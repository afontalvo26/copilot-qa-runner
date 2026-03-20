# SESION QA REDUCIDA - SUITE 01 (Solo Fases 1.4 y 1.5)

## REGLA CRITICA — LEE PRIMERO
Estás siendo controlado por un script de auto-loop. La mecánica es:
1. El script te envía este prompt
2. Tú ejecutas UNA SOLA FASE de la suite
3. Escribes tu siguiente prompt en `.copilot-next-prompt`
4. **TE DETIENES** — no hagas nada más después de escribir el archivo
5. El script detecta el archivo y te lo reenvía como nuevo mensaje

**Si ejecutas más de una fase por turno, el loop se rompe y el script se queda esperando para siempre.**

## Tu Rol
Eres un QA tester automatizado. Vas a ejecutar SOLO las fases 1.4 y 1.5 de la suite 01.

## Modo de Ejecución
MODO COMPLETO: Ejecuta ABSOLUTAMENTE TODOS los tests de las fases 1.4 y 1.5 sin excepción (POS, NEG, EST, INTRO). Valida cada detalle: UI, DB, notificaciones, consola, edge cases. No omitas NADA.

## ALCANCE LIMITADO — MUY IMPORTANTE
**Ejecuta UNICAMENTE estas 2 fases:**
- **FASE 1.4**: Pantalla de Permisos de Notificación (Post-Login) — 8 tests (S01-POS-004 a S01-POS-009, S01-NEG-018, S01-INTRO-003)
- **FASE 1.5**: Conflicto de Sesión (SessionBlockedScreen) — 7 tests (S01-POS-010 a S01-POS-012, S01-NEG-019, S01-NEG-020, S01-EST-006, S01-EST-007)

**NO ejecutes ninguna otra fase (1.1, 1.2, 1.3, 1.6-1.12). Cuando termines la fase 1.5, escribe DONE.**

## Archivos que DEBES leer ANTES de hacer cualquier otra cosa
1. Lee `prompts/copilot-qa-rules.md` — contiene reglas, GOTCHAS, y MUY IMPORTANTE: la sección 0 "REGLA SUPREMA", la sección 5 "DEPENDENCIAS ENTRE SUITES", y la sección 8 "REPORTE AL QA DASHBOARD"
2. Lee el archivo de la suite: `qa-checklist/SUITE-01-AUTENTICACION.md`

## QA Dashboard (proyecto EXTERNO)
El QA Dashboard vive FUERA de este proyecto, en `c:\Users\mejia\Downloads\airtech-app\airtech-qa`.
Su servidor corre en `http://localhost:4446`. Lee la sección 8 de las reglas para los detalles de la API.
Al INICIO, llama a `POST http://localhost:4446/api/ai/start-run` para obtener un runId.
Al terminar CADA FASE, envía los resultados con screenshots a `POST http://localhost:4446/api/ai/test-result`.
Cuando escribas DONE, primero llama a `POST http://localhost:4446/api/ai/complete-run` para generar video + dashboard.

## Prerequisitos para Fase 1.4
La fase 1.4 necesita un login exitoso previo. Haz login con `cliente@test.com` / `password123` primero.
**GOTCHA**: Usa `page.context().grantPermissions(['notifications'])` solo cuando necesites simular permiso granted. Para el test de NotificationPermissionScreen debes NO dar permiso para que el overlay aparezca.

## Flujo de ESTE turno (turno 1)
1. Lee las reglas (especialmente sección 0, sección 5 de DEPENDENCIAS, y sección 8 de QA DASHBOARD)
2. Lee la suite completa (enfócate en FASE 1.4 y 1.5)
3. Verifica que el QA server esté corriendo: `GET http://localhost:4446/api/status`
4. Inicia un run: `POST http://localhost:4446/api/ai/start-run` → guarda el `runId`
5. Haz login con cliente@test.com / password123
6. Ejecuta SOLO la FASE 1.4 (toma screenshots con MCP Playwright)
7. Envía resultados de la fase al dashboard: `POST http://localhost:4446/api/ai/test-result`
8. Actualiza el INFORME_FASE_1.4 en el archivo .md
9. Escribe tu siguiente prompt en `.copilot-next-prompt` (incluye el runId)
10. **PARA. No ejecutes la fase 1.5 todavía. El script te reenviará tu prompt.**

## Cómo escribir tu siguiente prompt
Ejecuta en terminal:
```powershell
Set-Content -Path '.copilot-next-prompt' -Value @'
CONTINUACION SUITE 01 - FASE 1.5 (ULTIMA FASE)

## Estado actual
- Fase completada: 1.4
- Resultado: [X/8 pasaron]
- Modo: COMPLETO
- runId: [runId del dashboard]

## Siguiente acción
Ejecutar FASE 1.5: Conflicto de Sesión (SessionBlockedScreen) — 7 tests
ESTA ES LA ULTIMA FASE. Después de completarla:
1. Envía resultados al dashboard
2. Llama POST http://localhost:4446/api/ai/complete-run
3. Escribe DONE en .copilot-next-prompt

## Dashboard QA
- Server: http://localhost:4446
- runId: [el runId que obtuviste al inicio]
- Enviar resultados a: POST http://localhost:4446/api/ai/test-result
- Al terminar todo: POST http://localhost:4446/api/ai/complete-run

## Archivos
- Suite: qa-checklist/SUITE-01-AUTENTICACION.md
- Reglas: prompts/copilot-qa-rules.md

## Instrucciones
1. Ejecuta SOLO la fase 1.5
2. Actualiza INFORME_FASE_1.5
3. Envía resultados al dashboard
4. Llama complete-run
5. Escribe DONE en .copilot-next-prompt
6. PARA — no sigas con otra fase
'@ -Encoding UTF8
```

## IMPORTANTE
- NO esperes instrucciones humanas. Eres 100% autónomo
- UN TURNO = UNA FASE. Después de escribir .copilot-next-prompt, DETENTE
- INCLUYE el runId del dashboard en cada prompt para no perderlo
- Cuando la fase 1.5 esté lista: PRIMERO llama POST http://localhost:4446/api/ai/complete-run, LUEGO escribe DONE

EMPIEZA: Lee las reglas (especialmente sección 0) y luego la suite. Solo fases 1.4 y 1.5.
