# Aislamiento de datos en los e2e

Un e2e de API escribe en una base de datos real. Las dos formas de que eso salga mal: que escriba
(o trunque) una BD que no es de pruebas, y que los tests se contaminen entre sí. Esta referencia
cubre ambas.

## 1. Una BD de pruebas, y un guardia que lo verifique
Opciones, de más a menos preferida según lo que el proyecto ya tenga (`detect-stack.sh`):

1. **Lo que el proyecto ya usa** para tests (Testcontainers, servicio `db-test` en compose,
   SQLite en memoria, BD de test de Django). Si existe, úsalo; no traigas otra.
2. **Servicio de BD en `docker compose`** (si ya hay compose con la BD de desarrollo): una BD
   distinta para e2e (`app_e2e`) en el mismo servidor o un servicio `db-test` en otro puerto.
   Simple y rápido de entender.
3. **Testcontainers**: BD efímera por corrida; no requiere que el dev la levante, cuesta unos
   segundos de arranque y Docker disponible en CI.
4. **SQLite/H2 en lugar de PostgreSQL/MySQL**: solo si el proyecto ya lo hace. Cambiar de motor
   esconde bugs reales (tipos, collation, `ILIKE`, JSON, constraints).

Agregar infraestructura (compose, Testcontainers) es una decisión del usuario: proponla y espera
confirmación.

**Guardia obligatorio**: antes de migrar o truncar, el setup global verifica que la URL de la BD
es de pruebas (host local/contenedor y nombre con `test`/`e2e`) y aborta si no. Ejemplo en
`nestjs-e2e.md` §2. Equivalentes: un `pytest` fixture de sesión que valide `DATABASE_URL`,
`@ActiveProfiles("test")` + Testcontainers en Spring. Nunca uses la `DATABASE_URL` de `.env` "porque
ya está ahí".

**Configuración de entorno de test** (`.env.test`, `application-test.yml`…): solo valores de
prueba (secretos JWT de prueba, claves sandbox, URLs de fakes). Si el proyecto ignora `.env*` en
git, crea `.env.test.example` versionado y documenta cómo copiarlo.

## 2. Migraciones
Aplica el esquema real una vez por corrida, con la herramienta del proyecto:
- Prisma: `prisma migrate reset --force --skip-seed` (BD desechable) o `prisma migrate deploy`.
- TypeORM: `migrationsRun: true` en la config de test o `typeorm migration:run`.
- Django: automático. Alembic: `alembic upgrade head`. Flyway/Liquibase: los aplica Spring al
  arrancar con el perfil de test.
No uses `synchronize: true` / `db push` si el proyecto usa migraciones: probarías un esquema que
no es el de producción.

## 3. Aislamiento entre tests
| Estrategia | Cuándo | Cuidado |
|---|---|---|
| **Truncar todo en `beforeEach`** | Default con Prisma/TypeORM/Sequelize. Simple y determinista. | Más lento con muchas tablas; truncar excluyendo la tabla de migraciones. |
| **Transacción + rollback por test** | Cuando el framework la soporta de forma nativa (Django `TestCase`, Spring `@Transactional` con MockMvc, pytest con sesión SQLAlchemy compartida) | No sirve si la app abre sus propias conexiones (Prisma, o Spring con `RANDOM_PORT`: el servidor corre en otro hilo y no ve la transacción). |
| **Datos únicos sin limpiar entre tests** | Suites grandes que se paralelizan | Cada test debe usar valores únicos (`randomUUID()` en emails/skus) y nunca afirmar conteos globales. |

Reglas:
- Ningún test depende de que otro haya corrido antes.
- Correr la suite dos veces seguidas debe dar el mismo resultado.
- Una semilla mínima común (catálogos, roles) es válida si es idempotente y explícita; los datos
  propios de cada caso los crea el caso.

## 4. Factories
- Crean entidades válidas por default con overrides puntuales (`createUser(prisma, { role: 'ADMIN' })`).
- Usan las **mismas reglas que la app** para lo que importa: hash de password con la utilidad
  real, estados iniciales correctos. Mejor aún, cuando sea barato, crear vía la propia API
  (`POST /users`) — así la factory no diverge.
- Si el proyecto ya usa `@faker-js/faker`/`factory_boy`, síguelo; si no, no lo introduzcas solo por
  esto.

## 5. Paralelismo
- Default: archivos en serie (`--runInBand` en Jest, sin `-n` en pytest-xdist) contra una BD.
- Para paralelizar: una BD (o schema) por worker — p. ej. `DATABASE_URL` con sufijo
  `JEST_WORKER_ID` / `PYTEST_XDIST_WORKER` creada en el setup. Solo si la suite ya es lenta; no es
  el punto de partida.

## 6. Servicios externos
Se falsean **en la frontera**, nunca el servicio bajo prueba:
- Sustitución del provider/cliente (NestJS `overrideProvider`, FastAPI `dependency_overrides`,
  Spring `@MockBean`/`@TestConfiguration`) con un fake que registre las llamadas.
- O interceptación HTTP (`nock`, `msw`, `respx`, WireMock) cuando el cliente es HTTP genérico.
- Con `nock`/`msw`: desactiva las conexiones de red reales salvo a localhost
  (`nock.disableNetConnect(); nock.enableNetConnect('127.0.0.1')`) para que un test nunca llame a
  un tercero real por accidente.
- Afirma también la interacción cuando es parte del contrato ("se envió el correo de
  confirmación a X").
