# bambu-api-test-matrix

Skill de Claude Code para **QA E2E manual de APIs backend** (REST/HTTP), en cualquier stack
(NestJS, Express, Fastify, FastAPI, Django, Spring, Go…) con recetas más profundas para
NestJS + Prisma. Es el equivalente backend de `bambu-e2e-test-matrix`: descubre los endpoints,
arma una matriz de casos para tu aprobación, la ejecuta por lotes con requests reales, deja
evidencia reproducible por caso y cierra con calificación y ranking. Todo local; nunca modifica el
código del backend.

Cubre: contrato, funcional, flujos encadenados (crear → leer → editar → borrar), validación por
tipo de campo, casos borde, autenticación, **autorización por rol y por objeto** (usuario B
accediendo a recursos de usuario A, asignación masiva), exposición de datos sensibles y,
opcionalmente, SAST (OWASP Top 10, OWASP API Top 10, CWE Top 25, secretos, CVEs).

## Estructura (auto-contenida)

```
bambu-api-test-matrix/
├── SKILL.md                     # el orquestador: intake, fases, reglas, calificación
├── scripts/
│   ├── setup.sh                 # verifica curl/jq + (opcional) instala los subagentes
│   ├── discover-api.sh          # stack, ORM, OpenAPI en repo y en vivo (determinista)
│   ├── http-case.sh             # ejecuta UNA request y guarda evidencia redactada
│   └── build-evidence-report.mjs # reporte-evidencias.html navegable (Node 18+, opcional)
├── references/
│   ├── api-discovery.md         # cómo armar el inventario de endpoints
│   ├── api-case-catalog.md      # casos por endpoint y por tipo de campo
│   ├── http-execution.md        # uso de http-case.sh, tokens por rol, encadenado, limpieza
│   ├── seguridad-sast.md        # SAST para backend + revisión dirigida OWASP API Top 10
│   └── agents/                  # api-explorer · api-runner · api-security-sast
└── assets/templates/            # matriz-api.csv · ESTADO-CORRIDA.md · reporte.md
```

## Instalación

```bash
npx skills add Bambu-Developers/skills/bambu-api-test-matrix

# …o manualmente, a nivel usuario o proyecto
cp -R bambu-api-test-matrix ~/.claude/skills/
cp -R bambu-api-test-matrix <tu-proyecto>/.claude/skills/
```

Verifica requisitos (solo `curl` y `jq`; no necesita ningún MCP) y, si quieres, instala los
subagentes para invocarlos por nombre:

```bash
bash ~/.claude/skills/bambu-api-test-matrix/scripts/setup.sh
```

## Uso

```text
/bambu-api-test-matrix
```

o en lenguaje natural: *"genera la matriz de pruebas de la API de órdenes en
https://api-dev.ejemplo.com/api/v1, incluye permisos por rol y SAST"*.

La skill pregunta el intake (URL base, **entorno**, autenticación y roles, repo, OpenAPI,
alcance, salida, SAST, tamaño de lote, modo de avance, umbral de latencia), arma el inventario y
la matriz (**Fase 1**), **espera tu aprobación** y ejecuta (**Fase 2**; **Fase 3** SAST si la
pediste).

### Salida

```text
qa/api/<fecha>/
├── matriz-api.csv            # casos: Estado, Status_obtenido, Tiempo_ms, Evidencia, Notas
├── ESTADO-CORRIDA.md         # checkpoint: módulos completos, activo, qué sigue
├── inventario-endpoints.md   # endpoints + discrepancias de contrato
├── evidencias/
│   ├── <MODULO>.log.ndjson   # bitácora continua del módulo
│   └── <MODULO>/<ID>.http    # request reproducible (REST Client / httpyac), sin secretos
│                 <ID>.response · <ID>.body
├── seguridad/                # solo si pediste SAST
├── reporte-evidencias.html   # evidencia navegable: filtros, request/respuesta/body, copiar .http
└── reporte.md                # bugs, contrato, autorización, calificación 0-100 + ranking
```

`reporte-evidencias.html` es un solo archivo sin dependencias: se puede mandar por correo o
adjuntar a un ticket tal cual. Los `.http` guardan la request con plantillas (`{{BASE_URL}}`, `{{TOKEN_ADMIN}}`), así que
cualquiera del equipo puede reproducir un bug con su propio token.

## Límites (explícitos)

- No modifica el código del backend ni escribe tests automatizados — para una suite versionada
  que corra en CI usa **`bambu-api-e2e-tests`**.
- En `prod` solo ejecuta lecturas (`GET`/`HEAD`/`OPTIONS`); el resto queda `Blocked` salvo
  autorización explícita caso por caso.
- No es pentesting activo, DAST, fuzzing ni prueba de carga. Los casos de seguridad son
  requests puntuales con su status esperado; el SAST es estático.
- No inventa credenciales: sin forma real de obtener un token para un rol, sus casos quedan
  `Blocked`.
- GraphQL solo como `POST` HTTP; gRPC y WebSockets fuera de alcance.

Licencia: MIT · Bambu Tech Services.
