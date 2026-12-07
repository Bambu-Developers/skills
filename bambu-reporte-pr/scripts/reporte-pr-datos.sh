#!/usr/bin/env bash
# Recolecta la actividad de GitHub del usuario (PRs propios, PRs revisados y commits)
# dentro de un rango de fechas, para el comando /reporte-pr.
# Uso: reporte-pr-datos.sh [inicio] [fin]
# Formatos aceptados: 2026-09-11, 2026-sep-11, 2026-SEP-9
# Sin argumentos: de lunes de esta semana a hoy.

set -uo pipefail

FROM="${1:-}"
TO="${2:-}"
MAX_PRS="${MAX_PRS:-40}"

norm_fecha() {
  local raw y mon d m
  raw=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  if [[ "$raw" =~ ^([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})$ ]]; then
    printf '%s-%02d-%02d' "${BASH_REMATCH[1]}" "$((10#${BASH_REMATCH[2]}))" "$((10#${BASH_REMATCH[3]}))"
    return 0
  fi
  if [[ "$raw" =~ ^([0-9]{4})-([a-z]{3})[a-z]*-([0-9]{1,2})$ ]]; then
    y="${BASH_REMATCH[1]}"; mon="${BASH_REMATCH[2]}"; d="${BASH_REMATCH[3]}"
    case "$mon" in
      ene|jan) m=01 ;; feb) m=02 ;; mar) m=03 ;; abr|apr) m=04 ;;
      may) m=05 ;; jun) m=06 ;; jul) m=07 ;; ago|aug) m=08 ;;
      sep|set) m=09 ;; oct) m=10 ;; nov) m=11 ;; dic|dec) m=12 ;;
      *) return 1 ;;
    esac
    printf '%s-%s-%02d' "$y" "$m" "$((10#$d))"
    return 0
  fi
  return 1
}

if [[ -z "$FROM" ]]; then
  dow=$(date +%u)
  FROM=$(date -v-$((dow - 1))d +%F)
fi
[[ -z "$TO" ]] && TO=$(date +%F)

FROM=$(norm_fecha "$FROM") || { echo "ERROR: fecha inicio invalida (usa YYYY-MM-DD, p.ej. 2026-09-09)"; exit 1; }
TO=$(norm_fecha "$TO") || { echo "ERROR: fecha fin invalida (usa YYYY-MM-DD, p.ej. 2026-09-11)"; exit 1; }
[[ "$FROM" > "$TO" ]] && { echo "ERROR: la fecha inicio ($FROM) es posterior a la fecha fin ($TO)"; exit 1; }
[[ "$(date -j -f %Y-%m-%d "$FROM" +%F 2>/dev/null)" == "$FROM" ]] || { echo "ERROR: la fecha inicio ($FROM) no existe en el calendario"; exit 1; }
[[ "$(date -j -f %Y-%m-%d "$TO" +%F 2>/dev/null)" == "$TO" ]] || { echo "ERROR: la fecha fin ($TO) no existe en el calendario"; exit 1; }

command -v gh >/dev/null 2>&1 || { echo "ERROR: gh no esta instalado"; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq no esta instalado"; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "ERROR: gh no esta autenticado (corre: gh auth login)"; exit 1; }

REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null) || {
  echo "ERROR: ejecuta el comando dentro de un repositorio de GitHub"; exit 1; }
ME=$(gh api user --jq .login 2>/dev/null)

echo "REPO: $REPO"
echo "USUARIO: $ME"
echo "RANGO: $FROM .. $TO"
echo

# --- Commits locales (sirven para atribuir el dia real de trabajo) ---
COMMITS=$(git log --all --no-merges \
  --author="$(git config user.email)" \
  --author="$(git config user.name)" \
  --since="$FROM 00:00" --until="$TO 23:59:59" \
  --pretty='%ad|%s' --date=short 2>/dev/null | awk '!seen[$0]++')

# --- Dias del rango con nombre y actividad ---
DIAS=(lunes martes miercoles jueves viernes sabado domingo)
echo "## DIAS DEL RANGO"
d="$FROM"
while [[ "$d" < "$TO" || "$d" == "$TO" ]]; do
  n=$(date -j -f %Y-%m-%d "$d" +%u)
  tipo="habil"; [[ "$n" -ge 6 ]] && tipo="fin-de-semana"
  c=$(printf '%s\n' "$COMMITS" | grep -c "^$d|" || true)
  echo "$d | ${DIAS[$((n - 1))]} | $tipo | commits: $c"
  d=$(date -j -v+1d -f %Y-%m-%d "$d" +%F)
done
echo

# --- PRs propios: creados o mergeados dentro del rango ---
authored=$( { gh search prs --repo "$REPO" --author=@me --created="$FROM..$TO" --limit "$MAX_PRS" --json number -q '.[].number' 2>/dev/null
              gh search prs --repo "$REPO" --author=@me --merged-at="$FROM..$TO" --limit "$MAX_PRS" --json number -q '.[].number' 2>/dev/null; } | sort -un)

echo "## PRS PROPIOS"
[[ -z "$authored" ]] && echo "(ninguno)"
for n in $authored; do
  gh pr view "$n" --repo "$REPO" \
    --json number,title,state,createdAt,mergedAt,additions,deletions,changedFiles,commits,body 2>/dev/null |
    jq -r '
      "- #\(.number) | \(.title)",
      "  estado: \(.state) | creado: \(.createdAt[0:10]) | merge: \((.mergedAt // "-")[0:10]) | +\(.additions)/-\(.deletions) en \(.changedFiles) archivos",
      "  commits: " + ([.commits[] | "\(.authoredDate[0:10]) \(.messageHeadline)"] | unique | .[0:8] | join(" ; ")),
      "  resumen: " + (((.body // "") | gsub("[\r\n]+"; " "))[0:200])
    '
done
echo

# --- PRs revisados por mi dentro del rango ---
reviewed=$(gh search prs --repo "$REPO" --reviewed-by=@me --updated="$FROM..$TO" --limit "$MAX_PRS" --json number -q '.[].number' 2>/dev/null | sort -un)

echo "## PRS REVISADOS POR MI"
found_review=0
for n in $reviewed; do
  out=$(gh pr view "$n" --repo "$REPO" \
    --json number,title,author,additions,deletions,changedFiles,reviews 2>/dev/null |
    jq -r --arg me "$ME" --arg f "$FROM" --arg t "$TO" '
      . as $pr
      | [ (.reviews // [])[]
          | select(.author.login == $me and (.submittedAt | type == "string")
                   and .submittedAt[0:10] >= $f and .submittedAt[0:10] <= $t) ] as $mine
      | if ($mine | length) == 0 then empty else
          "- #\($pr.number) | \($pr.title)",
          "  autor: \($pr.author.login) | +\($pr.additions)/-\($pr.deletions) en \($pr.changedFiles) archivos",
          "  mis revisiones: " + ([$mine[] | "\(.submittedAt[0:10]) \(.state)"] | join(" ; "))
        end
    ')
  [[ -n "$out" ]] && { echo "$out"; found_review=1; }
done
[[ "$found_review" -eq 0 ]] && echo "(ninguno)"
echo

# --- Commits locales ---
echo "## COMMITS LOCALES (sin merges, todas las ramas locales)"
if [[ -z "$COMMITS" ]]; then echo "(ninguno)"; else printf '%s\n' "$COMMITS" | sort -r | head -200; fi
