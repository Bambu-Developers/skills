#!/usr/bin/env bash
# setup.sh — Verifica lo que necesita bambu-api-test-matrix y, opcionalmente, instala sus
# 3 subagentes en ~/.claude/agents/ para invocarlos por nombre.
#
# Uso:
#   bash scripts/setup.sh                 # verifica + pregunta si instalar agentes
#   bash scripts/setup.sh --with-agents   # además instala los agentes sin preguntar
#   bash scripts/setup.sh --check         # solo verifica, no cambia nada
#
# Idempotente. No requiere ningún MCP: la ejecución es curl + jq vía scripts/http-case.sh.

set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
AGENTS_SRC="$SKILL_DIR/references/agents"

ok()   { printf "  \033[32m✅\033[0m %s\n" "$1"; }
warn() { printf "  \033[33m⚠️ \033[0m %s\n" "$1"; }
bad()  { printf "  \033[31m❌\033[0m %s\n" "$1"; }

WITH_AGENTS=0; CHECK_ONLY=0
for a in "$@"; do
  case "$a" in
    --with-agents) WITH_AGENTS=1 ;;
    --check) CHECK_ONLY=1 ;;
  esac
done

echo "== Requisitos (obligatorios) =="
MISSING=0
for t in curl jq; do
  if command -v "$t" >/dev/null 2>&1; then ok "$t $($t --version 2>/dev/null | head -1)"
  else bad "$t NO encontrado (macOS: brew install $t · Debian/Ubuntu: apt install $t)"; MISSING=1; fi
done
if command -v node >/dev/null 2>&1; then ok "node $(node -v) (reporte HTML de evidencia)"; else warn "node no encontrado: no se generará reporte-evidencias.html (opcional, Node 18+)"; fi
command -v perl >/dev/null 2>&1 && ok "perl (redacción de cuerpos no-JSON)" || warn "perl no encontrado: los cuerpos no-JSON se omiten de la evidencia en vez de redactarse"

chmod +x "$SCRIPT_DIR"/*.sh 2>/dev/null || true

if [ "$CHECK_ONLY" -eq 0 ]; then
  echo ""
  echo "== Subagentes en ~/.claude/agents/ (opcional) =="
  DO_AGENTS=$WITH_AGENTS
  if [ "$DO_AGENTS" -eq 0 ]; then
    printf "  ¿Instalar api-explorer, api-runner y api-security-sast a nivel usuario? [s/N] "
    read -r resp < /dev/tty 2>/dev/null || resp="n"
    case "$resp" in s|S|si|Si|y|Y) DO_AGENTS=1 ;; esac
  fi
  if [ "$DO_AGENTS" -eq 1 ]; then
    mkdir -p "$HOME/.claude/agents"
    if cp "$AGENTS_SRC"/*.md "$HOME/.claude/agents/" 2>/dev/null; then
      ok "Agentes instalados: $(cd "$AGENTS_SRC" && ls *.md | tr '\n' ' ')"
      warn "Reinicia Claude Code para que detecte los agentes nuevos."
    else
      bad "No se pudieron copiar los agentes desde $AGENTS_SRC"
    fi
  else
    ok "Omitido. La skill igual delega leyendo los perfiles de references/agents/ como prompt."
  fi
fi

echo ""
echo "== Herramientas SAST (OPCIONALES) =="
for t in semgrep osv-scanner gitleaks; do
  command -v "$t" >/dev/null 2>&1 && ok "$t $($t --version 2>/dev/null | head -1)" || warn "$t no instalado (opcional: brew install $t)"
done

echo ""
if [ "$MISSING" -eq 1 ]; then
  bad "Faltan requisitos obligatorios: instala curl/jq antes de usar la skill."
  exit 1
fi
echo "Listo. Usa /bambu-api-test-matrix o 'genera la matriz de pruebas de la API de <URL>'."
