---
name: bambu-spec-implement
description: Ejecuta la implementación de un feature cuyo spec (`SPEC NN`) ya está en estado Approved, consumiéndolo como el contrato completo — contexto, goals, non-goals, requisitos funcionales, interfaces y contratos, edge cases, criterios de aceptación — sin reinterpretar ni improvisar nada que el spec ya decidió. Usa este skill cuando el usuario pida "implementa el SPEC 04", "build SPEC 04", "empecemos a programar el spec de...", "implementemos lo que dice el spec...", "¿ya podemos hacer el SPEC 03?", o cuando haya un spec Approved listo para ejecutar. Se niega a arrancar si el spec referenciado no está en Approved (Draft, In review u Obsolete) o si alguna de sus dependencias (`Depends on:`) no está Implemented, aunque esté Approved — en ese caso reporta qué falta y qué hay que resolver primero, nunca procede con la mejor intención. Al terminar, marca el spec como Implemented con una referencia a PR/commit, actualiza la fila de ese spec en el tablero `STATE.md` del repo si existe, y nunca reescribe sus secciones sustantivas.
---

# Spec-driven design — implementación rápida

> "That is why this flow is deliberately slow during the definition phase and fast during the writing phase."

Este skill es la mitad **rápida** del flujo. La mitad lenta —producir y aprobar el contrato— es **bambu-spec-define**. Este skill no debate el diseño: lo ejecuta. Si algo en el spec sigue siendo ambiguo a pesar de estar Approved, eso es una falla de proceso, no una invitación a improvisar — se detiene y pregunta.

## Cuándo usar este skill

- "Implementa el SPEC 04", "build SPEC 04", "ship SPEC 04".
- "Empecemos a programar el spec del reintento de pagos."
- "¿Ya podemos hacer el SPEC 03?"
- Hay un spec Approved y el siguiente paso obvio es ejecutarlo.

No lo uses para decidir o modificar el contenido de un spec — eso es `bambu-spec-define`. No lo uses contra un spec que todavía esté Draft o In review, aunque "se vea casi listo": el gate de Approved existe precisamente para que esa decisión no quede a criterio de quien va a programar.

## Flujo de trabajo

### Paso 0 — Localizar el spec

```bash
test -d docs/specs && echo docs/specs || echo specs
```

Busca `<specs-dir>/SPEC-NN-*.md` por número o por título mencionado. Si el usuario no especificó cuál, pregunta — no asumas "el más reciente".

### Paso 1 — Verificar la precondición de Approved

Lee la línea `> **Status:**` del spec.

- Si **no** dice `Approved` (o `Aprobado`), **niégate a continuar**. Reporta el Status actual y qué falta para llegar a Approved (secciones incompletas, Open Questions pendientes, dependencias no aprobadas) y remite explícitamente a `bambu-spec-define` para resolverlo.
- Si dice Approved, abre cada spec de `Depends on:` y lee su Status: **todos deben estar Implemented**. Approved no basta: significa que el contrato está acordado, no que el código exista. Si falta alguna, niégate, nombra cuál y en qué estado está, y propone implementarla primero.
- No hay excepción para avanzar con mocks contra una dependencia Approved: lo construido así se verifica contra una suposición. Si dos specs tienen que avanzar en paralelo, su contrato común va en un spec propio que se implementa antes.
- Comprueba que el contrato esté completo, porque alguien pudo escribir `Approved` a mano: sin `{{...}}` de la plantilla, sin Open questions pendientes y con al menos un criterio de aceptación. Si algo falta, niégate y remite a `bambu-spec-define`. Si esa skill está instalada, su `scripts/spec-check.sh NN` hace esta revisión; si no, léelo tú. Un encabezado con otro nombre no es motivo para negarte si el contenido está.

### Paso 2 — Leer el contrato completo

Trata cada sección MANDATORY como la fuente de verdad, no como contexto ambiental:

- **Interfaces & contracts** — las firmas/esquemas exactos a implementar, sin margen de interpretación.
- **Functional requirements** — el comportamiento a cubrir, uno por uno.
- **Edge cases** — cada uno necesita su propio manejo explícito en el código, no un "ya debería estar cubierto".
- **Acceptance criteria** — el checklist contra el que vas a verificar al final.
- **Non-goals** — lo que NO debes construir, aunque parezca una mejora obvia mientras programas.

Si, leyendo el spec Approved, encuentras una ambigüedad real (algo que dos personas razonables implementarían distinto), **detente y pregunta al usuario** en vez de decidir por tu cuenta — improvisar aquí rompe la premisa completa del flujo. No es un fallo tuyo: es el spec el que debió haberlo cubierto, y vale la pena señalarlo.

### Paso 3 — Implementar

Ejecuta rápido: sigue las convenciones normales del repo de destino (y cualquier otro skill de ese repo — p. ej. `bambu-nest-rules`/`bambu-nest-test` si aplica) para el *cómo* del código; el spec ya resolvió el *qué*. No reabras decisiones de diseño que el spec ya tomó.

### Paso 4 — Verificar contra Acceptance Criteria

Recorre cada ítem `- [ ]` de `## Acceptance criteria` y confirma que el código lo satisface (con tests que lo demuestren cuando aplique). No reportes terminado si algún criterio queda sin cubrir — repórtalo como pendiente explícitamente.

### Paso 5 — Cerrar el handoff

Lo único que este skill escribe de vuelta en el archivo del spec:

- Cambia `> **Status:** Approved` → `> **Status:** Implemented`.
- Agrega una referencia de una línea (PR o commit), por ejemplo: `> **Status:** Implemented — PR #123`.

Nada más del archivo se toca. Si durante la implementación encontraste un hueco real en el spec, repórtalo al usuario y sugiere un spec nuevo que lo cubra — no edites las secciones sustantivas del que ya está Approved/Implemented.

Y si el repo tiene tablero (`<specs-dir>/STATE.md`, que genera y mantiene **bambu-spec-define**), actualiza ahí la fila de este spec. Esta es la transición en la que el tablero se desactualiza con más facilidad, precisamente porque ocurre fuera de la skill que lo mantiene.

**Contrato de la fila** — lo único que necesitas saber del tablero para esta escritura, sin abrir nada de la otra skill:

```
| # | Spec | Status | Depends on | Ref |
| --- | --- | --- | --- | --- |
| 04 | [PIN login](SPEC-04-pin-login.md) | ✅ Implemented | SPEC 02 | PR #123 |
```

- Toca **solo dos celdas de tu propia fila**: `Status` pasa a `✅ Implemented` (emoji + el token canónico en inglés, como en el archivo) y `Ref` recibe la misma referencia de PR/commit que acabas de escribir en la línea de Status del spec.
- **Nunca** escribas fuera del bloque delimitado por `<!-- spec-state:generated:start -->` y `<!-- spec-state:generated:end -->`, y nunca toques otra fila ni las secciones de listos/bloqueados/ruta crítica: cambian con esta transición, y las recalcula `bambu-spec-define` en su siguiente pasada.
- Si tu spec **no tiene fila** en el tablero, no la inventes ni reordenes la tabla: repórtalo y sigue. El tablero está desincronizado y quien lo arregla, regenerándolo entero, es `bambu-spec-define`.
- Si **no hay `STATE.md`**, no lo crees: es trabajo de `bambu-spec-define`. Menciónalo en el reporte final y sigue.

**Verificación (opcional).** Si `bambu-spec-define` está instalada, su script `state-check.sh` —solo lectura— confirma que la fila coincide con el archivo; córrelo desde el directorio de esa skill, apuntando al directorio de specs de este repo. Si no está disponible, no bloquees nada: reporta que el tablero quedó pendiente de regenerarse y termina el handoff igual. Esta skill nunca falla una implementación por no poder verificar un tablero.

## Reglas duras

- **Nunca** empieces a programar contra un spec cuyo Status no sea Approved.
- **Nunca** empieces si alguna dependencia de `Depends on:` no está Implemented, aunque esté Approved — compruébalo tú antes de arrancar.
- **Nunca** reinterpretes un Non-goal como alcance implícito porque "de todos modos ya estás ahí".
- **Nunca** edites las secciones sustantivas (Context, Goals, Non-goals, Functional requirements, Interfaces & contracts, Edge cases, Acceptance criteria) de un spec Approved o Implemented — si falta algo, repórtalo y propone un spec nuevo.
- **Nunca** improvises ante una ambigüedad real del spec — detente y pregunta.
- **Nunca** borres ni reescribas la línea de Status de un modo distinto al cambio mecánico Approved → Implemented.
- **Nunca** dejes el tablero `STATE.md` afirmando que este spec sigue Approved después de haberlo implementado — ni toques en él nada más que su fila.
- **Nunca** crees un `STATE.md` que no exista: el tablero lo genera y lo mantiene **bambu-spec-define**.
