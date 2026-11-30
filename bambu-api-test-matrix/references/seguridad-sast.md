# Referencia: Seguridad SAST para backend

> Guía del subagente `api-security-sast`. Solo LECTURA: no modifica código, no aplica fixes,
> no hace explotación activa ni DAST. Requiere la ruta local del repositorio.

Cubre OWASP Top 10, **OWASP API Security Top 10 (2023)**, CWE Top 25, secretos y CVEs de
dependencias. Lo que distingue un backend de un frontend: el riesgo se concentra en
**autorización por objeto/función**, **asignación masiva**, **consultas sin parametrizar** y
**exposición excesiva de datos** — por eso hay una sección de revisión dirigida además de las
herramientas.

## 1. Herramientas — código
Si `semgrep` está disponible:
```bash
semgrep --config p/owasp-top-ten --config p/cwe-top-25 --config p/secrets \
  [--config p/nodejsscan --config p/typescript | --config p/python | --config p/java | --config p/golang] \
  --json --output <salida>/seguridad/semgrep-report.json <ruta-repo>
```
Elige el ruleset de lenguaje según `discover-api.sh`. Versión legible: mismo comando sin
`--json --output`, a `<salida>/seguridad/semgrep-report.txt`. Si semgrep no está instalado,
repórtalo como limitación y sigue con la revisión dirigida (sección 4) — dejando claro que es
parcial.

## 2. Secretos
`gitleaks detect --source <repo> --no-git --report-path <salida>/seguridad/secrets-report.json`
o `trufflehog filesystem <repo>`, si están. Si no, `p/secrets` de semgrep y grep de patrones:
`AKIA[0-9A-Z]{16}`, `-----BEGIN (RSA |EC )?PRIVATE KEY-----`, `api[_-]?key`, `secret`,
`password\s*[:=]`, `ghp_`, `sk-`, `xox[baprs]-`, cadenas de conexión con credenciales
(`postgres(ql)?://[^:]+:[^@]+@`). Revisa también `.env*` versionados (`git ls-files | grep .env`)
y `JWT_SECRET` con valores por default en código. **Nunca** expongas el valor completo:
trúncalo (`AKIA****…1234`).

## 3. CVEs en dependencias
`osv-scanner --format json --output <salida>/seguridad/osv-report.json <repo>`; complementa con
el gestor (`npm audit --json`, `pnpm audit --json`, `pip-audit -f json`, `mvn
dependency-check:check` si ya está configurado, `govulncheck ./...`). Sin herramientas,
limitación explícita — no inventes CVEs ni versiones.

## 4. Revisión dirigida (OWASP API Top 10)
Lee el código con estos objetivos; cada hallazgo con archivo:línea.

| Riesgo | Qué buscar | Ejemplos NestJS + Prisma |
|---|---|---|
| API1 BOLA | Consultas por id sin filtro de dueño/tenant | `findUnique({ where: { id } })` en un endpoint de usuario sin `userId` en el `where` ni chequeo posterior |
| API2 Auth rota | JWT sin verificar expiración/algoritmo, secretos débiles por default, login sin rate limit | `ignoreExpiration: true`, `secret: 'secret'`, falta de `@nestjs/throttler` en `/auth/*` |
| API3 Propiedades | Mass assignment y exposición excesiva | `prisma.user.update({ data: body })` con el DTO completo; DTO sin `whitelist`; respuesta devuelve la entidad completa con `password` |
| API4 Recursos sin límite | Paginación sin tope, uploads sin tamaño máximo | `take: query.limit` sin `Math.min`; `FileInterceptor` sin `limits` |
| API5 Autorización por función | Endpoints de admin sin guard de rol | Controller sin `@UseGuards`/`@Roles` y sin guard global; `@Public()` en algo sensible |
| API7 SSRF | Fetch a URLs que vienen del usuario | `httpService.get(body.url)` |
| API8 Mala configuración | CORS `*` con credenciales, Swagger expuesto en prod sin auth, stack traces al cliente | `enableCors({ origin: '*', credentials: true })` |
| Inyección | SQL crudo con interpolación | `$queryRawUnsafe(\`… ${x}\`)`, `$executeRawUnsafe`, `Prisma.raw(x)`; TypeORM `query(\`… ${x}\`)` |
| API10 Consumo inseguro | Respuestas de terceros usadas sin validar | Webhooks sin verificar firma |

Para cada hallazgo de esta sección, propón —sin ejecutarlo— el caso funcional no destructivo que
lo confirmaría en la matriz (p. ej. "usuario B hace GET /orders/{id de A}").

## 5. Reporte
`<salida>/seguridad/seguridad-reporte.md`:
- Resumen por severidad (Crítica/Alta/Media/Baja) y por categoría (API Top 10, OWASP/CWE,
  Secretos, CVEs).
- Tabla: `ID,Categoria,Severidad,Archivo,Linea,Descripcion,CWE/OWASP,Evidencia,Sugerencia,Caso_propuesto`.
- Herramientas usadas vs. no disponibles (qué quedó sin cubrir).

## Instalación (opcional, macOS)
```bash
brew install semgrep osv-scanner gitleaks
```
