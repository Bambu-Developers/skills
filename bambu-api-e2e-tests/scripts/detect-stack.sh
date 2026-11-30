#!/usr/bin/env bash
# detect-stack.sh — Detección determinista de lo que decide cómo escribir tests E2E de API:
# framework, runner de tests, librería HTTP de test, ORM/BD, suite e2e existente, cómo se
# levanta una BD de pruebas y qué script corre los e2e. No adivina leyendo nombres de carpetas.
#
# Uso: detect-stack.sh [ruta-del-proyecto]   (default: directorio actual)
# Salida: líneas key=value. Ver references/stack-detection.md para qué hacer con cada una.

set -u
P="${1:-.}"
PKG="$P/package.json"

EXCL=(--exclude-dir=node_modules --exclude-dir=.git --exclude-dir=dist --exclude-dir=build --exclude-dir=target --exclude-dir=.venv --exclude-dir=venv --exclude-dir=coverage)
PRUNE=(-not -path '*/node_modules/*' -not -path '*/.git/*' -not -path '*/dist/*' -not -path '*/build/*' -not -path '*/target/*' -not -path '*/.venv/*' -not -path '*/venv/*')

has_dep() {
  # $1 = paquete npm en dependencies/devDependencies
  [ -f "$PKG" ] || return 1
  if command -v node >/dev/null 2>&1; then
    node -e "const p=require(process.argv[1]);const d={...p.dependencies,...p.devDependencies};process.exit(d[process.argv[2]]?0:1)" "$(cd "$P" && pwd)/package.json" "$1" 2>/dev/null
  else
    grep -q "\"$1\"" "$PKG"
  fi
}
get_script() {
  [ -f "$PKG" ] && command -v node >/dev/null 2>&1 || return 0
  node -e "const p=require(process.argv[1]);process.stdout.write((p.scripts&&p.scripts[process.argv[2]])||'')" "$(cd "$P" && pwd)/package.json" "$1" 2>/dev/null
}
txt() { cat "$@" 2>/dev/null; }

PLAYWRIGHT="no"; LANG_="desconocido"; FW="desconocido"; ADAPTER=""; PM=""; RUNNER="ninguno"; HTTPLIB="ninguna"; ORM="ninguno"
E2E_SCRIPT=""; START_CMD=""; EXTRA=""

if [ -f "$PKG" ]; then
  LANG_="node"
  PM="npm"
  [ -f "$P/pnpm-lock.yaml" ] && PM="pnpm"
  [ -f "$P/yarn.lock" ] && PM="yarn"
  { [ -f "$P/bun.lock" ] || [ -f "$P/bun.lockb" ]; } && PM="bun"
  if has_dep "@nestjs/core"; then
    FW="nestjs"
    if has_dep "@nestjs/platform-fastify"; then ADAPTER="fastify"; else ADAPTER="express"; fi
  elif has_dep "fastify"; then FW="fastify"
  elif has_dep "hono"; then FW="hono"
  elif has_dep "koa"; then FW="koa"
  elif has_dep "express"; then FW="express"
  fi
  for r in jest vitest mocha; do has_dep "$r" && { RUNNER="$r"; break; }; done
  [ "$RUNNER" = "ninguno" ] && has_dep "node:test" && RUNNER="node:test"
  for l in supertest pactum light-my-request; do has_dep "$l" && { HTTPLIB="$l"; break; }; done
  [ "$HTTPLIB" = "ninguna" ] && [ "$FW" = "fastify" ] && HTTPLIB="fastify.inject (nativo)"
  [ "$HTTPLIB" = "ninguna" ] && [ "$ADAPTER" = "fastify" ] && HTTPLIB="ninguna (con adaptador fastify: supertest sobre getHttpServer() tras ready(), o app.inject)"
  for o in prisma typeorm sequelize mongoose drizzle-orm @mikro-orm/core knex; do has_dep "$o" && { ORM="$o"; break; }; done
  for s in test:e2e e2e test:integration test:api; do
    v="$(get_script "$s")"; [ -n "$v" ] && { E2E_SCRIPT="$PM run $s  (= $v)"; break; }
  done
  for s in start:dev dev start; do
    v="$(get_script "$s")"; [ -n "$v" ] && { START_CMD="$PM run $s  (= $v)"; break; }
  done
  has_dep "@testcontainers/postgresql" || has_dep "testcontainers" && EXTRA="${EXTRA}testcontainers "
  has_dep "nock" && EXTRA="${EXTRA}nock "
  has_dep "msw" && EXTRA="${EXTRA}msw "
  has_dep "@faker-js/faker" && EXTRA="${EXTRA}faker "
  has_dep "nestjs-i18n" && EXTRA="${EXTRA}nestjs-i18n "
  has_dep "@nestjs/swagger" && EXTRA="${EXTRA}@nestjs/swagger "
  { has_dep "@casl/ability" || has_dep "nest-casl"; } && EXTRA="${EXTRA}casl "
  { has_dep "@nestjs/jwt" || has_dep "passport-jwt" || has_dep "jsonwebtoken"; } && EXTRA="${EXTRA}jwt "
  has_dep "@nestjs/throttler" && EXTRA="${EXTRA}throttler "
  if has_dep "@playwright/test"; then
    PWCFG="$(cd "$P" && ls playwright.config.* 2>/dev/null | head -1)"
    PLAYWRIGHT="si${PWCFG:+ ($PWCFG)}"
  fi
elif [ -f "$P/pyproject.toml" ] || [ -f "$P/requirements.txt" ] || [ -f "$P/manage.py" ]; then
  LANG_="python"
  D="$(txt "$P/pyproject.toml" "$P/requirements.txt" "$P"/requirements*.txt)"
  if printf '%s' "$D" | grep -qi fastapi; then FW="fastapi"
  elif [ -f "$P/manage.py" ] || printf '%s' "$D" | grep -qi django; then FW="django"
  elif printf '%s' "$D" | grep -qi flask; then FW="flask"; fi
  printf '%s' "$D" | grep -qi pytest && RUNNER="pytest"
  [ "$RUNNER" = "ninguno" ] && [ "$FW" = "django" ] && RUNNER="django test (unittest)"
  if printf '%s' "$D" | grep -qi httpx; then HTTPLIB="httpx"
  elif [ "$FW" = "fastapi" ]; then HTTPLIB="fastapi.testclient (requiere httpx)"
  elif [ "$FW" = "django" ]; then HTTPLIB="rest_framework.test.APIClient / django.test.Client"
  elif [ "$FW" = "flask" ]; then HTTPLIB="app.test_client()"; fi
  printf '%s' "$D" | grep -qi sqlalchemy && ORM="sqlalchemy"
  [ "$FW" = "django" ] && ORM="django-orm"
  printf '%s' "$D" | grep -qi testcontainers && EXTRA="${EXTRA}testcontainers "
  printf '%s' "$D" | grep -qi 'factory.boy\|factory_boy' && EXTRA="${EXTRA}factory_boy "
  E2E_SCRIPT="pytest (revisa markers/carpetas e2e o integration)"
elif [ -f "$P/pom.xml" ] || compgen -G "$P/build.gradle*" >/dev/null; then
  LANG_="java/kotlin"
  D="$(txt "$P/pom.xml" "$P"/build.gradle*)"
  printf '%s' "$D" | grep -q spring-boot && FW="spring-boot"
  RUNNER="junit5"
  if printf '%s' "$D" | grep -q rest-assured; then HTTPLIB="rest-assured"
  else HTTPLIB="MockMvc / WebTestClient / TestRestTemplate (spring-boot-starter-test)"; fi
  printf '%s' "$D" | grep -q data-jpa && ORM="spring-data-jpa"
  printf '%s' "$D" | grep -q testcontainers && EXTRA="${EXTRA}testcontainers "
  [ -f "$P/pom.xml" ] && E2E_SCRIPT="mvn verify (failsafe *IT)" || E2E_SCRIPT="./gradlew test / integrationTest"
elif [ -f "$P/go.mod" ]; then
  LANG_="go"
  G="$(txt "$P/go.mod")"
  FW="net/http"
  printf '%s' "$G" | grep -q gin-gonic && FW="gin"
  printf '%s' "$G" | grep -q labstack/echo && FW="echo"
  printf '%s' "$G" | grep -q go-chi && FW="chi"
  printf '%s' "$G" | grep -q gofiber && FW="fiber"
  RUNNER="go test"; HTTPLIB="net/http/httptest"
  printf '%s' "$G" | grep -q gorm.io && ORM="gorm"
  printf '%s' "$G" | grep -q testcontainers && EXTRA="${EXTRA}testcontainers "
  E2E_SCRIPT="go test ./... (build tags e2e/integration si existen)"
fi

# --- Base de datos ---------------------------------------------------------------------------
DB="desconocida"
SCHEMA="$(find "$P" "${PRUNE[@]}" -name 'schema.prisma' -type f 2>/dev/null | head -1)"
if [ -n "$SCHEMA" ]; then
  DB="$(grep -A3 'datasource' "$SCHEMA" | grep -oE 'provider[[:space:]]*=[[:space:]]*"[a-z]+"' | head -1 | grep -oE '"[a-z]+"' | tr -d '"')"
  [ -z "$DB" ] && DB="desconocida"
fi
COMPOSE="$(find "$P" -maxdepth 2 \( -name 'docker-compose*.y*ml' -o -name 'compose*.y*ml' \) -type f 2>/dev/null | tr '\n' ' ')"
COMPOSE_DB=""
if [ -n "$COMPOSE" ]; then
  COMPOSE_DB="$(cat $COMPOSE 2>/dev/null | grep -oE 'image:[[:space:]]*[\"'"'"']?(postgres|postgis/postgis|mysql|mariadb|mongo|redis|mcr.microsoft.com/mssql/server)[^[:space:]\"'"'"']*' | sed -E 's/image:[[:space:]]*["'"'"']?//' | sort -u | tr '\n' ' ')"
fi
ENV_TEST="$(find "$P" -maxdepth 2 \( -name '.env.test' -o -name '.env.test.*' -o -name '.env.e2e' -o -name 'application-test.y*ml' -o -name 'application-test.properties' -o -name 'pytest.ini' \) -type f 2>/dev/null | tr '\n' ' ')"

# --- Suite e2e existente ---------------------------------------------------------------------
SUITE=""
for f in $(find "$P" "${PRUNE[@]}" -type f \( -name 'jest-e2e.json' -o -name 'vitest.e2e.config.*' -o -name '*.e2e-spec.ts' -o -name '*.e2e.spec.ts' -o -name '*.e2e.test.ts' -o -name '*IT.java' -o -name '*IT.kt' -o -name '*_e2e_test.go' \) 2>/dev/null | head -50); do
  SUITE="$SUITE$(dirname "${f#$P/}") "
done
SUITE="$(printf '%s' "$SUITE" | tr ' ' '\n' | sort -u | grep -v '^$' | tr '\n' ' ')"
for d in tests/e2e tests/integration test/e2e test/integration e2e; do
  [ -d "$P/$d" ] && case " $SUITE " in *" $d "*) ;; *) SUITE="$SUITE$d " ;; esac
done
N_SPECS="$(find "$P" "${PRUNE[@]}" -type f \( -name '*.e2e-spec.ts' -o -name '*.e2e.spec.ts' -o -name '*.e2e.test.ts' -o -name '*IT.java' -o -name '*IT.kt' -o -name '*_e2e_test.go' \) 2>/dev/null | wc -l | tr -d ' ')"
if [ "$LANG_" = "python" ]; then
  N_PY="$(find "$P" "${PRUNE[@]}" -type f -path '*e2e*' -name 'test_*.py' 2>/dev/null | wc -l | tr -d ' ')"
  N_SPECS=$((N_SPECS + N_PY))
fi

# --- Monorepo NestJS -----------------------------------------------------------------------
MONO=""
if [ "$FW" = "nestjs" ] && [ -f "$P/nest-cli.json" ] && grep -q '"monorepo"[[:space:]]*:[[:space:]]*true' "$P/nest-cli.json"; then
  MONO="si — apps: $(ls -d "$P"/apps/*/ 2>/dev/null | xargs -n1 basename 2>/dev/null | tr '\n' ' ')"
fi
SETUP_FN=""
if [ "$FW" = "nestjs" ]; then
  SETUP_FN="$(grep -rlE "${EXCL[@]}" --include='*.ts' 'export (async )?function (configure|setup|bootstrap)[A-Za-z]*\(app' "$P" 2>/dev/null | head -3 | tr '\n' ' ')"
fi

echo "lenguaje=$LANG_"
echo "framework=$FW"
[ -n "$ADAPTER" ] && echo "adaptador_http=$ADAPTER"
[ -n "$PM" ] && echo "gestor_paquetes=$PM"
[ -n "$MONO" ] && echo "monorepo_nest=$MONO"
echo "runner_tests=$RUNNER"
echo "lib_http_test=$HTTPLIB"
echo "orm=$ORM"
echo "base_datos=$DB"
echo "docker_compose=$(printf "%s" "${COMPOSE:-no}" | sed "s#$P/##g")"
[ -n "$COMPOSE_DB" ] && echo "imagenes_bd_compose=$COMPOSE_DB"
echo "config_entorno_test=$(printf "%s" "${ENV_TEST:-ninguna}" | sed "s#$P/##g")"
echo "suite_e2e_existente=${SUITE:-no}"
echo "specs_e2e_existentes=$N_SPECS"
echo "script_e2e=${E2E_SCRIPT:-ninguno}"
echo "comando_arranque=${START_CMD:-desconocido}"
[ "$FW" = "nestjs" ] && echo "funcion_setup_app_compartida=${SETUP_FN:-ninguna (los e2e deben replicar main.ts — ver references/nestjs-e2e.md)}"
echo "playwright=$PLAYWRIGHT"
echo "extras=${EXTRA:-ninguno}"
