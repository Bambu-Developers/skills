# bambu-reporte-pr

Genera tu **bitácora diaria de 8 h** a partir de los PRs que creaste, los PRs que revisaste y tus commits locales en un rango de fechas. Sirve para cargar horas o pedir cards en RAD sin armarla a mano.

## Requisitos

| Herramienta | Para qué | Cómo verificar |
|---|---|---|
| macOS | El script usa el `date` de BSD (`-j`, `-v`); en Linux falla | `date -j -f %Y-%m-%d 2026-01-01 +%F` |
| [`gh`](https://cli.github.com/) autenticado | Buscar PRs propios y revisados | `gh auth status` |
| [`jq`](https://jqlang.github.io/jq/) | Procesar la respuesta de `gh` | `jq --version` |
| `git` con `user.name` / `user.email` | Encontrar tus commits locales | `git config user.email` |

Si te falta alguno: `brew install gh jq` y luego `gh auth login`.

## Instalación

```bash
npx skills add Bambu-Developers/skills/bambu-reporte-pr
```

Reinicia Claude Code para que la skill aparezca. El comando copia un snapshot; para recibir cambios vuelve a correrlo.

## Uso

Abre Claude Code **en la raíz del repositorio** del que quieres el reporte (el script toma el repo de `gh repo view`) y corre:

```text
/bambu-reporte-pr <inicio> <fin>
```

| Ejemplo | Qué cubre |
|---|---|
| `/bambu-reporte-pr` | De lunes de esta semana a hoy |
| `/bambu-reporte-pr 2026-11-24 2026-11-28` | Una semana concreta |
| `/bambu-reporte-pr 2026-nov-30 2026-nov-30` | Un solo día (acepta meses en español o inglés) |

También se activa sola si le pides a Claude algo como "mi bitácora de horas de esta semana" o "qué hice del 24 al 28".

## Qué obtienes

Un bloque por día hábil (y por fin de semana solo si hubo actividad), con 1 a 4 tareas que suman exactamente 8 h:

```text
### lunes 2026-11-30 · 8h

| Tarea | Descripción | Duración | Fuente |
|---|---|---|---|
| Borrado masivo pedidos | Endpoint de borrado masivo de pedidos que reporta los omitidos | 3.5h | #120 |
| Revisión PR reembolsos | Revisión del cálculo de reembolsos en el módulo de pagos | 1.5h | #118 |
| Pruebas y QA | Pruebas en qa del borrado masivo de pedidos | 1.5h | — |
```

- **Fuente** dice de qué PR sale cada tarea. `—` marca horas de relleno (tareas de apoyo plausibles cuando la actividad real no llega a 8 h); revísalas antes de cargarlas.
- Al final viene una línea con el rango, los días, el total de horas y cuántas fueron de relleno.
- Solo se imprime en la terminal; no escribe archivos salvo que se lo pidas.

## Correr solo el script de datos

Para ver los datos crudos sin pasar por Claude (útil para depurar), desde la raíz del repo y con la ruta donde se instaló la skill (p. ej. `.claude/skills/bambu-reporte-pr`):

```bash
bash .claude/skills/bambu-reporte-pr/scripts/reporte-pr-datos.sh 2026-11-24 2026-11-28
```

Imprime las secciones `DIAS DEL RANGO`, `PRS PROPIOS`, `PRS REVISADOS POR MI` y `COMMITS LOCALES`. Por defecto trae hasta 40 PRs por búsqueda; súbelo con `MAX_PRS=80 bash …`.

## Problemas comunes

| Mensaje | Solución |
|---|---|
| `ERROR: gh no esta autenticado` | `gh auth login` |
| `ERROR: jq no esta instalado` / `gh no esta instalado` | `brew install jq gh` |
| `ERROR: ejecuta el comando dentro de un repositorio de GitHub` | Abre Claude Code en la raíz del repo, no en una subcarpeta sin remoto de GitHub |
| `ERROR: fecha inicio invalida` | Usa `YYYY-MM-DD` (p. ej. `2026-11-24`), no `24-11-2026` |
| `ERROR: … no existe en el calendario` / `… es posterior a la fecha fin` | Revisa el día y el orden: primero inicio, luego fin |
| `date: illegal option` o fechas vacías | Estás en Linux; el script solo funciona con el `date` de macOS |
| La skill no aparece en `/` | Vuelve a correr `npx skills add Bambu-Developers/skills/bambu-reporte-pr` y reinicia Claude Code |
| Un día sale casi todo con `—` | No hubo PRs ni commits tuyos ese día en este repo; corre el reporte en el repo donde trabajaste |
