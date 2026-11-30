#!/usr/bin/env bash
# discover-api.sh — Punto de partida determinista de la Fase 1: qué stack es, dónde está el
# contrato (OpenAPI) y cuántas rutas declara el código. No adivina leyendo prosa.
#
# Uso: discover-api.sh [ruta-repo] [url-base]
#   ruta-repo  default: directorio actual. Solo lectura.
#   url-base   opcional. Si se pasa, sondea (solo GET) rutas típicas de Swagger/OpenAPI.
#
# Salida: líneas key=value. Ver references/api-discovery.md para qué hacer con cada una.

set -u
REPO="${1:-.}"
BASE_URL="${2:-}"; BASE_URL="${BASE_URL%/}"

PRUNE=(-not -path '*/node_modules/*' -not -path '*/.git/*' -not -path '*/dist/*' -not -path '*/build/*' -not -path '*/target/*' -not -path '*/.venv/*' -not -path '*/venv/*' -not -path '*/vendor/*' -not -path '*/coverage/*')

grep_count() {
  # $1 regex extendida, $2 globs de archivo separados por espacio. Imprime nº de coincidencias.
  local re="$1" incs=() g
  for g in $2; do incs+=(--include="$g"); done
  grep -rEoh "${incs[@]}" --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=dist \
    --exclude-dir=build --exclude-dir=target --exclude-dir=.venv --exclude-dir=venv \
    --exclude-dir=coverage --exclude-dir=test --exclude-dir=tests "$re" "$REPO" 2>/dev/null | wc -l | tr -d ' '
}
has_text() { grep -qsE "$1" "$2" 2>/dev/null; }

# --- Stack ----------------------------------------------------------------------------------
FRAMEWORK="desconocido"; LANG_="desconocido"; ROUTES="0"; ROUTE_HINT=""
PKG="$REPO/package.json"
if [ -f "$PKG" ]; then
  LANG_="node"
  if   has_text '"@nestjs/core"' "$PKG"; then FRAMEWORK="nestjs"
  elif has_text '"fastify"' "$PKG";       then FRAMEWORK="fastify"
  elif has_text '"hono"' "$PKG";          then FRAMEWORK="hono"
  elif has_text '"koa"' "$PKG";           then FRAMEWORK="koa"
  elif has_text '"express"' "$PKG";       then FRAMEWORK="express"
  fi
elif [ -f "$REPO/pyproject.toml" ] || [ -f "$REPO/requirements.txt" ] || [ -f "$REPO/manage.py" ]; then
  LANG_="python"
  PYDEPS="$(cat "$REPO/pyproject.toml" "$REPO/requirements.txt" 2>/dev/null)"
  if   printf '%s' "$PYDEPS" | grep -qi 'fastapi'; then FRAMEWORK="fastapi"
  elif [ -f "$REPO/manage.py" ] || printf '%s' "$PYDEPS" | grep -qi 'django'; then FRAMEWORK="django"
  elif printf '%s' "$PYDEPS" | grep -qi 'flask'; then FRAMEWORK="flask"
  fi
elif [ -f "$REPO/pom.xml" ] || compgen -G "$REPO/build.gradle*" >/dev/null; then
  LANG_="java/kotlin"
  if cat "$REPO/pom.xml" "$REPO"/build.gradle* 2>/dev/null | grep -q 'spring-boot'; then FRAMEWORK="spring-boot"; fi
elif [ -f "$REPO/go.mod" ]; then
  LANG_="go"
  if   has_text 'gin-gonic/gin' "$REPO/go.mod"; then FRAMEWORK="gin"
  elif has_text 'labstack/echo' "$REPO/go.mod"; then FRAMEWORK="echo"
  elif has_text 'go-chi/chi' "$REPO/go.mod";    then FRAMEWORK="chi"
  elif has_text 'gofiber/fiber' "$REPO/go.mod"; then FRAMEWORK="fiber"
  else FRAMEWORK="net/http"; fi
fi

case "$FRAMEWORK" in
  nestjs)
    ROUTES="$(grep_count '@(Get|Post|Put|Patch|Delete|Options|Head|All)\(' '*.ts')"
    ROUTE_HINT="decoradores @Get/@Post/... en *.controller.ts; prefijo en @Controller() + setGlobalPrefix/enableVersioning en main.ts" ;;
  express|koa|hono|fastify)
    ROUTES="$(grep_count '\b(app|router|r|fastify|server)\.(get|post|put|patch|delete)\(' '*.ts *.js *.mjs')"
    ROUTE_HINT="llamadas app/router.<método>(); revisa también app.use('/prefijo', router)" ;;
  fastapi)
    ROUTES="$(grep_count '@[A-Za-z_]+\.(get|post|put|patch|delete)\(' '*.py')"
    ROUTE_HINT="decoradores @router.<método> / @app.<método>; prefijos en include_router(prefix=...)" ;;
  django)
    ROUTES="$(grep_count '\b(path|re_path)\(' 'urls.py')"
    ROUTE_HINT="urls.py (path/re_path) + routers de DRF (router.register) — cada ViewSet expande varias rutas" ;;
  flask)
    ROUTES="$(grep_count '\.route\(' '*.py')"
    ROUTE_HINT="decoradores @app.route / @bp.route; prefijo en register_blueprint(url_prefix=...)" ;;
  spring-boot)
    ROUTES="$(grep_count '@(Get|Post|Put|Patch|Delete|Request)Mapping' '*.java *.kt')"
    ROUTE_HINT="@GetMapping/... en @RestController; prefijo en @RequestMapping de la clase y server.servlet.context-path" ;;
  gin|echo|chi|fiber|net/http)
    ROUTES="$(grep_count '\.(GET|POST|PUT|PATCH|DELETE|Get|Post|Put|Patch|Delete|HandleFunc|Handle)\(' '*.go')"
    ROUTE_HINT="registro de handlers (r.GET, e.POST, mux.HandleFunc); revisa grupos/subrouters" ;;
esac

# --- ORM (para saber qué es dueño de qué y cómo limpiar datos) ------------------------------
ORM="ninguno-detectado"
if [ -f "$PKG" ]; then
  for o in prisma typeorm sequelize mongoose drizzle-orm @mikro-orm/core knex; do
    has_text "\"$o\"" "$PKG" && { ORM="$o"; break; }
  done
elif [ "$LANG_" = "python" ]; then
  printf '%s' "${PYDEPS:-}" | grep -qi sqlalchemy && ORM="sqlalchemy"
  [ "$FRAMEWORK" = "django" ] && ORM="django-orm"
elif [ "$LANG_" = "java/kotlin" ]; then
  cat "$REPO/pom.xml" "$REPO"/build.gradle* 2>/dev/null | grep -q 'data-jpa' && ORM="spring-data-jpa"
elif [ "$LANG_" = "go" ]; then
  has_text 'gorm.io' "$REPO/go.mod" && ORM="gorm"
fi

# --- Contrato OpenAPI -----------------------------------------------------------------------
SPEC_FILES="$(find "$REPO" "${PRUNE[@]}" -type f \( -iname 'openapi*.json' -o -iname 'openapi*.y*ml' -o -iname 'swagger*.json' -o -iname 'swagger*.y*ml' \) 2>/dev/null | head -10 | tr '\n' ' ')"
SWAGGER_CODE="no"
case "$FRAMEWORK" in
  nestjs) [ -f "$PKG" ] && has_text '"@nestjs/swagger"' "$PKG" && SWAGGER_CODE="si (@nestjs/swagger; ruta en SwaggerModule.setup de main.ts)" ;;
  express|koa|hono|fastify) [ -f "$PKG" ] && grep -qsE '"(swagger-ui-express|@fastify/swagger|swagger-jsdoc|@hono/zod-openapi)"' "$PKG" && SWAGGER_CODE="si (librería de swagger en package.json)" ;;
  fastapi) SWAGGER_CODE="si (FastAPI expone /openapi.json y /docs por default salvo que se deshabilite)" ;;
  django) printf '%s' "${PYDEPS:-}" | grep -qiE 'drf-spectacular|drf-yasg' && SWAGGER_CODE="si (drf-spectacular/drf-yasg)" ;;
  spring-boot) cat "$REPO/pom.xml" "$REPO"/build.gradle* 2>/dev/null | grep -q 'springdoc' && SWAGGER_CODE="si (springdoc: /v3/api-docs)" ;;
esac
NEST_SWAGGER_PATH=""
if [ "$FRAMEWORK" = "nestjs" ]; then
  NEST_SWAGGER_PATH="$(grep -rhoE --include='main.ts' --exclude-dir=node_modules "SwaggerModule\.setup\(\s*['\"][^'\"]+" "$REPO" 2>/dev/null | head -1 | sed -E "s/.*['\"]//")"
fi

# --- Sondeo en vivo (solo GET, solo si se pasó url-base) ------------------------------------
LIVE="no-sondeado"
if [ -n "$BASE_URL" ] && command -v curl >/dev/null 2>&1; then
  LIVE="no-encontrado"; TMPF="$(mktemp)"
  ORIGIN="$(printf '%s' "$BASE_URL" | sed -E 's#^(https?://[^/]+).*#\1#')"
  CANDS="/openapi.json /swagger.json /api-docs /api-docs-json /docs-json /swagger-json /api/docs-json /v3/api-docs /api/schema/ /swagger/v1/swagger.json"
  [ -n "$NEST_SWAGGER_PATH" ] && CANDS="/$NEST_SWAGGER_PATH-json /${NEST_SWAGGER_PATH}/json $CANDS"
  for root in "$BASE_URL" "$ORIGIN"; do
    for p in $CANDS; do
      u="$root$p"
      code="$(curl -s -o "$TMPF" -w '%{http_code}' --max-time 5 "$u" 2>/dev/null)"
      if [ "$code" = "200" ] && grep -qE '"(openapi|swagger)"[[:space:]]*:' "$TMPF" 2>/dev/null; then
        LIVE="$u"; break 2
      fi
    done
  done
  rm -f "$TMPF"
fi

echo "lenguaje=$LANG_"
echo "framework=$FRAMEWORK"
echo "orm=$ORM"
echo "rutas_declaradas_aprox=$ROUTES"
echo "donde_buscar_rutas=$ROUTE_HINT"
echo "openapi_en_repo=${SPEC_FILES:-ninguno}"
echo "openapi_generado_por_codigo=$SWAGGER_CODE"
[ -n "$NEST_SWAGGER_PATH" ] && echo "nest_swagger_path=/$NEST_SWAGGER_PATH"
echo "openapi_en_vivo=$LIVE"
