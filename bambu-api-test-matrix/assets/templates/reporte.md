# Reporte de pruebas de API — <sistema> (<fecha>)

Entorno: <entorno> · URL base: <url> · Stack: <framework / ORM>

## Resumen de cobertura
- Endpoints en inventario: <n> · en alcance: <n> · con al menos un caso ejecutado: <n>
- Casos aprobados: <n> · Ejecutados: <n> (Cobertura: <%>)
- Passed: <n> · Failed: <n> · Blocked: <n> · Pendiente: <n>
- Blocked que no entran al score (prod / sin credenciales): <n>

> El score refleja SOLO lo efectivamente ejecutado. Una cobertura baja no debe leerse como
> "la API califica alto".

## Bugs encontrados (Failed)
| ID | Módulo | Endpoint | Título | Esperado | Obtenido | Evidencia |
|----|--------|----------|--------|----------|----------|-----------|
| API-XXX-000 | XXX | POST /x | ... | 403 | 200 | evidencias/XXX/API-XXX-000.s2.http |

## Autorización y exposición de datos
- <BOLA / rol sin permiso / mass assignment / campos sensibles expuestos — con ID y evidencia>

## Hallazgos de contrato
- Endpoints no documentados: <lista>
- Documentados pero inexistentes: <lista>
- Códigos o campos distintos a los documentados: <lista>

## Observaciones de latencia (request única, no percentiles)
| Endpoint | Tiempo_ms | Umbral |
|----------|-----------|--------|

## Seguridad (SAST) — si aplica
- Crítica <n> · Alta <n> · Media <n> · Baja <n> — detalle en seguridad/seguridad-reporte.md

## Datos de prueba sin limpiar
- <id / recurso>

## Calificación y ranking
- **Score por categoría** (0-100, ponderado por prioridad):
  - Contrato: <score>
  - Funcional/Flujo: <score>
  - Validación: <score>
  - Seguridad de acceso (Auth + Autorización): <score>
- **Score SAST** (independiente): <score>
- **Score global**: <score> → Clasificación: **<A/B/C/D>**
  - A ≥ 90 · B 75–89 · C 60–74 · D < 60
  - Tope por acceso: <aplica / no aplica — si hay un Failed de autorización que expone o modifica
    datos ajenos, la clasificación máxima es C>

### Ranking por módulo (peor a mejor)
| # | Módulo | Score | Passed/Total |
|---|--------|-------|--------------|
| 1 | <MODULO> | <score> | <p>/<t> |
