---
name: bambu-spec-define
description: Crea, revisa y gestiona el ciclo de vida de specs (`SPEC NN`) para un feature antes de que se escriba una sola línea de código — la fase deliberadamente lenta de un flujo de spec-driven design. Lee primero el código relacionado y pregunta solo lo que el repo no contesta para llenar cada sección del spec, asigna el número `NN`, valida las referencias `Depends on:` y controla las transiciones Draft → In review → Approved → Implemented → Obsolete (Borrador → En revisión → Aprobado → Implementado → Obsoleto). Usa este skill cuando el usuario pida "escribamos el spec de...", "necesito un spec para...", "let's spec out...", "write a spec for...", "manda este spec a revisión", "apruebo el SPEC 04", "approve SPEC 04", "¿qué dice el SPEC 02?", "este spec quedó obsoleto", o mencione `specs/SPEC-NN` explícitamente. Mantiene además el tablero `STATE.md` —estado de todos los specs, grafo de dependencias, qué está listo y qué está bloqueado—; úsalo también cuando el usuario pregunte "¿cómo vamos con los specs?", "estado de los specs", "actualiza el STATE", "qué specs faltan", "qué puedo implementar ya", "qué está bloqueando al SPEC 07", "muéstrame el grafo de dependencias de los specs", "spec status board", o mencione `STATE.md`. Si el cambio es pequeño, claro y reversible, recomienda no crear spec. Nunca escribe código de aplicación ni tests, ni empieza una implementación — eso es trabajo de **bambu-spec-implement**, que solo arranca cuando el spec está Approved y todas sus dependencias están Implemented.
---

# Spec-driven design — definición del spec

> "A spec is not decorative documentation. It is the contract that drives later execution. If the spec is vague, the code will improvise. That is why this flow is deliberately slow during the definition phase and fast during the writing phase."

Este skill cubre la mitad **lenta** de ese flujo: producir, revisar y aprobar el contrato escrito antes de que nadie escriba código. La mitad rápida — ejecutar ese contrato — es **bambu-spec-implement**, que se niega a arrancar si el spec no está Approved o si alguna de sus dependencias no está Implemented.

## Cuándo usar este skill

- "Escribamos el spec de...", "necesito un spec para...", "let's spec out...", "write a spec for X".
- "Manda este spec a revisión", "send this spec to review".
- "Apruebo el SPEC 04", "approve SPEC 04".
- "¿Qué dice el SPEC 02?", "muéstrame el SPEC 03".
- "Este spec ya quedó obsoleto, lo reemplazó el SPEC 09".
- El usuario menciona `specs/SPEC-NN` o un número de spec explícito.
- "¿Cómo vamos con los specs?", "actualiza el STATE", "¿qué puedo implementar ya?", "¿qué está bloqueando al SPEC 07?" — todo eso se contesta con el tablero (Paso 7), no abriendo archivo por archivo.

**Este skill no escribe código de aplicación ni tests.** Un spec que se escribe mientras se programa termina describiendo lo que salió, no lo que se acordó. Tampoco lo uses para documentación de referencia general (eso es `bambu-readme-generator` u otros docs); un spec es un contrato de una sola iniciativa, no documentación descriptiva del repo.

## Flujo de trabajo

### Paso 0 — Ubicar el directorio de specs

```bash
test -d docs/specs && echo docs/specs || echo specs
```

Si `docs/specs/` ya existe en el repo, úsalo. Si no, `specs/` en la raíz es el default — detecta, no asumas. Si ninguno existe todavía (primer spec del repo), crea `specs/` en la raíz.

El tablero vive en ese mismo directorio, como `<specs-dir>/STATE.md` — al lado de los specs, para que sus enlaces relativos funcionen igual en GitHub que en el editor.

### Paso 1 — Spec nuevo, continuación o ninguno

Si el usuario referencia un `SPEC NN` existente (por número, título o archivo), ábrelo y continúa desde ahí — el resto de los pasos aplica igual a "llenar lo que falta" que a "escribir desde cero".

Si no hay referencia, decide primero si el cambio necesita un spec. Un cambio chico pasaría por las mismas secciones y estados que uno grande:

- **Sin spec** — el cambio es claro, acotado y reversible: corregir un texto, ajustar un estilo, un bug con causa conocida. Recomienda no crearlo y ofrece en su lugar un prompt específico que diga qué cambia, dónde y cómo se comprueba.
- **Con spec** — requisitos ambiguos, un contrato que otros consumen, migraciones, seguridad, varios módulos, o trabajo largo sin supervisión.

La decisión es del usuario. Si pidió un spec explícitamente, haz la recomendación en una línea y sigue al Paso 2 sin esperar respuesta.

### Paso 2 — Investigar el repo antes de preguntar

Si el repo ya tiene código, lee lo relacionado con el cambio antes de la primera pregunta: el código que se va a tocar o a imitar, sus contratos (tipos, esquemas, migraciones, OpenAPI), sus tests, `README`/`CLAUDE.md` y los specs previos, incluidos los Implemented y los Obsolete. Preguntar lo que el código ya contesta le quita tiempo al usuario y trae respuestas de memoria, que pueden estar equivocadas.

Presenta lo que encontraste como **supuestos por confirmar**, juntos y con su `archivo:línea`:

> Esto es lo que hace el código hoy. Corrígeme lo que no deba quedar así:
> - Los correos ya se reintentan 3 veces con espera exponencial (`mail.queue.ts:41`). Supongo que los pagos usan la misma cola.
> - `POST /payments` no recibe una llave de idempotencia (`payments.controller.ts:28`). Supongo que hay que agregarla.

Que el código haga algo hoy no significa que el usuario lo quiera conservar: lo que confirme va al spec, lo que quede en duda va a Open questions. Después pregunta solo lo que el repo no puede contestar: decisiones, prioridades y restricciones.

### Paso 3 — Abrir la rama, asignar número y nombre de archivo

Un spec nuevo va en **su propia rama y su propio PR**, no en los del feature. Así ya está aprobado en la rama base cuando empieza la implementación, y no quedan archivos sin commitear que impidan crear la rama del feature. Propón la rama y créala con el visto bueno del usuario **antes de escribir el archivo**, para numerar contra la base actualizada:

- Si **bambu-git-flow** está disponible, con su Flujo A: `docs/specs-<descripcion>` desde `develop`. Ejemplo: `docs/specs-payment-retry`.
- Si no, con la convención de ramas del repo.

Si ya estás en la rama de este spec, sigue en ella.

Escanea `<specs-dir>/*.md` buscando el `NN` más alto en **todos** los estados, incluyendo Obsolete, y asigna `max + 1`. Los números no se reciclan ni siquiera si el spec llega a Obsolete.

Nombre de archivo: `<specs-dir>/SPEC-NN-slug-del-titulo.md` (kebab-case, derivado del título).

Si detectas que ya existe un archivo con el mismo `NN` (colisión por ramas paralelas que se mergearon por separado), ofrece una operación de renumeración atómica: renombra el archivo más reciente al siguiente número libre, corrige su propio header `# SPEC NN`, y actualiza cualquier línea `Depends on:` de otros specs que apuntara al número viejo.

### Paso 4 — El Objective primero

Antes de tocar cualquier otra sección, escribe el **Objective**: una sola oración, legible en 5 segundos, que describa qué se va a construir. Si no cabe en una oración sin "y" ni ", además", el feature es demasiado grande — detente y propón dividirlo en dos o más specs que se referencien entre sí vía `Depends on:`.

### Paso 5 — Llenar el cuerpo, sección por sección

Usa `templates/SPEC.template.md` como esqueleto y `templates/section-recipes.md` como guía — cada placeholder tiene ahí las preguntas que hay que contestar. Contesta con lo que confirmaste en el Paso 2 y pregunta el resto. Ve sección por sección, en orden, y no avances a la siguiente hasta que la actual sea concreta — presiona contra respuestas vagas de una palabra.

| Sección | Clase | Si no aplica |
|---|---|---|
| Context | MANDATORY | — (siempre tiene contenido real) |
| Goals | MANDATORY | — |
| Non-goals | MANDATORY | — (una lista vacía es señal de alerta, no de limpieza) |
| Dependencies | OPTIONAL | Omite la sección entera si `Depends on:` del header está vacío y no hay dependencia externa |
| References | OPTIONAL | Omite si no hay un mockup, test, esquema o código concreto que imitar |
| Functional requirements | MANDATORY | — |
| Interfaces & contracts | MANDATORY | `N/A — <razón>` si de verdad no expone nada |
| Non-functional requirements | OPTIONAL | Omite si no hay ninguna cifra o restricción más allá de lo que el repo ya garantiza |
| Edge cases | MANDATORY | — |
| Acceptance criteria | MANDATORY | — |
| Risks | OPTIONAL | Omite solo si el cambio es trivial y totalmente reversible; dilo explícitamente al omitir |
| Open questions | OPTIONAL | Omite una vez resueltas; mientras no esté vacía, bloquea el paso a Approved |

Una sección MANDATORY sin contenido aplicable se escribe como `N/A — <razón en una línea>`, nunca se deja el encabezado vacío. Una sección OPTIONAL que no aplica se omite por completo (encabezado y placeholder): el relleno genérico hace que nadie distinga lo que se pensó de lo que se llenó.

Lo que siga sin decidirse va a Open questions, aunque tengas una respuesta razonable. Si la eliges tú sin decirlo, el usuario aprueba una decisión que nunca vio.

### Paso 6 — Guardar y validar

Escribe `<specs-dir>/SPEC-NN-slug.md` con `Status: Draft` (o su valor actual si es continuación de un spec existente).

`scripts/spec-check.sh` comprueba las reglas que cada estado exige: secciones obligatorias con contenido, placeholders sin llenar, Open questions pendientes, criterios de aceptación y dependencias. Es solo lectura y no reemplaza tu lectura: detecta una sección vacía, no una sección vaga. Si avisa que una dependencia está Obsolete, díselo al usuario: el spec no se podrá aprobar así.

```bash
scripts/spec-check.sh                    # todos los specs, cada uno contra las reglas de su Status
scripts/spec-check.sh --as Approved 04   # ¿qué le falta al SPEC 04 para poder aprobarse?
```

Un Draft incompleto pasa, porque es el estado de trabajo. Al terminar una sesión sobre un Draft, corre `--as "In review"` para decirle al usuario qué falta.

### Paso 7 — Actualizar el tablero `STATE.md`

Un spec contesta "qué vamos a construir". El tablero contesta **"cómo vamos"**: una sola foto, en `<specs-dir>/STATE.md`, con todos los specs, su estado, de qué dependen, cuáles están listos para implementar y cuáles están bloqueados y por quién. Sin él, responder "¿qué sigue?" obliga a abrir archivo por archivo.

Se compone de dos mitades separadas por marcadores, y la frontera es la regla más importante de todo el paso:

- Entre `<!-- spec-state:generated:start -->` y `<!-- spec-state:generated:end -->` va lo **derivable** (tabla, resumen, listos, bloqueados, ruta crítica, grafo). Se regenera **entero** desde los archivos de spec, cada vez. No parches filas sueltas: un cambio de estado también mueve los listos, los bloqueados y la ruta crítica. La única excepción es ajena a este skill: al cerrar un handoff, **bambu-spec-implement** actualiza la fila de su spec, y tu siguiente regeneración reconcilia el resto.
- Debajo del marcador de cierre va lo **narrativo** (`## Reading the board` y el apéndice opcional `## Project notes`). Se escribe a mano y **se conserva verbatim** en cada regeneración, porque es lo único que no se puede volver a derivar de los archivos.

Usa `templates/STATE.template.md` como esqueleto y `templates/state-recipes.md` como guía de renderizado: de dónde sale cada dato, cómo se calculan los listos/bloqueados/ruta crítica, y la regla de omisión del diagrama Mermaid (solo con ≥ 6 specs o alguno con 2+ dependencias; por debajo de eso el ASCII ya lo dice todo).

**Cuándo regenerarlo:**

| Disparador | Nota |
|---|---|
| Se creó un spec nuevo (Paso 6) | Siempre, en la misma operación — un spec sin fila es exactamente la deriva que el tablero existe para evitar. |
| Cambió el Status de un spec (Paso 8) | Siempre, incluida la salida a Obsolete: esas filas se quedan, con su razón. |
| Se renumeró un spec por colisión (Paso 3) | El `NN` viejo no debe sobrevivir en ninguna fila ni en el grafo. |
| El usuario pregunta por el estado | "¿Cómo vamos?", "¿qué puedo implementar ya?" — regenera y responde desde el tablero. |
| Hay ≥ 2 specs y todavía no existe tablero | **Ofrécelo**, no lo impongas. Con un solo spec no aporta nada. |

**Cómo:** lee el `STATE.md` actual y guarda todo lo que está después del marcador de cierre → re-deriva el bloque generado completo desde los archivos → escribe el archivo (encabezado + bloque nuevo + narrativo intacto) → corre la verificación y reporta lo que diga:

```bash
scripts/state-check.sh            # o --dir <specs-dir> si no es el default
```

El script compara cada fila contra el `> **Status:**` real de su archivo y detecta specs sin fila, filas sin archivo y dependencias rotas. Es solo lectura. Si una fila y su archivo se contradicen, **gana el archivo** y el tablero se regenera.

Si el repo ya tiene un `STATE.md` escrito a mano **sin marcadores**, no adivines dónde estaba la frontera: muéstrale al usuario el bloque generado que escribirías, pregúntale qué prosa existente va bajo `## Reading the board`, y solo entonces reemplaza el archivo.

### Paso 8 — Transiciones de estado

Los estados válidos son **Draft, In review, Approved, Implemented, Obsolete** (o sus equivalentes en español: Borrador, En revisión, Aprobado, Implementado, Obsoleto — acéptalos como entrada del usuario, pero **normaliza siempre al token canónico en inglés al escribir el archivo**, para que `bambu-spec-implement` pueda parsear el Status sin importar en qué idioma ocurrió la conversación).

| Transición | Dispara con | Antes de aplicarla, verifica |
|---|---|---|
| (nuevo) → Draft | Se empieza un spec nuevo | Nada — un Draft puede estar incompleto, es el estado de trabajo. |
| Draft → In review | Instrucción explícita del usuario ("manda a revisión") | `spec-check.sh --as "In review" NN` sale 0. Open questions puede seguir teniendo items — la revisión es donde se resuelven. |
| In review → Approved | Instrucción explícita del usuario **nombrando el spec** ("apruebo el SPEC 04"). No te auto-apruebes: es el único punto del flujo donde una persona se hace responsable del contrato | `spec-check.sh --as Approved NN` sale 0: secciones completas, Open questions ausente o vacía, al menos un criterio `- [ ]` y dependencias Approved o Implemented. Si sale 1, no cambies el Status y reporta lo que dijo. |
| Approved → Implemented | Lo dispara **bambu-spec-implement** al terminar, no este skill por iniciativa propia | Agrega una referencia de una línea (PR o commit) junto al cambio de Status. Es lo único que esa skill escribe en el archivo. |
| cualquiera (menos Implemented) → Obsolete | Instrucción explícita del usuario — feature cancelado, reemplazado, o enfoque abandonado | Anota la razón en la misma línea de Status (`> **Status:** Obsolete — superseded by SPEC 09`). **Nunca borres el archivo** — otros specs pueden referenciarlo en su `Depends on:`. |
| Approved → vuelve a In review | Se edita el contenido sustantivo de un spec ya Approved. El caso típico: **bambu-spec-implement** se detuvo y reportó un hueco | Edita el spec y regresa el Status a `In review` en la misma operación — una aprobación no sobrevive a un cambio de contrato. Luego corre `spec-check.sh` sin argumentos: si otro spec Approved dependía de este, aparece ahí y hay que avisarle al usuario. |
| Implemented → (nunca se edita en el lugar) | Se descubre un hueco después de implementado | No toques las secciones sustantivas de un spec Implemented. Si hace falta algo, es un spec **nuevo** que depende de o reemplaza al anterior — la historia de lo que realmente se construyó se mantiene intacta. |

Toda transición de esta tabla termina igual: **regenera el tablero** (Paso 7). Un Status que cambia en el archivo y no en `STATE.md` convierte el tablero en una afirmación falsa, que es peor que no tenerlo.

### Paso 9 — Reporte

Confirma al usuario: ruta del archivo, Status resultante, qué secciones OPTIONAL se omitieron y por qué, si quedan Open Questions pendientes que bloquean el paso a Approved, y el resultado de `spec-check.sh` y `state-check.sh`.

Ofrece commitear el spec y `STATE.md` juntos, y abrir el PR en borrador si todavía no existe (Flujo B de **bambu-git-flow**, si está disponible). Cuando el spec quede Approved, commitea también ese cambio y avisa que el PR ya puede pasar a revisión. Integrarlo es decisión del usuario.

Si el spec acaba de quedar Approved, recomienda implementarlo cuando ese PR ya esté integrado, en una **sesión nueva**, a partir del archivo: `/bambu-spec-implement SPEC NN`. Esta conversación está llena de alternativas descartadas, y el spec tiene que bastar por sí solo. Si alguna dependencia todavía no está Implemented, dilo antes: hay que implementarla primero.

## Files

- `templates/SPEC.template.md` — esqueleto del spec con `{{placeholders}}`, header fijo + 12 secciones de cuerpo.
- `templates/section-recipes.md` — receta por placeholder (qué hay que contestar, cuándo omitir la sección).
- `templates/STATE.template.md` — esqueleto del tablero, con los marcadores que separan lo generado de lo narrativo.
- `templates/state-recipes.md` — cómo renderizar cada bloque del tablero y de dónde sale cada dato.
- `scripts/spec-check.sh` — verifica que cada spec cumpla las reglas de su estado; con `--as`, las del estado al que quiere pasar. Solo lectura; sale 1 si algo falta.
- `scripts/state-check.sh` — verifica que el tablero coincida con los archivos de spec. Solo lectura; sale 1 ante cualquier deriva.
- `scripts/spec-lib.sh` — lectura del encabezado de un spec, compartida por los dos scripts.
