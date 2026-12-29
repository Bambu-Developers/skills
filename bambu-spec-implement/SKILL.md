---
name: bambu-spec-implement
description: Ejecuta la implementación de un feature cuyo spec (`SPEC NN`) ya está en estado Approved, consumiéndolo como el contrato completo — contexto, goals, non-goals, requisitos funcionales, interfaces y contratos, edge cases, criterios de aceptación — sin reinterpretar ni improvisar nada que el spec ya decidió. Usa este skill cuando el usuario pida "implementa el SPEC 04", "build SPEC 04", "empecemos a programar el spec de...", "implementemos lo que dice el spec...", "¿ya podemos hacer el SPEC 03?", o cuando haya un spec Approved listo para ejecutar. Se niega a arrancar si el spec referenciado no está en Approved (Draft, In review u Obsolete) o si alguna de sus dependencias (`Depends on:`) no está Implemented, aunque esté Approved — en ese caso reporta qué falta y qué hay que resolver primero, nunca procede con la mejor intención. Antes de programar convierte los criterios de aceptación en tests y espera el visto bueno del usuario; al final pide la revisión contra el spec a un agente distinto. Al terminar, marca el spec como Implemented con una referencia a PR/commit, actualiza la fila de ese spec en el tablero `STATE.md` del repo si existe, y nunca reescribe sus secciones sustantivas.
---

# Spec-driven design — implementación rápida

> "That is why this flow is deliberately slow during the definition phase and fast during the writing phase."

Este skill es la mitad **rápida** del flujo. La mitad lenta —producir y aprobar el contrato— es **bambu-spec-define**. Este skill no debate el diseño: lo ejecuta. Si algo en el spec sigue siendo ambiguo a pesar de estar Approved, eso es una falla de proceso, no una invitación a improvisar — se detiene y lo reporta.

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
- **Acceptance criteria** — lo que se convierte en tests antes de programar (Paso 3).
- **References** (si existe) — toma de cada una solo lo que el spec dice que se toma.
- **Non-goals** — lo que NO debes construir, aunque parezca una mejora obvia mientras programas.

**Si el spec tiene un hueco** — algo que dos personas razonables implementarían distinto, un caso que no cubre, una contradicción —, detente y repórtalo: qué falta, dónde, y qué opciones ves. Vale igual si lo descubres a medio programar o si lo reporta un revisor, y aunque parezca menor: si solo cambia qué mensaje de error sale, también lo decide el usuario. No lo resuelvas en el código ni solo en el chat, porque la respuesta tiene que quedar en el contrato:

- Hueco en un spec **Approved**: **bambu-spec-define** lo edita y lo regresa a In review. Retomas cuando el usuario lo vuelva a aprobar, y pides de nuevo el visto bueno solo de los tests que cambien.
- Hueco en un spec **Implemented**: no se edita. Va en un spec nuevo.

### Paso 3 — Convertir los criterios en tests, antes de programar

Quien escribe los tests después del código termina probando lo que hizo, no lo que el spec pedía.

1. Escribe al menos un test de aceptación por cada ítem de `## Acceptance criteria`, con el framework y la ubicación que ya usa el repo. Prueba el comportamiento que describe el criterio, no la estructura interna que piensas darle. Si el repo no tiene tests, usa un comando ejecutable (`curl`, un script) en vez de instalar un framework sin preguntar.
2. Si un criterio no se puede automatizar, márcalo como **verificación manual** y escribe sus pasos y el resultado esperado.
3. Corre los tests. Deben fallar porque falta el comportamiento, no por un fixture mal armado o un import equivocado. Uno que ya pasa necesita explicación: o el comportamiento ya existía, o el test no prueba nada.
4. Muestra el resultado y **espera el visto bueno del usuario** antes de escribir código de aplicación:

   | Criterio | Verificación | Hoy | Por qué |
   |---|---|---|---|
   | Un cobro duplicado responde 409 | `cobros.spec.ts` › "rechaza duplicados" | falla | responde 201 |
   | El correo se lee bien en Outlook | manual: enviar el de prueba y abrirlo | pendiente | no automatizable |

5. Con el visto bueno, guarda la versión aprobada de cada archivo de test, y de los helpers y fixtures que usen, y anota el hash en tu respuesta. Es lo que permite demostrar después que nadie los aflojó:

   ```bash
   git hash-object -w <archivo-de-test>
   ```

**Trabajo sin supervisión.** Solo si el usuario lo pidió explícitamente, el visto bueno lo da un revisor como el del Paso 5, con la misma comprobación antes y después: lánzalo aquí con el spec y los tests, y pídele que reporte también los huecos del spec. Si objeta un test, corrígelo y pide el visto bueno a un revisor nuevo antes de programar. Di en el reporte final que el usuario no los revisó. Sin esa instrucción, el silencio no es un visto bueno.

El revisor aprueba tests; no decide por el usuario. Si aparece un hueco del spec, aplica el Paso 2 aunque nadie esté disponible: no programes, deja el spec en Approved y termina con el reporte del hueco. Si no, el usuario se encuentra ya construida una decisión que nunca tomó.

### Paso 4 — Implementar

Ejecuta rápido: sigue las convenciones normales del repo de destino (y cualquier otro skill de ese repo — p. ej. `bambu-nest-rules`/`bambu-nest-test` si aplica) para el *cómo* del código; el spec ya resolvió el *qué*. No reabras decisiones de diseño que el spec ya tomó.

Los tests aprobados no se tocan para que pasen: ni borrarlos, ni saltarlos, ni aflojar una aserción, ni simular justo lo que deberían ejercitar. Si uno está mal, detente, muestra el cambio y pide otra vez el visto bueno. Agregar tests no necesita permiso, pero van en otro archivo: una sola línea agregada, como un `return`, puede anular uno aprobado. Al terminar, `git diff <hash> <archivo-de-test>` debe salir vacío.

### Paso 5 — Revisión independiente

Con los tests en verde, lanza un subagente que compare el diff con el spec. No lo hagas tú: quien escribió el código ya cree que cumple. Tiene que ser un agente **nuevo**, no un fork que herede esta conversación, y de un tipo **sin herramientas de edición**: uno de revisión que ya exista en `.claude/agents/` del repo o, si no hay, `Explore`. Dale este encargo, sin contarle tus conclusiones:

```
Compara una implementación con su spec. No edites archivos ni cambies el estado del repo.

Spec: <ruta del spec>
Cambios: `git diff <commit base>` y los archivos nuevos que liste `git status --short`
Tests aprobados: `git diff <hash> <archivo-de-test>` debe salir vacío

Lee completos el spec y los archivos cambiados. Por cada requisito funcional, edge case y
non-goal responde "cumple", "no cumple" o "no se pudo comprobar", con archivo:línea.
Revisa también que cada test pruebe lo que dice su criterio y que ninguno se haya debilitado.

Reporta solo problemas de correctitud: algo que el spec pide y falta, algo que se comporta
distinto a lo que dice, o un non-goal que se construyó. Nada de estilo, nombres ni mejoras.
```

`Explore` no puede editar pero conserva la terminal. Corre esto en la raíz del repo antes de lanzarlo y otra vez cuando termine:

```bash
git status --short -uall
git diff HEAD | git hash-object --stdin
git ls-files -o --exclude-standard | git hash-object --stdin-paths
```

Las dos salidas tienen que ser iguales. Los hashes hacen falta porque `git status` no distingue una segunda edición de un archivo que ya estaba modificado o que todavía es nuevo. Si difieren, el revisor editó algo: averigua qué y dilo en el reporte antes de seguir.

Corrige lo que no cumpla y pide otra revisión a un subagente nuevo. Si no estás de acuerdo con un hallazgo, no lo descartes en silencio: va al reporte con tu evidencia. Si no puedes lanzar subagentes, dale el encargo al usuario para que lo corra en una sesión nueva; mientras tanto el spec sigue Approved.

### Paso 6 — Evidencia por criterio

Después de la última corrección, corre otra vez todas las verificaciones y entrega una línea por criterio con el test o comando ejecutado y su resultado.

Un criterio de verificación manual sigue pendiente hasta que alguien ejecute sus pasos y confirme lo que vio. **Con un criterio pendiente el spec se queda en Approved**: reporta cuáles faltan y no sigas al Paso 7. Marcarlo Implemented desbloquearía a los specs que dependen de él.

### Paso 7 — Cerrar el handoff

Lo único que este skill escribe de vuelta en el archivo del spec:

- Cambia `> **Status:** Approved` → `> **Status:** Implemented`.
- Agrega una referencia de una línea (PR o commit), por ejemplo: `> **Status:** Implemented — PR #123`.

Nada más del archivo se toca, tampoco los `- [ ]` de los criterios: la evidencia va en el reporte.

Y si el repo tiene tablero (`<specs-dir>/STATE.md`, que genera y mantiene **bambu-spec-define**), actualiza ahí la fila de este spec. Esta es la transición en la que el tablero se desactualiza con más facilidad, precisamente porque ocurre fuera de la skill que lo mantiene.

**Contrato de la fila** — lo único que necesitas saber del tablero para esta escritura, sin abrir nada de la otra skill:

```
| # | Spec | Status | Depends on | Ref |
| --- | --- | --- | --- | --- |
| 04 | [PIN login](SPEC-04-pin-login.md) | ✅ Implemented | SPEC 02 | PR #123 |
```

- Toca **solo dos celdas de tu propia fila**: `Status` pasa a `✅ Implemented` (emoji + el token canónico en inglés, como en el archivo) y `Ref` recibe la misma referencia de PR/commit que acabas de escribir en la línea de Status del spec.
- **Nunca** escribas fuera del bloque delimitado por `<!-- spec-state:generated:start -->` y `<!-- spec-state:generated:end -->`, y nunca toques otra fila ni las secciones de listos/bloqueados/ruta crítica: cambian con esta transición, y las recalcula `bambu-spec-define` en su siguiente pasada. Dilo en el reporte, porque un spec que dependía de este puede haber quedado listo.
- Si tu spec **no tiene fila** en el tablero, no la inventes ni reordenes la tabla: repórtalo y sigue. El tablero está desincronizado y quien lo arregla, regenerándolo entero, es `bambu-spec-define`.
- Si **no hay `STATE.md`**, no lo crees: es trabajo de `bambu-spec-define`. Menciónalo en el reporte final y sigue.

**Verificación (opcional).** Si `bambu-spec-define` está instalada, su script `state-check.sh` —solo lectura— confirma que la fila coincide con el archivo; córrelo desde el directorio de esa skill, apuntando al directorio de specs de este repo. Si no está disponible, no bloquees nada: reporta que el tablero quedó pendiente de regenerarse y termina el handoff igual. Esta skill nunca falla una implementación por no poder verificar un tablero.

## Reglas duras

- **Nunca** empieces a programar contra un spec cuyo Status no sea Approved.
- **Nunca** empieces si alguna dependencia de `Depends on:` no está Implemented, aunque esté Approved — compruébalo tú antes de arrancar.
- **Nunca** reinterpretes un Non-goal como alcance implícito porque "de todos modos ya estás ahí".
- **Nunca** edites las secciones sustantivas de un spec, ni improvises para tapar un hueco — detente y repórtalo (Paso 2).
- **Nunca** borres ni reescribas la línea de Status de un modo distinto al cambio mecánico Approved → Implemented.
- **Nunca** dejes el tablero `STATE.md` afirmando que este spec sigue Approved después de haberlo implementado — ni toques en él nada más que su fila.
- **Nunca** crees un `STATE.md` que no exista: el tablero lo genera y lo mantiene **bambu-spec-define**.
