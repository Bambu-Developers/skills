# bambu-spec-define

Skill de Claude Code para la mitad **lenta** de un flujo de spec-driven design:
crea y mantiene specs (`SPEC NN`) como el contrato escrito que precede al código,
con preguntas sección por sección y un ciclo de vida de estados que
bloquea el paso a Approved mientras algo siga ambiguo. Forma pareja con
[**bambu-spec-implement**](../bambu-spec-implement), que ejecuta rápido una vez
que el spec correspondiente está Approved.

> "A spec is not decorative documentation. It is the contract that drives later
> execution. If the spec is vague, the code will improvise."

## Estructura (auto-contenida)

```
bambu-spec-define/
├── SKILL.md                      # metadata + flujo de trabajo + ciclo de vida de estados
├── templates/
│   ├── SPEC.template.md          # esqueleto del spec con {{placeholders}}
│   ├── section-recipes.md        # receta por sección (qué contestar, cuándo omitir)
│   ├── STATE.template.md         # esqueleto del tablero de estado de todos los specs
│   └── state-recipes.md          # cómo se renderiza cada bloque del tablero
└── scripts/
    ├── spec-check.sh             # verifica que cada spec cumpla las reglas de su estado (solo lectura)
    ├── state-check.sh            # verifica que el tablero coincida con los archivos (solo lectura)
    └── spec-lib.sh               # lectura del encabezado, compartida por los dos
```

## Instalación

```bash
# A nivel usuario (sirve para todos tus proyectos)
cp -R bambu-spec-define ~/.claude/skills/

# …o a nivel proyecto
cp -R bambu-spec-define <tu-proyecto>/.claude/skills/
```

O instálalo junto con el resto de la colección:

```bash
npx skills add Bambu-Developers/skills/bambu-spec-define
```

Reinicia Claude Code y confírmalo escribiendo `/bambu-spec-define` (debe aparecer
en el autocompletado).

## Uso

Dentro del repositorio donde quieras el spec:

```text
/bambu-spec-define reintento de pagos
```

o en lenguaje natural, por ejemplo:

- *"Escribamos el spec del reintento de pagos."*
- *"Necesito un spec para el login con PIN de taquilla."*
- *"Manda el SPEC 04 a revisión."*
- *"Apruebo el SPEC 04."*
- *"¿Qué dice el SPEC 02?"*
- *"El SPEC 07 quedó obsoleto, lo reemplazó el SPEC 11."*
- *"¿Cómo vamos con los specs?"*, *"¿qué puedo implementar ya?"*, *"¿qué está bloqueando al SPEC 07?"*

La skill ubica (o crea) el directorio `specs/` en la raíz del repo —o usa
`docs/specs/` si ya existe—, lee el código relacionado y te presenta lo que
encontró como supuestos por confirmar. Después asigna el siguiente número `NN`
libre, exige que el **Objective** quepa en una sola oración, y va sección por
sección con `templates/section-recipes.md`, preguntando solo lo que el repo no
contesta, hasta llenar cada sección obligatoria o justificar por qué una opcional
se omite.

### Cuándo no hace falta un spec

Para un cambio claro, acotado y reversible la skill recomienda no crearlo y te
propone un prompt específico. Sí conviene cuando hay requisitos ambiguos,
contratos, migraciones, seguridad, varios módulos o trabajo largo sin supervisión.
Si pides el spec explícitamente, lo hace.

### Ciclo de vida de estados

```
Draft → In review → Approved → Implemented
  ↑___________________|   (editar contenido sustantivo regresa a In review)
  → Obsolete            (desde cualquier estado excepto Implemented)
```

| Estado | Español | Significado |
|---|---|---|
| Draft | Borrador | En construcción, puede estar incompleto. |
| In review | En revisión | Todas las secciones obligatorias están llenas; puede seguir teniendo Open Questions. |
| Approved | Aprobado | Open Questions vacía, Acceptance Criteria no vacío, dependencias también Approved/Implemented. Lo dispara solo una instrucción explícita del usuario. |
| Implemented | Implementado | Lo marca `bambu-spec-implement` al terminar, con todas sus dependencias Implemented; nunca se vuelve a editar en el lugar. |
| Obsolete | Obsoleto | Cancelado o reemplazado. El archivo nunca se borra. |

### Verificar los specs

Un script de solo lectura comprueba las condiciones de la tabla y sale 1 si algún
spec incumple su estado:

```bash
bambu-spec-define/scripts/spec-check.sh                    # todos los specs
bambu-spec-define/scripts/spec-check.sh --as Approved 04   # ¿el SPEC 04 se puede aprobar?
```

La skill lo corre antes de pasar un spec a In review o Approved. Para que la regla
también valga cuando alguien edita un spec a mano, instala la skill a nivel
proyecto y agrega el script al CI del repo:

```yaml
- run: .claude/skills/bambu-spec-define/scripts/spec-check.sh
```

Si el repo tiene specs anteriores que no pasan, no hace falta migrarlos: revisa solo
los que cambian en el PR. Necesita `fetch-depth: 0` en `actions/checkout`, y la
condición evita que el script, sin rutas, los revise todos:

```yaml
- run: |
    specs=$(git diff --name-only --diff-filter=d "origin/$GITHUB_BASE_REF..." -- '*SPEC-[0-9]*.md')
    [ -z "$specs" ] || .claude/skills/bambu-spec-define/scripts/spec-check.sh $specs
```

### En qué rama va el spec

En una propia, con su propio PR: `docs/specs-<descripcion>` desde `develop` si el
repo usa [`bambu-git-flow`](../bambu-git-flow). La skill propone crearla antes de
escribir el archivo, y commitea el spec junto con `STATE.md`. Así el spec aprobado
ya está en `develop` cuando empieza la implementación.

### Después de aprobar

Integra el PR del spec e impleméntalo en una sesión nueva, a partir del archivo:
`/bambu-spec-implement SPEC 04`. La conversación donde se escribió está llena de
alternativas descartadas, y el spec tiene que bastar por sí solo.

### El tablero `STATE.md`

Un spec dice *qué* se va a construir; el tablero dice **cómo vamos**. Vive en
`<specs-dir>/STATE.md` y se regenera al crear un spec, en cada cambio de estado
y cuando lo pidas. Tiene dos mitades, separadas por marcadores:

| Mitad | Qué contiene | Al regenerar |
|---|---|---|
| Generada | Tabla de estatus, resumen, **listos para implementar**, **bloqueados** (con el nombre de quien bloquea), ruta crítica y grafo de dependencias (ASCII siempre; Mermaid solo si el grafo lo amerita) | Se reconstruye entera desde los archivos de spec |
| Narrativa | `## Reading the board` y el apéndice opcional `## Project notes` | Se conserva **verbatim** |

*Listos para implementar* es exactamente la precondición que revalida
`bambu-spec-implement`: Status `Approved` y todas sus dependencias `Implemented`.
Un spec Approved que depende de otro todavía sin implementar aparece como bloqueado.

Como el tablero es una foto y las fotos se desactualizan solas, trae su propia
verificación — solo lectura, sale 1 ante cualquier deriva:

```bash
bambu-spec-define/scripts/state-check.sh --dir specs
```

Compara cada fila contra el `> **Status:**` real de su archivo y detecta specs sin
fila, filas sin archivo y dependencias rotas o apuntando a specs obsoletos. Si una
fila y su archivo se contradicen, **gana el archivo**.

### Salida

```text
specs/
├── STATE.md                        # tablero: índice, grafo y qué está listo/bloqueado
└── SPEC-04-reintento-de-pagos.md   # Status: Draft → ... → Approved
```

## Límites (explícitos)

- No escribe ni modifica código de aplicación, tampoco tests — eso lo hace `bambu-spec-implement`, y solo cuando el spec está Approved y sus dependencias están Implemented.
- No se auto-aprueba a sí misma — Approved requiere instrucción explícita del usuario nombrando el spec.
- No borra archivos de spec — los marca Obsolete con la razón en la línea de Status.
- No rellena secciones opcionales con relleno genérico — las omite por completo cuando su regla de omisión aplica.
- No parchea filas sueltas del tablero ni pisa su mitad narrativa — regenera el bloque generado completo y conserva la prosa.

Licencia: MIT · Bambu Tech Services.
