# Catálogo de casos para una API

Dos ejes: **casos por endpoint** (aplican a casi todo endpoint según sus características) y
**casos por tipo de campo** (aplican a cada campo de entrada según su tipo). No apliques el
catálogo a ciegas: si el inventario no muestra que una validación existe, no inventes el caso —
pero si el campo *debería* validarse (un email que acepta cualquier string), eso sí es un caso
`Validacion` que probablemente falle, y es un hallazgo legítimo.

El **status esperado** se toma del contrato/código, no de esta tabla. Donde dice "4xx", confirma
si el proyecto usa 400 o 422 para validación, 403 o 404 para recursos ajenos, etc. y escribe el
código exacto en la matriz.

## A. Casos por endpoint

| Característica del endpoint | Caso | Tipo | Esperado típico |
|---|---|---|---|
| Cualquiera | Happy path con datos válidos; verificar status, forma del cuerpo y tipos de campos | Contrato | 200/201/204 |
| Cualquiera | La respuesta no expone campos sensibles (`password`, hashes, tokens, datos internos) | Seguridad | Campos ausentes |
| Protegido | Sin `Authorization` | Auth | 401 |
| Protegido | Token mal formado (`Bearer abc`) | Auth | 401 |
| Protegido | Token expirado (si se puede obtener uno) o firmado con otro secreto | Auth | 401 |
| Con roles | Rol sin permiso (p. ej. usuario normal a endpoint de admin) | Autorizacion | 403 |
| Recurso con dueño (`/x/:id`) | Usuario B lee/edita/borra el recurso de usuario A (BOLA/IDOR) | Autorizacion | 403 o 404 — **nunca 200** |
| Listado con dueño | El listado de B no incluye recursos de A | Autorizacion | Solo los propios |
| Multi-tenant | Acceso a recurso de otro tenant (cambiando `tenantId` en ruta/body/header) | Autorizacion | 403/404 |
| Body con campos de privilegio | Mass assignment: enviar `role: "admin"`, `isVerified: true`, `ownerId: <otro>`, `price: 0` en un alta/edición normal | Autorizacion | Ignorados o 400; **nunca aplicados** |
| `/:id` | Id inexistente con formato válido | Negativo | 404 |
| `/:id` | Id con formato inválido (`abc` donde se espera uuid/int) | Validacion | 400 (no 500) |
| Alta con unicidad | Crear duplicado (mismo email/sku) | Negativo | 409 (o 400 según proyecto) |
| Edición/borrado | Editar/borrar recurso ya borrado | Negativo | 404 |
| Transiciones de estado | Transición inválida (cancelar una orden ya entregada) | Negativo | 400/409/422 |
| Listado | Paginación: `page=0`, `page=-1`, `limit` enorme (`10000`), `limit=0`, página fuera de rango | Borde | Validado o acotado, nunca 500 ni volcado completo |
| Listado | Orden/filtro por campo no permitido (`sort=password`) | Validacion | 400 o ignorado |
| Body JSON | JSON mal formado | Negativo | 400 (no 500) |
| Body JSON | `Content-Type` incorrecto (`text/plain`) | Negativo | 400/415 |
| Body JSON | Body vacío en un endpoint que requiere cuerpo | Validacion | 400 |
| Body JSON | Campos desconocidos | Validacion | Según `whitelist`/`forbidNonWhitelisted`: ignorados o 400 |
| Cualquiera | Método no soportado sobre la ruta (`DELETE` donde solo hay `GET`) | Negativo | 404/405 |
| Idempotencia | Repetir el mismo `PUT`/`DELETE` dos veces | Borde | Mismo resultado / 404 el segundo `DELETE` (confirmar) |
| Doble envío | Mismo `POST` de pago/alta dos veces seguidas (si hay `Idempotency-Key`, con la misma clave) | Borde | Un solo recurso creado |
| i18n | Mismo error con `Accept-Language: es` y `en` | Contrato | Mensaje traducido, misma forma |
| Uploads | Tipo no permitido, tamaño excedido, sin archivo | Validacion | 400/413/415 |
| Errores | Ningún error filtra stack trace, SQL ni rutas internas | Seguridad | Cuerpo de error genérico |

Los casos de flujo (`Tipo=Flujo`) encadenan endpoints del mismo recurso: crear → leer → listar
(aparece) → editar → leer (cambió) → borrar → leer (404). Son los que más bugs de integración
encuentran y los que deben ir primero en su lote.

## B. Casos por tipo de campo (cuerpo, query y path)

### String con longitud
| Caso | Valor | Esperado |
|---|---|---|
| Feliz | Texto típico | Acepta |
| Límite exacto | Longitud = máximo confirmado | Acepta |
| Límite + 1 | Máximo + 1 | 400 (o confirmar si trunca) |
| Vacío | `""` | 400 si es requerido |
| Solo espacios | `"   "` | Confirmar si cuenta como vacío |
| Ausente | Campo omitido | 400 si es requerido; default si es opcional |
| `null` | `null` | 400 si no es nullable (distinto de "ausente") |
| Tipo incorrecto | `123`, `true`, `[]`, `{}` | 400 — **no** coerción silenciosa salvo que esté documentada |
| Unicode | Emojis, acentos, `ñ` | Acepta y devuelve igual (sin mojibake) |

### Email
Feliz · sin `@` · sin dominio · sin TLD (confirmar) · espacios alrededor (¿`trim`?) ·
mayúsculas (¿normaliza? ¿el login distingue?) · múltiples `@` · longitud > 254.
Si el email es único: `USER@x.com` vs `user@x.com` — ¿se consideran duplicados?

### Numérico / monto
Feliz · negativo · cero · decimal en campo entero (`1.5`) · decimales de más en monto (`10.999`) ·
string numérico (`"10"`: ¿se coerciona?) · límite superior exacto y +1 · límite inferior exacto
y −1 · número enorme (`1e309`, `9007199254740993`) — 400, nunca 500.

### Fecha / datetime
Feliz (ISO 8601) · formato no ISO (`31/12/2025`) · fecha imposible (`2025-02-30`) · futura/pasada
si hay regla · rango invertido (`from > to`) · zona horaria (con y sin offset: ¿se guarda igual?).

### Enum
Cada valor válido (al menos uno) · valor inexistente · mismo valor con otro case
(`pending` vs `PENDING`).

### UUID / id
Válido existente · válido inexistente (404) · formato inválido (400, no 500) · id de otro usuario
(ver BOLA arriba).

### Booleano
`true`/`false` · `"true"` (string) · `1`/`0` — confirmar si hay coerción; en query strings los
booleanos siempre llegan como string.

### Arreglo
Feliz · vacío `[]` (¿permitido?) · un elemento inválido dentro de un arreglo válido ·
duplicados · tamaño máximo + 1 · no-arreglo (`"x"`).

### Objeto anidado
Feliz · objeto vacío `{}` · campo anidado inválido (¿se valida en profundidad? en NestJS requiere
`@ValidateNested()` + `@Type()`; si falta, el anidado pasa sin validar — hallazgo frecuente).

### Query params
Ausente · vacío (`?q=`) · repetido (`?status=a&status=b`: ¿arreglo o el último?) · caracteres
especiales codificados (`%`, `'`, `"`) — 200/400, nunca 500 (un 500 aquí sugiere query sin
parametrizar: anótalo como `Seguridad`, no lo explotes).

## C. Prioridad sugerida
- **Alta**: happy path de cada endpoint, Auth, Autorizacion (BOLA, rol, mass assignment), flujos
  principales, exposición de datos sensibles.
- **Media**: validación de campos requeridos y de formato, 404/409, paginación.
- **Baja**: unicode, i18n, método no soportado, idempotencia de lecturas.
