# Compatible con bash 3.2.

drop_reason_after_dash() {
  local label="${1%%—*}"
  printf '%s' "${label%% - *}"
}
unaccent()   { LC_ALL=C sed 's/ó/o/g'; }
drop_emoji() { LC_ALL=C tr -d '\200-\377'; }
trim()       { sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'; }

norm_status() {
  local label
  label=$(drop_reason_after_dash "$1" | unaccent | drop_emoji | trim)
  case "$label" in
    Draft|Borrador)            printf 'Draft' ;;
    "In review"|"En revision") printf 'In review' ;;
    Approved|Aprobado)         printf 'Approved' ;;
    Implemented|Implementado)  printf 'Implemented' ;;
    Obsolete|Obsoleto)         printf 'Obsolete' ;;
    *)                         printf '%s' "$label" ;;
  esac
}

norm_deps() {
  printf '%s' "$1" \
    | LC_ALL=C sed -E \
        -e 's/(SPEC-[0-9]+)-([a-z][^] ),]*|[^] ),]*[.]md)/\1/g' \
        -e 's#https?://[^ )]*/(pull|issues)/[0-9]+##g' \
        -e 's/PR ?#?[0-9]+//g' \
        -e 's/[0-9a-f]{7,40}//g' \
    | grep -o '[0-9][0-9]*' \
    | awk '{ printf "%02d\n", $1 }' \
    | sort -u \
    | tr '\n' ',' \
    | sed 's/,$//'
}

header_field() {
  local file="$1" label_regex="$2"
  grep -m1 -E "^> \*\*($label_regex):\*\*" "$file" 2>/dev/null | sed -E "s/^> \*\*($label_regex):\*\*[[:space:]]*//"
}

deps_field() {
  awk '
    found && (/^>?[ \t\r]*$/ || /^> *[*][*]/ || /^#/) { exit }
    found { sub(/^>/, ""); printf " %s", $0; next }
    /^> [*][*](Depends on|Depende de):[*][*]/ {
      sub(/^> [*][*][^*]*[*][*][ \t]*/, ""); printf "%s", $0; found = 1
    }
    END { exit !found }
  ' "$1"
}

spec_status() { norm_status "$(header_field "$1" 'Status|Estado')"; }
spec_deps()   { norm_deps "$(deps_field "$1")"; }
