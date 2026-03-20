# Copilot Auto-Loop v3: con sistema de senales + PromptFile + INFORME-aware
#
# COMO FUNCIONA:
#   1. Cada prompt le pide a Copilot que cree .copilot-signal cuando termine
#   2. El script vigila ese archivo (polling cada 2 seg)
#   3. Cuando aparece, lo borra y envia el siguiente prompt
#   4. Si el archivo contiene "DONE", el loop se detiene
#   5. NUEVO v3: -PromptFile lee un .md como prompt completo
#   6. NUEVO v3: TaskFile soporta lineas PROMPTFILE:ruta para cargar .md
#   7. NUEVO v3: ContinuePrompt analiza INFORME para decidir corregir o seguir
#
# Uso:
#   .\copilot-autoloop.ps1 -PromptFile "prompts\copilot-qa-mega-prompt.md" -AutoContinue -MaxLoops 15
#   .\copilot-autoloop.ps1 -TaskFile "prompts\copilot-qa-tasks.txt" -MaxLoops 20
#   .\copilot-autoloop.ps1 -Prompt "Revisa errores" -AutoContinue
#   .\copilot-autoloop.ps1 -AutoContinue -MaxLoops 10

param(
    [string]$Prompt,
    [string]$PromptFile,
    [string]$TaskFile,
    [switch]$AutoContinue,
    [int]$MaxLoops = 5,
    [int]$MinWaitSeconds = 15,
    [int]$MaxWaitSeconds = 600,
    [switch]$UseAgentMode,
    [string]$SignalFile = "c:\Users\mejia\Downloads\airtech-app\airtech-app\.copilot-signal"
)

$SignalSuffix = "IMPORTANTE: Cuando termines TODO tu trabajo en esta respuesta, como ULTIMO paso ejecuta en la terminal: Set-Content -Path '.copilot-signal' -Value 'DONE' si ya no hay mas trabajo, o Set-Content -Path '.copilot-signal' -Value 'CONTINUE' si hay mas tareas pendientes."

$ContinuePrompt = "Revisa el ultimo INFORME_FASE que generaste. Si el campo Decision dice DETENER_Y_CORREGIR, corrige los errores listados sin causar regresiones y vuelve a ejecutar los tests fallidos. Si dice CONTINUAR_SIGUIENTE_FASE, avanza a la siguiente fase o suite pendiente. Si dice REQUIERE_REVISION_MANUAL, detente y explica que necesita revision humana. Siempre muestra el INFORME actualizado al terminar. $SignalSuffix"

function Read-PromptFile {
    param([string]$Path)
    $resolvedPath = $Path
    if (-not [System.IO.Path]::IsPathRooted($Path)) {
        $resolvedPath = Join-Path (Get-Location) $Path
    }
    if (-not (Test-Path $resolvedPath)) {
        Write-Host "  ERROR: PromptFile no encontrado: $resolvedPath" -ForegroundColor Red
        return $null
    }
    $content = Get-Content $resolvedPath -Raw -Encoding UTF8
    Write-Host "  PromptFile cargado: $resolvedPath ($($content.Length) chars)" -ForegroundColor DarkGray
    return $content
}

Add-Type @"
using System;
using System.Runtime.InteropServices;

public class WinAPI2 {
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern int GetWindowText(IntPtr hWnd, System.Text.StringBuilder lpString, int nMaxCount);
}
"@

Add-Type -AssemblyName System.Windows.Forms

function Focus-VSCode {
    $processNames = @("Code", "Code - Insiders", "VSCode", "code")
    $hwnd = [IntPtr]::Zero

    foreach ($pname in $processNames) {
        $procs = Get-Process -Name $pname -ErrorAction SilentlyContinue
        if ($procs) {
            foreach ($p in $procs) {
                if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
                    $hwnd = $p.MainWindowHandle
                    break
                }
            }
            if ($hwnd -ne [IntPtr]::Zero) { break }
        }
    }

    if ($hwnd -eq [IntPtr]::Zero) {
        $allProcs = Get-Process | Where-Object {
            $_.MainWindowTitle -like "*Visual Studio Code*" -or
            $_.MainWindowTitle -like "*airtech*"
        }
        foreach ($p in $allProcs) {
            if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
                $hwnd = $p.MainWindowHandle
                break
            }
        }
    }

    if ($hwnd -eq [IntPtr]::Zero) {
        Write-Host "  ERROR: No se encontro VS Code" -ForegroundColor Red
        return $false
    }

    [WinAPI2]::ShowWindow($hwnd, 9) | Out-Null
    Start-Sleep -Milliseconds 300
    [WinAPI2]::SetForegroundWindow($hwnd) | Out-Null
    Start-Sleep -Milliseconds 500
    Write-Host "  VS Code enfocado" -ForegroundColor DarkGray
    return $true
}

function Send-ToCopilot {
    param([string]$Text)

    [System.Windows.Forms.SendKeys]::SendWait("^a")
    Start-Sleep -Milliseconds 100

    $prevClip = ""
    try { $prevClip = [System.Windows.Forms.Clipboard]::GetText() } catch {}
    [System.Windows.Forms.Clipboard]::SetText($Text)
    Start-Sleep -Milliseconds 100

    [System.Windows.Forms.SendKeys]::SendWait("^v")
    Start-Sleep -Milliseconds 300

    if ($prevClip) {
        try { [System.Windows.Forms.Clipboard]::SetText($prevClip) } catch {}
    }

    [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
}

function Wait-ForSignal {
    param([int]$MaxWaitSec = 600)

    if (Test-Path $SignalFile) {
        Remove-Item $SignalFile -Force
    }

    Write-Host "  Esperando senal (.copilot-signal)..." -ForegroundColor Cyan -NoNewline

    Start-Sleep -Seconds $MinWaitSeconds
    $elapsed = $MinWaitSeconds

    while ($elapsed -lt $MaxWaitSec) {
        if (Test-Path $SignalFile) {
            $content = (Get-Content $SignalFile -Raw).Trim()
            Remove-Item $SignalFile -Force
            Write-Host " SENAL recibida ($elapsed seg)" -ForegroundColor Green

            if ($content -like "*DONE*") {
                Write-Host "  >> DONE - no hay mas trabajo" -ForegroundColor Yellow
                return "DONE"
            } else {
                Write-Host "  >> CONTINUE - hay mas trabajo" -ForegroundColor Cyan
                return "CONTINUE"
            }
        }

        Start-Sleep -Seconds 2
        $elapsed += 2
        if ($elapsed % 10 -eq 0) {
            Write-Host "." -NoNewline
        }
    }

    Write-Host " TIMEOUT ($MaxWaitSec seg)" -ForegroundColor Red
    return "TIMEOUT"
}

# ============================================
# MAIN
# ============================================

Write-Host ""
Write-Host "  ========================================" -ForegroundColor Cyan
Write-Host "    COPILOT AUTO-LOOP v3" -ForegroundColor Cyan
Write-Host "    Con senales + PromptFile + INFORME" -ForegroundColor Cyan
Write-Host "  ========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Senal: $SignalFile" -ForegroundColor DarkGray

if (Test-Path $SignalFile) {
    Remove-Item $SignalFile -Force
    Write-Host "  (senal anterior eliminada)" -ForegroundColor DarkGray
}

$tasks = @()

if ($TaskFile -and (Test-Path $TaskFile)) {
    $rawLines = Get-Content $TaskFile | Where-Object { $_.Trim() -ne "" -and -not $_.StartsWith("#") }
    foreach ($line in $rawLines) {
        if ($line -match "^PROMPTFILE:(.+)$") {
            $pfPath = $Matches[1].Trim()
            $pfContent = Read-PromptFile -Path $pfPath
            if ($pfContent) {
                $tasks += "$pfContent`n`n$SignalSuffix"
            } else {
                Write-Host "  WARN: Saltando linea PROMPTFILE invalida: $pfPath" -ForegroundColor Yellow
            }
        } else {
            $tasks += "$line $SignalSuffix"
        }
    }
    Write-Host "Modo: TASK FILE ($($tasks.Count) tareas)" -ForegroundColor Yellow
} elseif ($PromptFile) {
    $pfContent = Read-PromptFile -Path $PromptFile
    if (-not $pfContent) { exit 1 }
    $tasks = @("$pfContent`n`n$SignalSuffix")
    if ($AutoContinue) {
        Write-Host "Modo: PROMPT FILE + AUTO-CONTINUE (max $MaxLoops loops)" -ForegroundColor Yellow
    } else {
        Write-Host "Modo: PROMPT FILE UNICO" -ForegroundColor Yellow
    }
} elseif ($Prompt) {
    $tasks = @("$Prompt $SignalSuffix")
    if ($AutoContinue) {
        Write-Host "Modo: PROMPT + AUTO-CONTINUE (max $MaxLoops loops)" -ForegroundColor Yellow
    } else {
        Write-Host "Modo: PROMPT UNICO" -ForegroundColor Yellow
    }
} elseif ($AutoContinue) {
    $tasks = @($ContinuePrompt)
    Write-Host "Modo: AUTO-CONTINUE (max $MaxLoops loops)" -ForegroundColor Yellow
} else {
    Write-Host "ERROR: Usa -Prompt, -PromptFile, -TaskFile, o -AutoContinue" -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host ">> Haz clic en el INPUT del chat de Copilot ahora!" -ForegroundColor Yellow
Write-Host "   (el chat que ya tienes abierto, NO abras uno nuevo)" -ForegroundColor Yellow
Write-Host ""

for ($countdown = 5; $countdown -gt 0; $countdown--) {
    Write-Host "  $countdown..." -ForegroundColor DarkYellow
    Start-Sleep -Seconds 1
}

if (-not (Focus-VSCode)) {
    exit 1
}
Start-Sleep -Milliseconds 500

$loopCount = 0
$stopped = $false

foreach ($task in $tasks) {
    if ($stopped) { break }
    $loopCount++

    Write-Host ""
    Write-Host "=== LOOP $loopCount ===" -ForegroundColor Magenta
    Write-Host "  Enviando prompt..." -ForegroundColor White

    Focus-VSCode | Out-Null
    Start-Sleep -Milliseconds 300

    Send-ToCopilot -Text $task
    Write-Host "  Prompt enviado OK" -ForegroundColor Green

    $result = Wait-ForSignal -MaxWaitSec $MaxWaitSeconds

    $timestamp = Get-Date -Format "HH:mm:ss"
    Write-Host "  [$timestamp] Resultado: $result" -ForegroundColor DarkGreen

    if ($result -eq "DONE" -or $result -eq "TIMEOUT") {
        $stopped = $true
    }
}

if ($AutoContinue -and -not $stopped) {
    for ($i = $loopCount + 1; $i -le $MaxLoops; $i++) {
        Write-Host ""
        Write-Host "=== AUTO-CONTINUE $i/$MaxLoops ===" -ForegroundColor Magenta

        Focus-VSCode | Out-Null
        Start-Sleep -Milliseconds 300

        Send-ToCopilot -Text $ContinuePrompt
        Write-Host "  Prompt enviado OK" -ForegroundColor Green

        $result = Wait-ForSignal -MaxWaitSec $MaxWaitSeconds
        $loopCount = $i

        $timestamp = Get-Date -Format "HH:mm:ss"
        Write-Host "  [$timestamp] Resultado: $result" -ForegroundColor DarkGreen

        if ($result -eq "DONE") {
            Write-Host "  Todo completo!" -ForegroundColor Green
            break
        } elseif ($result -eq "TIMEOUT") {
            Write-Host "  TIMEOUT - deteniendo" -ForegroundColor Red
            break
        }
    }
}

Write-Host ""
Write-Host "  ========================================" -ForegroundColor Green
Write-Host "    AUTO-LOOP v3 TERMINADO" -ForegroundColor Green
Write-Host "    Total loops: $loopCount" -ForegroundColor Green
Write-Host "  ========================================" -ForegroundColor Green
