# Endpoints protegidos en los e2e

El objetivo es probar la API como se comporta en producción: con sus guards, estrategias y
políticas reales. Un test que pasa porque la autenticación está apagada no protege nada.

## Regla base
- **Nunca** sobreescribas el guard de auth, la estrategia JWT, `get_current_user` o el
  `SecurityFilterChain` para "dejar pasar" en los tests. Eso convierte el e2e en un test de
  servicio y oculta exactamente los bugs que más cuestan (un endpoint que perdió su guard).
- **Nunca** pongas credenciales reales ni secretos de otros entornos. Los usuarios de los tests
  los crea el propio test (factories) con una password de prueba; el secreto JWT es uno de prueba
  en `.env.test`.

## Cómo obtener un token, en orden de preferencia
1. **Login real por la API** con un usuario sembrado por el test. Más fiel; también cubre que el
   login funciona. Un helper `loginAs(email)` por suite.
2. **Firmar el token con el servicio de la app** (NestJS `app.get(JwtService).signAsync(payload)`,
   el `create_access_token` del proyecto en FastAPI, el `JwtEncoder` en Spring). Útil cuando el
   login tiene OTP, SSO o CAPTCHA. El payload debe ser **exactamente** el que espera la validación
   (`sub`, `role`, `tenantId`…) — léelo de la estrategia, no lo inventes.
3. **Sesión por cookie**: usa el agente con cookies de la librería (`request.agent(server)` en
   supertest, `TestClient` mantiene cookies) y haz login una vez por usuario.

El endpoint de login en sí tiene su propio bloque de tests (credenciales válidas, password
incorrecta, usuario inexistente sin revelar cuál de los dos falló, cuenta bloqueada/inactiva,
campos faltantes).

## Tokens inválidos que conviene probar
- Sin header `Authorization` → 401.
- `Bearer abc` (mal formado) → 401.
- Firmado con otro secreto → 401 (firma con una clave distinta en el test).
- Expirado → 401 (firma con `expiresIn: '-1s'` o `exp` en el pasado con el secreto de prueba).
- Usuario del token eliminado/desactivado → el comportamiento que el proyecto defina (si no
  define ninguno y responde 200, es un hallazgo).

## Varios roles y autorización por objeto
- Un usuario sembrado por rol relevante, más **dos usuarios del mismo rol** (`owner` y
  `stranger`) para los casos BOLA: el `stranger` intenta leer/editar/borrar lo del `owner`.
- Tras un intento de edición/borrado ajeno, verifica en BD que el recurso **no cambió**: un 403
  después de haber aplicado el cambio también es un bug.
- Matriz de permisos (CASL, `@Roles`, `@PreAuthorize`): `describe.each` con `[rol, endpoint,
  statusEsperado]`; la tabla sale de la definición de permisos del proyecto, no de suposiciones.

## OTP, SSO y CAPTCHA
- **OTP**: si existe un modo de pruebas (código fijo por env, proveedor falso), úsalo; si no, usa
  la opción 2 (firmar el token) para los demás tests y prueba el flujo de OTP con el proveedor de
  envío sustituido por un fake que captura el código.
- **SSO/OAuth externo**: nunca contra el proveedor real. Firma el token (opción 2) o sustituye el
  cliente del proveedor por un fake que devuelva un perfil de prueba.
- **CAPTCHA**: el verificador es una frontera externa — fake en tests, con un caso que confirme
  que una verificación fallida rechaza la request.
- Si no hay ninguna forma limpia, dilo en el reporte: "el paso X de autenticación no está cubierto
  por la suite", en vez de simular que lo está.
