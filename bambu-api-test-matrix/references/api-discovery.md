# Descubrimiento de la API (Fase 1)

El objetivo es un **inventario de endpoints** confiable antes de proponer un solo caso. Un caso
escrito contra un endpoint que no existe, con un prefijo mal puesto o con un DTO imaginado, no
mide nada. El inventario se arma cruzando tres fuentes, en este orden de confianza para cada
pregunta:

| Pregunta | Fuente principal | Por qué |
|---|---|---|
| ¿Qué endpoints existen y con qué ruta exacta? | Código (rutas + prefijos) | El OpenAPI puede estar desactualizado u omitir rutas; el código es lo que corre. |
| ¿Qué forma tiene el cuerpo de entrada y qué valida? | Código (DTO / schema / serializer) | Las validaciones reales (longitudes, enums, opcionales) viven ahí; el OpenAPI a veces no las refleja. |
| ¿Qué responde y con qué códigos? | Sondeo en vivo (`GET` seguros) + OpenAPI | El código del controller no muestra el filtro global de excepciones, interceptores ni serialización. |
| ¿Quién puede llamarlo? | Código (guards, decorators, middlewares, policies) | El OpenAPI casi nunca documenta roles. |

## 1. Punto de partida determinista
`scripts/discover-api.sh <repo> [url-base]` imprime stack, ORM, nº aproximado de rutas, archivos
OpenAPI en el repo, si el código genera OpenAPI y si hay uno vivo. Si `rutas_declaradas_aprox`
difiere mucho del nº de operaciones del OpenAPI, ya tienes el primer hallazgo de contrato.

## 2. Leer el OpenAPI (si existe)
- Descárgalo/lee una sola vez y guárdalo en `<salida>/openapi.json` (es referencia de la corrida).
- Extrae la lista de operaciones sin volcar el JSON al contexto:
  ```bash
  jq -r '.paths | to_entries[] | .key as $p | .value | to_entries[]
         | select(.key|test("get|post|put|patch|delete"))
         | "\(.key|ascii_upcase) \($p) \(.value.security // [] | length > 0)"' openapi.json
  ```
- Por operación: parámetros (`path`/`query`), `requestBody` (schema), `responses` (códigos).
  Anota lo que el OpenAPI declara pero el código no tiene, y viceversa.

## 3. Leer el código (solo lectura)
Dónde mirar por stack (lo imprime también `discover-api.sh` en `donde_buscar_rutas`):

- **NestJS** — `*.controller.ts`: `@Controller('x')` + `@Get(':id')` etc. Ruta final =
  `setGlobalPrefix` + versión (`enableVersioning`, `@Version`) + controller + método. Entrada: DTO
  del `@Body()`/`@Query()`/`@Param()` con decoradores de `class-validator` (`@IsEmail`,
  `@MaxLength`, `@IsEnum`, `@IsOptional`, `@Min`). Revisa `ValidationPipe` en `main.ts`:
  `whitelist`, `forbidNonWhitelisted` y `transform` cambian lo que pasa con campos extra y tipos.
  Acceso: `@UseGuards`, guards globales (`APP_GUARD`), `@Public()`, `@Roles()`, policies CASL.
  Errores: filtros globales (`useGlobalFilters`, `APP_FILTER`) definen la forma del cuerpo de error;
  con `nestjs-i18n` el mensaje depende de `Accept-Language`.
- **Express / Koa / Hono / Fastify** — `router.<método>()`, `app.use('/prefijo', router)`.
  Validación en middlewares (zod, joi, celebrate, express-validator) o schemas de Fastify.
- **FastAPI** — `@router.<método>`, `include_router(prefix=...)`, modelos Pydantic, `Depends()`
  para auth.
- **Django/DRF** — `urls.py`, `router.register`, serializers (validación), `permission_classes`.
- **Spring Boot** — `@RestController`, `@RequestMapping`, `@Valid` + Bean Validation
  (`@NotNull`, `@Size`, `@Email`), `@PreAuthorize`/`SecurityFilterChain`.
- **Go** — registro de handlers (`r.GET`), struct tags de validación (`binding:"required"`),
  middlewares de auth por grupo.

Busca también reglas de negocio que generan casos: unicidad (`@unique` en el schema de Prisma,
`unique=True`), estados y transiciones (enums de status), topes, ventanas de fechas, soft-delete,
recursos con dueño (`userId`, `ownerId`, `tenantId` en la consulta).

## 4. Sondeo en vivo (solo lectura)
Con la URL base y, si hace falta, un token:
- `GET` a 1–2 endpoints de listado por módulo para ver la **forma real** de respuesta
  (envoltorio `{ data, meta }` o arreglo plano, paginación, nombres de campos).
- Un `GET` sin token a un endpoint protegido para ver la **forma real del 401**.
- Un `GET /recurso/<id-inexistente>` para ver la **forma real del 404**.
- **Nada de `POST/PUT/PATCH/DELETE` en la exploración**, ni siquiera "para ver el error de
  validación": eso es ejecución y va en la Fase 2 con aprobación.

## 5. Entregable: `inventario-endpoints.md`
Una tabla por módulo:

| Método | Ruta | Auth | Roles | Entrada (campos → tipo, reglas) | Respuesta OK | Códigos esperados | Dueño del recurso | Notas |
|---|---|---|---|---|---|---|---|---|
| POST | /orders | JWT | usuario, admin | `qty` int ≥1 · `productId` uuid | 201 `{id,status}` | 201, 400, 401, 404 (producto) | `userId` | `status` inicial `PENDING` |

Más una sección **Discrepancias de contrato**: endpoints en código sin OpenAPI, en OpenAPI sin
código, campos/códigos documentados distintos a los observados. Cada discrepancia se vuelve un
caso `Tipo=Contrato` en la matriz.
