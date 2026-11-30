---
name: bambu-api-test-matrix
description: >
  Genera y ejecuta matrices de pruebas E2E manuales de una API backend (REST/HTTP) — contrato,
  funcional, flujos encadenados, validación y casos borde, autenticación y autorización por rol
  (incluido acceso a recursos de otro usuario / BOLA-IDOR) — en cualquier stack (NestJS, Express,
  Fastify, FastAPI, Django, Spring, Go…), con recetas más profundas para NestJS + Prisma. Descubre
  los endpoints desde OpenAPI/Swagger y desde el código, arma la matriz para aprobación, la ejecuta
  por lotes (un módulo por sub-agente; el orquestador solo coordina) con requests HTTP reales,
  guarda evidencia reproducible por caso (.http + respuesta, con secretos redactados), corre hasta
  completar todos los casos aprobados con gate de completitud (checkpoint/retomado si se corta),
  opcionalmente corre SAST (OWASP Top 10, OWASP API Top 10, CWE Top 25, secretos, CVEs) y cierra
  con calificación/ranking. Úsala cuando el usuario pida "matriz de pruebas de la API", "probar la
  API", "probar los endpoints", "QA del backend", "pruebas E2E del backend", "evidencia de pruebas
  de la API", "probar permisos/roles de la API", "test the API endpoints", "API test matrix" o
  "análisis de seguridad/SAST del backend". Es genérica: pregunta primero la URL base, el entorno,
  el repositorio y la autenticación antes de empezar. NO modifica el código del proyecto y NO
  escribe tests automatizados (para eso: bambu-api-e2e-tests).
---

# API Test Matrix (genérico)

Skill reutilizable y **auto-contenida** para levantar pruebas E2E **manuales** sobre la API de
cualquier backend. Es el equivalente backend de `bambu-e2e-test-matrix`: misma mecánica de
matriz → aprobación → ejecución por lotes → checkpoint → calificación, pero el "navegador" es
HTTP y la evidencia es el intercambio request/response en vez de video. Todo se genera y guarda
**en local**. Nunca modifica el código del backend bajo prueba.

## Cuándo cargar esta skill
Cárgala cuando el usuario pida una matriz de pruebas de la API, QA del backend, probar los
endpoints/permisos de un servicio, evidencia reproducible de pruebas de API, o un SAST del
backend.

**Cuándo NO**: si lo que se quiere es una suite automatizada versionada que corra en CI, usa
`bambu-api-e2e-tests`. Esta skill ejecuta y documenta una corrida de QA; no deja código de tests
en el repo. Tampoco es prueba de carga/estrés ni pentesting activo.

## Preparación (una sola vez por equipo)
Requiere `curl` y `jq` (el script de casos depende de ambos). Verifica y, opcionalmente, registra
los subagentes:

```bash
bash scripts/setup.sh            # verifica dependencias + pregunta si instalar agentes
bash scripts/setup.sh --check    # solo verifica
```

No hace falta ningún MCP: la ejecución es `curl` vía `scripts/http-case.sh`. Node 18+ es opcional:
solo lo usa el reporte HTML de evidencia (`scripts/build-evidence-report.mjs`).

## Recursos incluidos (léelos cuando apliquen)
No los cargues todos de entrada:

- `scripts/discover-api.sh` — detección determinista: stack, ORM, specs OpenAPI en el repo,
  y (si le pasas la URL base) qué ruta de Swagger/OpenAPI responde en vivo. Córrelo en la Fase 1.
- `scripts/http-case.sh` — ejecuta UNA request y guarda su evidencia (redactada) + resultado
  compacto. Es la única forma en que un runner toca la API. Ver `references/http-execution.md`.
- `scripts/build-evidence-report.mjs` — genera `reporte-evidencias.html`: un archivo autocontenido
  con toda la evidencia por caso (request, respuesta y body), filtros y botón para copiar el
  `.http`. Vuelve a pasar un redactor de JWT/Bearer/llaves AWS como red de seguridad.
- `references/api-discovery.md` — cómo construir el inventario de endpoints (OpenAPI → código →
  sondeo). Léela antes de la Fase 1 o de delegar al explorer.
- `references/api-case-catalog.md` — catálogo de casos por endpoint y por tipo de campo. Léela al
  armar la matriz.
- `references/http-execution.md` — uso de `http-case.sh`, variables encadenadas entre pasos,
  tokens por rol, redacción, limpieza de datos. Léela antes de la Fase 2.
- `references/seguridad-sast.md` — guía SAST para backend.
- `references/agents/` — perfiles de los 3 subagentes (ver "Delegación").
- `assets/templates/` — `matriz-api.csv`, `ESTADO-CORRIDA.md`, `reporte.md`.

## Delegación a subagentes
`api-explorer` (inventario de endpoints + casos candidatos), `api-runner` (ejecuta un lote/módulo
con `http-case.sh`), `api-security-sast` (SAST).

- Si corriste `scripts/setup.sh` instalando agentes, invócalos por nombre.
- Si no, **lee** `references/agents/<nombre>.md` y úsalo como prompt de un subagente
  `general-purpose`. Pásale siempre la **ruta absoluta de esta skill** para que encuentre
  `scripts/` y `references/`.

## 0. Reglas duras (siempre)
- **No modificar el código** del backend. El repo es solo referencia de lectura.
- **Dos fases**: primero la matriz (para aprobación), luego la ejecución.
- **El entorno manda sobre lo que se puede ejecutar** (punto 2 del intake). La API muta datos
  reales en cuanto haces un `POST`; no hay "llegar hasta el paso previo" como en un navegador.
  - `local` / `dev` / `qa` / `staging`: se ejecutan todos los casos aprobados, limpiando lo que
    se crea.
  - `prod`: **solo métodos seguros** (`GET`/`HEAD`/`OPTIONS`). Todo caso con `Muta=Si` queda
    `Blocked` con nota "no ejecutado en prod" salvo autorización explícita del usuario caso por
    caso. `http-case.sh` aplica este guardia de forma determinista (lee `.corrida.env`).
- Toda evidencia va a una carpeta local con fecha. Nunca a la nube.
- **Secretos fuera de la evidencia**: tokens, passwords, cookies y API keys nunca quedan en
  `.http`, respuestas, CSV ni reporte. `http-case.sh` redacta; tú no copies valores a mano.
  `.auth/` y `.vars.env` se borran al cerrar la corrida salvo que el usuario pida conservarlos.
- **Login con OTP/2FA**: DETENTE y pide el código al usuario en el chat. Nunca lo inventes ni leas
  su bandeja. Obtén el token **una vez por rol** y reutilízalo (ver Fase 2).
- **Nunca inventes credenciales** ni asumas `admin/admin`. Sin forma confirmada de obtener un
  token para un rol, los casos de ese rol quedan `Blocked` con esa nota.
- **Sin ataques**: nada de fuerza bruta, fuzzing masivo, payloads de inyección destructivos,
  carga/estrés ni DoS. Los casos de seguridad son funcionales y puntuales (¿responde 401/403
  donde debe? ¿filtra datos de otro usuario?). El SAST es estático y de solo lectura.
- **No dejar casos sin ejecutar**: todos los aprobados terminan `Passed`/`Failed`/`Blocked`. El
  gate de completitud (Fase 2) impide declarar terminado con `Pendiente`.

## 1. Intake — pregunta esto ANTES de empezar
En un solo mensaje, y espera respuesta (no repitas lo que el usuario ya dijo):

1. **URL base de la API** (obligatorio), incluyendo prefijo/versión si aplica
   (`https://api-dev.ejemplo.com/api/v1`).
2. **Entorno**: `local` | `dev` | `qa` | `staging` | `prod`. Explica que en `prod` solo se
   ejecutan lecturas.
3. **Autenticación**: tipo (Bearer/JWT, cookie de sesión, API key, OAuth client credentials,
   ninguna) y cómo se obtiene: endpoint de login + credenciales de prueba, o tokens que el usuario
   pega. **Roles** a probar (p. ej. admin, usuario normal) — para pruebas de autorización entre
   usuarios hacen falta **al menos dos usuarios del mismo rol** (dueño y ajeno). Avisa si el login
   pide OTP.
4. **Ruta local del repositorio** (opcional pero muy recomendado; solo lectura): de ahí salen
   DTOs, guards, reglas de negocio y el OpenAPI.
5. **Spec OpenAPI/Swagger**, si existe (URL o archivo). Si no lo saben, la Fase 1 la busca.
6. **Alcance**: módulos/recursos (o "todos").
7. **Carpeta de salida** (default: `./qa/api/<YYYY-MM-DD>/`).
8. **¿Incluir SAST?** (sí/no). Requiere el punto 4.
9. **Tamaño de lote** (casos por sub-agente). Default **20**, techo recomendado **35**: un caso de
   API consume mucho menos contexto que uno de navegador, pero los flujos encadenados y las
   respuestas grandes sí suman. Un módulo más grande se parte en sub-lotes.
10. **Modo de avance**: `interactivo` (default — se detiene entre módulos a confirmar) o
    `corrido` (sin parar; combinar con `/loop`, ver sección 5).
11. **Umbral de latencia** para marcar observaciones (default 2000 ms). Es una observación, no un
    fallo: esto no es prueba de rendimiento.

## 2. Fase 1 — Descubrimiento y matriz (NO ejecutar todavía)
1. Corre `scripts/discover-api.sh <ruta-repo> [url-base]`. Te dice stack, ORM, archivos OpenAPI y
   si hay Swagger vivo. Crea la carpeta de salida y su `.corrida.env` (formato en Fase 2, paso 2):
   el explorer también usa `http-case.sh` para sus `GET`. Si esos `GET` requieren sesión, obtén ya
   el token del rol de menor privilegio (Fase 2, paso 3).
2. Delega al subagente **`api-explorer`** (perfil `references/agents/api-explorer.md`) con: salida
   del paso 1, URL base, entorno, ruta del repo, spec OpenAPI, alcance y roles. El explorer arma el
   **inventario de endpoints** (método, ruta, auth requerida, roles, DTO de entrada, respuesta,
   códigos esperados) y propone casos usando `references/api-case-catalog.md`. En la exploración
   solo hace requests `GET` sin efectos laterales.
3. Construye `matriz-api.csv` en la salida (plantilla `assets/templates/matriz-api.csv`):

   `ID,Modulo,Metodo,Endpoint,Titulo,Tipo,Prioridad,Rol,Muta,Precondiciones,Pasos,Datos,Resultado_esperado,Estado,Status_obtenido,Tiempo_ms,Evidencia,Notas`

   - **ID**: `API-<MODULO>-###`. Pasos de un flujo: `API-ORD-004.s1`, `.s2`… (en la evidencia).
   - **Tipo**: `Contrato` | `Funcional` | `Flujo` | `Validacion` | `Borde` | `Negativo` | `Auth` |
     `Autorizacion` | `Seguridad`.
   - **Prioridad**: `Alta` | `Media` | `Baja`.
   - **Rol**: rol con el que se ejecuta (`anonimo`, `admin`, `usuario`, `usuario_b`…).
   - **Muta**: `Si` si el caso crea/modifica/borra datos (cualquier paso no-`GET`), `No` si no.
   - **Pasos**: requests numeradas en una celda (`1. POST /orders {...} → guarda id | 2. GET
     /orders/{{ORDER_ID}}`).
   - **Resultado_esperado**: siempre con **status esperado** + condición del cuerpo
     (`201; body.id es UUID; body.status = "PENDING"; no expone password`).
   - **Estado** = `Pendiente`; `Status_obtenido`, `Tiempo_ms`, `Evidencia`, `Notas` vacíos.
4. Cobertura mínima por endpoint en alcance (ver catálogo): contrato del happy path, validación
   de cada campo de entrada según su tipo, sin token / token inválido, rol sin permiso, recurso
   inexistente, recurso de otro usuario (si el recurso tiene dueño), y duplicados/conflictos si
   hay unicidad.
5. Lista aparte los **endpoints no documentados** (en código pero no en OpenAPI o viceversa):
   son hallazgos de contrato en sí mismos.
6. **DETENTE.** Muestra resumen (endpoints × tipos, casos que mutan, casos que quedarían
   `Blocked` por entorno o por falta de credenciales) y pide aprobación explícita.

## 3. Fase 2 — Ejecución (solo con aprobación; corre hasta terminar TODOS los casos)

> **Regla de oro: el orquestador NO llama a la API en su propio contexto.** Solo coordina:
> reparte lotes a `api-runner`, recibe resúmenes compactos y actualiza CSV +
> `ESTADO-CORRIDA.md`. Las respuestas HTTP (a veces de cientos de KB) viven en los runners.

**Abrir la sesión de ejecución:**
1. Lee `ESTADO-CORRIDA.md` si existe (retomado) o créalo desde la plantilla. No re-ejecutes
   módulos completos.
2. Escribe `<salida>/.corrida.env` (lo lee `http-case.sh`):
   ```
   BASE_URL=https://api-dev.ejemplo.com/api/v1
   ENTORNO=dev
   LATENCIA_MS=2000
   ```
3. **Tokens por rol, una sola vez**: obtén el token de cada rol (login vía
   `http-case.sh --capture-token`, o el token que pegó el usuario) y déjalo en
   `<salida>/.auth/tokens.env` (`TOKEN_ADMIN=…`, `TOKEN_USUARIO=…`). Detalle en
   `references/http-execution.md`. Los runners los usan con `--auth <rol>` sin ver el valor. El
   OTP solo se vuelve a pedir si un token expira de verdad.
4. **Arma los lotes**: casos `Pendiente` agrupados por módulo en el orden de la matriz; módulos
   grandes en sub-lotes (`USR-1`, `USR-2`). Dentro de un lote, los casos que dependen de datos
   creados por otro van después de él.

Estructura de salida:
```
<salida>/
├── matriz-api.csv          # los "GOALS": módulos = metas, casos = entregables
├── ESTADO-CORRIDA.md       # la "MEMORY": dónde vamos, qué sigue
├── inventario-endpoints.md # de la Fase 1
├── .corrida.env            # BASE_URL, ENTORNO, LATENCIA_MS
├── .auth/tokens.env        # tokens por rol — se borra al cerrar
├── .vars.env               # IDs encadenados entre pasos — se borra al cerrar
├── evidencias/
│   ├── <MODULO>.log.ndjson # bitácora continua del módulo (el análogo al video)
│   └── <MODULO>/<ID>.http · <ID>.response · <ID>.body
├── seguridad/              # solo si se habilitó SAST
├── reporte-evidencias.html # evidencia navegable y compartible (sección 6)
└── reporte.md
```

Por cada **lote**:
1. **Delega el lote a `api-runner`** (perfil `references/agents/api-runner.md`), uno por lote.
   Pásale: casos del lote, ruta de la salida, ruta absoluta de la skill, nombre del lote y
   umbral de latencia. Te devuelve una fila compacta por caso: `Estado`, `Status_obtenido`,
   `Tiempo_ms`, `Evidencia`, `Notas`.
2. **Concurrencia baja a propósito**: lotes secuenciales, máximo 2 a la vez y nunca dos lotes que
   toquen el mismo recurso o usen el mismo usuario para mutar. La API suele compartir base de
   datos real; requests concurrentes con la misma cuenta se pisan y generan falsos fallos.
3. **Vuelca el resumen al CSV**.
4. Si el runner reporta **token expirado** (401 en casos que deberían pasar): renueva el token de
   ese rol (pide OTP si aplica) y re-delega **solo los casos no ejecutados**.
5. **Checkpoint**: actualiza `ESTADO-CORRIDA.md` (lote completo, siguiente activo, "qué sigue").
6. **Entre módulos**: `interactivo` → DETENTE, muestra el resumen del módulo y pregunta si
   continúas; `corrido` → sigue.

**Gate de completitud:** cuenta `Estado=Pendiente` en el CSV. Si es > 0 la corrida NO terminó.
Solo se declara completa con `Pendiente == 0`. Nunca marques como ejecutado algo que no corrió.

**Cierre:** genera el reporte de evidencia (sección 6), borra `.auth/` y `.vars.env` (salvo que el usuario pida conservarlos) y confirma que
los registros de prueba creados se limpiaron; lista en el reporte los que no se pudieron borrar.

## 3bis. Fase 3 (opcional) — SAST
Si se habilitó y hay repo: delega a **`api-security-sast`** (perfil
`references/agents/api-security-sast.md`, guía `references/seguridad-sast.md`) con la ruta del
repo y la salida. Corre independiente de la Fase 2. Sus hallazgos entran al CSV como
`Tipo=Seguridad`, `Estado=Failed`, con `Evidencia` al reporte. Cuando un hallazgo estático se
pueda confirmar con un caso funcional no destructivo (p. ej. "este endpoint no tiene guard"),
propón añadir ese caso a la matriz — con aprobación — en vez de explotarlo.

## 4. Notas
- **Prefijo/versionado**: si la API usa `/api/v1`, ponlo en `BASE_URL` y escribe los endpoints de
  la matriz relativos a ella. Si hay varias versiones, un módulo por versión.
- **GraphQL / gRPC / WebSockets**: fuera de alcance de las recetas; si el usuario los incluye,
  avisa que solo se cubre lo que se pueda probar como HTTP (un `POST /graphql` sí; gRPC no).
- **Rate limiting**: si aparecen `429`, baja el ritmo (el runner espera `Retry-After`) y regístralo
  como observación, no como bug, salvo que el caso sea justamente de rate limit.

## 5. Continuidad — loop + memoria persistente
`matriz-api.csv` son los "GOALS" (módulos = metas, casos = entregables) y `ESTADO-CORRIDA.md` es
la "MEMORY". Cada sesión: **abrir** (leer ambos, ubicar módulo activo y `Pendiente`), **trabajar**
(un lote a la vez con checkpoint), **cerrar** (actualizar estado y "qué sigue").

Lo no ejecutado queda `Pendiente` explícito, nunca en silencio ni como hecho. Para retomar:
*"continúa la matriz de API pendiente en `<salida>`"*. Para retomar automático:
`/loop 20m continúa la matriz de API pendiente en <salida>`. Al retomar, verifica que los tokens
sigan vigentes antes de delegar el primer lote.

## 6. Calificación y ranking
Al cerrar (completa o parcial), añade a `reporte.md` (plantilla `assets/templates/reporte.md`):

- **Puntaje por caso**: `Passed` = 100, `Blocked` = 50, `Failed` = 0. `Pendiente` no entra al
  score (solo a Cobertura). Los `Blocked` por entorno `prod` o por falta de credenciales **no
  entran al score**: no son culpa del sistema; repórtalos aparte.
- **Peso por prioridad**: `Alta` = 3, `Media` = 2, `Baja` = 1.
- **Score por categoría** (`Σ(puntaje × peso) / Σ(peso)`):
  - Contrato
  - Funcional/Flujo
  - Validación (Validacion + Borde + Negativo)
  - Seguridad de acceso (Auth + Autorizacion)
- **Regla de severidad de acceso**: cualquier `Failed` de `Autorizacion` que exponga o modifique
  datos de otro usuario (BOLA/IDOR) o permita una acción a un rol sin permiso tope la
  Clasificación global en **C** como máximo, sin importar el score. Un backend que filtra datos
  ajenos no es "B" aunque el resto pase.
- **Score SAST** (si se corrió): 100 − (Crítica 40 · Alta 20 · Media 10 · Baja 5), piso 0.
  Independiente del global.
- **Score global**: ponderado por prioridad de todos los casos ejecutados que entran al score
  (excluye `Seguridad` de SAST).
- **Cobertura**: `ejecutados / total_aprobados`, siempre junto al score.
- **Clasificación**: `A` ≥90 · `B` 75–89 · `C` 60–74 · `D` <60 (aplicando el tope de acceso).
- **Ranking por módulo** de peor a mejor.
- **Observaciones de latencia**: endpoints sobre el umbral (tiempo de una sola request, no
  percentiles — dilo así).

`reporte.md` final: cobertura y conteo por estado, bugs con `Evidencia` (ruta al `.http`
reproducible), hallazgos de contrato (campos de más/de menos, códigos distintos a los
documentados, endpoints no documentados, datos sensibles expuestos), resumen SAST si aplica,
datos de prueba no limpiados, y la sección de calificación.

**Reporte de evidencia navegable** (siempre al cerrar, también en cierres parciales):
```bash
node <ruta-skill>/scripts/build-evidence-report.mjs <salida> --titulo "<sistema> · <entorno>"
```
Genera `<salida>/reporte-evidencias.html` desde la matriz y `evidencias/`; nunca lee `.auth/` ni
`.vars.env`. Si imprime `aviso=se redactaron N valores…`, algo se coló sin redactar: revisa de
dónde salió antes de compartir nada. Enlázalo desde `reporte.md`. Para publicarlo como Artifact
usa `--fragmento --salida-html <ruta>`. Sin Node, `reporte.md` + `evidencias/` siguen siendo la
evidencia completa; dilo en el reporte.
