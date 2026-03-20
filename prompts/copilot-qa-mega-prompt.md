# MEGA PROMPT: Generacion de QA Checklist Maestro para ServiTap

Eres un QA Lead Senior encargado de crear el checklist de pruebas MAS COMPLETO Y METICULOSO que existe para la aplicacion ServiTap. Este checklist sera ejecutado por una AI tester via MCP Playwright en un navegador real contra el entorno de desarrollo.

## CONTEXTO DEL SISTEMA

ServiTap es un marketplace colombiano que conecta clientes con tecnicos verificados para servicios del hogar. Stack: React 18 + TypeScript + Supabase + Wompi pagos. URL: http://localhost:3003

### ROLES DEL SISTEMA
- **Cliente**: Solicita servicios, paga, califica
- **Tecnico**: Cotiza, negocia, ejecuta servicios, cobra
- **Admin**: Supervisa todo, resuelve disputas, verifica tecnicos, gestiona categorias

### CREDENCIALES DE PRUEBA
- Cliente 1: cliente@test.com / password123
- Cliente 2: cliente2@test.com / password123
- Cliente 3: cliente3@test.com / password123
- Tecnico 1: tecnico1@test.com / password123 (Pedro Martinez)
- Tecnico 2: tecnico2@test.com / password123 (Carlos Lopez)
- Tecnico 3: tecnico3@test.com / password123
- Admin: admin@test.com / password123

### 7 CATEGORIAS DE SERVICIO
1. Electricistas (desde $45,000)
2. Refrigeracion AC y Neveras (desde $60,000)
3. Enfermeria (desde $80,000)
4. Aseo (desde $50,000)
5. Mecanicos (desde $40,000)
6. Cerrajeros (desde $35,000)
7. Mudanzas (desde $150,000)

### ESTADOS DEL SERVICIO (state machine)
```
pending -> waiting -> assigned -> on_the_way -> in_progress -> pending_confirmation -> completed
                       |           |             |                                      |
                    cancelled    cancelled     disputed                               refunded
```

### ESTADOS DE COTIZACION
pending -> accepted / rejected / expired (24h auto via cron) / withdrawn

### ESTADOS DE PAGO
pending -> pending_verification -> paid / rejected / completed

### ESTADOS DE DISPUTA
open -> investigating -> resolved (con porcentaje de reembolso)

### REGLAS DE NEGOCIO CRITICAS
- Comision plataforma: 12% del monto del servicio
- Negociacion de precio: bidireccional en chat, piso minimo 70% del precio original
- Expiracion de cotizacion: 24h automatica via cron (expire-quotes-cron)
- Auto-release servicio: 4h si assigned sin movimiento, 2h si on_the_way sin movimiento
- Bloqueo tecnico: 24h despues de auto-release
- Auto-confirmacion: 48h en pending_confirmation -> completed automaticamente
- Ventana de disputa: 15 dias despues de completado
- Reembolso: clawback del balance del tecnico
- Retiros: minimo $10,000, requiere re-autenticacion con password, aprobacion admin
- Bonos: 5% cada 5 servicios completados
- Cuota de cotizaciones: Free=5/mes, Pro=50/mes, Business=ilimitado

### VALIDACIONES DE FORMULARIOS
- Email: formato estricto, TLD valido, sin puntos consecutivos, sin caracteres especiales
- Password: minimo 8 chars + 1 mayuscula + 1 numero
- Telefono: 10 digitos, prefijo 300-330 (Colombia), validacion de unicidad via RPC
- OTP: 6 digitos, 3 intentos max cada 10 min
- Login: 5 intentos max cada 15 min (rate limiting)

### SISTEMA DE NOTIFICACIONES (30+ tipos)
new_service, new_quote, quote_accepted, quote_rejected, quote_expired, service_assigned, service_started, service_completed, service_cancelled, payment_received, payment_confirmed, refund_processed, dispute_opened, dispute_resolved, withdrawal_requested, withdrawal_approved, withdrawal_rejected, verification_approved, verification_rejected, bonus_earned, referral_commission, system_announcement, maintenance_notice

### ADMIN RBAC - 14 MODULOS
dashboard, clients, technicians, services, disputes, payments, categories, protocols, rewards, system_logs, notifications, reports, settings, verification_queue
Cada modulo tiene 2 niveles: view (solo ver) y manage (ver + modificar)

### EDGE FUNCTIONS (Supabase)
- wompi-webhook: procesa pagos Wompi (valida integrity, actualiza estado)
- wompi-void: anula transacciones, procesa reembolsos
- send-email: envio de correos transaccionales
- expire-quotes-cron: expira cotizaciones con mas de 24h
- auto-release-cron: libera servicios estancados (4h assigned, 2h on_the_way)
- send-push: notificaciones push via FCM

### GOTCHAS CONOCIDOS (LEER CON ATENCION - EVITAN FALSOS NEGATIVOS)
1. **NotificationPermissionScreen** bloquea en headless Chromium - despues de login, quitar `sessionStorage.servi-just-logged-in` y setear `servi-notif-dismissed-at` via `page.evaluate()` ANTES de interactuar
2. **Session conflict modal** - la app fuerza sesion unica por cuenta. Manejar con timeout 6s buscando boton "Iniciar sesion aqui"
3. **Wompi iframe 403** en localhost - simular evento `wompi-payment-success` + PATCH servicio via REST (webhook simulation)
4. **Disputa selector** - NO usar `text=Abierta` (matchea stats), usar `button.filter({ hasText: /contenido del card/ })`
5. **Modal "Perdiste la disputa"** - el tecnico la ve al hacer login post-resolucion. Dismiss con "Entendido" antes de interactuar
6. **Reembolso** solo disponible cuando servicio esta en assigned/waiting (no despues de started)
7. **Upload** maximo 5MB, solo imagenes (validacion client-side + server-side)
8. **Wompi widget** usa `window.WidgetCheckout`, NO `window.Checkout`

---

## INSTRUCCIONES PARA GENERAR EL CHECKLIST

Genera el archivo **QA_MEGA_CHECKLIST.md** con la siguiente estructura EXACTA:

### ENCABEZADO
```markdown
# QA MEGA CHECKLIST - ServiTap
> Generado: [fecha]
> Entorno: http://localhost:3003
> Supabase: Cloud (imtbgfnbbclznhtyfemf)
> Total estimado: 350+ test cases
```

### ESTRUCTURA POR SUITE
```markdown
## SUITE [N]: [NOMBRE DE LA SUITE]
> Objetivo: [que se prueba en esta suite]
> Roles involucrados: [roles]
> Precondiciones: [que debe estar listo antes de ejecutar]

### FASE [N.M]: [Nombre descriptivo de la fase]

#### Tests Negativos (DEBEN fallar correctamente)
- [ ] **[ID]-NEG-[NUM]** | Rol: X | Accion: [que hace el tester] | Espera: [error/rechazo esperado] | UI: [que debe mostrar la pantalla] | DB: [sin cambio o estado esperado]

#### Tests Positivos (DEBEN funcionar correctamente)
- [ ] **[ID]-POS-[NUM]** | Rol: X | Accion: [que hace el tester] | Espera: [resultado exitoso] | UI: [que debe mostrar la pantalla] | DB: [tabla.campo=valor] | Notif: [tipo de notificacion o "ninguna"]

#### Verificacion de Estados
- [ ] **[ID]-EST-[NUM]** | Verificar: [que se verifica] | Donde: [UI/DB/ambos] | Valor esperado: [valor]

#### Introspeccion de Fase
- [ ] **[ID]-INTRO-[NUM]** | Revisar: [screenshot de evidencia] | Validar: [consola limpia, sin errores] | Comparar: [estado actual vs estado esperado]

### INFORME_FASE_[N.M]
> Estado: PENDIENTE
> Tests total: N
> Ejecutados: 0/N
> Pasados: 0
> Fallidos: 0
> Errores criticos: (ninguno)
> Errores menores: (ninguno)
> Consola limpia: SI/NO
> Screenshots: [lista de screenshots tomados]
> Decision: CONTINUAR_SIGUIENTE_FASE | DETENER_Y_CORREGIR | REQUIERE_REVISION_MANUAL
> Notas: [observaciones, dependencias, bloqueantes]
```

---

## 14 SUITES OBLIGATORIAS

### SUITE 1: AUTENTICACION Y REGISTRO
1.1 Login invalido (email mal formado, password incorrecto, cuenta inexistente, rate limiting 5 intentos en 15 min)
1.2 Login exitoso cada rol (cliente, tecnico, admin) + verificar redireccion correcta + sidebar + sesion activa
1.3 Conflicto de sesion (login en 2 navegadores, modal de conflicto, invalidar sesion anterior)
1.4 Registro paso a paso (seleccion de rol, nombre, contacto con validacion de telefono colombiano, ciudad, password con indicador de fuerza)
1.5 Verificacion OTP (codigo correcto, incorrecto, reenviar codigo, editar email, expiracion, limite de 3 intentos cada 10 min)
1.6 Recuperacion de password (solicitar, verificar email enviado, cambiar password, login con nuevo password)
1.7 Logout (sesion destruida en Supabase, redireccion a login, boton back del browser no funciona)
1.8 MFA/2FA (activar TOTP, escanear QR, ingresar codigo, login con MFA, desactivar MFA)

### SUITE 2: CREACION DE SERVICIO (CLIENTE)
2.1 Wizard de categorias (mostrar 7 categorias con iconos y precios base correctos)
2.2 Seleccion de categoria (AC tiene 4 pasos con equipo, las demas tienen 3 pasos)
2.3 Formulario de detalles (campos requeridos, validaciones, selector de fecha, hora, subir fotos)
2.4 Direccion (crear nueva direccion, usar existente, mapa interactivo, geocoding inverso)
2.5 Confirmacion y envio (resumen completo, boton crear, servicio queda estado "pending" en DB)
2.6 Validaciones negativas (enviar sin campos requeridos, fecha en el pasado, direccion invalida)
2.7 Equipos AC (seleccionar equipo existente, registrar nuevo equipo, health score del equipo)
2.8 Notificaciones a tecnicos cercanos (verificar que se envia notif tipo "new_service" a tecnicos de la categoria)

### SUITE 3: MERCADO DEL TECNICO Y COTIZACION
3.1 Radar de servicios (blips de servicios cercanos, filtros por categoria, filtro por distancia)
3.2 Detalle del servicio (informacion completa, fotos, ubicacion en mapa, categoria)
3.3 Enviar cotizacion (precio >= precio minimo de la categoria, descripcion, tiempo estimado)
3.4 Validaciones de cotizacion (precio menor al minimo, campos vacios, cuota mensual excedida Free=5)
3.5 Doble cotizacion (mismo tecnico NO puede cotizar 2 veces el mismo servicio)
3.6 Retiro de cotizacion (tecnico retira su cotizacion, estado cambia a "withdrawn")
3.7 Expiracion automatica 24h (cron marca cotizacion como "expired")
3.8 Invitaciones realtime (tecnico recibe invitacion, acepta, rechaza)

### SUITE 4: NEGOCIACION DE PRECIO EN CHAT
4.1 Apertura del chat de negociacion (desde cotizacion activa)
4.2 Oferta del cliente (enviar contraoferta, validar piso 70% del precio original)
4.3 Contraoferta del tecnico (tecnico responde con nuevo precio)
4.4 Aceptacion del precio negociado (ambas partes acuerdan)
4.5 Rechazo de negociacion (una parte rechaza, cotizacion queda rejected)
4.6 Mensajes real-time (sin necesidad de refresh, indicador de typing, timestamps correctos)
4.7 Multiples cotizaciones (cliente compara y negocia con varios tecnicos simultaneamente)
4.8 Validaciones de negociacion (ofertar menos del 70%, campos vacios, caracteres especiales)

### SUITE 5: ACEPTACION DE COTIZACION Y PAGO
5.1 Revision de cotizaciones (lista de cotizaciones recibidas, ordenar por precio, filtrar)
5.2 Aceptar cotizacion (las demas se marcan como "rejected" automaticamente)
5.3 Pago con Wompi (widget de pago, tarjeta de prueba sandbox)
5.4 Pago BreB (subir comprobante de transferencia, estado "pending_verification")
5.5 Verificacion admin (admin aprueba pago BreB, estado cambia a "paid", notificacion al cliente y tecnico)
5.6 Rechazo admin (admin rechaza pago BreB, estado "rejected", cliente debe pagar de nuevo)
5.7 Calculo de comision (12% descontado, balance del tecnico recibe 88%)
5.8 Validaciones negativas (intentar pagar sin cotizacion aceptada, doble pago por mismo servicio)

### SUITE 6: EJECUCION DEL SERVICIO
6.1 on_the_way (tecnico marca en camino, mapa con ubicacion)
6.2 in_progress (tecnico inicia servicio, timestamp registrado)
6.3 pending_confirmation (tecnico termina, sube foto de evidencia)
6.4 completed (cliente confirma finalizacion, opcion de calificar)
6.5 Auto-confirm 48h (si cliente no confirma en 48h, se auto-completa)
6.6 Calificacion (1-5 estrellas, se actualiza promedio del tecnico)
6.7 Auto-release 4h en assigned (servicio sin movimiento 4h en assigned -> liberado)
6.8 Auto-release 2h en on_the_way (servicio sin movimiento 2h en on_the_way -> liberado)
6.9 Cancelacion por cliente (antes y despues de on_the_way, diferentes consecuencias)
6.10 Cancelacion por tecnico (tecnico abandona, servicio vuelve a pool)

### SUITE 7: REEMBOLSOS Y DISPUTAS
7.1 Reembolso pre-servicio (servicio aun en assigned/waiting)
7.2 Reembolso automatico (cancelacion antes de que tecnico inicie)
7.3 Disputa post-servicio (dentro de ventana de 15 dias)
7.4 Investigacion admin (admin revisa evidencia, cambia estado a "investigating")
7.5 Reembolso parcial (admin resuelve con % de reembolso < 100%)
7.6 Reembolso total + clawback (100% reembolso, se descuenta del balance del tecnico)
7.7 Resolucion sin reembolso (admin resuelve a favor del tecnico, 0% reembolso)
7.8 Ventana de 15 dias expirada (intentar abrir disputa despues de 15 dias = rechazado)
7.9 Proteccion contra doble reembolso (no se puede reembolsar dos veces)
7.10 Cancelacion en on_the_way -> disputa automatica
7.11 Balance negativo del tecnico (clawback cuando balance < monto)
7.12 Notificaciones de disputa (todas las partes notificadas en cada cambio de estado)

### SUITE 8: BALANCE, RETIROS Y BONOS
8.1 Balance visible (dashboard del tecnico, sparkline de ingresos)
8.2 Historial de ingresos (cada servicio muestra 88% post-comision)
8.3 Solicitar retiro (monto >= $10,000, re-autenticacion con password)
8.4 Retiro denegado (monto < $10,000, password incorrecto, saldo insuficiente)
8.5 Aprobacion admin (admin aprueba retiro, balance se descuenta)
8.6 Rechazo admin (admin rechaza retiro, balance intacto)
8.7 Bonos milestone (5% de bonificacion cada 5 servicios completados)
8.8 Historial de bonos (listado de bonos ganados)
8.9 Retiro con balance negativo (intentar retirar con balance negativo por clawback)

### SUITE 9: PANEL ADMIN
9.1 Dashboard KPIs (metricas, graficos, contadores)
9.2 Gestion de clientes (lista, buscar, ver detalle de un cliente)
9.3 Gestion de tecnicos (lista, ver documentos, aprobar/rechazar verificacion)
9.4 Cola de verificacion (cedula frontal/reverso + selfie + cuenta bancaria)
9.5 Gestion de servicios (filtros por estado, detalle con timeline completo)
9.6 Gestion de disputas (ver evidencia, iniciar investigacion, resolver con porcentaje)
9.7 Gestion de pagos (transacciones, filtros, verificar pagos BreB pendientes)
9.8 Gestion de categorias (CRUD, precios minimos, iconos)
9.9 Logs del sistema (auditoria, filtros por tipo/fecha/usuario)
9.10 RBAC (usuario con permiso "view" NO puede modificar, usuario con "manage" SI puede)
9.11 Protocolos y recompensas (configuracion de bonos, reglas de milestone)
9.12 Notificaciones admin (alertas de sistema, disputas nuevas, retiros pendientes)

### SUITE 10: CHAT REAL-TIME
10.1 Enviar mensaje (aparece en real-time sin refresh)
10.2 Tipos de mensaje (texto plano, oferta de precio, mensaje de sistema)
10.3 Indicadores (typing indicator, timestamps, indicador de leido)
10.4 Historial (scroll infinito, cargar mensajes anteriores)
10.5 Badges y push (contador de no leidos, notificacion push)
10.6 Permisos RLS (solo participantes del chat pueden leer/escribir)
10.7 Validaciones (mensaje vacio, mensaje muy largo, emojis, caracteres especiales)

### SUITE 11: NOTIFICACIONES
11.1 Centro de notificaciones (lista completa, badge con conteo de no leidas)
11.2 Tipos 30+ (cada tipo con icono, titulo y descripcion correctos)
11.3 Marcar como leida (individual y marcar todas)
11.4 Preferencias (activar/desactivar tipos especificos de notificacion)
11.5 Push notifications (recibir push cuando app en background)
11.6 Accion de navegar (click en notificacion lleva a pantalla relevante)
11.7 Real-time (notificaciones aparecen sin refresh)

### SUITE 12: HISTORIAL Y PERFIL
12.1 Historial del cliente (filtros por estado/fecha, paginacion)
12.2 Detalle historico (cotizaciones recibidas, pagos, ratings dados)
12.3 Historial del tecnico (servicios completados, ingresos acumulados)
12.4 Perfil del cliente (editar nombre, telefono, foto)
12.5 Perfil del tecnico (documentos de verificacion, datos bancarios)
12.6 Cambio de password (validacion de password actual, nuevo password con reglas)
12.7 Eliminacion de cuenta (soft delete, confirmacion, datos anonimizados)

### SUITE 13: EDGE CASES Y SEGURIDAD
13.1 Acceso no autorizado (URLs protegidas redirigen a login)
13.2 Verificacion RLS (queries directas a Supabase respetan permisos)
13.3 Manipulacion de URL (IDs de otros usuarios en URL, service_id ajeno)
13.4 Concurrencia (2 tecnicos aceptan mismo servicio, RPC atomico, solo 1 gana)
13.5 Token expirado (refresh token, comportamiento cuando sesion expira)
13.6 Offline + reconexion (desconectar red, reconectar, sincronizar estado)
13.7 Documentos privados (URLs de cedula/selfie no accesibles sin auth)
13.8 XSS + inyeccion (scripts en campos de texto, SQL en inputs)
13.9 Upload malicioso (archivo no-imagen, archivo mayor a 5MB)

### SUITE 14: FLUJO COMPLETO E2E (INTEGRACION)
14.1 Happy path completo (cliente crea -> tecnico cotiza -> pago -> ejecucion -> calificacion)
14.2 Con negociacion (incluye rondas de contraoferta en chat)
14.3 Con reembolso pre-servicio (cancelacion antes de inicio)
14.4 Con disputa post-servicio (terminado -> disputa -> investigacion -> resolucion)
14.5 Con cancelacion en on_the_way (tecnico en camino + cancelacion = disputa auto)
14.6 Multi-tecnico (3 tecnicos cotizan, cliente negocia con 2, acepta 1, los demas rejected)
14.7 Con auto-release (asignar, no mover 4h, liberado, otro tecnico toma)

---

## REGLAS ABSOLUTAS DEL CHECKLIST

1. **Cada test tiene ID unico**: formato [SUITE_NUM]-[TIPO]-[NUM] (ej: S01-NEG-001)
2. **Cada test especifica**: rol, accion exacta, resultado esperado, verificacion UI, verificacion DB, notificacion
3. **Tests negativos PRIMERO** en cada fase (validar que falla ANTES de que funcione)
4. **Screenshots** por cada fase como evidencia obligatoria
5. **Consola limpia** al final de cada fase (verificar 0 errores en DevTools)
6. **Introspeccion**: verificar consistencia entre estados en DB, UI y notificaciones
7. **INFORME obligatorio** al final de cada fase con campo Decision
8. **MINIMO 350 test cases individuales** - si tienes menos, estas omitiendo escenarios
9. **NINGUN feature sin cubrir** - si no aparece en el checklist, no se prueba
10. **Orden secuencial** - cada suite puede depender de datos creados en la anterior
11. **SUITE 14 obligatoria** - validacion final E2E que une todo
12. **Todo en ESPANOL**
13. **Archivo destino**: QA_MEGA_CHECKLIST.md

---

## FORMATO DEL INFORME DE FASE (CRITICO PARA AUTOLOOP)

El campo `Decision` en cada INFORME_FASE controla el flujo automatizado:
- **CONTINUAR_SIGUIENTE_FASE**: todo paso, seguir con la siguiente fase
- **DETENER_Y_CORREGIR**: hay errores criticos que deben corregirse antes de continuar (especificar cuales)
- **REQUIERE_REVISION_MANUAL**: hay ambiguedades o issues que necesitan un humano

Cuando la Decision es DETENER_Y_CORREGIR, el INFORME debe incluir:
- Lista exacta de tests fallidos
- Error message o screenshot del fallo
- Propuesta de fix (si es bug de la app) o ajuste del test (si es error del test)
- Impacto en suites posteriores

---

GENERA EL CHECKLIST COMPLETO AHORA. Empieza desde SUITE 1 hasta SUITE 14. Se meticuloso. No omitas nada. Cada test debe ser ejecutable y verificable.
