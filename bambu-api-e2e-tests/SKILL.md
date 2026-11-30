---
name: bambu-api-e2e-tests
description: >
  Genera y actualiza suites de tests E2E/integración de API para cualquier backend HTTP (NestJS,
  Express, Fastify, FastAPI, Django, Spring, Go…), con recetas detalladas para NestJS + Prisma +
  Jest + supertest. A partir de un endpoint, recurso o flujo crítico, escribe tests versionados
  que levantan la app real (pipes, guards, filtros e interceptores de verdad) contra una base de
  datos de pruebas aislada, y cubren happy path, contrato de respuesta, validación sistemática
  por tipo de campo del DTO (email inválido, letras en un numérico, longitud máxima, enums, ids
  mal formados, campos desconocidos), autenticación, autorización por rol y por objeto (usuario B
  sobre recursos de usuario A, asignación masiva), 404/409 y flujos encadenados. Confirma status
  codes y forma real de errores contra la app corriendo antes de escribir aserciones, nunca a
  ciegas desde el código. Úsala cuando el usuario diga "genera tests e2e de la API", "tests de
  integración del endpoint…", "prueba este endpoint/controller", "cubre los edge cases de este
  DTO", "agrega tests e2e del módulo de órdenes", "que un cambio en el backend no rompa la API",
  "write API e2e tests for…", "supertest tests for…", "tests de API con Playwright", "smoke de
  la API contra staging/QA", "Playwright API testing", o pida reducir regresiones del backend.
  Tiene dos modos: en proceso (default, p. ej. supertest) y caja negra con Playwright
  APIRequestContext contra un servidor corriendo o un entorno desplegado.
  Detecta el stack antes de asumir convenciones. NO escribe tests unitarios con mocks (para NestJS
  eso es bambu-nest-test), NO configura CI y NO corre contra bases de datos que no sean de
  pruebas.
---

# bambu-api-e2e-tests

Genera suites E2E de API — tests que hacen requests HTTP reales a la aplicación levantada en
memoria (o en un puerto), atravesando todo el stack hasta una base de datos de pruebas — cubriendo
de forma sistemática happy paths, contrato, validación, autenticación y autorización. Es el
equivalente backend de `bambu-playwright-qa-e2e`: el objetivo es cazar regresiones que los tests
unitarios con mocks no ven (un `ValidationPipe` mal configurado, un guard que se cayó, un filtro de
excepciones que cambió la forma del error, una consulta que dejó de filtrar por dueño).

## Cuándo usar este skill
- El usuario pide tests e2e/integración para un endpoint, recurso, módulo o flujo del backend.
- Pide cubrir los edge cases de validación de un DTO/schema a nivel HTTP.
- Quiere que un cambio en el backend no rompa la API sin que nadie se entere (tests como gate).

**Cuándo NO usarla:**
- Tests unitarios con mocks de servicios/DTOs/controllers → en NestJS usa `bambu-nest-test`.
- Ejecutar una corrida de QA manual con evidencia y calificación → `bambu-api-test-matrix`.
- Configurar CI/CD. Esta skill escribe los tests y deja documentado cómo correrlos.
- Pruebas de carga, contract testing entre servicios con broker (Pact) o fuzzing.

Si el proyecto es NestJS, carga también `bambu-nest-rules` si está disponible: los tests deben
reflejar las convenciones de implementación (DTOs con i18n, filtros globales, CASL).

## Paso 0 — Detectar stack, suite existente y base de pruebas
1. Corre `scripts/detect-stack.sh <ruta-del-proyecto>`. Es determinista; no adivines el framework.
   Lee `references/stack-detection.md` para traducir su salida a decisiones (runner, librería
   HTTP, dónde van los archivos).
2. Si el usuario no indicó endpoint/recurso/flujo concreto, **pregúntale** antes de seguir. No
   elijas uno "representativo" por tu cuenta.
3. **Suite existente** (`suite_e2e_existente` ≠ `no`): lee 1–2 specs existentes y su config, y
   síguelos — estructura de carpetas, helpers de bootstrap, factories, cómo autentican, cómo
   limpian. Extiende; no crees una suite paralela.
4. **Base de datos de pruebas** — lee `references/test-data-isolation.md`. Antes de correr nada
   confirma que existe una forma aislada (BD de pruebas en docker compose, Testcontainers,
   SQLite/BD en memoria solo si el proyecto ya lo usa así). **Nunca** corras e2e contra una BD
   cuya URL no sea inequívocamente de pruebas: los e2e truncan tablas. Si no hay ninguna, propón
   la opción más simple que encaje con el proyecto y pide confirmación antes de añadir
   infraestructura.
5. **Elegir el modo** (decláralo al usuario en una línea antes de escribir):
   - **En proceso** (default): la app se levanta dentro del test (supertest, `TestClient`,
     `MockMvc`…). Es lo correcto para la suite de regresión del backend en CI: permite falsear
     fronteras externas, verificar en BD y firmar tokens con la app.
   - **Playwright API (caja negra)**: requests a un servidor corriendo con `APIRequestContext`.
     Úsalo si la suite debe correr contra un **entorno desplegado** (smoke post-deploy), si el
     proyecto **ya usa `@playwright/test`** (`playwright=si` en la detección) y el equipo quiere un
     solo runner o mezclar UI + API, o si el usuario lo pide. Receta y límites en
     `references/playwright-api.md`.
   - Pueden convivir: en proceso para CI del backend, Playwright para smoke contra entornos.
6. Si falta el runner o la librería HTTP, instálalos como devDependencies con el gestor detectado
   (p. ej. `supertest` + `@types/supertest`).

## Paso 1 — Leer, y confirmar en vivo (el código es una hipótesis)
1. Para cada endpoint en alcance, lee: ruta final (prefijo global + versión + controller +
   método), DTO/schema de entrada y sus validaciones, guards/roles/policies, servicio (reglas de
   negocio, unicidad, dueño del recurso, transiciones de estado) y qué devuelve.
2. **Confirma en vivo** lo que no se ve en el controller: levanta la app contra la BD de pruebas
   (o escribe primero un test-sonda mínimo que imprima status y cuerpo) y verifica:
   - status reales: ¿400 o 422 para validación? ¿403 o 404 para recurso ajeno? ¿201 o 200 en alta?
   - **forma real del cuerpo de error** (la define el filtro global de excepciones, no el
     controller) y, con i18n, en qué idioma llega según `Accept-Language`;
   - si los campos desconocidos se ignoran o rechazan (`whitelist`/`forbidNonWhitelisted`) y si
     hay coerción de tipos (`transform`);
   - la forma real de la respuesta (envoltorio `{ data, meta }`, serialización de fechas/decimales,
     campos excluidos);
   - en NestJS: qué configura `main.ts` que el `TestingModule` **no** aplica solo — ver
     `references/nestjs-e2e.md`. Es la fuente número uno de e2e que pasan en test y fallan en
     producción (o al revés).
3. Si algo observado contradice lo que el código sugiere, gana lo observado para entender el
   comportamiento, pero pregúntate si lo observado es correcto (ver Paso 4).

## Paso 2 — Matriz de casos
Usa `references/edge-case-catalog.md`: por cada endpoint, los casos de endpoint que apliquen
(auth, roles, BOLA, 404, 409, mass assignment, paginación…) y, por cada campo de entrada, los
casos de su tipo. Sin inventar validaciones que el Paso 1 no confirmó — pero si un campo
*debería* validarse y no lo hace, eso es un bug a reportar, no un caso a omitir. Reglas de negocio
concretas (topes, ventanas, transiciones) → casos en el límite exacto (±1).

Muestra la matriz resumida (endpoint × casos) al usuario antes de escribir si son más de ~25
casos o si añade infraestructura; si es acotada, procede.

## Paso 3 — Escribir los tests
1. **App real, dependencias externas falsas**: se levanta el módulo raíz real con su
   configuración global; solo se sustituyen las fronteras externas (correo, SMS, pagos, storage,
   APIs de terceros, colas) con fakes o interceptores HTTP (`nock`/`msw`/`respx`/WireMock).
   **Nunca** se desactivan guards ni pipes para que un test pase.
2. **Autenticación real**: tokens obtenidos por el endpoint de login real con usuarios sembrados,
   o firmados con el mismo servicio/secret de pruebas de la app. Un helper por rol. Ver
   `references/authenticated-endpoints.md`.
3. **Datos**: cada test crea lo que necesita con factories/helpers (o usa una semilla mínima
   conocida) y no depende del orden de ejecución. Valores únicos por test para unicidad.
   Limpieza según la estrategia del Paso 0.
4. **Estructura**: un archivo por recurso/módulo (`test/orders.e2e-spec.ts`), `describe` por
   endpoint (`describe('POST /orders')`), un `it` por caso con nombre que diga el comportamiento
   (`'rechaza qty = 0 con 400'`). Idioma de los nombres = idioma del proyecto.
5. **Aserciones de contrato**, no solo de status: tipos y presencia de campos clave, ausencia de
   campos sensibles, que el efecto se persistió (un `GET` posterior o una consulta directa al ORM
   de pruebas), y en errores la forma del cuerpo y qué campo falló — sin acoplarse a textos
   completos que cambian con i18n, salvo que el proyecto ya lo haga.
6. Las recetas por stack están en `references/stack-detection.md`; la receta completa NestJS +
   Prisma + Jest + supertest en `references/nestjs-e2e.md`; el modo caja negra en
   `references/playwright-api.md` (ahí cambian las reglas de datos: nunca truncar un entorno
   desplegado, cada test borra lo que crea).

## Paso 4 — Correr hasta que pase (sin maquillar bugs)
Corre la suite (`script_e2e` de la detección, o el comando que corresponda). Ante un fallo:
- Si el test asumió mal (ruta, status, forma), vuelve a confirmar en vivo y corrige el test.
- Si **la app** se comporta mal (un 500 ante un id inválido, un 200 donde debía ser 403, un campo
  sensible expuesto), **no ajustes la aserción al bug**. Deja el test afirmando el comportamiento
  correcto, márcalo como fallo conocido con el mecanismo del runner (`it.failing` en Jest,
  `@pytest.mark.xfail(strict=True)`, `@Disabled("BUG: …")`) con un comentario que describa el bug,
  y repórtalo. Si el usuario prefiere otra cosa, que lo decida él.
- Corre la suite **dos veces** seguidas: si la segunda falla y la primera no, hay datos que no se
  limpian o dependencia de orden.

## Paso 5 — Reporte final
- Qué endpoints y casos quedaron cubiertos (tabla breve) y cómo correr la suite.
- **Bugs reales** encontrados (con el test que los demuestra), especialmente autorización,
  validación ausente y exposición de datos.
- Riesgos de la configuración del test (p. ej. "`main.ts` y el helper de test duplican la
  configuración global; si alguien cambia uno sin el otro, los e2e mienten" → proponer extraer una
  función compartida, sin hacerlo sin permiso).
- Qué regresión futura detectaría cada grupo de tests.

## Reglas clave
- **Nunca** escribas aserciones sin haber confirmado status y forma de error reales (Paso 1).
- **Nunca** asumas el stack — corre `detect-stack.sh`.
- **Nunca** corras e2e contra una BD que no sea de pruebas; ante la duda, detente y pregunta.
- **Nunca** desactives guards, pipes o filtros globales para que un test pase, ni mockees el
  servicio bajo prueba (eso es un unit test, no un e2e).
- **Nunca** ajustes una aserción a un comportamiento incorrecto: márcalo como fallo conocido y
  repórtalo.
- **Nunca** pongas credenciales reales ni secretos de otros entornos en los tests o en
  `.env.test` versionado.
- **Nunca** corras una suite que muta datos contra producción, ni compartas un reporte de
  Playwright con traces: los traces guardan el header `Authorization` y la password del login en
  claro. Contra entornos compartidos, `trace: 'off'` y evidencia por adjuntos redactados.
- **Nunca** omitas los casos de autenticación/autorización de un endpoint protegido salvo que el
  usuario pida explícitamente solo happy path.

## Archivos de referencia
- `scripts/detect-stack.sh` — detección determinista (framework, runner, librería HTTP, ORM, BD,
  suite existente, script e2e).
- `references/stack-detection.md` — de la salida del script a decisiones, con receta mínima por
  stack.
- `references/nestjs-e2e.md` — receta completa NestJS + Prisma + Jest + supertest y sus gotchas.
- `references/test-data-isolation.md` — BD de pruebas, guardia de seguridad, limpieza, factories,
  paralelismo, fakes de servicios externos.
- `references/edge-case-catalog.md` — casos por endpoint y por tipo de campo.
- `references/authenticated-endpoints.md` — tokens por rol, BOLA con dos usuarios, OTP/SSO.
- `references/playwright-api.md` — modo caja negra con Playwright: cuándo sí, config con
  `webServer`, gotcha de `baseURL`, fixtures de tokens por rol, limpieza por API, evidencia
  redactada y por qué los traces no se comparten.
