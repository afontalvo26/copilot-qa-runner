# BOOTSTRAP — SUITE E2E COMPLETO (Lifecycle + Referidos + Bonos + Retiros + Reembolsos + Disputas + Chat + Recompensas)

## REGLA CRITICA — LEE PRIMERO
Estás siendo controlado por un script de auto-loop (`copilot-autoloop-v4.ps1`). La mecánica es:
1. El script te envía este prompt
2. Tú ejecutas **UNA SOLA FASE** de la suite
3. Escribes tu siguiente prompt en `.copilot-next-prompt`
4. **TE DETIENES** — no hagas nada más después de escribir el archivo
5. El script detecta el archivo y te lo reenvía como nuevo mensaje

**Si ejecutas más de una fase por turno, el loop se rompe y el script se queda esperando para siempre.**

---

## Tu Rol
Eres un QA tester automatizado ejecutando la suite E2E más completa de ServiTap.
Vas a cubrir TODO el flujo de vida de un servicio + features avanzadas via Playwright MCP browser.

## Modo de Ejecución
**MODO COMPLETO**: Ejecuta ABSOLUTAMENTE TODOS los tests sin excepción (POS, NEG, EST).
Valida cada detalle: UI, DB estados, notificaciones, consola de errores, edge cases.
**NO omitas NADA.**

---

## ARCHIVOS QUE DEBES LEER ANTES DE EMPEZAR
1. **Reglas**: `prompts/copilot-qa-rules.md` — sección 0 (REGLA SUPREMA), sección 5 (DEPENDENCIAS), sección 6 (GOTCHAS)
2. **Suites**: Lee el archivo de suite que corresponda a la fase actual (ver mapa abajo)

---

## GOTCHAS CRÍTICOS (memoriza esto)

### 1. NotificationPermissionScreen — BYPASS OBLIGATORIO
Antes de CUALQUIER test, ejecutar en consola del browser:
```js
localStorage.setItem('servi-notif-dismissed-at', Date.now().toString())
```

### 2. Session Conflict Modal
Si aparece "Sesión activa en otro dispositivo", espera 6 segundos y clickea "Iniciar sesión aquí".

### 3. Wompi iframe — NO CARGA en localhost
**NUNCA** intentes cargar el iframe real de Wompi. Simula el pago con:
```js
window.dispatchEvent(new CustomEvent('wompi:payment-result', { detail: { status: 'APPROVED', id: 'test-' + Date.now() } }))
```

### 4. Cuentas de Prueba (todas password: `password123`)
| Rol | Email | Nombre |
|-----|-------|--------|
| Cliente 1 | cliente@test.com | Carlos (Cliente principal) |
| Cliente 2 | cliente2@test.com | Cliente 2 |
| Cliente 3 | cliente3@test.com | Cliente 3 |
| Técnico 1 | tecnico1@test.com | Pedro Martínez |
| Técnico 2 | tecnico2@test.com | Carlos López |
| Técnico 3 | tecnico3@test.com | Ana García |
| Admin | admin@test.com | Admin User |

### 5. Dev Server
URL base: `http://localhost:3000`

### 6. Supabase Project ID
`imtbgfnbbclznhtyfemf`

### 7. Multi-Session en mismo browser
Para tests que requieren dos usuarios simultáneos (ej: cliente + técnico), usa pestañas diferentes.
Para cambiar de usuario: navega a `/login`, haz logout primero si hay sesión activa.

### 8. Console Errors
En CADA fase, después de ejecutar los tests, revisa la consola del browser con:
```js
// Capturar errores
console.error messages
```
Si hay errores de consola NO relacionados con el test, repórtalos como errores menores.
Si hay errores que AFECTAN el flujo, detente y repórtalos como errores críticos.

---

## MAPA DE FASES E2E

Este bootstrap cubre **10 BLOQUES** con **28 fases** totales.
Cada fase se ejecuta en UN turno separado.

### BLOQUE A: SETUP + CREACIÓN DE SERVICIO (Fases A1-A3)
### BLOQUE B: MERCADO + COTIZACIÓN DEL TÉCNICO (Fases B1-B2)  
### BLOQUE C: CHAT + NEGOCIACIÓN (Fases C1-C3)
### BLOQUE D: ACEPTACIÓN + PAGO (Fases D1-D2)
### BLOQUE E: EJECUCIÓN DEL SERVICIO (Fases E1-E3)
### BLOQUE F: REFERIDOS (Fases F1-F2)
### BLOQUE G: BONOS + RETIROS (Fases G1-G3)
### BLOQUE H: REEMBOLSO APROBADO + REEMBOLSO NEGADO (Fases H1-H3)
### BLOQUE I: DISPUTAS (Fases I1-I4)
### BLOQUE J: RECOMPENSAS (Fases J1-J2)

---

## DETALLE DE CADA FASE

---

### FASE A1: Login del Cliente + Verificación Dashboard
**Actor**: cliente@test.com
**Suite ref**: SUITE-01, SUITE-02
**Precondiciones**: Ninguna

**Tests:**
1. **A1-POS-001**: Navegar a `http://localhost:3000` → bypass notificaciones → login con `cliente@test.com` / `password123`
   - Esperar: Redirect a HomeScreen (`/`)
   - Validar: Nombre del cliente visible en header/dashboard
   - Validar: Categorías de servicio visibles (AC, Electricistas, Plomería, etc.)
   - Screenshot: `evidence/A1-dashboard.png`

2. **A1-POS-002**: Verificar elementos del dashboard
   - Validar: Botón "Solicitar Servicio" o "Nuevo Servicio" visible y clickeable
   - Validar: Sección de equipos o acceso a equipos visible
   - Validar: Sin errores de consola

3. **A1-EST-001**: Verificar estado de autenticación
   - Ejecutar en consola: `const { data: { user } } = await window.__supabase?.auth.getUser(); console.log(user?.email)`
   - Validar: email = `cliente@test.com`

**Resultado esperado**: Cliente logueado y dashboard funcional ✅

---

### FASE A2: Crear Servicio — Wizard Completo
**Actor**: cliente@test.com (ya logueado)
**Suite ref**: SUITE-02 (Fases 2.1-2.9)
**Precondiciones**: Login exitoso (A1)

**Tests:**
1. **A2-POS-001**: Click en "Solicitar Servicio" → navegar a selección de categoría
   - Validar: Grid de categorías visible (AC, Electricistas, Plomería, Cerrajería, etc.)
   - Screenshot: `evidence/A2-categorias.png`

2. **A2-POS-002**: Seleccionar categoría "Electricistas" (u otra NO-AC para wizard de 3 pasos)
   - Validar: Wizard se abre con paso 1 (tipo de servicio)
   - Validar: Lista de tipos de servicio para la categoría seleccionada

3. **A2-POS-003**: Paso 1 — Seleccionar tipo de servicio
   - Click en un tipo (ej: "Instalación eléctrica" o el primero disponible)
   - Validar: Paso 2 activado (detalles)

4. **A2-POS-004**: Paso 2 — Llenar detalles del servicio
   - Dirección: Escribir "Calle 50 #30-15 Barranquilla" o seleccionar dirección guardada
   - Barrio/Sector: Seleccionar del dropdown
   - Fecha: Seleccionar mañana o próximo día disponible
   - Hora: Seleccionar hora disponible
   - Notas: "Test automatizado QA — servicio de prueba E2E"
   - Presupuesto: Seleccionar rango válido (ej: $100.000 - $300.000 COP)
   - Urgencia: Normal (no urgente)
   - Validar: Todos los campos llenos, botón siguiente habilitado

5. **A2-POS-005**: Paso 3 — Revisión y confirmación
   - Validar: Resumen muestra todos los datos ingresados
   - Validar: Botón "Solicitar Servicio" / "Confirmar" visible
   - Screenshot: `evidence/A2-revision.png`

6. **A2-POS-006**: Click en "Solicitar Servicio" → enviar
   - Validar: Toast de éxito o redirect a pantalla de progreso del servicio
   - Validar: Servicio creado con status=`pending`
   - **GUARDAR**: El `service_id` del servicio creado (extraer de URL `/service/:id` o de la respuesta)
   - Screenshot: `evidence/A2-servicio-creado.png`

7. **A2-NEG-001**: Verificar GPS obligatorio
   - Si GPS no está activo, verificar que aparece mensaje de error o solicitud de permiso
   - Nota: En ambiente de test, el GPS puede estar simulado

8. **A2-EST-001**: Verificar estado en DB
   - Verificar en consola o via UI que el servicio aparece en estado `pending`

**Resultado esperado**: Servicio creado en estado `pending` ✅
**Datos a guardar**: `service_id`

---

### FASE A3: Verificar Servicio en Vista del Cliente
**Actor**: cliente@test.com
**Suite ref**: SUITE-02 (Fase 2.10-2.11)
**Precondiciones**: Servicio creado (A2)

**Tests:**
1. **A3-POS-001**: Navegar a `/negotiations` o pantalla donde se ven los servicios activos
   - Validar: El servicio recién creado aparece listado
   - Validar: Estado muestra "Pendiente" o "Buscando técnico"

2. **A3-POS-002**: Click en el servicio → ver detalle
   - Validar: Datos del servicio coinciden (dirección, tipo, presupuesto)
   - Validar: Sección de cotizaciones vacía (aún no hay)
   - Screenshot: `evidence/A3-detalle-servicio.png`

3. **A3-EST-001**: Verificar que no hay errores de consola
   - Validar: Consola limpia (sin errors rojos)

**Resultado esperado**: Servicio visible en vista del cliente ✅

---

### FASE B1: Técnico — Login + Radar de Mercado
**Actor**: tecnico1@test.com (Pedro)
**Suite ref**: SUITE-03 (Fases 3.1-3.2)
**Precondiciones**: Servicio `pending` existe (A2)

**Tests:**
1. **B1-POS-001**: Abrir nueva pestaña → navegar a `http://localhost:3000` → bypass notificaciones → login como `tecnico1@test.com` / `password123`
   - Validar: Redirect a TechnicianDashboard (`/tech` o `/tech/dashboard`)
   - Screenshot: `evidence/B1-tech-dashboard.png`

2. **B1-POS-002**: Navegar a `/tech/market` → Radar de servicios
   - Validar: Radar animado visible (sweep 360°)
   - Validar: Al menos un blip visible (el servicio creado en A2)
   - Screenshot: `evidence/B1-radar.png`

3. **B1-POS-003**: Click en el blip del servicio
   - Validar: Detalle del servicio se muestra (tipo, dirección, presupuesto, fecha)
   - Validar: Botón "Cotizar" o "Enviar Cotización" visible

4. **B1-EST-001**: Verificar que el servicio es el correcto
   - Comparar service_id con el guardado en A2

**Resultado esperado**: Técnico ve el servicio en el radar ✅

---

### FASE B2: Técnico — Enviar Cotización
**Actor**: tecnico1@test.com
**Suite ref**: SUITE-03 (Fases 3.3-3.5)
**Precondiciones**: Servicio visible en radar (B1)

**Tests:**
1. **B2-POS-001**: Click en "Cotizar" → se abre SubmitQuoteModal
   - Validar: Modal de cotización aparece
   - Validar: Campo de precio visible con rango permitido (70%-100% del estimado)
   - Screenshot: `evidence/B2-modal-cotizacion.png`

2. **B2-POS-002**: Ingresar precio de cotización
   - Usar precio dentro del rango válido (ej: 80% del estimado, o $150.000 si el rango lo permite)
   - Click "Enviar Cotización" / "Enviar"
   - Validar: Toast de éxito o confirmación
   - Validar: Cotización enviada — servicio ya no aparece en radar (o aparece con indicador de "cotizado")
   - **GUARDAR**: `quote_id` de la cotización
   - Screenshot: `evidence/B2-cotizacion-enviada.png`

3. **B2-NEG-001**: Intentar cotizar fuera de rango
   - Verificar que precios < 70% del estimado son rechazados
   - Verificar que precios > 100% del estimado son rechazados (si aplica)

4. **B2-EST-001**: Verificar cotización en DB
   - La cotización debe existir con status=`pending` en service_quotes

**Resultado esperado**: Cotización enviada exitosamente ✅
**Datos a guardar**: `quote_id`, `quoted_price`

---

### FASE C1: Chat — Apertura de Conversación + Mensajes de Texto
**Actor**: cliente@test.com (volver a pestaña del cliente)
**Suite ref**: SUITE-04 (Fases 4.1-4.2)
**Precondiciones**: Cotización enviada (B2)

**Tests:**
1. **C1-POS-001**: En vista del cliente, navegar a `/negotiations` o la sección de cotizaciones
   - Validar: La cotización de Pedro aparece con precio y nombre del técnico
   - Screenshot: `evidence/C1-cotizaciones-lista.png`

2. **C1-POS-002**: Click en la cotización → se abre ChatScreen (`/chat/:conversationId`)
   - Validar: Chat UI visible con header mostrando nombre del técnico
   - Validar: Mensaje inicial o cotización visible en el chat
   - Screenshot: `evidence/C1-chat-abierto.png`

3. **C1-POS-003**: Enviar mensaje de texto del cliente
   - Escribir en el campo de texto: "Hola Pedro, ¿puedes hacer el trabajo mañana a las 9am?"
   - Click botón enviar (o Enter)
   - Validar: Mensaje aparece en el chat como burbuja del remitente
   - Validar: Timestamp visible

4. **C1-POS-004**: Verificar recepción en tiempo real (cambiar a pestaña del técnico)
   - Navegar a la misma conversación como técnico (desde `/negotiations` del técnico)
   - Validar: El mensaje del cliente es visible en la conversación
   - Screenshot: `evidence/C1-mensaje-recibido-tech.png`

5. **C1-POS-005**: Técnico responde con mensaje de texto
   - Escribir: "¡Hola! Sí, puedo ir mañana a las 9. ¿La dirección es correcta?"
   - Enviar → validar burbuja del técnico visible
   - Cambiar a pestaña del cliente → validar mensaje recibido

6. **C1-EST-001**: Verificar sin errores de consola en ambas pestañas

**Resultado esperado**: Chat bidireccional funcional con mensajes de texto en tiempo real ✅

---

### FASE C2: Chat — Imágenes + Audio
**Actor**: Ambos (cliente y técnico)
**Suite ref**: SUITE-04 (Fase 4.4)
**Precondiciones**: Chat abierto (C1)

**Tests:**
1. **C2-POS-001**: Cliente envía imagen en el chat
   - Click botón de imagen/adjunto en ChatInput
   - Subir una imagen de test (usar file picker o simular upload)
   - Validar: Imagen aparece como burbuja con preview/thumbnail
   - Screenshot: `evidence/C2-imagen-enviada.png`
   - **Nota**: Si el file picker no puede ser automatizado con Playwright, simular con:
     ```js
     // Crear input file y disparar evento
     const input = document.querySelector('input[type="file"]');
     // O buscar el botón de upload y verificar que existe
     ```

2. **C2-POS-002**: Verificar imagen recibida en lado del técnico
   - Cambiar a pestaña técnico → validar que la imagen es visible
   - Validar: Click en imagen abre preview/lightbox (si aplica)

3. **C2-EST-001**: Verificar bucket de storage
   - Las imágenes se suben al bucket 'chat-media'
   - Verificar que no hay errores 413 (payload too large) o 403

**Resultado esperado**: Imágenes se pueden enviar y recibir en el chat ✅

---

### FASE C3: Negociación de Precio
**Actor**: cliente@test.com (inicia negociación)
**Suite ref**: SUITE-04 (Fases 4.5-4.8)
**Precondiciones**: Chat activo (C1/C2)

**Tests:**
1. **C3-POS-001**: Cliente inicia negociación de precio
   - Buscar botón/opción de "Negociar precio" o "Hacer contraoferta" en el chat
   - Click → se abre PriceNegotiator modal
   - Validar: Modal muestra precio original del técnico
   - Validar: Slider o input para proponer nuevo precio (rango 70%-100%)
   - Screenshot: `evidence/C3-negociador.png`

2. **C3-POS-002**: Cliente propone precio más bajo
   - Ajustar precio al 85% del original (o usar slider)
   - Click "Enviar Propuesta" / "Proponer"
   - Validar: Propuesta aparece en el chat como NegotiationBubble
   - Screenshot: `evidence/C3-propuesta-enviada.png`

3. **C3-POS-003**: Técnico ve y acepta la contraoferta
   - Cambiar a pestaña del técnico
   - Validar: NegotiationBubble visible con el precio propuesto
   - Click "Aceptar" en la burbuja de negociación
   - Validar: Estado de la oferta cambia a "aceptada"
   - Screenshot: `evidence/C3-oferta-aceptada-tech.png`

4. **C3-POS-004**: Cliente ve que la oferta fue aceptada
   - Cambiar a pestaña del cliente
   - Validar: Banner o modal de "Oferta aceptada" visible
   - Validar: Precio final actualizado al precio negociado
   - Screenshot: `evidence/C3-oferta-aceptada-cliente.png`

5. **C3-EST-001**: Verificar que el precio en la cotización se actualizó
   - El `quoted_price` en service_quotes debe reflejar el precio negociado

**Resultado esperado**: Negociación exitosa, precio acordado ✅
**Datos a guardar**: `final_price` (precio negociado)

---

### FASE D1: Aceptación de Cotización
**Actor**: cliente@test.com
**Suite ref**: SUITE-05 (Fases 5.1-5.2)
**Precondiciones**: Cotización con precio negociado (C3)

**Tests:**
1. **D1-POS-001**: En el chat o vista de cotizaciones, buscar botón "Aceptar y Pagar" o "Aceptar Cotización"
   - Click → se dispara `accept_quote_transaction` RPC
   - Validar: El servicio cambia a estado `assigned`
   - Validar: El `technician_id` se asigna al técnico (Pedro)
   - Screenshot: `evidence/D1-cotizacion-aceptada.png`

2. **D1-POS-002**: Verificar que otras cotizaciones fueron rechazadas
   - Si había múltiples cotizaciones, verificar que las demás tienen status=`rejected`

3. **D1-EST-001**: Verificar comisión creada
   - Verificar en platform_commissions: commission_rate=20%, provider_payout=80%
   - Verificar montos correctos basados en el precio final

**Resultado esperado**: Cotización aceptada atómicamente, técnico asignado ✅

---

### FASE D2: Pago con Wompi (Simulado)
**Actor**: cliente@test.com
**Suite ref**: SUITE-05 (Fases 5.4, 5.10-5.11)
**Precondiciones**: Cotización aceptada (D1)

**Tests:**
1. **D2-POS-001**: Buscar botón de pago o modal de Wompi Checkout
   - Si el pago se activa automáticamente después de aceptar, verificar que aparece
   - **IMPORTANTE**: NO intentar cargar iframe de Wompi. Simular directamente:
   ```js
   window.dispatchEvent(new CustomEvent('wompi:payment-result', { detail: { status: 'APPROVED', id: 'test-' + Date.now() } }))
   ```
   - Screenshot: `evidence/D2-pago-simulado.png`

2. **D2-POS-002**: Verificar pago completado
   - Validar: Toast/notificación "Pago exitoso" o similar
   - Validar: Servicio muestra payment_status=`paid`
   - Validar: Servicio sigue en estado `assigned` (listo para ejecución)
   - Screenshot: `evidence/D2-pago-exitoso.png`

3. **D2-POS-003**: Verificar transacción creada
   - Verificar que existe registro en transactions: type='service_payment', status='paid'
   - **GUARDAR**: `transaction_id`

4. **D2-NEG-001**: Simular pago rechazado (test separado)
   ```js
   window.dispatchEvent(new CustomEvent('wompi:payment-result', { detail: { status: 'DECLINED', id: 'test-declined-' + Date.now() } }))
   ```
   - Validar: Mensaje de error visible, servicio NO cambia de estado

**Resultado esperado**: Pago completado, servicio listo para ejecución ✅
**Datos a guardar**: `transaction_id`, `payment_status`

---

### FASE E1: Ejecución — Técnico En Camino + Llegada
**Actor**: tecnico1@test.com
**Suite ref**: SUITE-06 (Fases 6.1-6.3)
**Precondiciones**: Servicio `assigned` con pago `paid` (D2)

**Tests:**
1. **E1-POS-001**: En pestaña del técnico, navegar a `/tech/work-mode`
   - Validar: Servicio asignado visible con detalles (cliente, dirección, tipo)
   - Validar: Botón "Ir al servicio" / "En Camino" visible
   - Screenshot: `evidence/E1-work-mode-assigned.png`

2. **E1-POS-002**: Click "En Camino" / "Ir al servicio"
   - Validar: Estado cambia a `on_the_way`
   - Validar: UI muestra modo "en camino" con mapa/tracking
   - Validar: Se activa broadcast de ubicación (canal `location:serviceId`)
   - Screenshot: `evidence/E1-en-camino.png`

3. **E1-POS-003**: Verificar notificación al cliente
   - Cambiar a pestaña del cliente
   - Validar: Notificación "Tu técnico está en camino" o similar
   - Validar: ServiceProgressScreen muestra estado actualizado

4. **E1-POS-004**: Técnico inicia servicio — Click "Iniciar Servicio" / "Comenzar"
   - Cambiar a pestaña del técnico
   - Click botón "Iniciar Servicio" / "Comenzar trabajo"
   - Validar: Estado cambia a `in_progress`
   - Validar: Timer de servicio se inicia
   - Screenshot: `evidence/E1-en-progreso.png`

**Resultado esperado**: Servicio en progreso, técnico trabajando ✅

---

### FASE E2: Ejecución — Completar Servicio + Confirmación
**Actor**: tecnico1@test.com → cliente@test.com
**Suite ref**: SUITE-06 (Fases 6.6-6.7)
**Precondiciones**: Servicio `in_progress` (E1)

**Tests:**
1. **E2-POS-001**: Técnico completa el servicio
   - Click "Completar" / "Finalizar servicio"
   - Si hay checklist o fotos obligatorias, completarlas primero
   - Validar: Estado cambia a `pending_confirmation`
   - Screenshot: `evidence/E2-pending-confirmation.png`

2. **E2-POS-002**: Cliente recibe notificación
   - Cambiar a pestaña del cliente
   - Validar: Notificación "Tu servicio está listo" o modal de confirmación
   - Validar: ServiceProgressScreen muestra "Pendiente de confirmación"

3. **E2-POS-003**: Cliente confirma finalización
   - Buscar botón "Confirmar" / "Confirmar finalización"
   - Click → servicio avanza a fase de calificación
   - Screenshot: `evidence/E2-confirmacion-cliente.png`

**Resultado esperado**: Servicio completado y confirmado por el cliente ✅

---

### FASE E3: Calificación — Rating Bidireccional
**Actor**: cliente@test.com (primero) → tecnico1@test.com (después)
**Suite ref**: SUITE-06 (Fase 6.8)
**Precondiciones**: Servicio confirmado (E2)

**Tests:**
1. **E3-POS-001**: Cliente califica al técnico
   - Validar: RatingModal aparece con 5 estrellas (aria-labels para cada una)
   - Click 4 estrellas (o la cantidad deseada)
   - Validar: Estrellas se iluminan hasta la seleccionada
   - Screenshot: `evidence/E3-rating-4-estrellas.png`

2. **E3-POS-002**: Cliente escribe reseña
   - Campo de texto visible (max 400 caracteres)
   - Escribir: "Excelente servicio, Pedro fue muy profesional y puntual."
   - Click "Enviar calificación" / "Enviar"
   - Validar: Rating enviado, toast de confirmación
   - Screenshot: `evidence/E3-rating-enviado.png`

3. **E3-POS-003**: Verificar rating en sistema
   - Validar: Entrada en tabla `ratings` con rating=4, rater_role='client'
   - Validar: Review text guardado correctamente

4. **E3-POS-004**: Verificar que servicio pasa a `completed`
   - Validar: Estado del servicio ahora es `completed`
   - Validar: Trigger `trg_client_rating_release_earnings` se ejecutó (comisión pasa de pending a collected)

5. **E3-NEG-001**: Intentar calificar sin estrellas
   - Verificar que el botón "Enviar" está deshabilitado sin seleccionar estrellas

6. **E3-EST-001**: Verificar comisión liberada
   - platform_commissions.status debe ser 'collected' (ya no 'pending')
   - Técnico debe ver el monto en su wallet

**Resultado esperado**: Servicio completado con rating, ganancias liberadas ✅
**PRIMER CICLO COMPLETO** — servicio de principio a fin

---

### FASE F1: Referidos — Compartir Código
**Actor**: cliente@test.com
**Suite ref**: SUITE-08 (Fase 8.11) + lógica de referrals
**Precondiciones**: Login como cliente@test.com

**Tests:**
1. **F1-POS-001**: Navegar a `/referrals`
   - Validar: ReferralScreen se carga
   - Validar: Código de referido visible (formato REF_XXXXXXX)
   - Validar: Botón "Copiar" visible
   - Screenshot: `evidence/F1-pantalla-referidos.png`

2. **F1-POS-002**: Copiar código de referido
   - Click "Copiar" → verificar feedback visual (icono check o toast)
   - **GUARDAR**: el código de referido (ej: `REF_ABC123D`)

3. **F1-POS-003**: Verificar stats cards
   - Validar: Card "Total Referidos" muestra un número (puede ser 0)
   - Validar: Card "Referidos Completados" visible
   - Validar: Card "Total Ganado" visible con formato COP

4. **F1-EST-001**: Verificar que el código existe en DB
   - referral_codes table debe tener el código del usuario

**Resultado esperado**: Código de referido visible y funcional ✅
**Datos a guardar**: `referral_code`

---

### FASE F2: Referidos — Aplicar Código (nuevo usuario)
**Actor**: cliente2@test.com (referido)
**Suite ref**: Referral flow
**Precondiciones**: Código obtenido (F1)

**Tests:**
1. **F2-POS-001**: Login como cliente2@test.com
   - Bypass notificaciones → login → dashboard

2. **F2-POS-002**: Navegar a `/referrals` → sección "Aplicar Código"
   - Buscar campo de texto para ingresar código de referido
   - Escribir el código obtenido en F1
   - Click "Aplicar" / "Aplicar código"
   - Validar: Mensaje de éxito "Código aplicado exitosamente" o similar
   - Screenshot: `evidence/F2-codigo-aplicado.png`

3. **F2-NEG-001**: Intentar aplicar código inválido
   - Escribir "CODIGO_FALSO_123"
   - Click "Aplicar"
   - Validar: Mensaje de error "Código no válido" o similar

4. **F2-NEG-002**: Intentar aplicar el mismo código otra vez
   - Volver a escribir el código válido
   - Validar: Error "Ya aplicaste un código de referido" o similar

5. **F2-EST-001**: Verificar en DB
   - referrals table: referrer_id = cliente1, referred_id = cliente2, status = 'registered'

**Resultado esperado**: Referido registrado exitosamente ✅

---

### FASE G1: Wallet del Técnico — Balance y Ganancias
**Actor**: tecnico1@test.com
**Suite ref**: SUITE-08 (Fases 8.1-8.2)
**Precondiciones**: Al menos 1 servicio completado (E3)

**Tests:**
1. **G1-POS-001**: Login como técnico → navegar a `/tech/wallet`
   - Validar: WalletScreen se carga correctamente
   - Validar: Balance disponible visible (debe ser > $0 si hay servicio completado)
   - Validar: Sección de ganancias/resumen visible
   - Screenshot: `evidence/G1-wallet.png`

2. **G1-POS-002**: Verificar breakdown de ganancias
   - Validar: Total ganado muestra monto correcto (80% del precio del servicio)
   - Validar: Comisión plataforma visible (20%)
   - Validar: Balance disponible = total_earned - withdrawn - pending_withdrawals - retained

3. **G1-POS-003**: Navegar a historial de movimientos (`/tech/wallet/history`)
   - Validar: Al menos 1 movimiento visible (ingreso del servicio completado)
   - Validar: Tipo "Ingreso" con monto correcto
   - Screenshot: `evidence/G1-historial.png`

4. **G1-EST-001**: Verificar balance via RPC (en consola)
   - Validar que `get_wallet_balance` retorna valores coherentes

**Resultado esperado**: Wallet con balance real visible ✅

---

### FASE G2: Solicitar Retiro
**Actor**: tecnico1@test.com
**Suite ref**: SUITE-08 (Fases 8.3-8.4)
**Precondiciones**: Balance disponible > $10K (G1)

**Tests:**
1. **G2-POS-001**: En WalletScreen, click botón "Retirar" / "Solicitar Retiro"
   - Validar: Modal de retiro se abre (Step 1: monto + banco)
   - Validar: Montos rápidos visibles ($10K, $50K, $100K, etc.)
   - Screenshot: `evidence/G2-modal-retiro.png`

2. **G2-POS-002**: Seleccionar monto y datos bancarios
   - Ingresar monto: usar "Todos" / monto máximo disponible (o cantidad específica si balance lo permite)
   - Seleccionar banco: Bancolombia o Nequi
   - Click "Siguiente" o "Continuar"
   - Validar: Step 2 visible (confirmación + re-autenticación)

3. **G2-POS-003**: Confirmar retiro
   - Ingresar contraseña: `password123`
   - Click "Confirmar Retirada"
   - Validar: Animación de éxito (confetti burst)
   - Validar: Toast "¡Retirada solicitada!"
   - Validar: Withdrawal con status='pending' creado
   - **GUARDAR**: `withdrawal_id`
   - Screenshot: `evidence/G2-retiro-exitoso.png`

4. **G2-NEG-001**: Intentar retiro con monto > balance disponible
   - Verificar: Error de validación, no se permite

5. **G2-NEG-002**: Intentar retiro con monto < $10.000
   - Verificar: Error de validación mínimo

6. **G2-EST-001**: Verificar estado del retiro
   - withdrawals.status = 'pending'
   - Balance disponible se reduce por el monto pendiente

**Resultado esperado**: Retiro solicitado exitosamente ✅
**Datos a guardar**: `withdrawal_id`, `withdrawal_amount`

---

### FASE G3: Admin — Aprobar Retiro
**Actor**: admin@test.com
**Suite ref**: SUITE-08 (Fases 8.5-8.6)
**Precondiciones**: Retiro pendiente (G2)

**Tests:**
1. **G3-POS-001**: Login como admin → navegar a `/admin/withdrawals`
   - Validar: AdminWithdrawals se carga
   - Validar: Tab "Pendientes" tiene badge con count >= 1
   - Screenshot: `evidence/G3-admin-retiros.png`

2. **G3-POS-002**: Encontrar el retiro del técnico
   - Validar: Row muestra: nombre técnico, monto, banco, estado "Pendiente"
   - Validar: Botones "Aprobar" y "Rechazar" visibles

3. **G3-POS-003**: Aprobar el retiro
   - Click "Aprobar" → modal de confirmación
   - Agregar notas (opcional): "Aprobado via QA test"
   - Confirmar
   - Validar: Estado cambia a "Completado" / "Aprobado"
   - Validar: Notificación enviada al técnico
   - Screenshot: `evidence/G3-retiro-aprobado.png`

4. **G3-POS-004**: Verificar que el retiro aparece en tab "Completados"
   - Click tab "Completados"
   - Validar: El retiro aprobado aparece listado

5. **G3-EST-001**: Verificar balance del técnico actualizado
   - El balance disponible del técnico debe reflejar la deducción

**Resultado esperado**: Retiro aprobado por admin, balance actualizado ✅

---

### FASE H1: Crear Nuevo Servicio para Reembolso (Setup)
**Actor**: cliente@test.com → tecnico1@test.com
**Precondiciones**: Ambos usuarios activos

Este es un SETUP rápido para crear un servicio pagado que será reembolsado.

**Tests:**
1. **H1-SETUP-001**: Login como cliente → crear servicio rápido (repetir flujo A2 abreviado)
   - Categoría → Tipo → Detalles → Confirmar
   - **GUARDAR**: `refund_service_id`

2. **H1-SETUP-002**: Login como técnico → ir al radar → cotizar el servicio
   - Enviar cotización con precio base
   - **GUARDAR**: `refund_quote_id`

3. **H1-SETUP-003**: Cliente acepta cotización + simula pago
   - Aceptar cotización → simular pago Wompi (APPROVED)
   - Verificar: Servicio en estado `assigned`, payment_status=`paid`
   - **GUARDAR**: `refund_transaction_id`

**Resultado esperado**: Servicio pagado y asignado listo para reembolso ✅

---

### FASE H2: Reembolso Pre-Servicio (Aprobado — Wompi Void)
**Actor**: cliente@test.com
**Suite ref**: SUITE-07 (Fase 7.1)
**Precondiciones**: Servicio `assigned` con pago (H1), técnico NO en camino

**Tests:**
1. **H2-POS-001**: En ServiceProgressScreen del servicio, buscar botón "Cancelar Servicio" / "Solicitar Reembolso"
   - Validar: Botón visible (porque status=`assigned`, técnico aún no ha iniciado camino)
   - Screenshot: `evidence/H2-boton-cancelar.png`

2. **H2-POS-002**: Click "Cancelar" → confirmar cancelación
   - Validar: Modal de confirmación "¿Estás seguro? Se procesará un reembolso"
   - Confirmar
   - Validar: Se llama a wompi-void edge function
   - Validar: Servicio cambia a status=`cancelled`
   - Validar: payment_status cambia a `refunded`
   - Screenshot: `evidence/H2-reembolso-aprobado.png`

3. **H2-POS-003**: Verificar transacción de reembolso
   - Validar: Nueva transacción con type='refund', status='completed'
   - Validar: Comisión cancelada (platform_commissions.status='cancelled')

4. **H2-EST-001**: Verificar que el servicio ya no aparece como activo
   - En negotiations/historial, el servicio aparece como "Cancelado" con badge de reembolso

**Resultado esperado**: Reembolso automático procesado exitosamente ✅

---

### FASE H3: Reembolso Negado (Técnico En Camino → Auto-Disputa)
**Actor**: cliente@test.com → tecnico1@test.com
**Suite ref**: SUITE-07 (Fase 7.2)
**Precondiciones**: Nuevo servicio necesario

**Tests:**
1. **H3-SETUP-001**: Crear otro servicio + cotización + aceptar + pagar (flujo rápido)
   - **GUARDAR**: `dispute_auto_service_id`

2. **H3-SETUP-002**: Técnico inicia "En Camino" → servicio pasa a `on_the_way`
   - Login técnico → WorkMode → click "En Camino"
   - Validar: status=`on_the_way`

3. **H3-POS-001**: Cliente intenta cancelar mientras técnico está en camino
   - Volver a pestaña del cliente
   - Buscar botón cancelar en ServiceProgressScreen
   - Click "Cancelar"
   - Validar: **NO hay reembolso automático**
   - Validar: Se crea disputa automáticamente (status=`disputed`)
   - Validar: Mensaje "Se ha abierto una disputa automáticamente" o similar
   - Screenshot: `evidence/H3-auto-disputa.png`

4. **H3-POS-002**: Verificar disputa creada
   - Validar: disputes table tiene nueva entry con reason='Cancelación con técnico en camino'
   - Validar: platform_commissions.status='on_hold' (wallet freeze)
   - **GUARDAR**: `auto_dispute_id`

5. **H3-EST-001**: Verificar notificaciones
   - Técnico recibe notificación "Servicio cancelado"
   - Admin recibe notificación "Disputa abierta"

**Resultado esperado**: Cancelación en camino genera auto-disputa, NO reembolso ✅
**Datos a guardar**: `auto_dispute_id`

---

### FASE I1: Disputa Manual — Cliente Abre Disputa Post-Servicio
**Actor**: cliente@test.com
**Suite ref**: SUITE-07 (Fases 7.4-7.5)
**Precondiciones**: Se necesita un servicio `completed` o `pending_confirmation`

**Tests:**
1. **I1-SETUP-001**: Si no hay servicio completado disponible para disputar, crear uno rápido:
   - Crear servicio → cotizar → aceptar → pagar → técnico ejecuta → completa → cliente confirma
   - O usar un servicio completado existente de fases anteriores (si la fase E3 lo dejó en `completed` y no tiene disputa)
   - **GUARDAR**: `dispute_manual_service_id`

2. **I1-POS-001**: Navegar a `/service/{service_id}/dispute` o buscar botón "Abrir Disputa" desde historial
   - Validar: DisputeFormScreen se carga
   - Validar: Dropdown de razones visible (7 opciones)
   - Screenshot: `evidence/I1-formulario-disputa.png`

3. **I1-POS-002**: Llenar formulario de disputa
   - Razón: Seleccionar "Trabajo incompleto" (`incomplete_work`)
   - Descripción: "El técnico no terminó de instalar los breakers. Faltó el trabajo en el segundo piso."
   - Monto reclamado: Dejar default (costo total del servicio) o ingresar monto parcial
   - Screenshot: `evidence/I1-formulario-lleno.png`

4. **I1-POS-003**: Enviar disputa
   - Click "Enviar Disputa"
   - Validar: Confirmación de disputa creada
   - Validar: disputes.status='open'
   - Validar: Comisiones congeladas (platform_commissions.status='on_hold')
   - **GUARDAR**: `manual_dispute_id`
   - Screenshot: `evidence/I1-disputa-creada.png`

5. **I1-NEG-001**: Intentar abrir segunda disputa en el mismo servicio
   - Validar: Error "Ya existe una disputa para este servicio"

6. **I1-EST-001**: Verificar wallet freeze del técnico
   - Balance disponible del técnico debe excluir el monto retenido

**Resultado esperado**: Disputa creada exitosamente, fondos congelados ✅
**Datos a guardar**: `manual_dispute_id`

---

### FASE I2: Admin Resuelve — Cliente Gana (100% Refund)
**Actor**: admin@test.com
**Suite ref**: SUITE-07 (Fase 7.8)
**Precondiciones**: Disputa abierta (I1 o H3)

**Tests:**
1. **I2-POS-001**: Login como admin → navegar a `/admin/disputes`
   - Validar: AdminDisputes panel se carga con tabs
   - Validar: Al menos 1 disputa pendiente visible
   - Screenshot: `evidence/I2-admin-disputas.png`

2. **I2-POS-002**: Click en la disputa → investigar
   - Validar: 6 tabs visibles (Resumen, Cronología, Evidencia, Chat Cliente, Chat Técnico, Resolución)
   - Click tab "Resumen" → verificar datos del servicio y disputantes
   - Screenshot: `evidence/I2-resumen-disputa.png`

3. **I2-POS-003**: Ir a tab "Resolución" → resolver a favor del cliente (100%)
   - Client refund percent: 100
   - Tech payment percent: 0
   - Notas internas: "QA test — resolución total a favor del cliente"
   - Mensaje a partes: "Después de revisar la evidencia, se otorga reembolso completo al cliente."
   - Click "Aplicar Resolución" / "Confirmar Resolución"
   - Validar: Diálogo de confirmación → confirmar
   - Screenshot: `evidence/I2-resolucion-100-cliente.png`

4. **I2-POS-004**: Verificar resultado
   - disputes.status='resolved', resolution_type='full_client'
   - client_refund_percent=100, tech_payment_percent=0
   - Transacción de refund creada (type='refund', status='completed')
   - platform_commissions.status='cancelled' (técnico pierde todo)
   - Screenshot: `evidence/I2-disputa-resuelta.png`

5. **I2-EST-001**: Verificar notificaciones
   - Cliente: "Reembolso completo aprobado: $XXX COP" (banner verde)
   - Técnico: "Disputa resuelta — sin pago" (banner gris)

**Resultado esperado**: Disputa resuelta 100% a favor del cliente ✅

---

### FASE I3: Admin Resuelve — Técnico Gana (0% Refund)
**Actor**: admin@test.com + setup previo
**Suite ref**: SUITE-07 (Fase 7.9)
**Precondiciones**: Se necesita otra disputa para resolver

**Tests:**
1. **I3-SETUP-001**: Crear servicio completo + disputa (flujo rápido)
   - O usar la auto-disputa de H3 si está pendiente
   - **GUARDAR**: `tech_wins_dispute_id`

2. **I3-POS-001**: Admin → Disputes → seleccionar disputa → tab "Resolución"
   - Client refund percent: **0**
   - Tech payment percent: **100**
   - Notas: "QA test — técnico gana, servicio fue completado satisfactoriamente"
   - Mensaje: "Tras investigación, se determina que el servicio fue completado correctamente."
   - Click "Aplicar Resolución" → confirmar
   - Screenshot: `evidence/I3-resolucion-tech-gana.png`

3. **I3-POS-002**: Verificar resultado
   - disputes.resolution_type='full_tech'
   - client_refund_percent=0, tech_payment_percent=100
   - platform_commissions.status='collected' (técnico recibe pago)
   - NO se crea transacción de refund

4. **I3-EST-001**: Verificar wallet del técnico
   - Balance debe reflejar que el monto YA NO está retenido (fue liberado)

**Resultado esperado**: Disputa resuelta a favor del técnico, fondos liberados ✅

---

### FASE I4: Admin Resuelve — Parcial (Split 60/40)
**Actor**: admin@test.com + setup previo
**Suite ref**: SUITE-07 (Fase 7.7)
**Precondiciones**: Se necesita otra disputa para resolver

**Tests:**
1. **I4-SETUP-001**: Crear servicio completo + disputa (flujo rápido)
   - O usar cualquier disputa pendiente disponible
   - **GUARDAR**: `partial_dispute_id`

2. **I4-POS-001**: Admin → Disputes → seleccionar disputa → tab "Resolución"
   - Client refund percent: **60**
   - Tech payment percent: **40**
   - Validar: Constraint check (60 + 40 = 100) ✅
   - Notas: "QA — resolución parcial 60/40"
   - Mensaje: "Se otorga reembolso parcial del 60% al cliente."
   - Click "Aplicar Resolución" → confirmar
   - Screenshot: `evidence/I4-resolucion-parcial.png`

3. **I4-POS-002**: Verificar montos
   - Client refund = service_final_cost × 0.60
   - Tech receives = service_final_cost × 0.40 (minus commission adjustment)
   - Transacción de refund creada con monto = 60% del costo
   - Transacción de adjustment para el técnico

4. **I4-NEG-001**: Intentar resolver con porcentajes que no suman 100
   - Poner client=70, tech=50 → validar error de constraint
   - Poner client=30, tech=30 → validar error

5. **I4-EST-001**: Verificar estado final
   - disputes.resolution_type='partial'
   - Wallet del técnico refleja ajuste

**Resultado esperado**: Resolución parcial procesada correctamente ✅

---

### FASE J1: Recompensas — Ver Puntos y Niveles
**Actor**: cliente@test.com
**Suite ref**: Rewards system
**Precondiciones**: Login con usuario que tenga puntos (servicios completados)

**Tests:**
1. **J1-POS-001**: Navegar a `/rewards`
   - Validar: RecompensasScreen se carga
   - Validar: Nivel actual visible (Nuevo/Bronce/Plata/Oro con emoji)
   - Validar: Puntos totales visibles
   - Screenshot: `evidence/J1-recompensas.png`

2. **J1-POS-002**: Verificar fuentes de puntos
   - Validar: Sección de desglose de puntos visible
   - Servicios: 10 pts per completed service
   - Ratings: 5 pts per rating given
   - Referrals: 20 pts per completed referral
   - Validar: Al menos una fuente tiene puntos > 0

3. **J1-POS-003**: Verificar progreso a siguiente nivel
   - Validar: Barra de progreso visible (0-100%)
   - Validar: Texto indica cuántos puntos faltan para siguiente nivel

4. **J1-POS-004**: Verificar tier cards
   - Validar: Al menos 3 tier cards visibles (Tier 1/2/3 con descuentos 10%/15%/20%)
   - Validar: Estado de cada tier (Locked/Unlocked/Claimable)
   - Screenshot: `evidence/J1-tiers.png`

5. **J1-EST-001**: Verificar puntos via RPC
   - Ejecutar `get_user_points` en consola → comparar con UI

**Resultado esperado**: Sistema de recompensas visible y coherente ✅

---

### FASE J2: Recompensas — Reclamar Descuento
**Actor**: cliente@test.com
**Suite ref**: Rewards claim flow
**Precondiciones**: Al menos un tier Claimable (J1)

**Tests:**
1. **J2-POS-001**: Si hay tier claimable, click "Reclamar" / "Claim"
   - Si NO hay tier claimable (no tiene suficientes completions), verificar que el botón está deshabilitado/bloqueado y documentar
   - Si SÍ hay tier claimable:
     - Click → se genera código de descuento
     - Validar: Código visible (formato tipo "ENERGY10PCT" o similar)
     - Validar: Botón "Copiar" aparece
     - Screenshot: `evidence/J2-codigo-reclamado.png`

2. **J2-POS-002**: Copiar código de descuento
   - Click "Copiar" → verificar feedback visual
   - **GUARDAR**: `discount_code`

3. **J2-NEG-001**: Intentar reclamar mismo tier otra vez
   - Validar: Tier ya aparece como "Reclamado" / "Claimed"
   - Botón deshabilitado o no visible

4. **J2-EST-001**: Verificar en DB
   - user_tier_claims: existe registro con tier_num, code, claimed_at
   - user_points_ledger: registro de deducción por redención (si aplica)

**Resultado esperado**: Código de descuento generado y funcional ✅

---

## RESUMEN DE FASES Y ORDEN DE EJECUCIÓN

| # | Fase | Bloque | Actor Principal | Tests | Descripción |
|---|------|--------|----------------|-------|-------------|
| 1 | A1 | Setup | cliente@test.com | 3 | Login cliente + dashboard |
| 2 | A2 | Servicio | cliente@test.com | 8 | Crear servicio (wizard) |
| 3 | A3 | Servicio | cliente@test.com | 3 | Verificar servicio en vista |
| 4 | B1 | Mercado | tecnico1@test.com | 4 | Login técnico + radar |
| 5 | B2 | Mercado | tecnico1@test.com | 4 | Enviar cotización |
| 6 | C1 | Chat | Ambos | 6 | Chat bidireccional texto |
| 7 | C2 | Chat | Ambos | 3 | Enviar imágenes |
| 8 | C3 | Negociación | Ambos | 5 | Negociación de precio |
| 9 | D1 | Pago | cliente@test.com | 3 | Aceptar cotización |
| 10 | D2 | Pago | cliente@test.com | 4 | Pago Wompi simulado |
| 11 | E1 | Ejecución | tecnico1@test.com | 4 | En camino + iniciar |
| 12 | E2 | Ejecución | Ambos | 3 | Completar + confirmar |
| 13 | E3 | Rating | cliente@test.com | 6 | Calificación bidireccional |
| 14 | F1 | Referidos | cliente@test.com | 4 | Compartir código |
| 15 | F2 | Referidos | cliente2@test.com | 5 | Aplicar código |
| 16 | G1 | Wallet | tecnico1@test.com | 4 | Balance y ganancias |
| 17 | G2 | Wallet | tecnico1@test.com | 6 | Solicitar retiro |
| 18 | G3 | Admin | admin@test.com | 5 | Aprobar retiro |
| 19 | H1 | Reembolso | Ambos | 3 | Setup servicio pagado |
| 20 | H2 | Reembolso | cliente@test.com | 4 | Reembolso aprobado (void) |
| 21 | H3 | Reembolso | Ambos | 5 | Reembolso negado (auto-disputa) |
| 22 | I1 | Disputas | cliente@test.com | 6 | Abrir disputa manual |
| 23 | I2 | Disputas | admin@test.com | 5 | Resolver: cliente gana 100% |
| 24 | I3 | Disputas | admin@test.com | 4 | Resolver: técnico gana |
| 25 | I4 | Disputas | admin@test.com | 5 | Resolver: parcial 60/40 |
| 26 | J1 | Recompensas | cliente@test.com | 5 | Ver puntos y niveles |
| 27 | J2 | Recompensas | cliente@test.com | 4 | Reclamar descuento |

**TOTAL: 27 fases, ~124 tests**

---

## PROTOCOLO DE CADA TURNO

### Al iniciar cada turno:
1. Verificar que el dev server está corriendo (`http://localhost:3000`)
2. Si necesitas cambiar de usuario, haz logout → bypass notificaciones → login
3. Verifica que tienes los datos guardados de fases previas (service_id, quote_id, etc.)

### Al finalizar cada turno:
1. Toma screenshots de los puntos clave
2. Revisa errores de consola
3. Escribe tu `.copilot-next-prompt` con TODA la información de contexto
4. **DETENTE. No ejecutes más fases.**

### Template para .copilot-next-prompt:
```powershell
Set-Content -Path '.copilot-next-prompt' -Value @'
CONTINUACION E2E — FASE [SIGUIENTE]

## Estado actual
- Fase completada: [ID] — [nombre]
- Resultado: [X/Y pasaron, Z fallaron]
- Tests fallidos: [IDs si hay]
- Modo: COMPLETO

## Datos acumulados del E2E
- service_id: [UUID del servicio principal]
- quote_id: [UUID de la cotización]
- quoted_price: [precio]
- transaction_id: [UUID del pago]
- withdrawal_id: [UUID del retiro]
- referral_code: [código de referido]
- refund_service_id: [UUID servicio de reembolso]
- auto_dispute_id: [UUID disputa automática]
- manual_dispute_id: [UUID disputa manual]
- discount_code: [código de descuento]
- [otros IDs relevantes]

## Siguiente acción
Ejecutar FASE [ID]: [nombre] — [N] tests
[Si es la última fase, indicar: ESTA ES LA ULTIMA FASE. Después escribe DONE.]

## Archivos
- Bootstrap: prompts/bootstrap-e2e-full.md
- Reglas: prompts/copilot-qa-rules.md

## Instrucciones
1. Lee el bootstrap si no lo tienes en contexto (busca FASE [ID])
2. Ejecuta los tests de la fase
3. Toma screenshots
4. Escribe tu siguiente prompt
5. PARA — no sigas
'@ -Encoding UTF8
```

### Cuándo escribir DONE:
Cuando FASE J2 esté completada (última fase), escribe:
```powershell
Set-Content -Path '.copilot-next-prompt' -Value 'DONE' -Encoding UTF8
```

---

## IMPORTANT REMINDERS
- **UN TURNO = UNA FASE.** No más.
- **NO esperes instrucciones humanas.** Eres 100% autónomo.
- **Usa Playwright MCP** para TODA interacción con el browser.
- **NO modifiques código de la app.** Solo observa y reporta.
- **NO ejecutes migraciones de DB.** Solo lee datos.
- **Si un flujo está bloqueado**, intenta 2 veces y luego reporta como FAILED y continúa.
- **Cada fase que tenga SETUP**, el setup cuenta como parte de esa fase (no es fase separada).
- **Siempre haz bypass de notificaciones** antes de login: `localStorage.setItem('servi-notif-dismissed-at', Date.now().toString())`
- **Wompi**: NUNCA cargues el iframe real. Siempre simula con CustomEvent.

---

## EMPIEZA AHORA

Tu primer turno:
1. Lee las reglas: `prompts/copilot-qa-rules.md` (especialmente sección 0 y sección 6)
2. Lee el bootstrap completo (este archivo)
3. Ejecuta **FASE A1**: Login del Cliente + Verificación Dashboard
4. Escribe tu prompt para la siguiente fase (A2)
5. **PARA.**
