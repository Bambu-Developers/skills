# bambu-api-e2e-tests

Skill de Claude Code para generar y actualizar **suites de tests E2E/integración de API** en
cualquier backend HTTP — NestJS, Express, Fastify, FastAPI, Django, Spring, Go — con una receta
detallada para **NestJS + Prisma + Jest + supertest**. Es el equivalente backend de
`bambu-playwright-qa-e2e`: tests versionados que levantan la app real (pipes, guards, filtros e
interceptores de verdad) contra una base de datos de pruebas aislada y cubren de forma
sistemática happy path, contrato, validación por tipo de campo, autenticación y autorización por
rol y por objeto.

Tiene dos modos: **en proceso** (default; la app vive dentro del test) y **Playwright API**
(caja negra contra un servidor corriendo o un entorno desplegado, con reporte HTML como
evidencia). La skill elige según el caso y te lo dice.

Antes de escribir una aserción confirma contra la app corriendo los status reales y la forma de
los errores. No asume el stack: lo detecta.

## Estructura (auto-contenida)

```
bambu-api-e2e-tests/
├── SKILL.md                           # flujo paso a paso + reglas
├── scripts/
│   └── detect-stack.sh                # framework, runner, lib HTTP, ORM, BD, suite existente
└── references/
    ├── stack-detection.md             # salida del script → decisiones; receta mínima por stack
    ├── nestjs-e2e.md                  # receta NestJS + Prisma + Jest + supertest y sus gotchas
    ├── test-data-isolation.md         # BD de pruebas, guardia, limpieza, factories, fakes externos
    ├── edge-case-catalog.md           # casos por endpoint y por tipo de campo
    ├── authenticated-endpoints.md     # tokens por rol, BOLA, tokens inválidos, OTP/SSO
    └── playwright-api.md              # modo caja negra con Playwright APIRequestContext
```

## Instalación

```bash
npx skills add Bambu-Developers/skills/bambu-api-e2e-tests

# …o manualmente, a nivel usuario o proyecto
cp -R bambu-api-e2e-tests ~/.claude/skills/
cp -R bambu-api-e2e-tests <tu-proyecto>/.claude/skills/
```

## Uso

Dentro del repositorio del backend:

```text
/bambu-api-e2e-tests el módulo de órdenes: crear, consultar, cancelar
```

o en lenguaje natural:

- *"Genera tests e2e para el endpoint POST /users con todos los edge cases del DTO."*
- *"Agrega tests de integración del módulo de pagos, incluyendo permisos por rol."*
- *"Que un usuario no pueda ver las órdenes de otro — cúbrelo con tests."*
- *"Write supertest e2e tests for the auth controller."*

La skill detecta el stack (`scripts/detect-stack.sh`), localiza o propone una BD de pruebas
aislada (con un guardia que aborta si la URL no es de pruebas), confirma el comportamiento real,
arma la matriz de casos con el catálogo y escribe los tests siguiendo la suite existente si la
hay.

### Salida (NestJS, si no había suite)

```text
test/
├── jest-e2e.json
├── setup-env.ts              # carga .env.test antes de AppModule
├── global-setup.ts           # guardia de BD de pruebas + migraciones
├── utils/
│   ├── create-test-app.ts    # AppModule real + espejo de main.ts + fakes de fronteras externas
│   ├── db.ts                 # truncado entre tests
│   ├── factories.ts
│   └── auth.ts               # loginAs / bearer por rol
└── <recurso>.e2e-spec.ts
```

Más un reporte con: endpoints y casos cubiertos, **bugs reales** encontrados (marcados como fallo
conocido, nunca ajustando la aserción al bug), riesgos de configuración (p. ej. deriva entre
`main.ts` y el helper de test) y qué regresión protege cada grupo de tests.

### Modo Playwright API

Para smoke/regresión contra QA o staging, o si el proyecto ya usa `@playwright/test`. La receta
cubre `webServer` para local, tokens por rol cacheados por worker, limpieza por API, un guardia
que aborta contra producción y adjuntos de evidencia redactados. Importante: **los traces de
Playwright guardan el token y la password del login en claro** (verificado), así que contra
entornos compartidos van apagados y el reporte con traces nunca se publica.

## Límites (explícitos)

- No escribe tests unitarios con mocks — en NestJS para eso está **`bambu-nest-test`**.
- No ejecuta corridas de QA manual con evidencia y calificación — para eso
  **`bambu-api-test-matrix`**.
- No corre contra bases de datos que no sean de pruebas, ni desactiva guards/pipes para que un
  test pase.
- No agrega infraestructura (compose, Testcontainers) sin confirmación.
- No configura CI/CD, ni hace pruebas de carga, contract testing con broker (Pact) o fuzzing.

Licencia: MIT · Bambu Tech Services.
