# Catálogo de casos para tests e2e de API

Dos ejes: casos **por endpoint** y casos **por tipo de campo** de entrada (body, query, path).
El status exacto lo confirma el Paso 1 — esta tabla dice el comportamiento esperable, no el
código HTTP del proyecto. No pruebes validaciones que no existen; pero si un campo debería
validarse y no lo hace, el test afirma lo correcto y se marca como fallo conocido (Paso 4).

## A. Por endpoint

| Si el endpoint… | Caso | Afirmar |
|---|---|---|
| Existe | Happy path | Status, forma del cuerpo (campos clave y tipos), efecto persistido (consulta posterior) |
| Devuelve una entidad | Sin datos sensibles | `password`, hashes, tokens, campos internos ausentes |
| Es protegido | Sin token / token mal formado / token firmado con otro secreto | 401 |
| Tiene roles | Cada rol sin permiso | 403 (matriz rol × endpoint con `describe.each`) |
| Opera sobre un recurso con dueño | Otro usuario lee/edita/borra (BOLA) | 403 o 404 según el proyecto; **y** el recurso no cambió |
| Lista recursos con dueño | El listado de B no trae los de A | Ningún elemento ajeno |
| Es multi-tenant | Recurso de otro tenant | 403/404 |
| Acepta body en alta/edición | Asignación masiva (`role`, `ownerId`, `status`, `price`, `isVerified`) | Rechazado o ignorado; nunca aplicado (verificar en BD) |
| Recibe `:id` | Inexistente con formato válido | 404 |
| Recibe `:id` | Formato inválido | 400, no 500 |
| Crea con unicidad | Duplicado | 409 (o el que use el proyecto); no se crea un segundo registro |
| Edita/borra | Recurso ya borrado / soft-deleted | 404 |
| Tiene estados | Transición inválida | 400/409/422; estado sin cambio en BD |
| Lista con paginación | `page`/`limit` en 0, negativos, enormes, fuera de rango | Validado o acotado (nunca devuelve todo ni 500) |
| Lista con orden/filtro | Campo no permitido en `sort`/`filter` | 400 o ignorado |
| Acepta JSON | JSON mal formado, body vacío, `Content-Type` incorrecto | 400/415, no 500 |
| Acepta JSON | Campos desconocidos | Según `whitelist`/`forbidNonWhitelisted` |
| Es idempotente por contrato | Repetir `PUT`/`DELETE`, o `POST` con la misma `Idempotency-Key` | Un solo efecto |
| Tiene i18n | Error con `Accept-Language` distinto | Misma forma, mensaje en el idioma pedido |
| Sube archivos | Tipo/tamaño no permitido, sin archivo | 400/413/415 |
| Dispara efectos (correo, evento, cola) | Happy path | El fake registró la llamada correcta; en error, no se disparó |

**Flujos** (`describe('flujo de orden')`): crear → leer → listar (aparece) → editar → leer
(cambió) → borrar → leer (404). Un test por flujo, con pasos claros; es el que más bugs de
integración encuentra.

## B. Por tipo de campo

### String con longitud
Feliz · exactamente el máximo (acepta) · máximo + 1 (400) · `""` (400 si requerido) · solo espacios
(¿`trim`?) · ausente vs `null` (son casos distintos) · tipo incorrecto (`123`, `true`, `[]`, `{}`)
· unicode/acentos/emoji (se guarda y devuelve igual).

### Email
Feliz · sin `@` · sin dominio · sin TLD (confirmar) · espacios alrededor · mayúsculas (¿normaliza?
si es único: ¿`A@x.com` y `a@x.com` chocan?) · múltiples `@` · > 254 caracteres.

### Numérico / monto
Feliz · negativo · cero · decimal en entero · decimales de más en monto · string numérico (¿hay
coerción con `transform`?) · límite exacto y ±1 · número enorme (400, no 500). En query string todo
llega como string: confirma la coerción.

### Fecha
ISO válida · no ISO · imposible (`2025-02-30`) · futura/pasada según regla · rango invertido ·
con/sin zona horaria (¿se persiste el mismo instante?).

### Enum
Cada valor válido relevante · valor inexistente · otro case (`pending` vs `PENDING`).

### UUID / id
Válido existente · válido inexistente · mal formado · de otro usuario.

### Booleano
`true`/`false` · `"true"` · `1`/`0` — confirmar coerción (en query siempre son strings).

### Arreglo
Feliz · `[]` · elemento inválido dentro de un arreglo válido · duplicados · tamaño máximo + 1 ·
no-arreglo.

### Objeto anidado
Feliz · `{}` · campo anidado inválido. En NestJS, sin `@ValidateNested()` + `@Type(() => X)` el
anidado **no se valida**: este caso lo detecta.

### Query params
Ausente · vacío (`?q=`) · repetido (`?s=a&s=b`) · caracteres especiales (`%`, `'`, `"`) — 200/400,
nunca 500 (un 500 sugiere consulta sin parametrizar: repórtalo).

## C. Cómo escribirlos sin explotar el archivo
- Agrupa los casos de validación de un endpoint en un `it.each` / `@pytest.mark.parametrize` /
  `@ParameterizedTest` con `[nombre, patch, campoQueFalla]`, partiendo de un body válido.
- Agrupa la matriz de roles en `describe.each([[rol, status], …])`.
- Afirma siempre que el caso de error **no tuvo efecto** (conteo o consulta en BD) cuando el
  endpoint muta.
