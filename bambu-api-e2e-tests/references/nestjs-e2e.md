# Receta NestJS + Prisma + Jest + supertest

Receta completa para el stack principal de Bambu. Si el proyecto ya tiene una suite e2e,
**sus convenciones ganan** sobre esta receta; úsala para llenar huecos, no para reescribir lo que
existe.

## 1. El gotcha número uno: `main.ts` no corre en los tests
`Test.createTestingModule({ imports: [AppModule] })` + `createNestApplication()` levanta los
módulos, pero **no ejecuta `main.ts`**. Todo lo que `main.ts` configura sobre `app` se pierde:

| En `main.ts` | Si falta en el test… |
|---|---|
| `app.setGlobalPrefix('api')` / `enableVersioning()` | Las rutas del test no son las de producción (404 o tests contra rutas que no existen). |
| `app.useGlobalPipes(new ValidationPipe({ whitelist, forbidNonWhitelisted, transform }))` o `I18nValidationPipe` | **No hay validación**: los tests de validación dan 201 en vez de 400, o se escriben aceptando el bug. |
| `app.useGlobalFilters(...)` (p. ej. `I18nValidationExceptionFilter`, filtro de Prisma) | La forma del error y los status cambian (un `P2002` de Prisma da 500 en vez de 409). |
| `app.useGlobalInterceptors(new ClassSerializerInterceptor(...))` | Campos `@Exclude()` (como `password`) **sí** aparecen en la respuesta del test. |
| `app.use(cookieParser())`, `helmet()`, `bodyParser` con límites | Auth por cookie no funciona; límites de tamaño no aplican. |

Lo que se registra como provider global dentro de un módulo (`APP_PIPE`, `APP_GUARD`,
`APP_FILTER`, `APP_INTERCEPTOR`) **sí** se aplica solo — es la forma robusta.

**Qué hacer, en orden de preferencia:**
1. Si existe una función compartida (`detect-stack.sh` la reporta como
   `funcion_setup_app_compartida`, p. ej. `configureApp(app)`), llámala en el test.
2. Si no existe, replica la configuración de `main.ts` en un helper de test (`createTestApp`) con
   un comentario que apunte a `main.ts`, y **reporta el riesgo de deriva** proponiendo extraer
   `configureApp(app)` usada por ambos. No refactorices `main.ts` sin permiso.
3. Nunca omitas la configuración "porque el test pasa igual".

Swagger (`SwaggerModule.setup`) y `app.listen()` no hacen falta en el test.

## 2. Configuración de Jest para e2e
`test/jest-e2e.json` (en monorepo Nest, `apps/<servicio>/test/jest-e2e.json`):
```json
{
  "moduleFileExtensions": ["js", "json", "ts"],
  "rootDir": ".",
  "testEnvironment": "node",
  "testRegex": ".e2e-spec.ts$",
  "transform": { "^.+\\.(t|j)s$": "ts-jest" },
  "setupFiles": ["reflect-metadata", "<rootDir>/setup-env.ts"],
  "globalSetup": "<rootDir>/global-setup.ts",
  "moduleNameMapper": {
    "^@app/prisma(|/.*)$": "<rootDir>/../libs/prisma/src/$1",
    "^@app/shared(|/.*)$": "<rootDir>/../libs/shared/src/$1"
  }
}
```
- Copia el `moduleNameMapper` del `jest` de `package.json` ajustando `<rootDir>` (aquí `rootDir`
  es `test/`, por eso `../`). Sin esto, los imports `@app/*` no resuelven.
- Script: `"test:e2e": "jest --config ./test/jest-e2e.json --runInBand"`. `--runInBand` porque
  todos los archivos comparten una BD (ver `test-data-isolation.md` para paralelizar).

`test/setup-env.ts` — carga `.env.test` **antes** de que se importe `AppModule`:
```ts
import { config } from 'dotenv';
config({ path: '.env.test', override: true });
```
`ConfigModule.forRoot()` carga `.env` pero no sobreescribe variables ya presentes en
`process.env`, así que lo cargado aquí gana. Si el proyecto valida envs con Zod/Joi (patrón de
`bambu-nest-rules`), `.env.test` debe cumplir el schema completo o la app no arranca. Si el
bootstrap trae secretos de un gestor externo (AWS Secrets Manager, Vault), el entorno de test
debe saltarlo por configuración — nunca leer secretos reales desde un test.

`test/global-setup.ts` — guardia + migraciones, una vez por corrida:
```ts
import { execSync } from 'node:child_process';
import { config } from 'dotenv';

export default async function globalSetup(): Promise<void> {
  config({ path: '.env.test', override: true });
  assertTestDatabase(process.env.DATABASE_URL);
  // Ajusta --schema si el schema no está en prisma/schema.prisma (monorepo: libs/prisma/…)
  execSync('npx prisma migrate reset --force --skip-seed', { stdio: 'inherit', env: process.env });
}

function assertTestDatabase(url?: string): void {
  if (!url) throw new Error('DATABASE_URL no está definido para e2e');
  const { hostname, pathname } = new URL(url);
  const db = pathname.replace(/^\//, '');
  const localHost = ['localhost', '127.0.0.1', '0.0.0.0', 'host.docker.internal'].includes(hostname);
  if (!localHost || !/(test|e2e)/i.test(db)) {
    throw new Error(`e2e abortado: ${hostname}/${db} no parece una BD de pruebas (host local y nombre con "test"/"e2e")`);
  }
}
```
Adapta la lista de hosts si la BD de pruebas corre en un servicio de compose con otro nombre, pero
mantén el principio: el guardia rechaza por default.

## 3. Helper de la app de prueba
`test/utils/create-test-app.ts`:
```ts
import { INestApplication, ValidationPipe, VersioningType } from '@nestjs/common';
import { Test, TestingModuleBuilder } from '@nestjs/testing';
import { AppModule } from '../../src/app.module';
import { PrismaService } from '@app/prisma';
import { MailService } from '../../src/mail/mail.service';
import { FakeMailService } from './fakes';

export interface TestApp {
  app: INestApplication;
  prisma: PrismaService;
  server: ReturnType<INestApplication['getHttpServer']>;
  mail: FakeMailService;
}

export async function createTestApp(
  customize: (b: TestingModuleBuilder) => TestingModuleBuilder = (b) => b,
): Promise<TestApp> {
  const mail = new FakeMailService();
  const moduleRef = await customize(
    Test.createTestingModule({ imports: [AppModule] })
      // Solo fronteras externas: correo, SMS, pagos, storage, APIs de terceros, colas.
      .overrideProvider(MailService).useValue(mail),
  ).compile();

  const app = moduleRef.createNestApplication();
  // === Espejo de main.ts — mantener sincronizado (o reemplazar por configureApp(app)) ===
  app.setGlobalPrefix('api');
  app.enableVersioning({ type: VersioningType.URI, defaultVersion: '1' });
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true }));
  // app.useGlobalFilters(new I18nValidationExceptionFilter(), …)  ← copia los de main.ts
  // =====================================================================================
  await app.init();

  return { app, prisma: app.get(PrismaService), server: app.getHttpServer(), mail };
}
```
- Con adaptador Fastify: `moduleRef.createNestApplication<NestFastifyApplication>(new FastifyAdapter())`,
  luego `await app.init(); await app.getHttpAdapter().getInstance().ready();` antes de usar
  supertest.
- Filtros que necesitan DI (`new PrismaExceptionFilter(app.get(HttpAdapterHost))`): igual que en
  `main.ts`.
- `await app.close()` en `afterAll` cierra Prisma si el `PrismaService` implementa
  `onModuleDestroy`. Si Jest reporta handles abiertos, investiga con `--detectOpenHandles`;
  `--forceExit` solo como último recurso y repórtalo.

## 4. Datos: limpieza y factories
`test/utils/db.ts` (PostgreSQL):
```ts
import { PrismaService } from '@app/prisma';

export async function truncateAll(prisma: PrismaService): Promise<void> {
  const rows = await prisma.$queryRaw<{ tablename: string }[]>`
    SELECT tablename FROM pg_tables
    WHERE schemaname = current_schema() AND tablename <> '_prisma_migrations'`;
  if (rows.length === 0) return;
  // Nombres salidos del catálogo de la BD, no de input de usuario.
  const list = rows.map((r) => `"${r.tablename}"`).join(', ');
  await prisma.$executeRawUnsafe(`TRUNCATE TABLE ${list} RESTART IDENTITY CASCADE`);
}
```
MySQL: `SET FOREIGN_KEY_CHECKS = 0;` + `TRUNCATE` por tabla + `SET FOREIGN_KEY_CHECKS = 1;`.
No uses rollback por transacción con Prisma salvo que el proyecto ya tenga ese patrón: la app
abre sus propias conexiones y no comparte la transacción del test.

`test/utils/factories.ts` — crea datos **con las mismas reglas que la app** (hash de password con
la misma utilidad que usa el servicio de auth, no reimplementado):
```ts
import { randomUUID } from 'node:crypto';
import { PrismaService } from '@app/prisma';
import { hashPassword } from '../../src/auth/password.util'; // la utilidad real del proyecto

export const TEST_PASSWORD = 'Test-Password-123!';

export async function createUser(prisma: PrismaService, over: Partial<{ role: string; email: string }> = {}) {
  const email = over.email ?? `qa+${randomUUID()}@example.test`;
  return prisma.user.create({
    data: { email, password: await hashPassword(TEST_PASSWORD), role: over.role ?? 'USER' },
  });
}
```

## 5. Autenticación en el test
Ver `authenticated-endpoints.md` para el razonamiento. En Nest, dos formas válidas:
```ts
// a) Por el endpoint real (más fiel; recomendado si el login es barato)
export async function loginAs(server: any, email: string, password = TEST_PASSWORD): Promise<string> {
  const res = await request(server).post('/api/v1/auth/login').send({ email, password }).expect(200);
  return res.body.accessToken; // confirma el nombre real del campo en el Paso 1
}

// b) Firmando con el JwtService de la app (cuando el login tiene OTP/SSO). El payload debe ser
//    exactamente el que espera la JwtStrategy.validate() del proyecto.
const token = await app.get(JwtService).signAsync({ sub: user.id, role: user.role });
```
`export const bearer = (t: string) => ({ Authorization: `Bearer ${t}`, 'Accept-Language': 'es' });`
— fijar `Accept-Language` hace deterministas los mensajes con `nestjs-i18n`.

## 6. Spec de ejemplo
`test/orders.e2e-spec.ts`:
```ts
import request from 'supertest'; // o `import * as request` — el estilo que ya use la suite/tsconfig
import { createTestApp, TestApp } from './utils/create-test-app';
import { truncateAll } from './utils/db';
import { createUser, createProduct } from './utils/factories';
import { loginAs, bearer } from './utils/auth';

describe('Orders (e2e)', () => {
  let t: TestApp;
  let owner: { id: string; token: string };
  let stranger: { id: string; token: string };
  let productId: string;

  beforeAll(async () => { t = await createTestApp(); });
  afterAll(async () => { await t.app.close(); });

  beforeEach(async () => {
    await truncateAll(t.prisma);
    const a = await createUser(t.prisma);
    const b = await createUser(t.prisma);
    owner = { id: a.id, token: await loginAs(t.server, a.email) };
    stranger = { id: b.id, token: await loginAs(t.server, b.email) };
    productId = (await createProduct(t.prisma)).id;
  });

  const validBody = () => ({ productId, qty: 2 });

  describe('POST /api/v1/orders', () => {
    it('crea la orden y la persiste con status PENDING', async () => {
      const res = await request(t.server).post('/api/v1/orders').set(bearer(owner.token)).send(validBody());
      expect(res.status).toBe(201);
      expect(res.body).toMatchObject({ id: expect.any(String), status: 'PENDING', qty: 2 });
      const row = await t.prisma.order.findUnique({ where: { id: res.body.id } });
      expect(row?.userId).toBe(owner.id);
    });

    it('rechaza sin token con 401', async () => {
      await request(t.server).post('/api/v1/orders').send(validBody()).expect(401);
    });

    it.each([
      ['qty = 0', { qty: 0 }, 'qty'],
      ['qty negativo', { qty: -1 }, 'qty'],
      ['qty decimal', { qty: 1.5 }, 'qty'],
      ['qty como texto', { qty: 'abc' }, 'qty'],
      ['productId que no es UUID', { productId: 'abc' }, 'productId'],
      ['campo desconocido', { foo: 'bar' }, 'foo'],
    ])('rechaza %s con 400', async (_caso, patch, campo) => {
      const res = await request(t.server).post('/api/v1/orders').set(bearer(owner.token)).send({ ...validBody(), ...patch });
      expect(res.status).toBe(400);
      expectFieldError(res.body, campo);
      expect(await t.prisma.order.count()).toBe(0);
    });

    it('ignora o rechaza un status enviado por el cliente (asignación masiva)', async () => {
      const res = await request(t.server).post('/api/v1/orders').set(bearer(owner.token)).send({ ...validBody(), status: 'PAID' });
      if (res.status === 201) expect(res.body.status).toBe('PENDING');
      else expect(res.status).toBe(400);
    });
  });

  describe('GET /api/v1/orders/:id', () => {
    it('no deja a otro usuario leer la orden (BOLA)', async () => {
      const created = await request(t.server).post('/api/v1/orders').set(bearer(owner.token)).send(validBody()).expect(201);
      const res = await request(t.server).get(`/api/v1/orders/${created.body.id}`).set(bearer(stranger.token));
      expect([403, 404]).toContain(res.status); // fija el código exacto confirmado en el Paso 1
    });

    it('responde 400 (no 500) ante un id mal formado', async () => {
      await request(t.server).get('/api/v1/orders/abc').set(bearer(owner.token)).expect(400);
    });
  });
});

// Ajusta a la forma de error confirmada en el Paso 1 (ValidationPipe por default:
// { statusCode, message: string[], error }; I18nValidationExceptionFilter puede devolver objetos).
function expectFieldError(body: any, campo: string) {
  expect(JSON.stringify(body.message ?? body.errors ?? body)).toContain(campo);
}
```
El `expect([403, 404]).toContain(...)` y el `if` de asignación masiva están así solo porque el
ejemplo es genérico: en el spec real fija el comportamiento exacto que el Paso 1 confirmó.

## 7. Otros gotchas NestJS
- **CASL / roles**: para una matriz de permisos usa `describe.each` sobre
  `[rol, statusEsperado]` por endpoint; cada fila es un rol real con su usuario sembrado.
- **`@nestjs/throttler`**: puede producir `429` entre tests. Si el límite es configurable por env,
  súbelo en `.env.test`; si no, sobreescribe las opciones del módulo en `createTestApp`. Si el rate
  limit es un requisito, un spec aparte lo verifica con el límite real. No quites el guard en
  silencio.
- **Eventos (`@nestjs/event-emitter`)**: los listeners corren en el proceso; si son asíncronos,
  espera el efecto (consulta o fake) en vez de `setTimeout` fijos.
- **Colas (BullMQ)**: sustituye el productor/cola por un fake y afirma que se encoló el trabajo
  correcto; el worker se prueba aparte.
- **Prisma errors**: un `P2002` (unique) debe mapearse a 409 por un filtro. Si el test recibe 500,
  es un bug de la app (falta el filtro), no del test.
- **Fechas y decimales**: `Decimal` de Prisma se serializa como string; `DateTime` como ISO. Afirma
  el formato real, no el tipo de TypeScript.
- **Monorepo**: cada app tiene su `test/jest-e2e.json` y su `createTestApp` con su propio
  `AppModule`; las libs compartidas se resuelven por `moduleNameMapper`.
