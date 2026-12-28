#!/usr/bin/env bash
# Compatible con el bash 3.2 y el awk que trae macOS.
set -u

usage() {
  cat <<'USAGE'
spec-check.sh [opciones] [spec...] — verifica que cada spec cumpla las reglas de su estado

  spec           Número (04), nombre (SPEC-04) o ruta. Sin ninguno, revisa todos.
  --as <estado>  Evalúa los specs indicados como si ya estuvieran en ese estado. Sirve para
                 validar una transición antes de escribirla: --as Approved 04
  --dir <ruta>   Directorio de specs. Por default: docs/specs si existe, si no specs.
  -h, --help

In review, Approved e Implemented:
  1. Las 7 secciones obligatorias existen y tienen contenido (`N/A — <razón>` cuenta).
  2. No quedan placeholders {{ASÍ}} de la plantilla fuera de código.
  3. La línea `> **Depends on:**` se entiende (`—` si no hay ninguna) y toda dependencia
     existe. Avisa, sin fallar, si alguna está Obsolete.
Approved e Implemented, además:
  4. Open questions está ausente o vacía. Un subtítulo dentro cuenta como pregunta.
  5. Acceptance criteria tiene al menos un ítem `- [ ]` o `- [x]`.
  6. Toda dependencia está Approved o Implemented; para Implemented, todas Implemented.
Draft y Obsolete solo necesitan un Status reconocible.

Solo lectura. Sale 0 si todos cumplen, 1 si algún spec incumple su estado.

Encabezados aceptados:
  Context                  Contexto
  Goals                    Objetivos, Metas
  Non-goals                No objetivos, No metas, Fuera de alcance
  Functional requirements  Requisitos funcionales, Requerimientos funcionales
  Interfaces & contracts   Interfaces y contratos
  Edge cases               Casos borde, Casos de borde, Casos límite
  Acceptance criteria      Criterios de aceptación
  Open questions           Preguntas abiertas
USAGE
}

. "$(dirname "$0")/spec-lib.sh" || exit 1

die() { echo "$*" >&2; exit 1; }

SPECS_DIR=""
AS=""
TARGETS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || die "--dir necesita una ruta"; SPECS_DIR="$2"; shift 2 ;;
    --as)
      [ $# -ge 2 ] || die "--as necesita un estado"
      AS=$(norm_status "$2")
      case "$AS" in
        "In review"|Approved|Implemented) ;;
        *) die "--as acepta In review, Approved o Implemented (recibió \"$2\")" ;;
      esac
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Opción desconocida: $1" >&2; usage >&2; exit 1 ;;
    *) TARGETS+=("$1"); shift ;;
  esac
done

if [ -z "$SPECS_DIR" ]; then
  if [ -d docs/specs ]; then SPECS_DIR="docs/specs"; else SPECS_DIR="specs"; fi
fi

ERRORS=0
CHECKED=0
WARNINGS=0
err()  { echo "  ✗ $*"; ERRORS=$((ERRORS + 1)); }
warn() { echo "  ! $*"; WARNINGS=$((WARNINGS + 1)); }

specs_numbered() {
  local dir="$1" number="$2" file n
  for file in "$dir"/SPEC-[0-9]*.md; do
    [ -e "$file" ] || continue
    n=$(basename "$file" | sed -n 's/^SPEC-\([0-9][0-9]*\).*/\1/p')
    [ "$((10#$n))" -eq "$((10#$number))" ] && printf '%s\n' "$file"
  done
}

body_problems() {
  LC_ALL=C awk -v approval_rules="$2" '
    function alias(key, names,   n, i, parts) {
      n = split(names, parts, "|")
      for (i = 1; i <= n; i++) KEY[parts[i]] = key
    }
    function required(key, name, names) {
      ORDER[++TOTAL] = key; NAME[key] = name; alias(key, names)
    }
    function heading_level(s) {
      if (s !~ /^ ? ? ?#+[ \t]/) return 0
      match(s, /#+/)
      return RLENGTH
    }
    function heading_name(s) {
      sub(/^[ ]*#+[ \t]+/, "", s); sub(/[ \t]+#+[ \t]*$/, "", s)
      gsub(/á|Á/, "a", s); gsub(/é|É/, "e", s); gsub(/í|Í/, "i", s)
      gsub(/ó|Ó/, "o", s); gsub(/ú|Ú/, "u", s)
      gsub(/[^ -~]/, "", s)
      s = tolower(s)
      gsub(/&/, " and ", s); gsub(/[^a-z]+/, " ", s); gsub(/^ | $/, "", s)
      return s
    }
    function names_open_questions(name, level) {
      if (level < 2) return 0
      if (name ~ /(^| )(open|pending|unresolved) questions?( |$)/) return 1
      if (name ~ /(^| )(preguntas?|dudas?) (abiertas?|pendientes?|sin resolver|por resolver)( |$)/) return 1
      return level == 2 && name ~ /^(questions|preguntas|dudas|pendientes)$/
    }
    function indent_of(s,   i, c, n) {
      for (i = 1; (c = substr(s, i, 1)) == " " || c == "\t"; i++) n += (c == "\t") ? 4 - n % 4 : 1
      return n + 0
    }
    function list_text_column(s) {
      match(s, /^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/)
      s = substr(s, 1, RLENGTH); gsub(/[^ \t]/, " ", s)
      return indent_of(s)
    }
    function fence_len(s,   c, n) {
      c = substr(s, 1, 1)
      if (c != "`" && c != "~") return 0
      for (n = 1; substr(s, n + 1, 1) == c; n++) ;
      return n >= 3 ? n : 0
    }
    function content(s) {
      if (section == "") return
      if (section == "open" && pending == "") pending = s
      filled[section] = 1
    }
    function without_code_spans(s,   out, ticks, rest, tail, closed) {
      while (match(s, /`+/)) {
        ticks = RLENGTH
        out = out substr(s, 1, RSTART - 1)
        rest = tail = substr(s, RSTART + ticks)
        closed = 0
        while (!closed && match(tail, /`+/)) {
          if (RLENGTH == ticks) closed = 1
          tail = substr(tail, RSTART + RLENGTH)
        }
        if (closed) out = out "code"
        s = closed ? tail : rest
      }
      return out s
    }
    function without_code_and_comments(s,   i, prose) {
      s = without_code_spans(s)
      while (s != "") {
        i = index(s, comment ? "-->" : "<!--")
        if (!i) { if (!comment) prose = prose s; break }
        if (comment) { s = substr(s, i + 3); comment = 0 }
        else { prose = prose substr(s, 1, i - 1); s = substr(s, i + 4); comment = NR }
      }
      return prose
    }
    function says_nothing(s) {
      sub(/^[ \t>]*([-*+][ \t]+|[0-9]+[.)][ \t]+)?(\[[ xX]\])?/, "", s)
      s = tolower(s)
      if (section == "open" && s ~ /^[ \t]*n\/a[ \t]*(—|–|-|:)/) return 1
      gsub(/—|–/, "", s); gsub(/[-_*.: \t]/, "", s)
      if (section == "open" && s ~ /^(none|ninguna)$/) return 1
      return s == "" || s == "n/a"
    }
    BEGIN {
      required("context", "Context", "context|contexto")
      required("goals", "Goals", "goals|objetivos|metas")
      required("nongoals", "Non-goals", "non goals|no objetivos|no metas|fuera de alcance")
      required("functional", "Functional requirements", "functional requirements|requisitos funcionales|requerimientos funcionales")
      required("interfaces", "Interfaces & contracts", "interfaces and contracts|interfaces y contratos|interfaces and contratos")
      required("edge", "Edge cases", "edge cases|casos borde|casos de borde|casos limite")
      required("criteria", "Acceptance criteria", "acceptance criteria|criterios de aceptacion")
    }
    { sub(/\r$/, "") }

    fence {
      s = $0; sub(/^[ \t>]+/, "", s)
      if (substr(s, 1, 1) == fence_char && fence_len(s) >= fence) {
        rest = substr(s, fence_len(s) + 1)
        if (rest ~ /^[ \t]*$/) { fence = 0; after_blank = 1; next }
      }
      if ($0 ~ /[^ \t]/) content($0)
      next
    }
    !/[^ \t]/ { after_blank = 1; next }
    !comment {
      indent = indent_of($0)
      list_item = /^[ \t]*([-*+]|[0-9]+[.)])[ \t]/
      if (indented_code && indent < list_column + 4) indented_code = 0

      s = $0; sub(/^[ \t>]*([-*+][ \t]+|[0-9]+[.)][ \t]+)?/, "", s)
      n = fence_len(s)
      if (!indented_code && n && !(substr(s, 1, 1) == "`" && index(substr(s, n + 1), "`"))) {
        fence = n; fence_char = substr(s, 1, 1); fence_line = NR
        next
      }

      if (after_blank && !list_item && indent >= list_column + 4) indented_code = 1
      if (indented_code) { content($0); after_blank = 0; next }

      if (list_item) list_column = list_text_column($0)
      else if (after_blank && indent < list_column) list_column = indent
      after_blank = 0
    }
    {
      prose = without_code_and_comments($0)

      s = prose
      while (match(s, /[{][{][ ]*[A-Z][A-Z0-9_]*[ ]*[}][}]/)) {
        print "línea " NR ": placeholder sin llenar " substr(s, RSTART, RLENGTH)
        s = substr(s, RSTART + RLENGTH)
      }

      level = heading_level(prose)
      if (level) {
        list_column = 0; after_blank = 1
        name = heading_name(prose)
        if (names_open_questions(name, level)) {
          if (section != "open") { around_open = section; open_level = level }
          else if (level < open_level) open_level = level
          section = "open"
        }
        else if (level <= 2) {
          section = (level == 2 && name in KEY) ? KEY[name] : ""
          if (section != "") seen[section] = 1
        }
        else if (section == "open" && level <= open_level) section = around_open
        else if (section == "open") {
          sub(/^[ ]*#+[ \t]+/, "", prose)
          if (!says_nothing(prose)) content(prose)
        }
        next
      }

      if (section == "criteria" && prose ~ /^[ \t]*[-*+][ \t]+\[[ xX]\][ \t]+[^ \t]/) items++

      if (!says_nothing(prose)) content(prose)
    }
    END {
      if (fence) print "línea " fence_line ": bloque de código sin cerrar; oculta el resto del archivo"
      if (comment) print "línea " comment ": comentario HTML sin cerrar; oculta el resto del archivo"
      for (i = 1; i <= TOTAL; i++) {
        k = ORDER[i]
        if (!(k in seen)) print "falta la sección \"" NAME[k] "\""
        else if (!(k in filled)) print "\"" NAME[k] "\" está vacía" (k == "criteria" ? "" : " (si no aplica: N/A — <razón>)")
      }
      if (approval_rules) {
        if (("criteria" in filled) && !items) print "\"Acceptance criteria\" no tiene ningún ítem `- [ ]`"
        if ("open" in filled) {
          sub(/^[ \t]+/, "", pending)
          print "\"Open questions\" tiene pendientes: " pending
        }
      }
    }
  ' "$1"
}

says_no_deps() {
  case "$(printf '%s' "$1" | trim)" in
    ""|—*|–*|-*|[Nn]/[Aa]*|[Nn]one*|[Nn]ingun*|[Nn]ada*) return 0 ;;
  esac
  return 1
}

check_spec() {
  local file="$1" base dir status approval_rules problems problem deps dep found dep_status
  base=$(basename "$file"); dir=$(dirname "$file")
  CHECKED=$((CHECKED + 1))

  status=$(spec_status "$file")
  case "$status" in
    Draft|"In review"|Approved|Implemented|Obsolete) ;;
    "") err "$base: no tiene línea \`> **Status:**\`"; return ;;
    *)  err "$base: Status no reconocido: \"$status\""; return ;;
  esac
  [ -n "$AS" ] && status="$AS"

  case "$status" in
    Draft|Obsolete) return ;;
    "In review") approval_rules=0 ;;
    *) approval_rules=1 ;;
  esac

  problems=$(body_problems "$file" "$approval_rules") || die "no se pudo analizar $file"
  if [ -n "$problems" ]; then
    while IFS= read -r problem; do err "$base ($status): $problem"; done <<PROBLEMS
$problems
PROBLEMS
  fi

  if ! deps=$(deps_field "$file"); then
    err "$base ($status): no encuentro la línea \`> **Depends on:**\` (sin dependencias se escribe \`—\`)"
    return
  fi
  if [ -z "$(norm_deps "$deps")" ] && ! says_no_deps "$deps"; then
    err "$base ($status): no entiendo \`Depends on: $deps\`; se espera \`SPEC NN\` o \`—\`"
  fi

  for dep in $(norm_deps "$deps" | tr ',' ' '); do
    found=$(specs_numbered "$dir" "$dep")
    case "$(printf '%s' "$found" | grep -c .)" in
      0) err "$base ($status): depende de SPEC $dep, que no existe en $dir"; continue ;;
      1) ;;
      *) err "$base ($status): depende de SPEC $dep, y hay varios archivos con ese número"; continue ;;
    esac
    dep_status=$(spec_status "$found")
    case "$status/$dep_status" in
      */Implemented|Approved/Approved) ;;
      "In review/Obsolete") warn "$base ($status): depende de SPEC $dep, que está Obsolete; así no se podrá aprobar" ;;
      "In review"/*) ;;
      Approved/*) err "$base ($status): depende de SPEC $dep, que está ${dep_status:-sin Status}; debe estar Approved o Implemented" ;;
      Implemented/*) err "$base ($status): depende de SPEC $dep, que está ${dep_status:-sin Status}; debe estar Implemented" ;;
    esac
  done
}

if [ "${#TARGETS[@]}" -eq 0 ]; then
  [ -z "$AS" ] || die "--as necesita que indiques qué spec evaluar"
  [ -d "$SPECS_DIR" ] || die "no existe el directorio $SPECS_DIR"
  for file in "$SPECS_DIR"/SPEC-[0-9]*.md; do
    [ -e "$file" ] && check_spec "$file"
  done
else
  for target in "${TARGETS[@]}"; do
    if [ -f "$target" ]; then check_spec "$target"; continue; fi
    nn=$(basename "$target" | sed -n -E 's/^(SPEC[- ]*)?([0-9]+).*/\2/p')
    [ -n "$nn" ] || die "no entiendo qué spec es \"$target\""
    found=$(specs_numbered "$SPECS_DIR" "$nn")
    case "$(printf '%s' "$found" | grep -c .)" in
      0) err "no existe SPEC $nn en $SPECS_DIR" ;;
      1) check_spec "$found" ;;
      *) err "hay varios archivos con el número $nn en $SPECS_DIR" ;;
    esac
  done
fi

if [ "$ERRORS" -gt 0 ]; then
  echo "$ERRORS problema(s) en $CHECKED spec(s) revisado(s)."
  exit 1
fi
echo "  ✓ $CHECKED spec(s) revisado(s), sin problemas."
[ "$WARNINGS" -eq 0 ] || echo "  $WARNINGS aviso(s)."
