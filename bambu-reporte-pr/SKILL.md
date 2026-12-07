---
name: bambu-reporte-pr
description: Genera una bitácora diaria de 8h a partir de los PRs creados y revisados por el usuario y sus commits locales, en un rango de fechas, para cargar horas o pedir cards en RAD. Cárgala cuando el usuario pida "reporte de PRs", "bitácora de horas", "mis horas de la semana", "qué hice del X al Y", "/reporte-pr" o algo equivalente.
argument-hint: "[YYYY-MM-DD inicio] [YYYY-MM-DD fin]"
allowed-tools: Bash(bash:*), Bash(gh:*), Bash(git:*), Bash(jq:*), Bash(date:*)
---

# Bitácora diaria desde PRs

## 1. Junta los datos

Corre el script que vive junto a este archivo, desde la raíz del repositorio de GitHub del que se quiere el reporte:

```bash
bash "<directorio base de esta skill>/scripts/reporte-pr-datos.sh" <inicio> <fin>
```

- `<directorio base de esta skill>` es la ruta que aparece como "Base directory for this skill" al cargarla.
- Fechas en `YYYY-MM-DD` (también acepta `2026-sep-11`). Sin fechas toma de lunes de esta semana a hoy.
- Requiere `gh` autenticado (`gh auth login`) y `jq`. Usa `date` de macOS (`-j`, `-v`).
- Si la salida empieza con `ERROR:`, muestra ese error y detente.

## 2. Arma la bitácora

Con los datos, genera una **bitácora diaria en español** y muéstrala en la terminal (no escribas archivos salvo que el usuario lo pida).

### Reglas

1. **Días**: un bloque por cada día marcado como `habil` en `DIAS DEL RANGO`.
   Incluye un día `fin-de-semana` solo si tuvo commits o revisiones.
2. **Tareas**: mínimo 1, máximo 4 por día.
3. **Título**: máximo **25 caracteres contando espacios**. En español, sin emojis y sin
   prefijos de commit (`feat:`, `fix:`, `chore:`). Cuenta los caracteres antes de escribirlo
   y recórtalo si se pasa.
4. **Descripción**: una sola línea, máximo 140 caracteres, en español: qué se hizo y sobre
   qué módulo/servicio. Sin jerga de git.
5. **Duración**: horas en múltiplos de 0.5 (mínimo 0.5h). **La suma de cada día debe dar
   exactamente 8h.** Verifica la suma día por día antes de imprimir.
6. **Atribución por día**: usa la fecha de los commits del PR y la fecha de tus revisiones,
   no la fecha de merge. Los `COMMITS LOCALES` ayudan a ubicar el trabajo que todavía no
   tenía PR ese día.
7. **Estimación**: escala el tiempo con el tamaño (`+N/-M`, archivos tocados) y la cantidad
   de commits. Revisar un PR ajeno suele valer entre 0.5h y 1.5h según su tamaño; agrupa
   varias revisiones del mismo día en una sola tarea.
8. **Reparto**: un PR grande puede ocupar varios días; varios PRs chicos del mismo tema van
   en una sola tarea. Nunca repitas el mismo PR como tarea principal en dos días distintos
   salvo que sus commits estén repartidos en esos días.
9. **Relleno**: si la actividad real no llega a 8h, completa con tareas de apoyo plausibles
   y coherentes con el contexto del día (revisión de código, pruebas y QA, atención a
   comentarios de PR, seguimiento con el equipo, despliegue). Marca esas tareas con `—` en
   la columna **Fuente**. **Nunca inventes números de PR ni cambios que no estén en los datos.**

### Formato de salida

Para cada día:

```
### lunes 2026-09-08 · 8h

| Tarea | Descripción | Duración | Fuente |
|---|---|---|---|
| Corte por empresa | Ajuste del resumen por empresa en cortes de caja | 3h | #1767 |
```

Al final, una línea de cierre: rango cubierto, número de días, total de horas y cuántas
horas fueron de relleno (`—`).
