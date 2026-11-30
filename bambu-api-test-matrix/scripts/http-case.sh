#!/usr/bin/env bash
# http-case.sh — Ejecuta UNA request HTTP de un caso de la matriz y guarda su evidencia.
#
# Es la única vía por la que un runner toca la API: así cada request deja evidencia uniforme,
# reproducible (.http) y SIN secretos (tokens, passwords, cookies y API keys se redactan).
#
# Uso:
#   http-case.sh --out <salida> --id <ID> --module <MOD> --method <M> --url <ruta|url> [opciones]
#
# Opciones:
#   --data '<json>' | --data @archivo   Cuerpo (admite {{VAR}}). Content-Type JSON por default.
#   --header 'K: V'                     Repetible. Admite {{VAR}}.
#   --auth <rol>                        Agrega 'Authorization: Bearer {{TOKEN_<ROL>}}'.
#   --cookies <nombre>                  Usa/actualiza el cookie jar <salida>/.auth/cookies-<nombre>.txt
#   --expect <codigos>                  Ej: 201 | 2xx | '400|422'. Calcula match=si/no.
#   --save-var NOMBRE=<filtro jq>       Repetible. Guarda un valor del body en <salida>/.vars.env
#   --capture-token <rol>=<filtro jq>   Guarda TOKEN_<ROL> del body en <salida>/.auth/tokens.env
#   --allow-mutation                    Permite métodos no seguros con ENTORNO=prod (autorización explícita).
#   --max-time <seg>                    Timeout (default 30).
#
# Variables: {{NOMBRE}} en url/headers/body se resuelve desde <salida>/.vars.env y
# <salida>/.auth/tokens.env; {{BASE_URL}} desde <salida>/.corrida.env. Una ruta que empieza
# con '/' se antepone con BASE_URL.
#
# Salida (stdout, key=value): id, status, esperado, match, tiempo_ms, lento, evidencia, body, vars
# Códigos de salida: 0 ejecutado (cualquier status HTTP) · 2 uso/variable sin resolver ·
#                    3 error de red (status=000, con evidencia) · 4 bloqueado por guardia de prod
#
# Requiere: bash 3.2+, curl, jq. Opcional: perl (redacción de cuerpos no-JSON).

set -u

die() { echo "error=$1" >&2; exit "${2:-2}"; }

command -v curl >/dev/null 2>&1 || die "curl no encontrado"
command -v jq   >/dev/null 2>&1 || die "jq no encontrado"

OUT=""; ID=""; MODULE=""; METHOD=""; URL_T=""; DATA_T=""; HAS_DATA=0
AUTH_ROLE=""; COOKIES=""; EXPECT=""; ALLOW_MUT=0; MAXT=30
HEADERS_T=(); SAVE_VARS=(); CAPTURE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --id) ID="$2"; shift 2 ;;
    --module) MODULE="$2"; shift 2 ;;
    --method) METHOD="$(printf '%s' "$2" | tr '[:lower:]' '[:upper:]')"; shift 2 ;;
    --url) URL_T="$2"; shift 2 ;;
    --data)
      HAS_DATA=1
      case "$2" in
        @*) f="${2#@}"; [ -f "$f" ] || die "no existe el archivo de datos $f"; DATA_T="$(cat "$f")" ;;
        *) DATA_T="$2" ;;
      esac
      shift 2 ;;
    --header) HEADERS_T+=("$2"); shift 2 ;;
    --auth) AUTH_ROLE="$2"; shift 2 ;;
    --cookies) COOKIES="$2"; shift 2 ;;
    --expect) EXPECT="$2"; shift 2 ;;
    --save-var) SAVE_VARS+=("$2"); shift 2 ;;
    --capture-token) CAPTURE="$2"; shift 2 ;;
    --allow-mutation) ALLOW_MUT=1; shift ;;
    --max-time) MAXT="$2"; shift 2 ;;
    -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
    *) die "opción desconocida: $1" ;;
  esac
done

[ -n "$OUT" ] && [ -n "$ID" ] && [ -n "$MODULE" ] && [ -n "$METHOD" ] && [ -n "$URL_T" ] \
  || die "faltan argumentos obligatorios (--out --id --module --method --url)"
[ -d "$OUT" ] || die "no existe la carpeta de salida $OUT"

case "$ID$MODULE" in *[!A-Za-z0-9._-]*) die "--id/--module solo admiten [A-Za-z0-9._-]" ;; esac

role_var() { printf 'TOKEN_%s' "$(printf '%s' "$1" | tr '[:lower:]-' '[:upper:]_')"; }

# --- Config de la corrida ----------------------------------------------------------------
conf_get() {
  # $1 = clave en .corrida.env; imprime el valor (sin hacer 'source' del archivo)
  [ -f "$OUT/.corrida.env" ] || return 0
  grep -E "^$1=" "$OUT/.corrida.env" | tail -1 | cut -d= -f2-
}
BASE_URL="$(conf_get BASE_URL)"; BASE_URL="${BASE_URL%/}"
ENTORNO="$(conf_get ENTORNO | tr '[:upper:]' '[:lower:]')"
LATENCIA_MS="$(conf_get LATENCIA_MS)"; LATENCIA_MS="${LATENCIA_MS:-2000}"

# --- Guardia de producción (determinista) -------------------------------------------------
case "$METHOD" in GET|HEAD|OPTIONS) SAFE=1 ;; *) SAFE=0 ;; esac
if [ "$ENTORNO" = "prod" ] && [ "$SAFE" -eq 0 ] && [ "$ALLOW_MUT" -eq 0 ]; then
  echo "id=$ID"
  echo "estado=Blocked"
  echo "razon=metodo $METHOD no permitido en ENTORNO=prod sin --allow-mutation"
  exit 4
fi

# --- Plantillas (lo que queda en evidencia) ----------------------------------------------
[ -n "$AUTH_ROLE" ] && HEADERS_T+=("Authorization: Bearer {{$(role_var "$AUTH_ROLE")}}")
if [ "$HAS_DATA" -eq 1 ]; then
  has_ct=0
  for h in ${HEADERS_T[@]+"${HEADERS_T[@]}"}; do
    case "$(printf '%s' "$h" | tr '[:upper:]' '[:lower:]')" in content-type:*) has_ct=1 ;; esac
  done
  [ "$has_ct" -eq 0 ] && HEADERS_T+=("Content-Type: application/json")
fi
case "$URL_T" in /*) URL_T="{{BASE_URL}}$URL_T" ;; esac

# --- Resolución de {{VAR}} (sin 'source' de archivos) -------------------------------------
subst() {
  local s="$1" f line k v
  s="${s//"{{BASE_URL}}"/$BASE_URL}"
  for f in "$OUT/.vars.env" "$OUT/.auth/tokens.env"; do
    [ -f "$f" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in ''|'#'*) continue ;; esac
      k="${line%%=*}"; v="${line#*=}"
      s="${s//"{{$k}}"/$v}"
    done < "$f"
  done
  printf '%s' "$s"
}
unresolved() {
  # imprime el primer {{NOMBRE}} sin resolver (solo el nombre, nunca un valor)
  printf '%s' "$1" | grep -oE '\{\{[A-Za-z0-9_]+\}\}' | head -1
}

URL="$(subst "$URL_T")"
[ -z "$BASE_URL" ] && case "$URL" in "{{BASE_URL}}"*|/*) die "BASE_URL no definido en $OUT/.corrida.env" ;; esac
u="$(unresolved "$URL")"; [ -n "$u" ] && die "variable sin resolver en url: $u"
HEADERS=()
for h in ${HEADERS_T[@]+"${HEADERS_T[@]}"}; do
  r="$(subst "$h")"; u="$(unresolved "$r")"; [ -n "$u" ] && die "variable sin resolver en header: $u"
  HEADERS+=("$r")
done
DATA=""
if [ "$HAS_DATA" -eq 1 ]; then
  DATA="$(subst "$DATA_T")"; u="$(unresolved "$DATA")"; [ -n "$u" ] && die "variable sin resolver en body: $u"
fi

# --- Redacción ----------------------------------------------------------------------------
SENSITIVE_KEYS='password|passwd|secret|token|otp|authorization|api[_-]?key|cookie|credential|cvv|card_?number|^pin$'
JQ_RED='def red: if type=="object" then with_entries(if (.key|test($re;"i")) then (if (.value|type)=="string" and (.value|contains("{{")) then . else .value="***REDACTED***" end) else (.value |= red) end) elif type=="array" then map(red) else . end; red'

redact_json_or_text() {
  # stdin -> stdout. JSON: redacta claves sensibles. Texto: redacta pares clave=valor sensibles.
  local tmp; tmp="$(mktemp)"; cat > "$tmp"
  if jq -e . "$tmp" >/dev/null 2>&1; then
    jq --arg re "$SENSITIVE_KEYS" "$JQ_RED" "$tmp"
  elif command -v perl >/dev/null 2>&1; then
    perl -pe 's/((?:password|passwd|secret|token|otp|api[_-]?key)[^=&\s"]*=)[^&\s]*/$1***REDACTED***/gi' "$tmp"
  else
    echo "<cuerpo no-JSON omitido de la evidencia: sin perl para redactarlo ($(wc -c < "$tmp" | tr -d ' ') bytes)>"
  fi
  rm -f "$tmp"
}
redact_header_line() {
  # Valores literales de headers sensibles -> ***REDACTED*** (las plantillas {{VAR}} se conservan)
  local line="$1" name lname
  name="${line%%:*}"; lname="$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')"
  case "$lname" in
    authorization|proxy-authorization|cookie|set-cookie|x-api-key|api-key|apikey|x-auth-token|x-access-token|x-csrf-token)
      case "$line" in *"{{"*) printf '%s' "$line" ;; *) printf '%s: ***REDACTED***' "$name" ;; esac ;;
    *) printf '%s' "$line" ;;
  esac
}
redact_url() {
  printf '%s' "$1" | sed -E 's/([?&][A-Za-z_]*([Tt]oken|[Kk]ey|[Ss]ecret|[Pp]assword|[Ss]ignature|[Ss]ig)=)[^&]*/\1***REDACTED***/g'
}

# --- Ejecución ---------------------------------------------------------------------------
EVD="$OUT/evidencias/$MODULE"; mkdir -p "$EVD"
HDR="$(mktemp)"; RAW="$(mktemp)"; REQ="$(mktemp)"
trap 'rm -f "$HDR" "$RAW" "$REQ"' EXIT

CURL=(curl -sS --max-time "$MAXT" -D "$HDR" -o "$RAW" -w '%{http_code} %{time_total}')
if [ "$METHOD" = "HEAD" ]; then CURL+=(-I); else CURL+=(-X "$METHOD"); fi
for h in ${HEADERS[@]+"${HEADERS[@]}"}; do CURL+=(-H "$h"); done
if [ "$HAS_DATA" -eq 1 ]; then printf '%s' "$DATA" > "$REQ"; CURL+=(--data-binary "@$REQ"); fi
if [ -n "$COOKIES" ]; then
  mkdir -p "$OUT/.auth"; JAR="$OUT/.auth/cookies-$COOKIES.txt"
  CURL+=(-b "$JAR" -c "$JAR")
fi
CURL+=("$URL")

W="$("${CURL[@]}" 2>"$REQ.err")"; RC=$?
STATUS="${W%% *}"; TT="${W#* }"
[ "$RC" -ne 0 ] && STATUS="000"
TIME_MS="$(awk -v t="${TT:-0}" 'BEGIN{printf "%d", t*1000}')"
NET_ERR=""; [ "$RC" -ne 0 ] && NET_ERR="$(head -1 "$REQ.err" 2>/dev/null)"
rm -f "$REQ.err"

# --- Match contra lo esperado --------------------------------------------------------------
MATCH="n/a"
if [ -n "$EXPECT" ]; then
  MATCH="no"
  OLDIFS="$IFS"; IFS='|'
  for p in $EXPECT; do
    case "$p" in
      [1-5]xx|[1-5]XX) [ "${STATUS:0:1}" = "${p:0:1}" ] && MATCH="si" ;;
      *) [ "$STATUS" = "$p" ] && MATCH="si" ;;
    esac
  done
  IFS="$OLDIFS"
fi
LENTO="no"; [ "$TIME_MS" -gt "$LATENCIA_MS" ] 2>/dev/null && LENTO="si"

# --- Extracción de variables y token (sobre el body crudo, ANTES de redactar) -------------
set_kv() {
  # $1 archivo, $2 clave, $3 valor — reemplaza la línea si ya existe
  local f="$1" tmp; tmp="$(mktemp)"
  [ -f "$f" ] && grep -vE "^$2=" "$f" > "$tmp"
  printf '%s=%s\n' "$2" "$3" >> "$tmp"; mv "$tmp" "$f"
}
SAVED=""; VAR_ERR=""
for sv in ${SAVE_VARS[@]+"${SAVE_VARS[@]}"}; do
  name="${sv%%=*}"; filt="${sv#*=}"
  val="$(jq -er "$filt" "$RAW" 2>/dev/null)"
  if [ $? -eq 0 ] && [ -n "$val" ] && [ "$(printf '%s' "$val" | wc -l | tr -d ' ')" = "0" ]; then
    set_kv "$OUT/.vars.env" "$name" "$val"; SAVED="${SAVED:+$SAVED,}$name"
  else
    VAR_ERR="${VAR_ERR:+$VAR_ERR,}$name"
  fi
done
TOKEN_OK=""
if [ -n "$CAPTURE" ]; then
  role="${CAPTURE%%=*}"; filt="${CAPTURE#*=}"
  tok="$(jq -er "$filt" "$RAW" 2>/dev/null)"
  if [ $? -eq 0 ] && [ -n "$tok" ]; then
    mkdir -p "$OUT/.auth"; touch "$OUT/.auth/tokens.env"; chmod 600 "$OUT/.auth/tokens.env"
    set_kv "$OUT/.auth/tokens.env" "$(role_var "$role")" "$tok"; TOKEN_OK="$(role_var "$role")"
  else
    TOKEN_OK="ERROR"
  fi
fi

# --- Evidencia -----------------------------------------------------------------------------
BASE="$EVD/$ID"
{
  echo "### $ID — $METHOD"
  echo "# Reproducible con REST Client / httpyac: define BASE_URL y los TOKEN_<ROL> de tu entorno."
  echo "$METHOD $(redact_url "$URL_T")"
  for h in ${HEADERS_T[@]+"${HEADERS_T[@]}"}; do redact_header_line "$h"; echo; done
  if [ "$HAS_DATA" -eq 1 ]; then echo; printf '%s' "$DATA_T" | redact_json_or_text; echo; fi
} > "$BASE.http"

{
  echo "# $ID $METHOD $(redact_url "$URL")"
  echo "# fecha $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "# status $STATUS · ${TIME_MS} ms · esperado ${EXPECT:-—} · match $MATCH"
  [ -n "$NET_ERR" ] && echo "# error_red $NET_ERR"
  echo
  tr -d '\r' < "$HDR" | while IFS= read -r line; do redact_header_line "$line"; echo; done
} > "$BASE.response"

CT="$(tr -d '\r' < "$HDR" | grep -i '^content-type:' | tail -1 | cut -d: -f2- | tr -d ' ')"
SIZE="$(wc -c < "$RAW" | tr -d ' ')"
LIMIT=102400
if [ "$SIZE" -eq 0 ]; then
  : > "$BASE.body"
elif jq -e . "$RAW" >/dev/null 2>&1; then
  jq --arg re "$SENSITIVE_KEYS" "$JQ_RED" "$RAW" > "$BASE.body"
elif printf '%s' "$CT" | grep -qiE '^(text/|application/(xml|x-www-form-urlencoded))'; then
  redact_json_or_text < "$RAW" > "$BASE.body"
else
  echo "<binario de $SIZE bytes, content-type ${CT:-desconocido}; no se guarda>" > "$BASE.body"
fi
BSIZE="$(wc -c < "$BASE.body" | tr -d ' ')"
if [ "$BSIZE" -gt "$LIMIT" ]; then
  head -c "$LIMIT" "$BASE.body" > "$BASE.body.tmp"
  printf '\n…[truncado: %s bytes en total]\n' "$BSIZE" >> "$BASE.body.tmp"
  mv "$BASE.body.tmp" "$BASE.body"
fi

REL_HTTP="evidencias/$MODULE/$ID.http"; REL_BODY="evidencias/$MODULE/$ID.body"
jq -nc \
  --arg id "$ID" --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg method "$METHOD" \
  --arg url "$(redact_url "$URL")" --arg status "$STATUS" --argjson ms "$TIME_MS" \
  --arg expect "$EXPECT" --arg match "$MATCH" --arg http "$REL_HTTP" \
  '{id:$id, ts:$ts, method:$method, url:$url, status:$status, ms:$ms, esperado:$expect, match:$match, evidencia:$http}' \
  >> "$OUT/evidencias/$MODULE.log.ndjson"

# --- Resultado compacto ----------------------------------------------------------------------
echo "id=$ID"
echo "status=$STATUS"
echo "esperado=${EXPECT:-}"
echo "match=$MATCH"
echo "tiempo_ms=$TIME_MS"
echo "lento=$LENTO"
echo "evidencia=$REL_HTTP"
echo "body=$REL_BODY"
[ -n "$SAVED" ] && echo "vars=$SAVED"
[ -n "$VAR_ERR" ] && echo "vars_error=$VAR_ERR"
[ -n "$TOKEN_OK" ] && echo "token=$TOKEN_OK"
[ -n "$NET_ERR" ] && echo "error_red=$NET_ERR"
[ "$RC" -ne 0 ] && exit 3
exit 0
