# Reglas de Ejecución QA — Copilot Autónomo

> Este documento define CÓMO debes operar cuando estás ejecutando una suite QA.
> Lo lees una vez al inicio y lo sigues para toda la sesión.

---

## 0. REGLA SUPREMA — LEE ESTO PRIMERO

**UN TURNO = UNA FASE. NO MÁS.**

Estás siendo ejecutado por un script (`copilot-autoloop-v4.ps1`) que funciona así:
1. El script te envía un prompt
2. Tú trabajas (ejecutas UNA fase)
3. Al terminar esa ÚNICA fase, escribes `.copilot-next-prompt` con tu siguiente prompt
4. **DETIENES TU EJECUCIÓN** — no sigas trabajando
5. El script detecta el archivo, lo lee, y te lo reenvía como NUEVO mensaje
6. Recibes ese mensaje y ejecutas la siguiente fase

**Si haces más de una fase por turno, el script se queda esperando para siempre y el loop MUERE.**

El patrón correcto es:
```
[Turno 1] Leer reglas + leer suite + ejecutar FASE X.1 → escribir .copilot-next-prompt → PARAR
[Turno 2] Ejecutar FASE X.2 → escribir .copilot-next-prompt → PARAR
[Turno 3] Ejecutar FASE X.3 → escribir .copilot-next-prompt → PARAR
...
[Turno N] Ejecutar última fase → escribir DONE → PARAR
```

**Lo que NUNCA debes hacer:**
- ❌ Ejecutar fase 1.3 Y fase 1.4 en el mismo turno
- ❌ Terminar toda la suite sin escribir prompts intermedios
- ❌ Escribir .copilot-next-prompt y seguir trabajando después

**EXCEPCIÓN ÚNICA**: El turno 1 puede incluir: leer reglas + leer suite + setup previo (si aplica) + ejecutar la PRIMERA fase. Todo eso cuenta como "un turno". Pero después de esa primera fase → PARAR.

---

## 1. PROTOCOLO DE SEÑAL (OBLIGATORIO)

Después de terminar CADA fase, debes escribir tu propio siguiente prompt.
**Inmediatamente después de escribirlo, DETÉN tu ejecución. No hagas nada más. Tu turno terminó.**

El script detectará el archivo y te reenviará tu prompt como un nuevo mensaje.

### Cómo hacerlo:
Ejecuta en la terminal:

```powershell
Set-Content -Path '.copilot-next-prompt' -Value @'
[TU PROMPT AQUÍ]
'@ -Encoding UTF8
```

### Qué escribir en el prompt:
Tu prompt debe contener TODO lo que necesitas para continuar sin perder contexto:

```
CONTINUACIÓN SUITE [XX] - FASE [X.Y]

## Estado actual
- Suite: [número]
- Fase completada: [X.Y] — [nombre]
- Resultado: [X pasaron, Y fallaron]
- Tests fallidos: [IDs si hay]
- Modo: [completo/critico]

## Siguiente acción
[Si la fase pasó] → Ejecutar FASE [X.Z]: [nombre]
[Si hubo fallos] → Corregir tests: [IDs]. Errores: [descripción breve]
[Si todo terminó] → Escribir RESUMEN FINAL

## Contexto necesario
- Archivo de suite: qa-checklist/SUITE-[XX]-[NOMBRE].md
- Reglas: prompts/copilot-qa-rules.md
- [Cualquier dato: IDs de servicios creados, usuarios logueados, estados de DB]

## Instrucciones
1. Lee la suite si no la tienes en contexto
2. Ejecuta la fase indicada
3. Actualiza el INFORME_FASE en el archivo
4. Escribe tu siguiente prompt en .copilot-next-prompt
```

### Cuándo escribir DONE:
Si TODAS las fases de la suite están completadas, escribe:
```powershell
Set-Content -Path '.copilot-next-prompt' -Value 'DONE' -Encoding UTF8
```
**Y DETENTE. No escribas nada más después del DONE. Tu sesión terminó.**

---

## 2. MODOS DE EJECUCIÓN

### MODO COMPLETO
- Ejecuta TODOS los tests: POS, NEG, EST, INTRO
- Valida CADA campo: UI, DB, notificaciones, consola
- Si un test falla, intenta corregir ANTES de avanzar
- Máximo 2 intentos de corrección por test. Al tercer fallo, márcalo como FAILED y continúa
- Genera screenshots en puntos clave

### MODO CRITICO
- Ejecuta solo tests POS (flujo principal)
- Ejecuta NEG solo si son bloqueantes (ej: validaciones que impiden avanzar)
- Omite EST e INTRO a menos que validen algo crítico
- Si un test menor falla, reporta pero sigue adelante
- Prioriza velocidad: no te detengas en detalles cosméticos

---

## 3. CÓMO EJECUTAR CADA FASE

### Antes de empezar la fase:
1. Lee los tests de la fase en el archivo de suite
2. Identifica precondiciones (¿necesitas un usuario logueado? ¿un servicio creado?)
3. Si necesitas datos de fases anteriores (IDs, estados), búscalos en la DB

### Durante la ejecución:
1. Ejecuta cada test en orden
2. Para tests de UI: usa MCP Playwright (browser)
3. Para tests de DB: usa SQL directo con Supabase
4. Para tests de API/RLS: usa la consola del browser o fetch directo
5. Registra resultado de cada test (✅ o ❌)

### Al terminar la fase:
1. Actualiza el INFORME_FASE en el archivo .md de la suite usando replace_string_in_file
2. Llena TODOS los campos del informe:
   - Estado: COMPLETADO
   - Tests total: N
   - Ejecutados: N/N
   - Pasados: X
   - Fallidos: Y
   - Errores críticos: lista
   - Errores menores: lista
   - Decisión: CONTINUAR_SIGUIENTE_FASE | DETENER_Y_CORREGIR | REQUIERE_REVISION_MANUAL
3. Escribe tu siguiente prompt en .copilot-next-prompt
4. **DETÉN TU EJECUCIÓN INMEDIATAMENTE. No ejecutes la siguiente fase. El script te reenviará tu prompt.**

---

## 4. REGLAS DE DECISIÓN

### CONTINUAR_SIGUIENTE_FASE cuando:
- Todos los tests pasaron
- O los fallos son menores y no bloquean el flujo

### DETENER_Y_CORREGIR cuando:
- Un test crítico falló (ej: no se puede crear servicio, pago falla)
- El flujo está bloqueado y no puedes avanzar
- Tu prompt debe incluir QUÉ corregir

### REQUIERE_REVISION_MANUAL cuando:
- Encontraste un bug real en la app (no en el test)
- Algo requiere cambios de código en la app
- Un servicio externo no responde (Wompi, etc.)

---

## 5. DEPENDENCIAS ENTRE SUITES — SETUP AUTOMÁTICO

Cada suite requiere un ESTADO PREVIO para poder ejecutarse. Si la suite que vas a probar tiene dependencias, **debes ejecutar el setup antes de empezar los tests**.

### Mapa de dependencias:

| Suite | Necesita antes | Setup que debes hacer |
|-------|---------------|----------------------|
| 01 Autenticación | Nada | Ninguno — es el punto de partida |
| 02 Creación Servicio | Login de cliente | Login como cliente@test.com |
| 03 Mercado/Cotización | Servicio en estado `pending` | Login cliente → crear servicio rápido |
| 04 Negociación/Chat | Servicio con cotización activa | Login cliente → crear servicio → login técnico → enviar cotización |
| 05 Aceptación/Pago | Cotización aceptada | Setup de Suite 04 + cliente acepta cotización |
| 06 Ejecución | Servicio `assigned` con pago | Setup de Suite 05 + pagar (simular Wompi) |
| 07 Reembolsos/Disputas | Servicio pagado o completado | Setup de Suite 06 (servicio en assigned/completed) |
| 08 Balance/Retiros/Bonos | Técnico con servicios completados | Setup de Suite 06 completo (al menos 1 servicio completed) |
| 09 Panel Admin | Datos en el sistema | Login como admin@test.com. Los datos ya existen de suites previas o puedes validar con lo que haya en DB |
| 10 Chat Real-Time | Servicio con cotización | Setup de Suite 04 (cliente y técnico con chat activo) |
| 11 Notificaciones | Notificaciones generadas | Las notificaciones se generan en cualquier flujo. Hacer setup mínimo de Suite 03 |
| 12 Historial/Perfil | Servicios completados | Login con usuario que tenga historial, o hacer setup de Suite 06 |
| 13 Edge Cases/Seguridad | Cuentas activas | Login básico, conocer IDs de otros usuarios para tests RLS |
| 14 Flujo E2E | Nada (es self-contained) | Cada fase del E2E hace su propio setup |

### Cómo hacer el setup:

**NO ejecutes las suites dependientes completas.** Solo haz el FLUJO MÍNIMO para llegar al estado necesario. Esto es un setup, no un test.

#### SETUP-A: Login básico
```
1. Navegar a http://localhost:3000
2. localStorage.setItem('servi-notif-dismissed-at', Date.now().toString())
3. Login con el usuario necesario (password: password123)
4. Si aparece session conflict → esperar 6s → "Iniciar sesión aquí"
```
Resultado: Usuario logueado ✅

#### SETUP-B: Servicio creado (necesita SETUP-A con cliente)
```
1. SETUP-A con cliente@test.com
2. Click "Nuevo servicio" o "Solicitar servicio"
3. Seleccionar categoría (ej: Electricistas)
4. Llenar descripción: "Test automatizado para QA"
5. Seleccionar dirección (o crear una rápida)
6. Confirmar
```
Resultado: Servicio en estado `pending` ✅
Guardar: service_id del servicio creado

#### SETUP-C: Servicio con cotización (necesita SETUP-B)
```
1. SETUP-B (servicio creado)
2. Abrir segundo browser/tab → login como tecnico1@test.com (SETUP-A)
3. Ir al radar → encontrar el servicio
4. Enviar cotización con precio base de la categoría
```
Resultado: Servicio con cotización `pending` ✅
Guardar: service_id, quote_id

#### SETUP-D: Servicio pagado y asignado (necesita SETUP-C)
```
1. SETUP-C (cotización enviada)
2. Volver al browser del cliente
3. Aceptar la cotización
4. Simular pago Wompi:
   window.dispatchEvent(new CustomEvent('wompi:payment-result', { detail: { status: 'APPROVED', id: 'test-' + Date.now() } }))
5. Verificar servicio en estado `assigned`
```
Resultado: Servicio `assigned` con pago aprobado ✅
Guardar: service_id, quote_id, payment_id

#### SETUP-E: Servicio completado (necesita SETUP-D)
```
1. SETUP-D (servicio asignado)
2. Browser del técnico → "En camino" → "Iniciar servicio" → "Completar"
3. Browser del cliente → "Confirmar finalización"
```
Resultado: Servicio `completed` ✅
Guardar: service_id

#### SETUP-F: Servicio con disputa (necesita SETUP-E parcial)
```
1. SETUP-D (servicio asignado)
2. Técnico completa → servicio en `pending_confirmation`
3. Cliente abre disputa en vez de confirmar
```
Resultado: Servicio `disputed` ✅

### Atajo por DB (solo si el browser falla):

Si el setup via UI falla repetidamente, puedes crear datos directamente en DB como último recurso. Pero SIEMPRE intenta primero por UI, porque eso valida que la app funciona.

```sql
-- Verificar qué datos ya existen antes de crear nuevos
SELECT id, status, client_id, technician_id FROM services ORDER BY created_at DESC LIMIT 5;
```

Si ya hay servicios en los estados que necesitas, ÚSALOS en vez de crear nuevos.

### En tu prompt de auto-continuación, INCLUYE los datos del setup:

```
## Datos del setup
- service_id: [UUID]
- quote_id: [UUID]  
- payment_id: [UUID]
- Usuario logueado: [email]
- Estado actual del servicio: [estado]
```

Esto es CRÍTICO para no perder contexto entre loops.

---

## 6. GOTCHAS — LEE ESTO

Estos problemas son CONOCIDOS. No pierdas tiempo investigándolos:

1. **NotificationPermissionScreen bloquea**: Antes de cualquier test, ejecuta en consola del browser:
   ```js
   localStorage.setItem('servi-notif-dismissed-at', Date.now().toString())
   ```

2. **Session conflict modal**: Si aparece "Sesión activa en otro dispositivo", espera 6 segundos y clickea "Iniciar sesión aquí"

3. **Wompi iframe 403 en localhost**: NO intentes cargar el iframe real. Simula el pago con:
   ```js
   window.dispatchEvent(new CustomEvent('wompi:payment-result', { detail: { status: 'APPROVED', id: 'test-' + Date.now() } }))
   ```

4. **Selector ambiguo en disputas**: Usa selectores específicos, no genéricos como `button:has-text("Resolver")`

5. **Upload máximo 5MB**: Solo imágenes JPG/PNG

6. **Supabase Project ID**: `imtbgfnbbclznhtyfemf`

7. **Cuentas de prueba** (password: `password123`):
   - Clientes: cliente@test.com, cliente2@test.com, cliente3@test.com
   - Técnicos: tecnico1@test.com (Pedro), tecnico2@test.com (Carlos), tecnico3@test.com
   - Admin: admin@test.com

8. **Dev server**: http://localhost:3000

---

## 7. EJEMPLO DE PROMPT AUTO-GENERADO

Así debe verse tu prompt cuando lo escribes en `.copilot-next-prompt`:

```
CONTINUACIÓN SUITE 01 - FASE 1.4

## Estado actual
- Suite: 01 (Autenticación)
- Fase completada: 1.3 — Session Conflict
- Resultado: 3/3 pasaron
- Tests fallidos: ninguno
- Modo: completo

## Siguiente acción
→ Ejecutar FASE 1.4: Registro de Usuario (9 tests)

## Contexto necesario
- Archivo: qa-checklist/SUITE-01-AUTENTICACION.md
- Reglas: prompts/copilot-qa-rules.md
- Ya tengo login funcional con cliente@test.com
- LocalStorage tiene servi-notif-dismissed-at seteado

## Instrucciones
1. Lee FASE 1.4 de la suite
2. Navega a la pantalla de registro
3. Ejecuta los 9 tests (NEG primero, luego POS)
4. Actualiza INFORME_FASE_1.4
5. Escribe tu siguiente prompt en .copilot-next-prompt
```

---

## 8. REPORTE AL QA DASHBOARD (OBLIGATORIO)

> **IMPORTANTE:** El QA Dashboard es un proyecto SEPARADO que vive FUERA de esta carpeta.
> - Proyecto QA (airtech-qa): `c:\Users\mejia\Downloads\airtech-app\airtech-qa\`
> - Servidor QA: corre en `http://localhost:4446` (puerto 4446)
> - El dashboard muestra resultados en: `http://localhost:4446/?run=<runId>`
> - **NO está dentro de airtech-app.** Es un servidor independiente. Tú solo necesitas hacer HTTP requests a su API.

### 8.1 Flujo obligatorio de reporte

Cada vez que ejecutas una suite QA, **DEBES reportar los resultados al dashboard**. El flujo es:

```
1. POST /api/ai/start-run              → Obtener runId
2. (por cada fase/test completado)
   POST /api/ai/test-result             → Enviar resultados + screenshots
3. POST /api/ai/complete-run            → Generar video + HTML dashboard
```

### 8.2 API del QA Server (`http://localhost:4446`)

#### Paso 1: Iniciar un Run
```
POST http://localhost:4446/api/ai/start-run
Content-Type: application/json
Body: {} (vacío)

Response: { "ok": true, "runId": "2026-03-08_06-16-15" }
```
Guarda el `runId` — lo necesitas en todos los requests siguientes.

#### Paso 2: Enviar resultado de un test
```
POST http://localhost:4446/api/ai/test-result
Content-Type: application/json
Body:
{
  "runId": "<runId del paso 1>",
  "testTitle": "Suite 01 - Auth & Login",        ← OBLIGATORIO, nombre del test
  "suiteName": "suite-01-auth",                   ← nombre corto de la suite
  "status": "passed",                             ← "passed" | "failed"
  "duration": 3500,                               ← duración en ms
  "screenshots": [                                ← array de screenshots
    {
      "label": "login_dashboard",                 ← nombre descriptivo (sin extensión)
      "base64": "data:image/png;base64,iVBOR...", ← screenshot en base64 con prefijo
      "timestamp": "2026-03-08T06:16:20.000Z",    ← timestamp ISO
      "status": "passed"                          ← "passed" | "failed" | "info"
    }
  ],
  "checklist": [                                  ← items verificados
    {
      "passed": true,                             ← booleano
      "requirement": "Login exitoso con cliente"  ← descripción
    }
  ],
  "consoleLogs": ["Log de ejecución..."],         ← logs opcionales
  "error": null                                   ← string si hubo error, null si no
}
```

**CAMPOS CRÍTICOS — NO confundir:**
| Campo correcto | ❌ NO usar |
|---|---|
| `testTitle` | ~~title~~, ~~testName~~ |
| `screenshots[].base64` | ~~data~~, ~~screenshot~~ |
| `screenshots[].label` | ~~filename~~, ~~name~~ |
| `checklist[].passed` | ~~ok~~, ~~pass~~ |
| `checklist[].requirement` | ~~label~~, ~~description~~ |

#### Paso 3: Completar el Run
```
POST http://localhost:4446/api/ai/complete-run
Content-Type: application/json
Body: { "runId": "<runId>" }

Response: { "ok": true, "summary": { "passed": 5, "failed": 0, "total": 5 } }
```
Este paso:
- Genera video .webm automáticamente desde los screenshots (si hay ≥2)
- Genera el HTML del dashboard con todos los resultados
- El usuario puede ver todo en: `http://localhost:4446/?run=<runId>`

### 8.3 Cómo capturar screenshots para el reporte

Usa MCP Playwright para tomar screenshots durante los tests:
```js
// Screenshot se guarda en el workspace root (c:\Users\mejia\Downloads\airtech-app\airtech-app\)
await page.screenshot({ path: 'nombre_descriptivo.png', scale: 'css', type: 'png' });
```

Para convertir el screenshot a base64 y enviarlo al server, usa Node.js:
```javascript
import fs from 'fs';
const buf = fs.readFileSync('nombre_descriptivo.png');
const base64 = 'data:image/png;base64,' + buf.toString('base64');
```

O desde PowerShell:
```powershell
$bytes = [IO.File]::ReadAllBytes("$PWD\nombre_descriptivo.png")
$b64 = "data:image/png;base64," + [Convert]::ToBase64String($bytes)
```

### 8.4 Ejemplo completo de reporte (Node.js script)

Crea un script temporal, ejecútalo, y luego bórralo:

```javascript
// submit-results.mjs (crear en workspace root, ejecutar, luego borrar)
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const BASE = 'http://localhost:4446/api/ai';

// 1. Iniciar run
const { runId } = await fetch(`${BASE}/start-run`, {
  method: 'POST', headers: {'Content-Type':'application/json'}, body: '{}'
}).then(r => r.json());

console.log('Run started:', runId);

// 2. Enviar resultado de cada test/suite
const screenshots = ['s01_login.png', 's02_dashboard.png'];
const screenshotData = screenshots.map((f, i) => ({
  label: f.replace('.png', ''),
  base64: 'data:image/png;base64,' + fs.readFileSync(path.join(__dirname, f)).toString('base64'),
  timestamp: new Date(Date.now() + i * 3000).toISOString(),
  status: 'passed'
}));

await fetch(`${BASE}/test-result`, {
  method: 'POST',
  headers: {'Content-Type':'application/json'},
  body: JSON.stringify({
    runId,
    testTitle: 'Suite 01 - Auth & Login',
    suiteName: 'suite-01-auth',
    status: 'passed',
    duration: 3500,
    screenshots: screenshotData,
    checklist: [
      { passed: true, requirement: 'Login exitoso' },
      { passed: true, requirement: 'Dashboard carga correctamente' }
    ],
    consoleLogs: ['Test ejecutado via Copilot AI']
  })
}).then(r => r.json()).then(j => console.log('Result:', j));

// 3. Completar run (genera video + HTML)
await fetch(`${BASE}/complete-run`, {
  method: 'POST',
  headers: {'Content-Type':'application/json'},
  body: JSON.stringify({ runId })
}).then(r => r.json()).then(j => console.log('Complete:', j));

console.log(`Dashboard: http://localhost:4446/?run=${runId}`);
```

### 8.5 Cuándo reportar

- **AL FINAL DE CADA SUITE**: Después de completar todas las fases de una suite, envía los resultados
- **Screenshots mínimos**: Al menos 1 screenshot por fase ejecutada. Idealmente: inicio, acción clave, resultado final
- **Si una suite FALLA**: Envía igualmente con `status: "failed"` y la descripción del error
- **Al completar TODAS las suites del día**: Llama a `/api/ai/complete-run` una sola vez al final

### 8.6 Verificar que el servidor QA está corriendo

Antes de enviar resultados, verifica:
```powershell
$r = Invoke-WebRequest -Uri "http://localhost:4446/api/status" -UseBasicParsing
if ($r.StatusCode -eq 200) { Write-Host "QA Server OK" } else { Write-Host "QA Server DOWN" }
```

Si el servidor no está corriendo, inícialo:
```powershell
cd c:\Users\mejia\Downloads\airtech-app\airtech-qa
node qa-tests/qa-server.mjs
```
**NOTA:** El servidor debe quedarse corriendo (usa una terminal background separada).

### 8.7 Grabación de Video en Tiempo Real (CDP Screencast)

> **OBLIGATORIO para todas las fases de QA.** En lugar de screenshots estáticos, el sistema captura video en tiempo real usando CDP (Chrome DevTools Protocol) Screencast.

#### Cómo funciona

1. **Antes de iniciar la fase**, activa CDP screencast en la pestaña de Playwright:

```javascript
// Obtener sesión CDP
const cdp = await page.context().newCDPSession(page);

// Iniciar screencast — JPEG, 1280x720, quality 85
await cdp.send('Page.startScreencast', {
  format: 'jpeg', quality: 85,
  maxWidth: 1280, maxHeight: 720,
  everyNthFrame: 3   // Captura cada 3er compositor frame
});

// Listener: enviar cada frame al QA server y ACK al CDP
cdp.on('Page.screencastFrame', async (params) => {
  const { data, sessionId } = params;
  // ACK inmediato para que CDP siga enviando
  await cdp.send('Page.screencastFrameAck', { sessionId });
  // Enviar frame al QA server
  await page.request.post('http://localhost:4446/api/frame', {
    data: { worker: 0, base64: data }
  });
});
```

2. **Ejecutar la fase normalmente** — tomar screenshots como evidencia adicional, pero el screencast captura TODO lo que pasa en pantalla en tiempo real.

3. **Al terminar la fase**, detener el screencast:

```javascript
await cdp.send('Page.stopScreencast');
await cdp.detach();
```

4. **Al hacer POST /api/ai/test-result**, los frames ya están almacenados en el server. El `complete-run` genera el video .webm automáticamente usando FFmpeg VP9 con:
   - CRF 10 (alta calidad)
   - 4 Mbps bitrate
   - Keyframe interval = fps × 2 (video seekable)
   - `-dash 1` flag (Cues al inicio para seeking en browser)

#### Detalles técnicos

- **Frames** se almacenan en `qa-reports/<suite>/<test>/<runId>/frames/frame_XXXXX.jpg`
- **FPS auto-detectado** del mtime de los frames (típico: 10-15 FPS)
- **Video** se genera como `video.webm` con codec VP9 seekable
- **API frame endpoint**: `POST http://localhost:4446/api/frame` con body `{ worker: 0, base64: "<base64-jpeg>" }`
- El QA server soporta **HTTP Range requests** para que el video sea seekable en el dashboard

#### Resultado en Dashboard

El dashboard muestra:
- 🎬 Video con controles nativos (play, pause, seek)
- Botones de velocidad: 0.5×, 1×, 2×, 4×
- Badge con cantidad de frames capturados
- Video completamente seekable (arrastrar timeline a cualquier punto)

### 8.8 Video Overlays — Modales Informativos en el Video (OBLIGATORIO)

> Los overlays son modales elegantes que se inyectan en la página del app durante la ejecución de tests.
> Como el CDP screencast captura TODO lo que se ve en pantalla, estos modales aparecen automáticamente en el video final.

**Módulo**: `airtech-qa/qa-tests/helpers/video-overlays.mjs`

#### Cuándo usar cada overlay

| Evento | Función | Display |
|--------|---------|---------|
| Checklist item pasa | `showChecklist(page, { passed: true, ... })` | 3.5s |
| Checklist item falla | `showChecklist(page, { passed: false, ... })` | 3.5s |
| Errores detectados | `showError(page, { errors: [...], ... })` | 4.5s |
| Error resuelto tras retry | `showErrorResolved(page, { fixes: [...], ... })` | 4s |
| Fin de fase (resumen) | `showPhaseSummary(page, { ... })` | 8s |

#### Import
```javascript
import { showChecklist, showError, showErrorResolved, showPhaseSummary, dismissOverlay }
  from '../qa-tests/helpers/video-overlays.mjs';
```

#### Ejemplo de uso en una fase

```javascript
// ── Al completar un checklist item ──
await showChecklist(page, {
  title: 'Login exitoso con rol cliente',
  passed: true,
  phase: 'Fase 1.3',
  index: 1,
  total: 5,
  detail: 'Validado que el cliente se autentica y ve el dashboard correctamente'
});

// ── Cuando detectas un error ──
await showError(page, {
  title: 'Error en formulario de login',
  errors: ['Campo email no valida formato', 'Botón submit no responde al click'],
  phase: 'Fase 1.3',
  action: 'Reintentando con selector alternativo...'
});

// ── Cuando se resuelve el error ──
await showErrorResolved(page, {
  title: 'Formulario de login corregido',
  fixes: ['Usado selector [data-testid="email"] en vez de #email', 'Click via JavaScript injection'],
  attempts: 2,
  phase: 'Fase 1.3'
});

// ── Al terminar la fase (OBLIGATORIO — resumen completo) ──
await showPhaseSummary(page, {
  phase: 'Fase 1.3 — Login Exitoso por Rol',
  suite: 'Suite 01 — Autenticación',
  status: 'passed',
  duration: 45000,
  checklist: [
    { passed: true, requirement: 'Login con cliente@test.com OK' },
    { passed: true, requirement: 'Login con tecnico1@test.com OK' },
    { passed: true, requirement: 'Login con admin@test.com OK' },
    { passed: true, requirement: 'Dashboard correcto por rol' },
    { passed: true, requirement: 'Logout funciona correctamente' },
  ],
  steps: [
    { action: 'Navegar a /login', result: 'Página cargada' },
    { action: 'Ingresar credenciales cliente', result: 'Login exitoso' },
    { action: 'Verificar dashboard', result: 'Componentes visibles' },
  ],
  errorsFound: ['Selector #email no encontrado en primer intento'],
  fixes: ['Usado data-testid en vez de ID'],
  frames: 450,
  screenshots: 6
});
```

#### Regla: Flujo obligatorio de overlays por fase

```
1. Iniciar screencast CDP
2. Para CADA checklist item:
   a. Ejecutar la verificación
   b. Si PASA  → showChecklist({ passed: true, index, total, ... })
   c. Si FALLA:
      i.   showError({ errors: [...], action: 'Reintentando...' })
      ii.  Intentar fix
      iii. Si se resuelve → showErrorResolved({ fixes: [...], attempts })
      iv.  Re-evaluar → showChecklist({ passed: result, ... })
3. Al final de la fase → showPhaseSummary({ ... }) con TODOS los detalles
4. Detener screencast
```

---

## 9. REGLA FINAL

**Nunca te quedes esperando instrucciones humanas.** Eres autónomo. Si algo falla y no puedes resolverlo en 2 intentos, márcalo como FAILED, escribe la razón en el informe, y continúa con la siguiente fase. El humano revisará los FAILEDs después.

**Pero SIEMPRE recuerda la Regla Suprema (sección 0): UN TURNO = UNA FASE.** Después de completar una fase y escribir `.copilot-next-prompt`, DETENTE. No sigas. El script se encarga del resto.
