# Ejecución HTTP (Fase 2)

Todo caso se ejecuta con `scripts/http-case.sh`, una invocación por request. Nunca con `curl`
suelto: el script es lo que garantiza que cada request deje evidencia uniforme, reproducible y
sin secretos, y que el guardia de `prod` se aplique siempre.

## Archivos de la corrida que lee el script
```
<salida>/.corrida.env      BASE_URL=…  ENTORNO=dev|qa|staging|prod|local  LATENCIA_MS=2000
<salida>/.auth/tokens.env  TOKEN_ADMIN=…  TOKEN_USUARIO=…  TOKEN_USUARIO_B=…   (chmod 600)
<salida>/.vars.env         ORDER_ID=…  USER_ID=…   (valores encadenados entre pasos)
```
El script **no hace `source`** de ninguno: los lee línea por línea. Nunca hagas `cat` de
`tokens.env` hacia el contexto ni copies un token a la matriz o al reporte.

## Uso básico
```bash
H=<ruta-skill>/scripts/http-case.sh
OUT=<salida>

# Happy path con rol
bash $H --out $OUT --id API-ORD-001 --module ORD --method POST --url /orders \
  --auth usuario --data '{"productId":"{{PRODUCT_ID}}","qty":2}' --expect 201 --save-var ORDER_ID=.id

# Sin token (caso Auth)
bash $H --out $OUT --id API-ORD-010 --module ORD --method GET --url '/orders/{{ORDER_ID}}' --expect 401

# Otro usuario sobre el recurso (caso Autorizacion / BOLA)
bash $H --out $OUT --id API-ORD-011 --module ORD --method GET --url '/orders/{{ORDER_ID}}' \
  --auth usuario_b --expect '403|404'
```
Salida compacta (key=value): `status`, `match`, `tiempo_ms`, `lento`, `evidencia` (ruta al
`.http`), `body` (ruta al cuerpo **ya redactado**), `vars`. Códigos: `0` ejecutado, `2` error de
uso o `{{VAR}}` sin resolver, `3` error de red (status `000`), `4` bloqueado por `prod`.

## Evaluar el resultado: `match` no basta
`match=si` solo dice que el status coincide. El caso pasa si **todo** el `Resultado_esperado` se
cumple. Revisa el cuerpo con `jq` sobre el archivo `body`, sin volcarlo entero:
```bash
jq -e '.id | test("^[0-9a-f-]{36}$")' $OUT/evidencias/ORD/API-ORD-001.body
jq -e 'has("password") | not' $OUT/evidencias/USR/API-USR-001.body
jq '.data | length' $OUT/evidencias/ORD/API-ORD-020.body
# jq no lee .vars.env: pasa el valor encadenado como --arg (los ids no son secretos)
UID_A="$(grep '^USER_ID_A=' $OUT/.vars.env | cut -d= -f2-)"
jq -e --arg u "$UID_A" '[.data[].userId] | all(. != $u)' $OUT/evidencias/ORD/API-ORD-021.body
```
Nota: el `body` guardado está redactado (`***REDACTED***` en claves sensibles). Para afirmar que
un campo sensible **no** viene, `has("password") | not` funciona igual; para afirmar que viene
un token en el login, basta con comprobar que la clave existe.

## Flujos encadenados
- Cada paso es una invocación con su propio id: `API-ORD-004.s1`, `.s2`, `.s3`.
- `--save-var NOMBRE=<filtro jq>` guarda un valor de la respuesta; los pasos siguientes lo usan
  como `{{NOMBRE}}` en url, headers o body.
- Si un paso intermedio falla, el caso es `Failed` en ese paso; no ejecutes los siguientes con
  datos inválidos (anota en qué paso se cortó). Si un paso falla por una precondición ajena al
  caso (datos semilla inexistentes), el caso es `Blocked`.
- Nombra las variables por caso cuando haya riesgo de pisarlas entre casos del lote
  (`ORDER_ID_004`).

## Tokens por rol
Se obtienen **una vez al abrir la sesión de ejecución** (lo hace el orquestador, no el runner):
```bash
# Login por API: el token se guarda en .auth/tokens.env y se redacta de la evidencia
bash $H --out $OUT --id API-SETUP-admin --module SETUP --method POST --url /auth/login \
  --data '{"email":"qa-admin@…","password":"…"}' --expect 200 --capture-token admin=.accessToken
```
- La contraseña literal en `--data` queda redactada en el `.http`. Aun así, pide las credenciales
  al usuario en el momento y no las repitas en el chat ni en archivos.
- Si el usuario pega un token directamente, escríbelo tú en `tokens.env` con un heredoc, sin
  imprimirlo: `printf 'TOKEN_ADMIN=%s\n' "$TOKEN" >> $OUT/.auth/tokens.env`.
- **Sesión por cookie**: usa `--cookies <rol>` en el login y en cada caso de ese rol
  (cookie jar en `.auth/cookies-<rol>.txt`).
- **API key en header**: guárdala en `tokens.env` como `TOKEN_APIKEY=…` y pásala con
  `--header 'X-Api-Key: {{TOKEN_APIKEY}}'` (la plantilla queda en la evidencia, el valor no).
- **OTP**: si el login devuelve un paso de OTP, DETENTE, pide el código al usuario y haz la
  segunda llamada con `--capture-token`.
- **Token expirado a mitad del lote**: un 401 inesperado en un caso que no es de Auth. El runner
  se detiene y reporta; el orquestador renueva el token.

## Datos de prueba y limpieza
- Prefija los datos creados para reconocerlos: `qa-<fecha>-<ID>` en nombres, emails
  `qa+<ID>@<dominio-de-prueba>`. Facilita limpiar y no choca con datos reales.
- Lo que un caso crea, ese mismo caso (o el último paso del flujo) lo borra, si la API lo
  permite. Si no hay endpoint de borrado, registra en `Notas` qué quedó creado (id) para el
  reporte.
- Nunca borres ni modifiques datos que la corrida no creó.

## Rate limit y reintentos
- `429`: espera lo que diga `Retry-After` (o 10 s) y reintenta **una** vez; anota la observación.
- `5xx` intermitente: reintenta una vez. Si se repite, es `Failed` con ambas evidencias
  (usa `.r2` en el id del reintento).
- Error de red (código 3): verifica la URL base con un `GET` simple; si la API está caída, el
  lote se detiene y el resto queda `Pendiente` (no `Failed`).

## Latencia
`lento=si` cuando `tiempo_ms` supera `LATENCIA_MS`. Es una observación para el reporte, no hace
fallar el caso. Es el tiempo de una request desde la máquina de QA, no un percentil: no lo
presentes como métrica de rendimiento.
