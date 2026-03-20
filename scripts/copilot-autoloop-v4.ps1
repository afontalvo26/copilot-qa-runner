# Copilot Auto-Loop v4: Script tonto, Copilot es el cerebro
#
# COMO FUNCIONA:
#   1. Ejecutas el script y seleccionas suite + modo desde un menu interactivo
#   2. El script envia un prompt inicial (bootstrap) a Copilot
#   3. Copilot trabaja, y al terminar escribe SU PROPIO siguiente prompt en .copilot-next-prompt
#   4. El script lee ese archivo y lo envia de vuelta a Copilot
#   5. Repite hasta que Copilot escriba "DONE" en el archivo
#   6. La consola se cierra sola y queda solo VS Code
#
# El script NO tiene inteligencia. Solo es un mensajero.
#
# Uso:
#   .\copilot-autoloop-v4.ps1                             # Menu interactivo (recomendado)
#   .\copilot-autoloop-v4.ps1 -Suite 1                    # Fast test (default)
#   .\copilot-autoloop-v4.ps1 -Suite 1 -Complete           # Completo: TODOS los tests
#   .\copilot-autoloop-v4.ps1 -BootstrapFile "mi-prompt.md"

param(
    [int]$Suite = 0,
    [switch]$Complete,
    [string]$BootstrapFile,
    [int]$MaxLoops = 15,
    [int]$MinWaitSeconds = 20,
    [int]$MaxWaitSeconds = 900,
    [int]$CountdownSeconds = 5,
    [string]$NextPromptFile = ".copilot-next-prompt",
    [string]$LogFile = ".copilot-loop-log.txt"
)

# ============================================
# WIN32 + SENDKEYS SETUP
# ============================================

Add-Type @"
using System;
using System.Runtime.InteropServices;

public class WinAPI4 {
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
"@

Add-Type -AssemblyName System.Windows.Forms

# ============================================
# FUNCIONES
# ============================================

function Write-Log {
    param([string]$Message, [string]$Color = "White")
    $timestamp = Get-Date -Format "HH:mm:ss"
    $line = "[$timestamp] $Message"
    Write-Host "  $line" -ForegroundColor $Color
    Add-Content -Path $LogFile -Value $line -ErrorAction SilentlyContinue
}

function Focus-VSCode {
    $hwnd = [IntPtr]::Zero
    
    foreach ($pname in @("Code", "Code - Insiders")) {
        $procs = Get-Process -Name $pname -ErrorAction SilentlyContinue
        foreach ($p in $procs) {
            if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
                $hwnd = $p.MainWindowHandle
                break
            }
        }
        if ($hwnd -ne [IntPtr]::Zero) { break }
    }

    if ($hwnd -eq [IntPtr]::Zero) {
        $allProcs = Get-Process | Where-Object { $_.MainWindowTitle -like "*Visual Studio Code*" }
        foreach ($p in $allProcs) {
            if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
                $hwnd = $p.MainWindowHandle
                break
            }
        }
    }

    if ($hwnd -eq [IntPtr]::Zero) {
        Write-Log "ERROR: No se encontro VS Code" "Red"
        return $false
    }

    [WinAPI4]::ShowWindow($hwnd, 9) | Out-Null
    Start-Sleep -Milliseconds 300
    [WinAPI4]::SetForegroundWindow($hwnd) | Out-Null
    Start-Sleep -Milliseconds 500
    return $true
}

function Send-ToCopilot {
    param([string]$Text)

    # Seleccionar todo lo que haya en el input
    [System.Windows.Forms.SendKeys]::SendWait("^a")
    Start-Sleep -Milliseconds 100

    # Guardar clipboard, pegar prompt, restaurar
    $prevClip = ""
    try { $prevClip = [System.Windows.Forms.Clipboard]::GetText() } catch {}
    [System.Windows.Forms.Clipboard]::SetText($Text)
    Start-Sleep -Milliseconds 100

    [System.Windows.Forms.SendKeys]::SendWait("^v")
    Start-Sleep -Milliseconds 300

    if ($prevClip) {
        try { [System.Windows.Forms.Clipboard]::SetText($prevClip) } catch {}
    }

    # Enter para enviar
    [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
}

function Wait-ForNextPrompt {
    param([int]$MaxWaitSec)

    # Limpiar archivo si existe
    if (Test-Path $NextPromptFile) {
        Remove-Item $NextPromptFile -Force
    }

    Write-Log "Esperando que Copilot escriba su siguiente prompt..." "Cyan"

    Start-Sleep -Seconds $MinWaitSeconds
    $elapsed = $MinWaitSeconds

    while ($elapsed -lt $MaxWaitSec) {
        if (Test-Path $NextPromptFile) {
            Start-Sleep -Milliseconds 500  # Dar tiempo a que termine de escribir
            $content = (Get-Content $NextPromptFile -Raw -Encoding UTF8).Trim()
            Remove-Item $NextPromptFile -Force

            if ($content.Length -lt 5) {
                Write-Log "Archivo vacio o muy corto, ignorando..." "Yellow"
                Start-Sleep -Seconds 2
                continue
            }

            Write-Log "Prompt recibido ($($content.Length) chars, $elapsed seg)" "Green"

            # Si Copilot escribio DONE, paramos
            if ($content -eq "DONE" -or $content -match "^DONE\b") {
                return @{ Status = "DONE"; Content = $content }
            }

            return @{ Status = "CONTINUE"; Content = $content }
        }

        Start-Sleep -Seconds 2
        $elapsed += 2
        if ($elapsed % 30 -eq 0) {
            Write-Log "...esperando ($elapsed seg)" "DarkGray"
        }
    }

    Write-Log "TIMEOUT ($MaxWaitSec seg)" "Red"
    return @{ Status = "TIMEOUT"; Content = "" }
}

function Build-BootstrapPrompt {
    param([int]$SuiteNum, [bool]$IsComplete)

    $suiteStr = $SuiteNum.ToString("D2")
    $rulesPath = "prompts/copilot-qa-rules.md"
    
    $modeDesc = if ($IsComplete) {
        "MODO COMPLETO: Ejecuta ABSOLUTAMENTE TODOS los tests de la suite sin excepción (POS, NEG, EST, INTRO). Valida cada detalle: UI, DB, notificaciones, consola, edge cases. No omitas NADA. Cada test marcado en el checklist debe ser ejecutado y reportado."
    } else {
        "MODO RAPIDO (fastTest): Ejecuta SOLO los tests mínimos necesarios para validar que el flujo principal funciona. Esto significa: solo los tests POS (positivos) del happy path. Omite completamente los NEG (negativos), EST (estrés) e INTRO (introspección). Si hay varios tests POS redundantes que validan lo mismo, ejecuta solo uno representativo. El objetivo es velocidad: confirmar que el flujo funciona de punta a punta con el mínimo de tests posible."
    }

    $prompt = @"
# INICIO DE SESION QA - SUITE $suiteStr

## REGLA CRITICA — LEE PRIMERO
Estás siendo controlado por un script de auto-loop. La mecánica es:
1. El script te envía este prompt
2. Tú ejecutas UNA SOLA FASE de la suite
3. Escribes tu siguiente prompt en ``.copilot-next-prompt``
4. **TE DETIENES** — no hagas nada más después de escribir el archivo
5. El script detecta el archivo y te lo reenvía como nuevo mensaje

**Si ejecutas más de una fase por turno, el loop se rompe y el script se queda esperando para siempre.**

## Tu Rol
Eres un QA tester automatizado. Vas a ejecutar la suite $suiteStr del QA checklist.

## Modo de Ejecución
$modeDesc

## Archivos que DEBES leer ANTES de hacer cualquier otra cosa
1. Lee ``$rulesPath`` — contiene reglas, GOTCHAS, y MUY IMPORTANTE: la sección 0 "REGLA SUPREMA", la sección 5 "DEPENDENCIAS ENTRE SUITES", y la sección 8 "REPORTE AL QA DASHBOARD"
2. Lee el archivo de la suite: ``qa-checklist/SUITE-$suiteStr-*.md`` (busca el archivo que empiece con SUITE-$suiteStr)

## QA Dashboard (proyecto EXTERNO)
El QA Dashboard vive FUERA de este proyecto, en ``c:\Users\mejia\Downloads\airtech-app\airtech-qa``.
Su servidor corre en ``http://localhost:4446``. Lee la sección 8 de las reglas para los detalles de la API.
Al INICIO de la suite, llama a ``POST http://localhost:4446/api/ai/start-run`` para obtener un runId.
Al terminar CADA FASE, envía los resultados con screenshots a ``POST http://localhost:4446/api/ai/test-result``.
Cuando escribas DONE, primero llama a ``POST http://localhost:4446/api/ai/complete-run`` para generar video + dashboard.

## Flujo de ESTE turno (turno 1)
1. Lee las reglas (especialmente sección 0, sección 5 de DEPENDENCIAS, y sección 8 de QA DASHBOARD)
2. Lee la suite completa
3. Verifica que el QA server esté corriendo: ``GET http://localhost:4446/api/status``
4. Inicia un run: ``POST http://localhost:4446/api/ai/start-run`` → guarda el ``runId``
5. Revisa si esta suite necesita setup previo → ejecútalo si aplica
6. Ejecuta SOLO la PRIMERA fase de la suite (toma screenshots con MCP Playwright)
7. Envía resultados de la fase al dashboard: ``POST http://localhost:4446/api/ai/test-result``
8. Actualiza el INFORME_FASE en el archivo .md
9. Escribe tu siguiente prompt en ``.copilot-next-prompt`` (incluye el runId)
10. **PARA. No ejecutes la fase 2. El script te reenviará tu prompt.**

## Cómo escribir tu siguiente prompt
Ejecuta en terminal:
``````powershell
Set-Content -Path '.copilot-next-prompt' -Value @'
CONTINUACION SUITE $suiteStr - FASE [siguiente]

## Estado actual
- Fase completada: [X.Y]
- Resultado: [X/Y pasaron]
- Modo: [rapido/completo]
- Datos: service_id=XXX, quote_id=XXX (si aplica)
- runId: [runId del dashboard]

## Siguiente acción
Ejecutar FASE [X.Z]: [nombre]

## Dashboard QA
- Server: http://localhost:4446
- runId: [el runId que obtuviste al inicio]
- Enviar resultados a: POST http://localhost:4446/api/ai/test-result
- Al terminar todo: POST http://localhost:4446/api/ai/complete-run

## Archivos
- Suite: qa-checklist/SUITE-$suiteStr-*.md
- Reglas: $rulesPath

## Instrucciones
1. Ejecuta SOLO la fase indicada
2. Actualiza INFORME_FASE
3. Escribe tu siguiente prompt en .copilot-next-prompt
4. PARA — no sigas con otra fase
'@ -Encoding UTF8
``````

## IMPORTANTE
- NO esperes instrucciones humanas. Eres 100% autónomo
- UN TURNO = UNA FASE. Después de escribir .copilot-next-prompt, DETENTE
- INCLUYE los IDs y datos del setup en cada prompt para no perder contexto
- INCLUYE el runId del dashboard en cada prompt para no perderlo
- Cuando todas las fases estén listas: PRIMERO llama POST http://localhost:4446/api/ai/complete-run con el runId, LUEGO escribe DONE

EMPIEZA: Lee las reglas (especialmente sección 0) y luego la suite.
"@

    return $prompt
}

# ============================================
# MENU INTERACTIVO
# ============================================

$suiteNames = @(
    "01 - Autenticacion y Registro"
    "02 - Creacion de Servicio"
    "03 - Mercado y Cotizacion"
    "04 - Negociacion y Chat"
    "05 - Aceptacion y Pago"
    "06 - Ejecucion de Servicio"
    "07 - Reembolsos y Disputas"
    "08 - Balance, Retiros y Bonos"
    "09 - Panel Admin"
    "10 - Chat Realtime"
    "11 - Notificaciones"
    "12 - Historial y Perfil"
    "13 - Edge Cases y Seguridad"
    "14 - Flujo E2E Completo"
)

function Show-Menu {
    Clear-Host
    Write-Host ""
    Write-Host "  ╔══════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "  ║        COPILOT AUTO-LOOP v4  -  QA          ║" -ForegroundColor Cyan
    Write-Host "  ║     Script tonto, Copilot es el cerebro     ║" -ForegroundColor Cyan
    Write-Host "  ╚══════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  Selecciona una suite:" -ForegroundColor Yellow
    Write-Host ""
    
    for ($i = 0; $i -lt $suiteNames.Count; $i++) {
        $num = ($i + 1).ToString().PadLeft(2)
        Write-Host ('    ' + $num + ') ' + $suiteNames[$i]) -ForegroundColor White
    }
    
    Write-Host ""
    Write-Host '     0) Salir' -ForegroundColor DarkGray
    Write-Host ""
}

function Show-ModeMenu {
    param([string]$SuiteName)
    Write-Host ""
    Write-Host "  Suite: $SuiteName" -ForegroundColor Green
    Write-Host ""
    Write-Host "  Selecciona el modo:" -ForegroundColor Yellow
    Write-Host ""
    Write-Host '    1) Rapido   - Solo tests esenciales del happy path (POS)' -ForegroundColor White
    Write-Host '    2) Completo - TODOS los tests (POS, NEG, EST, INTRO)' -ForegroundColor White
    Write-Host ""
}

# ============================================
# MAIN
# ============================================

# Si no se paso -Suite ni -BootstrapFile, mostrar menu interactivo
if ($Suite -eq 0 -and -not $BootstrapFile) {
    Show-Menu
    
    do {
        Write-Host '  >> ' -NoNewline -ForegroundColor Cyan
        $input_suite = Read-Host
        $input_suite = $input_suite.Trim()
        
        if ($input_suite -eq "0") {
            Write-Host "  Saliendo..." -ForegroundColor DarkGray
            exit 0
        }
        
        $suiteNum = 0
        if ([int]::TryParse($input_suite, [ref]$suiteNum) -and $suiteNum -ge 1 -and $suiteNum -le 14) {
            $Suite = $suiteNum
        } else {
            Write-Host '  Opcion invalida. Escribe un numero del 1 al 14 (0 para salir)' -ForegroundColor Red
        }
    } while ($Suite -eq 0)
    
    Show-ModeMenu -SuiteName $suiteNames[$Suite - 1]
    
    do {
        Write-Host '  >> ' -NoNewline -ForegroundColor Cyan
        $input_mode = Read-Host
        $input_mode = $input_mode.Trim()
        
        if ($input_mode -eq "1" -or $input_mode -eq "") {
            $Complete = [switch]::new($false)
            break
        } elseif ($input_mode -eq "2") {
            $Complete = [switch]::new($true)
            break
        } else {
            Write-Host '  Opcion invalida. 1=Rapido (default), 2=Completo' -ForegroundColor Red
        }
    } while ($true)
    
    $modeLabel = if ($Complete) { "COMPLETO" } else { "RAPIDO" }
    Write-Host ""
    Write-Host "  ┌──────────────────────────────────────────┐" -ForegroundColor Green
    Write-Host ("  │  Suite: " + $suiteNames[$Suite - 1]) -ForegroundColor Green
    Write-Host "  │  Modo:  $modeLabel" -ForegroundColor Green
    Write-Host "  │  Loops: $MaxLoops" -ForegroundColor Green
    Write-Host "  └──────────────────────────────────────────┘" -ForegroundColor Green
    Write-Host ""
}

# Header (si se paso por parametro)
if ($Suite -gt 0 -and -not $BootstrapFile) {
    Write-Host ""
    Write-Host "  ==========================================" -ForegroundColor Cyan
    Write-Host "    COPILOT AUTO-LOOP v4" -ForegroundColor Cyan
    Write-Host "  ==========================================" -ForegroundColor Cyan
    Write-Host ""
}

# Limpiar log
if (Test-Path $LogFile) { Remove-Item $LogFile -Force }

# Limpiar signal anterior
if (Test-Path $NextPromptFile) {
    Remove-Item $NextPromptFile -Force
    Write-Log "Archivo de prompt anterior eliminado" "DarkGray"
}

# Construir prompt inicial
$bootstrapPrompt = ""

if ($BootstrapFile) {
    if (-not (Test-Path $BootstrapFile)) {
        Write-Log "ERROR: BootstrapFile no encontrado: $BootstrapFile" "Red"
        exit 1
    }
    $bootstrapPrompt = Get-Content $BootstrapFile -Raw -Encoding UTF8
    Write-Log "Bootstrap desde archivo: $BootstrapFile" "Yellow"
} elseif ($Suite -gt 0) {
    $modeLabel = if ($Complete) { "COMPLETO" } else { "RAPIDO (fastTest)" }
    $bootstrapPrompt = Build-BootstrapPrompt -SuiteNum $Suite -IsComplete $Complete.IsPresent
    Write-Log "Suite: $($Suite.ToString('D2')) | Modo: $modeLabel | Max loops: $MaxLoops" "Yellow"
} else {
    Write-Log "ERROR: Usa -Suite N o ejecuta sin parametros para menu interactivo" "Red"
    exit 1
}

# Countdown — la consola se cerrara despues
Write-Host ""
Write-Host "  >> Abre una conversacion NUEVA en Copilot Chat" -ForegroundColor Yellow
Write-Host "     y pon el cursor en el input del chat" -ForegroundColor Yellow
Write-Host ""
Write-Host "  La consola se cerrara automaticamente al iniciar." -ForegroundColor DarkGray
Write-Host "  El log queda en: $LogFile" -ForegroundColor DarkGray
Write-Host ""

for ($i = $CountdownSeconds; $i -gt 0; $i--) {
    Write-Host "  $i..." -ForegroundColor DarkYellow
    Start-Sleep -Seconds 1
}

# Focus VS Code
if (-not (Focus-VSCode)) {
    Write-Log "No se pudo enfocar VS Code. Abortando." "Red"
    exit 1
}
Start-Sleep -Milliseconds 500

# ============================================
# LOOP PRINCIPAL
# ============================================

$loopCount = 0
$totalPrompt = $bootstrapPrompt

while ($loopCount -lt $MaxLoops) {
    $loopCount++
    
    Write-Host ""
    Write-Host "  === LOOP $loopCount/$MaxLoops ===" -ForegroundColor Magenta

    # Enviar prompt
    Focus-VSCode | Out-Null
    Start-Sleep -Milliseconds 300

    $promptPreview = if ($totalPrompt.Length -gt 80) { $totalPrompt.Substring(0, 80) + "..." } else { $totalPrompt }
    Write-Log "Enviando: $promptPreview" "White"

    Send-ToCopilot -Text $totalPrompt
    Write-Log "Prompt enviado OK" "Green"

    # Esperar respuesta
    $result = Wait-ForNextPrompt -MaxWaitSec $MaxWaitSeconds

    switch ($result.Status) {
        "DONE" {
            Write-Log "COPILOT DIJO: DONE - Todo terminado" "Green"
            break
        }
        "TIMEOUT" {
            Write-Log "TIMEOUT - Copilot no respondio en $MaxWaitSeconds seg" "Red"
            Write-Log "Reintentando con prompt de recovery..." "Yellow"
            $totalPrompt = "Parece que no escribiste tu siguiente prompt en .copilot-next-prompt. Recuerda: al terminar cada fase, debes ejecutar en terminal: Set-Content -Path '.copilot-next-prompt' -Value 'tu siguiente prompt aqui' -Encoding UTF8. Revisa las reglas en prompts/copilot-qa-rules.md y continua donde te quedaste."
            continue
        }
        "CONTINUE" {
            Write-Log "Copilot escribio su siguiente prompt" "Cyan"
            $totalPrompt = $result.Content
            continue
        }
    }

    # Si llego aqui es DONE
    break
}

# ============================================
# RESUMEN FINAL
# ============================================

Write-Host ""
Write-Host "  ==========================================" -ForegroundColor Green
Write-Host "    AUTO-LOOP v4 TERMINADO" -ForegroundColor Green
Write-Host "    Total loops: $loopCount" -ForegroundColor Green
Write-Host "    Log: $LogFile" -ForegroundColor Green
Write-Host "  ==========================================" -ForegroundColor Green
# Cerrar la ventana de consola (dejar solo VS Code)
Start-Sleep -Seconds 2
try {
    # Si se abrio como ventana independiente (doble clic / powershell.exe), cerrar
    $myPid = $PID
    $parentId = (Get-CimInstance Win32_Process -Filter "ProcessId = $myPid" -ErrorAction SilentlyContinue).ParentProcessId
    $parentName = (Get-Process -Id $parentId -ErrorAction SilentlyContinue).ProcessName
    
    # Solo cerrar si el padre es powershell/pwsh/cmd/explorer (ventana independiente)
    # NO cerrar si el padre es Code (terminal integrado de VS Code)
    if ($parentName -and $parentName -notmatch "Code|code") {
        Stop-Process -Id $myPid -Force -ErrorAction SilentlyContinue
    }
} catch {}