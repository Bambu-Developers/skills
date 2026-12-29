# bambu-spec-implement

Skill de Claude Code para la mitad **rápida** de un flujo de spec-driven design:
ejecuta un spec (`SPEC NN`) que ya está en estado Approved, tratándolo como el
contrato completo — sin reabrir decisiones de diseño ni improvisar donde el spec
ya decidió. Forma pareja con
[**bambu-spec-define**](../bambu-spec-define), que produce y aprueba ese
contrato antes de que esta skill pueda arrancar.

> "That is why this flow is deliberately slow during the definition phase and
> fast during the writing phase."

## Estructura (auto-contenida)

```
bambu-spec-implement/
└── SKILL.md   # metadata + flujo de trabajo + contrato de handoff
```

## Instalación

```bash
# A nivel usuario (sirve para todos tus proyectos)
cp -R bambu-spec-implement ~/.claude/skills/

# …o a nivel proyecto
cp -R bambu-spec-implement <tu-proyecto>/.claude/skills/
```

O instálalo junto con el resto de la colección:

```bash
npx skills add Bambu-Developers/skills/bambu-spec-implement
```

Reinicia Claude Code y confírmalo escribiendo `/bambu-spec-implement` (debe
aparecer en el autocompletado). Instálalo junto con `bambu-spec-define` — son
un par, no tienen sentido por separado.

## Uso

Dentro del repositorio donde vive el spec:

```text
/bambu-spec-implement SPEC 04
```

o en lenguaje natural, por ejemplo:

- *"Implementa el SPEC 04."*
- *"Empecemos a programar el spec del reintento de pagos."*
- *"¿Ya podemos hacer el SPEC 03?"*

La skill localiza `specs/SPEC-NN-*.md` (o `docs/specs/`), verifica que su
`Status` sea **Approved** y que cada entrada de `Depends on:` esté **Implemented**,
y lee las secciones de contrato (Interfaces & contracts, Functional requirements,
Edge cases, Acceptance criteria, Non-goals) como fuente de verdad. Después:

1. Convierte cada criterio de aceptación en un test y lo corre: tiene que fallar.
2. Te muestra cuáles fallan y por qué, y **espera tu visto bueno**.
3. Implementa sin tocar esos tests.
4. Pide a un subagente nuevo, sin herramientas de edición, que compare el diff con
   el spec.
5. Entrega la evidencia de cada criterio: qué test o comando corrió y qué resultó.

Los criterios que no se pueden automatizar quedan como verificación manual, con sus
pasos. Mientras uno siga pendiente, el spec no pasa a Implemented.

Si le pides explícitamente trabajar sin supervisión, un revisor independiente ocupa
tu lugar en el paso 2 y el reporte final lo dice. Un hueco en el spec la detiene igual:
lo reporta y no programa.

### Si el spec no está listo

La skill se niega a arrancar y reporta exactamente qué falta:

```text
SPEC 04 está en estado "In review" — no se puede implementar todavía.
Pendiente para llegar a Approved: 2 Open Questions sin resolver.
Resuélvelo con bambu-spec-define antes de pedir la implementación.
```

Lo mismo si depende de algo que todavía no existe, aunque ya esté aprobado:

```text
SPEC 05 depende de SPEC 04, que está Approved pero no Implemented.
Implementa primero el SPEC 04.
```

### Al terminar

La única escritura que hace sobre el archivo del spec:

```diff
- > **Status:** Approved
+ > **Status:** Implemented — PR #123
```

Ninguna otra sección del spec se modifica. Si el repo tiene tablero
(`<specs-dir>/STATE.md`, que mantiene
[**bambu-spec-define**](../bambu-spec-define)), actualiza además **solo la fila
de ese spec** — Status y la misma referencia de PR/commit —, porque esta es la
transición en la que el tablero se desactualiza con más facilidad: ocurre fuera
de la skill que lo mantiene. El resto del tablero lo recalcula `bambu-spec-define`
en su siguiente pasada.

El contrato de esa fila va escrito dentro de `SKILL.md`, así que esta skill no
necesita leer archivos de la otra para hacer su única escritura. Si el tablero no
existe, no lo crea; si la fila no está, no la inventa; y si `bambu-spec-define`
no está instalada para verificarlo, lo reporta y cierra el handoff igual — nunca
falla una implementación por un tablero.

## Límites (explícitos)

- No implementa nada contra un spec que no esté Approved — ni siquiera si "se ve casi listo" — ni sobre dependencias que no estén Implemented.
- No decide ni edita el contenido de un spec — eso es trabajo de `bambu-spec-define`.
- No reinterpreta los Non-goals como alcance implícito.
- No improvisa ante un hueco del spec — se detiene y lo reporta. Si el spec está Approved, `bambu-spec-define` lo edita y lo regresa a In review; si ya está Implemented, el hueco va en un spec nuevo.
- No marca Implemented un spec con criterios pendientes ni sin la revisión independiente.
- No crea el tablero `STATE.md` si no existe, ni toca en él nada más que la fila del spec que acaba de implementar.

Licencia: MIT · Bambu Tech Services.
