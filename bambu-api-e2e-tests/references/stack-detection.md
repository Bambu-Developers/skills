# Detección de stack → decisiones

Lo que es igual en cualquier stack: un test e2e de API **levanta la app real con su
configuración global**, le hace requests HTTP y afirma status, cuerpo y efecto persistido en una
BD de pruebas. Lo que cambia por stack es solo cómo se levanta la app, con qué librería se hacen
las requests y dónde vive la suite. `scripts/detect-stack.sh` resuelve eso de forma determinista.

## Cómo leer la salida del script

| Clave | Decisión que habilita |
|---|---|
| `framework`, `adaptador_http` | Qué receta usar (tabla de abajo). En NestJS con Fastify cambia el bootstrap. |
| `runner_tests`, `lib_http_test` | Qué instalar si falta. Si ya hay uno, se usa ese aunque la receta sugiera otro. |
| `orm`, `base_datos` | Estrategia de limpieza y de migraciones (`test-data-isolation.md`). |
| `docker_compose`, `imagenes_bd_compose` | Si ya hay una BD levantable para pruebas. |
| `config_entorno_test` | Si ya existe `.env.test` / `application-test.yml` / etc. Si no, hay que crearlo (sin secretos reales). |
| `suite_e2e_existente`, `specs_e2e_existentes` | > 0 → **extender** esa suite con sus convenciones. |
| `script_e2e` | Comando para correr la suite; si no existe, se agrega uno siguiendo el estilo del proyecto. |
| `funcion_setup_app_compartida` (Nest) | Si existe, el test la reutiliza; si no, ver `nestjs-e2e.md` §1. |
| `playwright` | `si` → el proyecto ya usa `@playwright/test`: candidato al modo caja negra (`playwright-api.md`), agregando un proyecto `api` a su config existente. |
| `extras` | `nestjs-i18n` → fijar `Accept-Language`; `casl` → matriz de permisos; `throttler` → cuidado con 429; `nock`/`msw` → ya hay forma de falsear HTTP externo; `testcontainers` → ya hay BD efímera. |

Si `framework=desconocido`, pregunta al usuario cómo se levanta la app y si hay una BD de
pruebas; no inventes una receta.

## Receta mínima por stack

| Stack | Levantar la app en el test | Requests | Dónde suelen vivir | Notas |
|---|---|---|---|---|
| **NestJS (Express)** | `Test.createTestingModule({ imports: [AppModule] })` → `createNestApplication()` → replicar `main.ts` → `app.init()` | `supertest(app.getHttpServer())` | `test/*.e2e-spec.ts` + `test/jest-e2e.json` | Receta completa en `nestjs-e2e.md`. |
| **NestJS (Fastify)** | Igual con `new FastifyAdapter()` + `await app.getHttpAdapter().getInstance().ready()` | `supertest` o `app.inject()` | Igual | — |
| **Express / Koa / Hono** | Importar la app **sin** `listen()` (si `app.ts` exporta la app y `server.ts` escucha, perfecto; si no, reportarlo) | `supertest(app)` (Hono: `app.request()`) | `test/e2e/` o `tests/` | Si la app no se puede importar sin abrir puerto, el test levanta en puerto 0. |
| **Fastify** | `buildApp()` → `await app.ready()` | `app.inject({ method, url, payload, headers })` | `test/` | `inject` no abre puerto. |
| **FastAPI** | `app` importada; override de dependencias con `app.dependency_overrides[get_db] = …` para la BD de pruebas | `TestClient(app)` o `httpx.AsyncClient(transport=ASGITransport(app))` | `tests/e2e/` o `tests/integration/` | `dependency_overrides` es solo para la sesión de BD y fronteras externas, nunca para `get_current_user` (eso saltaría la auth). |
| **Django / DRF** | `pytest-django` o `TestCase` (BD de test automática por Django) | `APIClient` | `tests/` por app | Django ya crea y destruye la BD de test; respeta `TEST: NAME` de settings. |
| **Spring Boot** | `@SpringBootTest(webEnvironment = RANDOM_PORT)` + perfil `test` | `RestAssured` / `TestRestTemplate` / `WebTestClient` (o `MockMvc` con `@AutoConfigureMockMvc`) | `src/test/java/**/*IT.java` (failsafe) | BD con Testcontainers + `@DynamicPropertySource`, o la que defina `application-test.yml`. |
| **Playwright API (cualquier stack, caja negra)** | Servidor corriendo: `webServer` en local o `API_BASE_URL` de un entorno | `APIRequestContext` (`request.newContext`) | `e2e/api/` o el `testDir` existente | Modo alterno, no default. Ver `playwright-api.md`. |
| **Go** | Construir el router real (`NewRouter(deps)`) con dependencias de prueba | `httptest.NewServer(router)` o `httptest.NewRecorder()` | `*_test.go` con build tag `e2e`/`integration` si el proyecto lo usa | — |

## Instalación si falta algo
- Instala solo lo que falte, como devDependency, con el gestor detectado (`gestor_paquetes`).
- NestJS: `supertest @types/supertest` (Jest y ts-jest ya vienen en el template de Nest).
- No cambies de runner (p. ej. de Jest a Vitest) aunque prefieras otro: el proyecto manda.
