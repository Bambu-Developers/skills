# Variante Playwright API testing (caja negra)

Tests que le pegan por HTTP a un servidor **corriendo** con el `APIRequestContext` de
`@playwright/test`. La aplicación no vive dentro del test: no hay `overrideProvider`, no hay
`app.get(PrismaService)`, no se puede firmar un token con el `JwtService` de la app. A cambio, la
misma suite corre contra local **y** contra un entorno desplegado, y deja el reporte HTML de
Playwright como evidencia.

## Cuándo usar esta variante (y cuándo no)
Úsala si se cumple al menos una:
1. La suite debe correr **contra un entorno desplegado** (smoke/regresión en QA o staging después
   de un deploy).
2. El proyecto **ya usa `@playwright/test`** (p. ej. front y back en el mismo repo) y el equipo
   quiere un solo runner, o mezclar UI + API (crear datos por API y probar la pantalla).
3. El usuario la pide explícitamente.

Para la suite de regresión en CI de un backend Node (NestJS + Prisma), el default sigue siendo
**en proceso** (supertest, `nestjs-e2e.md`): simular fronteras externas, verificar en BD y
firmar tokens con la app son cosas que el modo caja negra no puede hacer bien. Las dos variantes
pueden convivir: en proceso para CI del backend, Playwright para smoke post-deploy.

## Diferencias que cambian cómo se escribe

| Necesidad | En proceso (supertest) | Playwright caja negra |
|---|---|---|
| Servicios externos | `overrideProvider` con un fake | El servidor arranca en modo test con drivers falsos por env (`MAIL_DRIVER=log`, sandbox de pagos). Si la app no tiene ese interruptor, **repórtalo** y no escribas casos que disparen efectos reales. |
| Verificar que se persistió | Consulta al ORM | Por la propia API (`GET` después del `POST`). Contra local, opcionalmente un cliente de BD con el mismo guardia de BD de pruebas. |
| Tokens | Login real o firmar con la app | Login real por API con usuarios de prueba (por rol). Sin firmar tokens. |
| Limpieza | Truncar tablas | **Nunca truncar** un entorno desplegado: cada test borra lo que creó (por API) y usa datos únicos. |
| Evidencia | Reporte del runner | Reporte HTML + adjuntos por paso (ver "Evidencia"). |

## Configuración
Si ya existe `playwright.config.*` (UI), agrega un **proyecto** `api` con su propio `testDir`;
no crees una segunda config salvo que la existente lo haga imposible.

```ts
// playwright.config.ts (o el proyecto 'api' dentro de la config existente)
import { defineConfig } from '@playwright/test';

const external = !!process.env.API_BASE_URL;                       // entorno desplegado
const baseURL = (process.env.API_BASE_URL ?? 'http://127.0.0.1:3001/api/v1').replace(/\/?$/, '/');

export default defineConfig({
  testDir: './e2e/api',
  globalSetup: './e2e/api/global-setup.ts',
  workers: 1,                     // datos y usuarios compartidos: en serie salvo que se aíslen por worker
  reporter: [['html', { open: 'never' }], ['list']],
  use: {
    baseURL,                      // termina en '/': las rutas se escriben SIN '/' inicial ('orders')
    extraHTTPHeaders: { 'Accept-Language': 'es' },
    trace: external ? 'off' : 'retain-on-failure',   // ver "Evidencia": los traces guardan tokens
  },
  webServer: external ? undefined : {
    command: 'pnpm run start:e2e',                    // arranca la app con .env.test (BD de pruebas, drivers falsos)
    url: 'http://127.0.0.1:3001/api/v1/health',       // un endpoint que responda 200 sin auth
    reuseExistingServer: !process.env.CI,
    timeout: 120_000,
  },
});
```

**Gotcha de `baseURL` con path**: Playwright resuelve las rutas como URLs relativas. Con
`baseURL = 'http://h/api/v1'` y `api.get('/orders')`, la request va a `http://h/orders` (se pierde
`/api/v1`). Por eso: `baseURL` **termina en `/`** y las rutas van **sin `/` inicial**
(`api.get('orders')`). Un 404 en todos los tests suele ser esto.

```ts
// e2e/api/global-setup.ts — guardia de entorno, antes de cualquier request
export default async function globalSetup(): Promise<void> {
  const env = (process.env.E2E_ENV ?? 'local').toLowerCase();
  if (env === 'prod' || env === 'production') {
    throw new Error('La suite e2e de API crea y borra datos: no se corre contra producción.');
  }
  // Local: siembra usuarios de prueba con el seed del proyecto contra la BD de pruebas,
  // aplicando el mismo guardia de BD de test-data-isolation.md. Desplegado: los usuarios ya existen.
}
```

## Usuarios y tokens por rol
- **Local**: el setup siembra usuarios de prueba (seed del proyecto) en la BD de pruebas.
- **Desplegado**: usuarios de prueba dedicados, creados una vez en ese entorno; sus credenciales
  van en secretos del CI (`E2E_USUARIO_EMAIL`, `E2E_USUARIO_PASSWORD`…), nunca en el repo.
- Dos usuarios del mismo rol (`usuario`, `usuario_b`) para los casos BOLA.

```ts
// e2e/api/fixtures.ts
import { test as base, expect, type APIRequestContext } from '@playwright/test';

export type Rol = 'usuario' | 'usuario_b' | 'admin';

function credenciales(rol: Rol) {
  const k = rol.toUpperCase();
  const email = process.env[`E2E_${k}_EMAIL`], password = process.env[`E2E_${k}_PASSWORD`];
  if (!email || !password) throw new Error(`Faltan E2E_${k}_EMAIL / E2E_${k}_PASSWORD`);
  return { email, password };
}

export const test = base.extend<
  { como: (rol: Rol) => Promise<APIRequestContext> },
  { tokenDe: (rol: Rol) => Promise<string> }
>({
  // Un login por rol y por worker (no uno por test): menos carga y sin chocar con rate limits.
  tokenDe: [async ({ playwright }, use, workerInfo) => {
    const anon = await playwright.request.newContext({ baseURL: workerInfo.project.use.baseURL });
    const cache = new Map<Rol, string>();
    await use(async (rol) => {
      if (!cache.has(rol)) {
        const res = await anon.post('auth/login', { data: credenciales(rol) });
        if (res.status() !== 200) throw new Error(`El login de ${rol} respondió ${res.status()}`);
        cache.set(rol, (await res.json()).accessToken);   // confirma el nombre del campo en el Paso 1
      }
      return cache.get(rol)!;
    });
    await anon.dispose();
  }, { scope: 'worker' }],

  // Un contexto HTTP autenticado por rol; se cierran todos al terminar el test.
  como: async ({ playwright, baseURL, tokenDe }, use) => {
    const abiertos: APIRequestContext[] = [];
    await use(async (rol) => {
      const ctx = await playwright.request.newContext({
        baseURL,
        extraHTTPHeaders: { Authorization: `Bearer ${await tokenDe(rol)}`, 'Accept-Language': 'es' },
      });
      abiertos.push(ctx);
      return ctx;
    });
    await Promise.all(abiertos.map((c) => c.dispose()));
  },
});
export { expect };
```
Para casos sin token usa el fixture `request` normal de Playwright (sin `Authorization`). Si los
tokens expiran antes de que termine la corrida, invalida la caché ante un 401 inesperado o baja
su vida a nivel test. **Sesión por
cookie**: el proyecto `setup` hace login y guarda `storageState` por rol; el contexto se crea con
`playwright.request.newContext({ baseURL, storageState: 'playwright/.auth/usuario.json' })`.

## Spec de ejemplo
```ts
// e2e/api/orders.spec.ts
import { test, expect } from './fixtures';
import { adjuntarIntercambio } from './evidencia';

const productId = process.env.E2E_PRODUCT_ID!;   // dato semilla conocido del entorno

test.describe('POST orders', () => {
  test('crea la orden con status PENDING', async ({ como }, testInfo) => {
    const api = await como('usuario');
    const res = await api.post('orders', { data: { productId, qty: 2 } });
    await adjuntarIntercambio(testInfo, 'crear', 'POST orders', { productId, qty: 2 }, res);
    expect(res.status()).toBe(201);
    const orden = await res.json();
    try {
      expect(orden).toMatchObject({ status: 'PENDING', qty: 2 });
      const leida = await api.get(`orders/${orden.id}`);       // persistencia verificada por la API
      expect(leida.status()).toBe(200);
    } finally {
      await api.delete(`orders/${orden.id}`);                  // limpieza aunque falle la aserción
    }
  });

  test('usuario B no puede leer la orden de A (BOLA)', async ({ como }, testInfo) => {
    const a = await como('usuario'), b = await como('usuario_b');
    const orden = await (await a.post('orders', { data: { productId, qty: 1 } })).json();
    try {
      const res = await b.get(`orders/${orden.id}`);
      await adjuntarIntercambio(testInfo, 'lectura ajena', `GET orders/${orden.id}`, undefined, res);
      expect(res.status()).toBe(404);                         // el código exacto confirmado en el Paso 1
    } finally {
      await a.delete(`orders/${orden.id}`);
    }
  });

  const casosInvalidos: Array<[string, Record<string, unknown>]> = [
    ['qty = 0', { qty: 0 }],
    ['qty como texto', { qty: 'abc' }],
    ['productId que no es UUID', { productId: 'abc' }],
  ];
  for (const [caso, patch] of casosInvalidos) {
    test(`rechaza ${caso} con 400`, async ({ como }) => {
      const api = await como('usuario');
      const valido = { productId, qty: 1 };
      const res = await api.post('orders', { data: { ...valido, ...patch } });
      expect(res.status()).toBe(400);
    });
  }
});
```
Un caso de validación que por error responda 201 crea datos: en entornos desplegados, si el
endpoint devuelve un id inesperado, bórralo en el mismo test antes de fallar.

## Evidencia
El reporte HTML (`playwright-report/`) muestra cada test, sus pasos y sus adjuntos.

**Los traces guardan los secretos en claro**: cada request de `APIRequestContext` queda en el
trace con su header `Authorization` y su body (incluida la password del login), y el reporte HTML
incrusta los traces. Por eso:
- Contra entornos desplegados o compartidos: `trace: 'off'` y evidencia por **adjuntos
  redactados** (abajo).
- En local: `retain-on-failure` está bien para depurar, pero no compartas ese reporte.
- En CI: sube `playwright-report/` como artefacto **privado** y con retención corta; nunca lo
  publiques en GitHub Pages ni lo adjuntes a un ticket externo si tiene traces.

Adjuntos redactados — la evidencia que sí se puede compartir:
```ts
// e2e/api/evidencia.ts
import type { APIResponse, TestInfo } from '@playwright/test';

const SENSIBLE = /pass(word|wd)?|secret|token|otp|authorization|api[_-]?key|cookie|credential/i;

function redactar(valor: unknown): unknown {
  if (Array.isArray(valor)) return valor.map(redactar);
  if (valor && typeof valor === 'object') {
    return Object.fromEntries(Object.entries(valor).map(([k, v]) => [k, SENSIBLE.test(k) ? '***REDACTED***' : redactar(v)]));
  }
  return valor;
}

export async function adjuntarIntercambio(
  testInfo: TestInfo, nombre: string, request: string, body: unknown, res: APIResponse,
): Promise<void> {
  const headers = Object.fromEntries(
    Object.entries(res.headers()).map(([k, v]) => [k, SENSIBLE.test(k) || k === 'set-cookie' ? '***REDACTED***' : v]),
  );
  let respuesta: unknown;
  try { respuesta = await res.json(); } catch { respuesta = (await res.text()).slice(0, 20_000); }
  await testInfo.attach(nombre, {
    contentType: 'application/json',
    body: JSON.stringify({ request, body: redactar(body), status: res.status(), headers, respuesta: redactar(respuesta) }, null, 2),
  });
}
```
Adjunta los pasos que deciden el caso (la request ajena en BOLA, la respuesta del error de
validación), no cada request del test.

## Scripts y CI
- `"test:e2e:api": "playwright test --project=api"` (o `--config` si la suite tiene su propia
  config).
- Contra un entorno: `API_BASE_URL=https://api-qa.ejemplo.com/api/v1/ E2E_ENV=qa pnpm test:e2e:api`.
- Configurar el job de CI no es parte de esta skill; deja el comando documentado en el reporte.
