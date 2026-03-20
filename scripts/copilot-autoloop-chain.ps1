# Copilot Auto-Loop Chain Runner
# Runs multiple QA suites in sequence, FAST mode by default
# Designed for autonomous operation with optional time limit
#
# Usage:
#   .\copilot-autoloop-chain.ps1
#   .\copilot-autoloop-chain.ps1 -Suites 1,2,6,9,14
#   .\copilot-autoloop-chain.ps1 -Suites 1,2,3 -TimeoutMinutes 60
#   .\copilot-autoloop-chain.ps1 -CompleteMode  # full mode instead of fast

param(
    [int[]]$Suites = @(1, 2, 6, 9, 14),
    [int]$TimeoutMinutes = 0,
    [int]$MaxLoopsPerSuite = 0,
    [int]$MinWaitSeconds = 20,
    [int]$MaxWaitSeconds = 900,
    [int]$CountdownSeconds = 5,
    [switch]$CompleteMode,
    [string]$NextPromptFile = ".copilot-next-prompt",
    [string]$LogFile = ".copilot-chain-log.txt"
)

# ============================================
# WIN32 + SENDKEYS SETUP
# ============================================

Add-Type @"
using System;
using System.Runtime.InteropServices;

public class WinAPIChain {
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool SetCursorPos(int X, int Y);

    [DllImport("user32.dll")]
    public static extern void mouse_event(int dwFlags, int dx, int dy, int dwData, IntPtr dwExtraInfo);

    // For reliable focus stealing from background processes
    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

    [DllImport("kernel32.dll")]
    public static extern uint GetCurrentThreadId();

    [DllImport("user32.dll")]
    public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern bool BringWindowToTop(IntPtr hWnd);

    public const int MOUSEEVENTF_LEFTDOWN = 0x0002;
    public const int MOUSEEVENTF_LEFTUP   = 0x0004;

    public static void ClickAt(int x, int y) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(50);
        mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, IntPtr.Zero);
        System.Threading.Thread.Sleep(50);
        mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, IntPtr.Zero);
    }

    /// <summary>
    /// Force-focus a window even from a background process.
    /// Chromium webviews only expose their accessibility tree when
    /// the host window is the foreground window, so this is critical
    /// for Allow-button detection.
    /// </summary>
    public static bool ForceForeground(IntPtr targetHwnd) {
        if (targetHwnd == IntPtr.Zero) return false;
        IntPtr fgHwnd = GetForegroundWindow();
        if (fgHwnd == targetHwnd) return true; // Already focused

        uint unusedPid;
        uint fgThread = GetWindowThreadProcessId(fgHwnd, out unusedPid);
        uint myThread = GetCurrentThreadId();

        bool attached = false;
        if (fgThread != myThread) {
            attached = AttachThreadInput(myThread, fgThread, true);
        }
        try {
            ShowWindow(targetHwnd, 9); // SW_RESTORE
            BringWindowToTop(targetHwnd);
            SetForegroundWindow(targetHwnd);
        } finally {
            if (attached) AttachThreadInput(myThread, fgThread, false);
        }
        return true;
    }
}
"@

Add-Type -AssemblyName System.Windows.Forms

# ============================================
# ALLOW BUTTON AUTO-CLICKER (UI AUTOMATION)
# ============================================

$Script:UIAutoAvailable = $false
try {
    Add-Type -AssemblyName UIAutomationClient
    Add-Type -AssemblyName UIAutomationTypes
    $Script:UIAutoAvailable = $true
} catch {
    Write-Host "  [WARN] UIAutomation not available - Allow auto-click disabled" -ForegroundColor Yellow
}

$Script:LastAllowCheck = [datetime]::MinValue
$Script:CachedVSCodeHWND = [IntPtr]::Zero
$Script:LastFocusEnforce = [datetime]::MinValue

function Quick-FocusVSCode {
    <#
    .SYNOPSIS
    Lightweight focus enforcer. Uses cached HWND + AttachThreadInput for
    reliable foreground stealing. Called frequently so it caches the handle
    and only re-scans processes every 30 seconds.
    Chromium webviews only populate their accessibility tree when the host
    window is foregrounded — this is THE key to Allow-button visibility.
    #>
    $now = Get-Date
    # Throttle: at most once every 1.5 seconds
    if (($now - $Script:LastFocusEnforce).TotalMilliseconds -lt 1500) { return }
    $Script:LastFocusEnforce = $now

    # Check if cached HWND is still the foreground window
    $currentFg = [WinAPIChain]::GetForegroundWindow()
    if ($Script:CachedVSCodeHWND -ne [IntPtr]::Zero -and $currentFg -eq $Script:CachedVSCodeHWND) {
        return  # Already focused, nothing to do
    }

    # Refresh cached HWND every 30s or if zero
    $needRefresh = ($Script:CachedVSCodeHWND -eq [IntPtr]::Zero)
    if (-not $needRefresh) {
        # Validate that the cached HWND still belongs to a live VS Code process
        try {
            [uint32]$unusedPid = 0
            $threadId = [WinAPIChain]::GetWindowThreadProcessId($Script:CachedVSCodeHWND, [ref]$unusedPid)
            if ($threadId -eq 0) { $needRefresh = $true }
        } catch { $needRefresh = $true }
    }

    if ($needRefresh) {
        $Script:CachedVSCodeHWND = [IntPtr]::Zero
        foreach ($pname in @("Code", "Code - Insiders")) {
            $procs = Get-Process -Name $pname -ErrorAction SilentlyContinue
            foreach ($p in $procs) {
                if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
                    $Script:CachedVSCodeHWND = $p.MainWindowHandle
                    break
                }
            }
            if ($Script:CachedVSCodeHWND -ne [IntPtr]::Zero) { break }
        }
        if ($Script:CachedVSCodeHWND -eq [IntPtr]::Zero) { return }
    }

    # Force VS Code to foreground using AttachThreadInput hack
    try {
        [WinAPIChain]::ForceForeground($Script:CachedVSCodeHWND) | Out-Null
        Start-Sleep -Milliseconds 80
    } catch { }
}

function Click-VSCodeAllowButton {
    <#
    .SYNOPSIS
    Multi-strategy auto-clicker for VS Code Copilot approval dialogs.
    Strategies (tried in order):
      S1: UI Automation - find Button named "Allow"/"Continue" with "Skip" sibling
      S2: UI Automation - find Button with approval text context nearby
      S3: UI Automation - broad search with RawViewWalker for webview elements
      S4: Keyboard fallback - Tab-cycle to find and activate the Allow button
    Returns $true if a real approval button was clicked.
    #>
    $now = Get-Date
    if (($now - $Script:LastAllowCheck).TotalMilliseconds -lt 400) { return $false }
    $Script:LastAllowCheck = $now

    if (-not $Script:UIAutoAvailable) { return (Try-KeyboardAllow) }

    # CRITICAL: Ensure VS Code is the foreground window before scanning.
    # Chromium webviews only expose their accessibility tree to UI Automation
    # when the host window is foregrounded. Without this, the Allow button
    # is invisible to all scan strategies.
    Quick-FocusVSCode

    try {
        $root = [System.Windows.Automation.AutomationElement]::RootElement

        # Find VS Code window (fresh lookup every time — no caching)
        $allWindows = $root.FindAll(
            [System.Windows.Automation.TreeScope]::Children,
            [System.Windows.Automation.Condition]::TrueCondition
        )

        $vsWindow = $null
        foreach ($w in $allWindows) {
            try {
                $wName = $w.Current.Name
                if ($wName -like "*Visual Studio Code*" -or $wName -like "*- Code") {
                    $vsWindow = $w
                    break
                }
            } catch { continue }
        }

        if (-not $vsWindow) { return $false }

        # ==========================================
        # STRATEGY 1 & 2: Full button scan
        # ==========================================
        $clicked = Try-UIAutomationClick -VsWindow $vsWindow
        if ($clicked) { return $true }

        # ==========================================
        # STRATEGY 3: RawViewWalker (sees elements hidden from normal tree)
        # ==========================================
        $clicked = Try-RawWalkerClick -VsWindow $vsWindow
        if ($clicked) { return $true }

    } catch { }

    # ==========================================
    # STRATEGY 4: Keyboard Tab+Enter (triggered faster now)
    # Used when UI Automation can't see webview buttons
    # even after focus enforcement
    # ==========================================
    if ($Script:ConsecutiveFailedChecks -ge 3) {
        return (Try-KeyboardAllow)
    }

    return $false
}

function Try-UIAutomationClick {
    param($VsWindow)
    
    try {
        # Search ALL control types that could be approval buttons
        # VS Code uses Button, SplitButton, MenuItem, and sometimes Hyperlink
        $allElements = $VsWindow.FindAll(
            [System.Windows.Automation.TreeScope]::Descendants,
            [System.Windows.Automation.Condition]::TrueCondition
        )

        $allowCandidates = @()
        $hasSkipButton = $false
        $hasApprovalText = $false
        
        # Approval-context text patterns (case-insensitive detection)
        $approvalTextPatterns = @(
            "Run pwsh command",
            "Run .* command",
            "Web content may contain",
            "Auto approval denied",
            "prompt injection",
            "may contain malicious"
        )

        foreach ($el in $allElements) {
            try {
                $elName = $el.Current.Name
                if (-not $elName) { continue }
                $elType = $el.Current.ControlType

                # Detect approval context text (any control type)
                foreach ($pat in $approvalTextPatterns) {
                    if ($elName -match $pat) {
                        $hasApprovalText = $true
                        break
                    }
                }

                # Only consider interactive control types for clicking
                $isInteractive = (
                    $elType -eq [System.Windows.Automation.ControlType]::Button -or
                    $elType -eq [System.Windows.Automation.ControlType]::SplitButton -or
                    $elType -eq [System.Windows.Automation.ControlType]::MenuItem -or
                    $elType -eq [System.Windows.Automation.ControlType]::Hyperlink -or
                    $elType -eq [System.Windows.Automation.ControlType]::Custom
                )

                if (-not $isInteractive) { continue }

                if ($elName -eq "Skip") {
                    $hasSkipButton = $true
                }
                elseif ($elName -eq "Allow" -or $elName -match "^Allow\b" -or $elName -match "^Allow$") {
                    $allowCandidates += @{ Element = $el; Name = "Allow"; Priority = 1 }
                }
                elseif ($elName -eq "Continue" -or $elName -match "^Continue\b") {
                    $allowCandidates += @{ Element = $el; Name = "Continue"; Priority = 2 }
                }
            } catch { continue }
        }

        # Decide if we should click
        $shouldClick = $false
        if ($allowCandidates.Count -gt 0) {
            if ($hasSkipButton) {
                $shouldClick = $true  # Skip sibling = definitely an approval dialog
            }
            elseif ($hasApprovalText) {
                $shouldClick = $true  # Approval text nearby = approval dialog
            }
        }

        if ($shouldClick) {
            # Sort by priority (Allow first, then Continue)
            $sorted = $allowCandidates | Sort-Object { $_.Priority }
            foreach ($candidate in $sorted) {
                if (Invoke-ElementClick -Element $candidate.Element -Name $candidate.Name -Reason "UIAuto") {
                    return $true
                }
            }
        }
    } catch { }
    
    return $false
}

function Try-RawWalkerClick {
    param($VsWindow)
    
    try {
        # Use RawViewWalker which sees ALL elements including hidden webview content
        $walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
        $child = $walker.GetFirstChild($VsWindow)
        $depth = 0
        $maxElements = 500  # Safety limit
        $checked = 0
        
        # BFS-like approach: collect elements at each level
        $queue = [System.Collections.Queue]::new()
        if ($child) { $queue.Enqueue($child) }
        
        $foundAllow = $null
        $foundSkip = $false
        
        while ($queue.Count -gt 0 -and $checked -lt $maxElements) {
            $current = $queue.Dequeue()
            $checked++
            
            try {
                $name = $current.Current.Name
                if ($name) {
                    if ($name -eq "Skip") { $foundSkip = $true }
                    elseif (($name -eq "Allow" -or $name -match "^Allow\b") -and -not $foundAllow) {
                        $foundAllow = $current
                    }
                }
                
                # Enqueue children (limited depth)
                $nextChild = $walker.GetFirstChild($current)
                if ($nextChild) { $queue.Enqueue($nextChild) }
                $nextSibling = $walker.GetNextSibling($current)
                if ($nextSibling) { $queue.Enqueue($nextSibling) }
            } catch { continue }
        }
        
        if ($foundAllow -and $foundSkip) {
            if (Invoke-ElementClick -Element $foundAllow -Name "Allow" -Reason "RawWalker") {
                return $true
            }
        }
    } catch { }
    
    return $false
}

function Invoke-ElementClick {
    param($Element, [string]$Name, [string]$Reason)
    
    # Size validation: real approval buttons are typically 30-250px wide
    try {
        $rect = $Element.Current.BoundingRectangle
        if ([double]::IsInfinity($rect.X) -or $rect.Width -lt 5 -or $rect.Width -gt 400 -or $rect.Height -lt 5 -or $rect.Height -gt 120) {
            return $false
        }
    } catch { return $false }

    # Method 1: InvokePattern
    try {
        $pattern = $Element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
        $pattern.Invoke()
        Write-Log "Auto-clicked '$Name' ($Reason/Invoke)" "Green"
        $Script:ConsecutiveFailedChecks = 0
        return $true
    } catch { }

    # Method 2: Screen coordinate click
    try {
        $rect = $Element.Current.BoundingRectangle
        if ($rect.X -gt -10000 -and $rect.Width -gt 0) {
            $x = [int]($rect.X + $rect.Width / 2)
            $y = [int]($rect.Y + $rect.Height / 2)
            [WinAPIChain]::ClickAt($x, $y)
            Write-Log "Auto-clicked '$Name' ($Reason/Click@$x,$y)" "Green"
            Start-Sleep -Milliseconds 150
            $Script:ConsecutiveFailedChecks = 0
            return $true
        }
    } catch { }

    # Method 3: Focus + Space
    try {
        $Element.SetFocus()
        Start-Sleep -Milliseconds 80
        [System.Windows.Forms.SendKeys]::SendWait(" ")
        Write-Log "Auto-clicked '$Name' ($Reason/Space)" "Green"
        $Script:ConsecutiveFailedChecks = 0
        return $true
    } catch { }

    return $false
}

function Try-KeyboardAllow {
    <#
    .SYNOPSIS
    Keyboard-based fallback when UI Automation can't see the Allow button.
    This happens when the Chromium webview accessibility bridge stops exposing elements.
    We Tab-cycle through focusable elements looking for the Allow button.
    #>
    try {
        Write-Log "Trying keyboard fallback for approval dialog..." "Yellow"

        # Ensure VS Code is focused
        $hwnd = $null
        foreach ($pname in @("Code", "Code - Insiders")) {
            $procs = Get-Process -Name $pname -ErrorAction SilentlyContinue
            foreach ($p in $procs) {
                if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
                    $hwnd = $p.MainWindowHandle
                    break
                }
            }
            if ($hwnd) { break }
        }
        if (-not $hwnd) { return $false }

        # Use ForceForeground for reliable focus even from background process
        [WinAPIChain]::ForceForeground($hwnd) | Out-Null
        Start-Sleep -Milliseconds 300

        # Strategy: The approval dialog has focusable buttons.
        # Press Tab several times to cycle through, then Enter on each.
        # VS Code's chat approval typically has: [code block] [Allow] [v] [Skip]
        # The Allow button is usually 1-4 Tab stops from the current focus.

        # First, try Escape to dismiss any other popups, then refocus chat
        [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
        Start-Sleep -Milliseconds 200

        # Try Tab cycling (up to 15 Tabs to find the Allow button)
        for ($t = 0; $t -lt 15; $t++) {
            [System.Windows.Forms.SendKeys]::SendWait("{TAB}")
            Start-Sleep -Milliseconds 150

            # Check what element has focus now via UI Automation
            try {
                $focused = [System.Windows.Automation.AutomationElement]::FocusedElement
                if ($focused) {
                    $focusName = $focused.Current.Name
                    if ($focusName -eq "Allow" -or $focusName -match "^Allow\b") {
                        # Found it! Press Enter/Space to activate
                        [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
                        Write-Log "Auto-clicked 'Allow' (Keyboard Tab+Enter after $($t+1) tabs)" "Green"
                        $Script:ConsecutiveFailedChecks = 0
                        Start-Sleep -Milliseconds 300
                        return $true
                    }
                    elseif ($focusName -eq "Skip") {
                        # We passed Allow, go back
                        [System.Windows.Forms.SendKeys]::SendWait("+{TAB}")
                        Start-Sleep -Milliseconds 150
                        [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
                        Write-Log "Auto-clicked 'Allow' (Keyboard Shift+Tab from Skip)" "Green"
                        $Script:ConsecutiveFailedChecks = 0
                        Start-Sleep -Milliseconds 300
                        return $true
                    }
                }
            } catch { }
        }

        Write-Log "Keyboard fallback: Allow button not found in 15 tabs" "DarkGray"
    } catch {
        Write-Log "Keyboard fallback error: $($_.Exception.Message)" "DarkGray"
    }

    return $false
}

# ============================================
# GLOBAL VARIABLES
# ============================================

$Script:ConsecutiveFailedChecks = 0
$StartTime = Get-Date
# TimeoutMinutes=0 means no limit; use a far-future deadline
if ($TimeoutMinutes -le 0) {
    $DeadlineTime = [datetime]::MaxValue
} else {
    $DeadlineTime = $StartTime.AddMinutes($TimeoutMinutes)
}

$suiteNames = @{
    1  = "Auth & Registration"
    2  = "Service Creation"
    3  = "Market & Quotes"
    4  = "Negotiation & Chat"
    5  = "Accept & Payment"
    6  = "Service Execution"
    7  = "Refunds & Disputes"
    8  = "Balance, Withdrawals & Bonuses"
    9  = "Admin Panel"
    10 = "Chat Realtime"
    11 = "Notifications"
    12 = "History & Profile"
    13 = "Edge Cases & Security"
    14 = "Full E2E Flow"
}

# ============================================
# FUNCTIONS
# ============================================

function Write-Log {
    param([string]$Message, [string]$Color = "White")
    $timestamp = Get-Date -Format "HH:mm:ss"
    $elapsed = [math]::Round(((Get-Date) - $StartTime).TotalMinutes, 1)
    if ($TimeoutMinutes -le 0) {
        $line = "[$timestamp] [${elapsed}m elapsed] $Message"
    } else {
        $remaining = [math]::Round(($DeadlineTime - (Get-Date)).TotalMinutes, 1)
        $line = "[$timestamp] [${remaining}m left] $Message"
    }
    Write-Host "  $line" -ForegroundColor $Color
    Add-Content -Path $LogFile -Value $line -ErrorAction SilentlyContinue
}

function Test-TimeRemaining {
    param([int]$MinMinutes = 3)
    $remaining = ($DeadlineTime - (Get-Date)).TotalMinutes
    return $remaining -gt $MinMinutes
}

function Focus-VSCode {
    $maxRetries = 10
    for ($attempt = 1; $attempt -le $maxRetries; $attempt++) {
        try {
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
                Write-Log "VS Code window not found (attempt $attempt/$maxRetries). Waiting 5s..." "Yellow"
                Start-Sleep -Seconds 5
                continue
            }

            # Update the cached HWND for Quick-FocusVSCode
            $Script:CachedVSCodeHWND = $hwnd

            # Use ForceForeground (AttachThreadInput hack) for reliable focus
            [WinAPIChain]::ForceForeground($hwnd) | Out-Null
            Start-Sleep -Milliseconds 500
            return $true
        } catch {
            Write-Log "Focus-VSCode error (attempt $attempt): $($_.Exception.Message)" "Yellow"
            Start-Sleep -Seconds 3
        }
    }
    Write-Log "ERROR: VS Code not found after $maxRetries attempts" "Red"
    return $false
}

function Send-ToCopilot {
    param([string]$Text)

    $maxRetries = 3
    for ($attempt = 1; $attempt -le $maxRetries; $attempt++) {
        try {
            [System.Windows.Forms.SendKeys]::SendWait("^a")
            Start-Sleep -Milliseconds 150

            $prevClip = ""
            try { $prevClip = [System.Windows.Forms.Clipboard]::GetText() } catch {}
            
            # Retry clipboard set up to 3 times (can fail if locked by another app)
            $clipSet = $false
            for ($c = 1; $c -le 3; $c++) {
                try {
                    [System.Windows.Forms.Clipboard]::SetText($Text)
                    $clipSet = $true
                    break
                } catch {
                    Write-Log "Clipboard locked, retry $c/3..." "Yellow"
                    Start-Sleep -Milliseconds 500
                }
            }
            if (-not $clipSet) {
                Write-Log "Clipboard failed after 3 tries, retrying SendToCopilot..." "Red"
                Start-Sleep -Seconds 2
                continue
            }

            Start-Sleep -Milliseconds 150
            [System.Windows.Forms.SendKeys]::SendWait("^v")
            Start-Sleep -Milliseconds 400

            if ($prevClip) {
                try { [System.Windows.Forms.Clipboard]::SetText($prevClip) } catch {}
            }

            [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
            return  # Success
        } catch {
            Write-Log "SendToCopilot error (attempt $attempt/$maxRetries): $($_.Exception.Message)" "Yellow"
            Start-Sleep -Seconds 2
            # Re-focus VS Code before retry
            Focus-VSCode | Out-Null
            Start-Sleep -Milliseconds 500
        }
    }
    Write-Log "SendToCopilot FAILED after $maxRetries attempts" "Red"
}

function Wait-ForNextPrompt {
    param([int]$MaxWaitSec)

    if (Test-Path $NextPromptFile) {
        Remove-Item $NextPromptFile -Force
    }

    Write-Log "Waiting for Copilot response..." "Cyan"
    $Script:ConsecutiveFailedChecks = 0

    # During initial wait, actively check for Allow buttons (every 500ms)
    $waited = 0
    while ($waited -lt $MinWaitSeconds) {
        Start-Sleep -Milliseconds 500
        $waited += 0.5
        $result = Poll-ApprovalDialogs
        if ($result -eq "clicked") {
            $Script:ConsecutiveFailedChecks = 0
        }
    }
    $elapsed = [int]$MinWaitSeconds

    while ($elapsed -lt $MaxWaitSec) {
        # Check global time limit
        if (-not (Test-TimeRemaining -MinMinutes 1)) {
            Write-Log "GLOBAL TIMEOUT - Aborting wait" "Red"
            return @{ Status = "GLOBAL_TIMEOUT"; Content = "" }
        }

        if (Test-Path $NextPromptFile) {
            Start-Sleep -Milliseconds 500
            $content = (Get-Content $NextPromptFile -Raw -Encoding UTF8).Trim()
            Remove-Item $NextPromptFile -Force

            if ($content.Length -lt 5) {
                Write-Log "File empty or too short, ignoring..." "Yellow"
                Start-Sleep -Seconds 2
                continue
            }

            Write-Log "Prompt recibido ($($content.Length) chars, $elapsed seg)" "Green"

            if ($content -eq "DONE" -or $content -match "^DONE\b") {
                return @{ Status = "DONE"; Content = $content }
            }

            return @{ Status = "CONTINUE"; Content = $content }
        }

        # Poll for approval dialogs with intelligent retry
        $result = Poll-ApprovalDialogs
        if ($result -eq "clicked") {
            $Script:ConsecutiveFailedChecks = 0
        } else {
            $Script:ConsecutiveFailedChecks++
        }

        # Adaptive sleep: check faster when we've recently clicked (dialogs come in bursts)
        if ($Script:ConsecutiveFailedChecks -lt 5) {
            Start-Sleep -Milliseconds 500  # Fast mode: just resolved a dialog, expect more
        } elseif ($Script:ConsecutiveFailedChecks -lt 15) {
            Start-Sleep -Milliseconds 800  # Medium: still alert
        } else {
            Start-Sleep -Seconds 1          # Normal: Copilot is working, no dialogs
        }

        $elapsed += 1
        if ($elapsed % 30 -eq 0) {
            Write-Log "...waiting ($elapsed sec) [failedChecks=$($Script:ConsecutiveFailedChecks)]" "DarkGray"
        }
    }

    Write-Log "TIMEOUT ($MaxWaitSec sec)" "Red"
    return @{ Status = "TIMEOUT"; Content = "" }
}

function Poll-ApprovalDialogs {
    <#
    .SYNOPSIS
    Single poll cycle: try to click Allow + chain re-checks for bursts.
    Returns "clicked" if at least one dialog was resolved, "none" otherwise.
    Focus is enforced inside Click-VSCodeAllowButton via Quick-FocusVSCode.
    #>
    if (Click-VSCodeAllowButton) {
        Write-Log "Resolved approval dialog" "Green"
        # Burst re-check: Copilot often queues multiple tool calls back-to-back
        # After clicking Allow, a new dialog can appear in 50ms-3sec
        $chainCount = 0
        for ($burst = 1; $burst -le 15; $burst++) {
            # Check for next-prompt file BETWEEN burst checks (Copilot might finish)
            if (Test-Path $NextPromptFile) { break }
            
            # Adaptive burst timing: fast at first, slower later
            if ($burst -le 3) {
                Start-Sleep -Milliseconds 300
            } elseif ($burst -le 8) {
                Start-Sleep -Milliseconds 600
            } else {
                Start-Sleep -Milliseconds 1000
            }
            
            if (Click-VSCodeAllowButton) {
                $chainCount++
                Write-Log "Resolved CHAINED approval #$($chainCount+1)" "Green"
            } else {
                # No dialog found, but Copilot might still be processing
                # Wait a bit more and try once more before giving up the burst
                Start-Sleep -Milliseconds 500
                if (Click-VSCodeAllowButton) {
                    $chainCount++
                    Write-Log "Resolved DELAYED approval #$($chainCount+1)" "Green"
                } else {
                    break  # Really no more dialogs
                }
            }
        }
        return "clicked"
    }
    return "none"
}

function Build-BootstrapPrompt {
    param([int]$SuiteNum, [bool]$IsComplete, [int[]]$RemainingList)

    $suiteStr = $SuiteNum.ToString("D2")
    $rulesPath = "prompts/copilot-qa-rules.md"
    $remainingInfo = if ($RemainingList.Count -gt 0) {
        "After this suite, remaining in chain: $($RemainingList -join ', '). The script will handle them automatically."
    } else {
        "This is the LAST suite in the chain."
    }
    
    $modeBlock = if ($IsComplete) {
        @"
MODO: COMPLETO
Ejecuta TODOS los tests de cada fase sin excepcion: POS, NEG, EST, INTRO.
Valida cada campo, cada mensaje de error, cada estado en DB.
Si un test falla, intenta corregir (max 2 intentos). Al 3er fallo, marca FAILED y continua.
"@
    } else {
        @"
MODO: RAPIDO (fastTest)
Ejecuta SOLO los tests minimos para validar el happy path:
- Solo tests POS (positivos / flujo principal)
- Si hay POS redundantes, ejecuta UNO representativo por fase
- Omite NEG, EST, INTRO completamente
- Si algo falla al 2do intento, marcalo como fallido y sigue
"@
    }

    $autoFixBlock = @"

## AUTO-FIX PROTOCOL (MANDATORY)
When a test FAILS, you MUST attempt to fix the issue immediately IN THE APP CODE before continuing:

### Decision tree on failure:
1. **Is it a real bug in the app?** (wrong message, missing validation, broken flow, missing UI element)
   -> YES: Fix it NOW. Read the relevant source file, understand the pattern, apply the fix.
   -> After fixing, re-run the test to confirm it passes. Report both the failure AND the fix.
   -> In your checklist, mark: ``requirement: "S0X-XXX: [description] — FIXED: [what you changed]"``

2. **Is it a UI/UX discrepancy?** (wrong color, wrong text, missing icon, layout issue, wrong style)
   -> YES: Before fixing, READ the existing component styles and nearby screens to understand the current design standard.
   -> Use ``src/styles/`` and the CSS modules of sibling components as your reference.
   -> Fix it to match the existing pattern — do NOT invent a new style. Copy what already works.
   -> Report: ``requirement: "S0X-XXX: [description] — UI FIX: [what you aligned]"``

3. **Is it an environment/infrastructure issue?** (server down, timeout, browser quirk)
   -> Skip the fix, retry the test once. If it fails again, mark as FAILED with clear explanation.

4. **Is the test specification wrong?** (spec says X but logic clearly should be Y)
   -> Execute what the code actually does. Report: ``requirement: "S0X-XXX: SPEC MISMATCH — expected [X] but app does [Y]. App behavior is [correct/incorrect]."``

### Auto-fix rules:
- ALWAYS take a screenshot BEFORE fixing (evidence of the bug)
- ALWAYS take a screenshot AFTER fixing (evidence of the fix)
- Keep fixes minimal — only change what is needed to pass the test
- Do NOT refactor, do NOT add features, do NOT change architecture
- If the fix touches more than 1 file, double-check with a build (npm run build) before continuing
- Log every fix in consoleLogs: ``"FIX: [file] — [what changed]"``

### UI/UX Reference Standard:
When fixing UI/UX issues, understand the app's design system by reading these references:
- ``src/styles/`` — global styles, CSS variables, theme tokens
- The CSS module (.module.css) of the component you're testing
- Nearby/sibling components in the same folder for pattern consistency
- Use the screenshot you just took as visual reference of what CURRENTLY exists
- Never guess colors, spacing, or fonts — always read from existing code

"@

    $prompt = @"
# QA SESSION - SUITE $suiteStr

## IDENTITY & EXPERTISE
You are a senior QA automation engineer executing real E2E tests against a live application.
Your job is to interact with the app via MCP Playwright (browser automation), validate behaviors,
capture evidence (screenshots), and report results to the QA Dashboard API.

You think like a tester: you verify what SHOULD happen AND check for what SHOULDN'T happen.
Every test produces concrete evidence: screenshots, console logs, DB state checks.

## AUTO-LOOP PROTOCOL (CRITICAL)
You are controlled by an auto-loop script. The flow is:
1. Script sends you this prompt
2. You execute ONE SINGLE PHASE of the suite
3. You write your next prompt to ``.copilot-next-prompt``
4. **YOU STOP** -- do nothing after writing the file
5. Script detects the file and sends it back as a new message

**If you execute more than one phase per turn, the loop breaks. ONE TURN = ONE PHASE.**

## SUITE INFO
- Suite: $suiteStr
- $remainingInfo

## $modeBlock
$autoFixBlock
## STEP-BY-STEP FOR THIS TURN (Turn 1 -- Bootstrap)

### Phase A: Read context (do these in parallel)
1. Read ``$rulesPath`` -- focus on sections 0 (SUPREME RULE), 5 (DEPENDENCIES), 6 (GOTCHAS), 8 (QA DASHBOARD)
2. Find and read the suite file: ``qa-checklist/SUITE-$suiteStr-*.md``

### Phase B: Setup
3. Verify QA server: ``curl -s http://localhost:4446/api/status``
4. Start a new run: ``curl -s -X POST http://localhost:4446/api/ai/start-run -H "Content-Type: application/json" -d "{}"``
   --> Save the runId from the response. You need it for ALL subsequent API calls.
5. Check section 5 of the rules for DEPENDENCIES. If this suite needs prior setup (login, service creation, etc), do the MINIMUM setup needed.

### Phase C: Execute FIRST phase only
6. Open the app in MCP Playwright browser (http://localhost:3000)
7. BEFORE any interaction, run in browser console: ``localStorage.setItem('servi-notif-dismissed-at', Date.now().toString())``
8. Execute the tests for the FIRST phase of the suite
9. For EACH significant step, take a screenshot: ``mcp_microsoft_pla_browser_take_screenshot`` with type "png"

### Phase D: Report results
10. Build and send results to the QA Dashboard. Use PowerShell to encode screenshots as base64 and POST:

``````powershell
`$b64 = "data:image/png;base64," + [Convert]::ToBase64String([IO.File]::ReadAllBytes("`$PWD\screenshot_name"))
`$body = @{
    runId = "THE_RUN_ID"
    testTitle = "Suite $suiteStr - FASE X.Y: Phase Name"
    suiteName = "suite-$suiteStr-name"
    status = "passed"
    duration = 5000
    screenshots = @(
        @{ label = "step_description"; base64 = `$b64; timestamp = (Get-Date -Format "yyyy-MM-ddTHH:mm:ss.fffZ"); status = "passed" }
    )
    checklist = @(
        @{ passed = `$true; requirement = "S$suiteStr-POS-XXX: Description of what was verified" }
    )
    consoleLogs = @("Brief execution log")
    error = `$null
} | ConvertTo-Json -Depth 5 -Compress
Invoke-RestMethod -Uri "http://localhost:4446/api/ai/test-result" -Method POST -ContentType "application/json" -Body `$body
``````

CRITICAL FIELD NAMES (do NOT use other names):
- ``testTitle`` (not title, not testName)
- ``screenshots[].base64`` (not data, not screenshot)
- ``screenshots[].label`` (not filename, not name)
- ``checklist[].passed`` (boolean, not ok, not pass)
- ``checklist[].requirement`` (not label, not description)

### Phase E: Update suite file
11. Update INFORME_FASE in the suite .md file using replace_string_in_file

### Phase F: Write next prompt and STOP
12. Write your continuation prompt to ``.copilot-next-prompt``:

``````powershell
Set-Content -Path '.copilot-next-prompt' -Value @'
CONTINUATION SUITE $suiteStr - PHASE [next_phase_number]

## Current state
- Phase completed: [X.Y] -- [phase name]
- Result: [X passed, Y failed out of Z]
- Mode: [rapido/completo]
- Data: service_id=XXX, quote_id=XXX (if applicable)
- runId: [the runId from start-run]
- User logged in: [email] at [route]

## Next action
Execute PHASE [X.Z]: [phase name]

## QA Dashboard
- Server: http://localhost:4446
- runId: [runId]
- Report to: POST http://localhost:4446/api/ai/test-result
- When ALL phases done: POST http://localhost:4446/api/ai/complete-run

## Files
- Suite: qa-checklist/SUITE-$suiteStr-*.md
- Rules: $rulesPath

## GOTCHAS (from rules section 6)
- BEFORE any interaction: localStorage.setItem('servi-notif-dismissed-at', Date.now().toString())
- Session conflict modal: wait 6s then click "Iniciar sesion aqui"
- Wompi iframe 403: simulate with window.dispatchEvent(new CustomEvent('wompi:payment-result', {detail:{status:'APPROVED',id:'test-'+Date.now()}}))
- Test accounts (password: password123): cliente@test.com, tecnico1@test.com, admin@test.com
- Dev server: http://localhost:3000
- Screenshots: always use type "png" with mcp_microsoft_pla_browser_take_screenshot

## Instructions
1. Read the phase from the suite file if not in context
2. Execute ONLY the indicated phase
3. Take screenshots at key moments
4. If a test FAILS: read the source code, fix the bug, re-test, take before/after screenshots
5. For UI/UX fixes: read src/styles/ and sibling .module.css files to match app design standard
6. POST results to http://localhost:4446/api/ai/test-result (include fixes in consoleLogs)
7. Update INFORME_FASE in the suite .md
8. Write next prompt to .copilot-next-prompt (include list of fixes made in ## Fixes applied)
9. STOP -- do not continue to the next phase
'@ -Encoding UTF8
``````

13. **STOP. Your turn is over. Do not execute another phase.**

## WHEN ALL PHASES ARE DONE
When you finish the LAST phase of the suite:
1. FIRST: ``curl -s -X POST http://localhost:4446/api/ai/complete-run -H "Content-Type: application/json" -d '{"runId":"THE_RUN_ID"}'``
2. THEN: ``Set-Content -Path '.copilot-next-prompt' -Value 'DONE' -Encoding UTF8``
3. STOP.

## QUALITY STANDARDS
- Every phase MUST produce at least 1 screenshot as evidence
- Every phase MUST report to the dashboard API (POST test-result)
- Every phase MUST update INFORME_FASE in the suite .md file
- If a test fails, capture a screenshot of the failure state
- If a test fails due to a bug: FIX IT in the source code, re-test, capture before/after screenshots
- For UI/UX fixes: read existing styles (src/styles/, .module.css) to match app design standard — never invent styles
- Report console errors if any appear during testing
- Be precise: report exactly which test IDs passed/failed (e.g., S01-POS-001)
- In consoleLogs, include every fix: "FIX: [file] - [description]"
- In your next prompt, include a ## Fixes applied section listing all files changed

BEGIN: Read the rules file and the suite file, then start Phase A.
"@

    return $prompt
}

function Run-Suite {
    param([int]$SuiteNum, [bool]$IsComplete, [int[]]$Remaining)

    $suiteStr = $SuiteNum.ToString("D2")
    $suiteName = $suiteNames[$SuiteNum]
    
    Write-Host ""
    Write-Host "  +----------------------------------------------+" -ForegroundColor Cyan
    Write-Host "  |  SUITE ${suiteStr}: $suiteName" -ForegroundColor Cyan
    Write-Host "  +----------------------------------------------+" -ForegroundColor Cyan

    # Check time
    if (-not (Test-TimeRemaining -MinMinutes 5)) {
        Write-Log "Not enough time for suite $suiteStr. Skipping." "Red"
        return "SKIPPED"
    }

    # Clean previous prompt
    if (Test-Path $NextPromptFile) {
        Remove-Item $NextPromptFile -Force
    }

    # Bootstrap
    $bootstrapPrompt = Build-BootstrapPrompt -SuiteNum $SuiteNum -IsComplete $IsComplete -RemainingList $Remaining
    Write-Log "Starting suite $suiteStr in $(if ($IsComplete) {'COMPLETE'} else {'FAST'}) mode" "Yellow"

    # Open new Copilot Chat conversation (Ctrl+L)
    Focus-VSCode | Out-Null
    Start-Sleep -Milliseconds 500
    [System.Windows.Forms.SendKeys]::SendWait("^l")
    Start-Sleep -Milliseconds 1500

    # Suite loop
    $loopCount = 0
    $totalPrompt = $bootstrapPrompt
    $suiteResult = "COMPLETED"

    $consecutiveErrors = 0
    $maxConsecutiveErrors = 5

    while ($MaxLoopsPerSuite -le 0 -or $loopCount -lt $MaxLoopsPerSuite) {
        $loopCount++

        # Check global time limit
        if (-not (Test-TimeRemaining -MinMinutes 2)) {
            Write-Log "GLOBAL TIMEOUT during suite $suiteStr. Aborting." "Red"
            $suiteResult = "TIME_LIMIT"
            break
        }

        try {
            $loopLabel = if ($MaxLoopsPerSuite -le 0) { "$loopCount" } else { "$loopCount/$MaxLoopsPerSuite" }
            Write-Log "Suite $suiteStr - Loop $loopLabel (errors: $consecutiveErrors/$maxConsecutiveErrors)" "Magenta"

            Focus-VSCode | Out-Null
            Start-Sleep -Milliseconds 300

            $promptPreview = if ($totalPrompt.Length -gt 80) { $totalPrompt.Substring(0, 80) + "..." } else { $totalPrompt }
            Write-Log "Enviando: $promptPreview" "White"

            Send-ToCopilot -Text $totalPrompt
            Write-Log "Prompt enviado OK" "Green"

            $result = Wait-ForNextPrompt -MaxWaitSec $MaxWaitSeconds

            switch ($result.Status) {
                "DONE" {
                    Write-Log "Suite ${suiteStr}: COMPLETADA" "Green"
                    $suiteResult = "DONE"
                    break
                }
                "GLOBAL_TIMEOUT" {
                    Write-Log "Suite ${suiteStr}: ABORTADA por tiempo global" "Red"
                    $suiteResult = "TIME_LIMIT"
                    break
                }
                "TIMEOUT" {
                    $consecutiveErrors++
                    Write-Log "TIMEOUT in suite $suiteStr ($consecutiveErrors/$maxConsecutiveErrors) - Retrying..." "Yellow"
                    if ($consecutiveErrors -ge $maxConsecutiveErrors) {
                        Write-Log "Too many consecutive errors. Opening NEW chat and re-bootstrapping..." "Red"
                        $consecutiveErrors = 0
                        # Open new Copilot Chat
                        Focus-VSCode | Out-Null
                        Start-Sleep -Milliseconds 500
                        [System.Windows.Forms.SendKeys]::SendWait("^l")
                        Start-Sleep -Milliseconds 1500
                        $totalPrompt = $bootstrapPrompt
                    } else {
                        $totalPrompt = "TIMEOUT RECOVERY: You did not write your next prompt to .copilot-next-prompt. After finishing each phase you MUST run: Set-Content -Path '.copilot-next-prompt' -Value 'your next prompt here' -Encoding UTF8. Continue where you left off. REMEMBER: If a test fails, FIX the app code immediately (read source, fix bug, re-test, screenshot before/after). For UI/UX fixes, read src/styles/ and .module.css to match existing design. If you already finished ALL phases, first call POST http://localhost:4446/api/ai/complete-run with the runId, then write DONE to the file."
                    }
                    continue
                }
                "CONTINUE" {
                    $consecutiveErrors = 0  # Reset on success
                    $totalPrompt = $result.Content
                    continue
                }
            }

            if ($suiteResult -ne "COMPLETED") { break }
        } catch {
            $consecutiveErrors++
            Write-Log "EXCEPTION in loop (attempt $consecutiveErrors/$maxConsecutiveErrors): $($_.Exception.Message)" "Red"
            if ($consecutiveErrors -ge $maxConsecutiveErrors) {
                Write-Log "Too many errors. Re-bootstrapping suite with new chat..." "Red"
                $consecutiveErrors = 0
                Focus-VSCode | Out-Null
                Start-Sleep -Milliseconds 500
                try { [System.Windows.Forms.SendKeys]::SendWait("^l") } catch {}
                Start-Sleep -Milliseconds 1500
                $totalPrompt = $bootstrapPrompt
            }
            Start-Sleep -Seconds 5
            continue
        }
    }

    if ($MaxLoopsPerSuite -gt 0 -and $loopCount -ge $MaxLoopsPerSuite -and $suiteResult -eq "COMPLETED") {
        Write-Log "Suite ${suiteStr}: MAX LOOPS reached ($MaxLoopsPerSuite)" "Yellow"
        $suiteResult = "MAX_LOOPS"
    }

    return $suiteResult
}

# ============================================
# MAIN
# ============================================

Clear-Host
Write-Host ""
Write-Host "  +------------------------------------------------------+" -ForegroundColor Cyan
Write-Host "  |     COPILOT AUTO-LOOP CHAIN RUNNER                    |" -ForegroundColor Cyan
Write-Host "  |     Autonomous multi-suite QA execution               |" -ForegroundColor Cyan
Write-Host "  +------------------------------------------------------+" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Suites to run: $($Suites -join ', ')" -ForegroundColor Yellow
Write-Host "  Mode: $(if ($CompleteMode) {'COMPLETE'} else {'FAST'})" -ForegroundColor Yellow
$tlLabel = if ($TimeoutMinutes -le 0) { 'UNLIMITED' } else { "$TimeoutMinutes minutes" }
$mlLabel = if ($MaxLoopsPerSuite -le 0) { 'UNLIMITED' } else { "$MaxLoopsPerSuite" }
$dlLabel = if ($TimeoutMinutes -le 0) { 'N/A (unlimited)' } else { $DeadlineTime.ToString('HH:mm:ss') }
Write-Host "  Time limit: $tlLabel" -ForegroundColor Yellow
Write-Host "  Max loops per suite: $mlLabel" -ForegroundColor Yellow
Write-Host "  Deadline: $dlLabel" -ForegroundColor Yellow
Write-Host "  Allow auto-clicker: $(if ($Script:UIAutoAvailable) {'ENABLED (UI Automation)'} else {'DISABLED'})" -ForegroundColor $(if ($Script:UIAutoAvailable) {'Green'} else {'Red'})
Write-Host ""

# Clean log
if (Test-Path $LogFile) { Remove-Item $LogFile -Force }

# Verify servers — auto-start if not running
Write-Log "Checking servers..." "Cyan"

# --- QA Server (port 4446) ---
$qaRunning = $false
try {
    $null = Invoke-WebRequest "http://localhost:4446/api/status" -UseBasicParsing -TimeoutSec 5
    Write-Log "QA Server OK (puerto 4446)" "Green"
    $qaRunning = $true
} catch {
    Write-Log "QA Server not running. Auto-starting..." "Yellow"
    $qaDir = "c:\Users\mejia\Downloads\airtech-app\airtech-qa"
    $qaServer = "$qaDir\qa-tests\qa-server.mjs"
    if (Test-Path $qaServer) {
        Start-Process powershell -ArgumentList "-NoProfile -Command cd '$qaDir'; node qa-tests/qa-server.mjs" -WindowStyle Minimized
        Write-Log "Launched: node qa-tests/qa-server.mjs (port 4446)" "Cyan"
    } else {
        Write-Log "ERROR: Cannot find QA server at $qaDir" "Red"
    }
    # Wait up to 30s for it to come up
    for ($w = 1; $w -le 15; $w++) {
        Start-Sleep -Seconds 2
        try {
            $null = Invoke-WebRequest "http://localhost:4446/api/status" -UseBasicParsing -TimeoutSec 3
            Write-Log "QA Server is now running" "Green"
            $qaRunning = $true
            break
        } catch {
            if ($w % 5 -eq 0) { Write-Log "Waiting for QA Server... ($w/15)" "DarkGray" }
        }
    }
    if (-not $qaRunning) {
        Write-Log "QA Server failed to start after 30s. Continuing anyway..." "Red"
    }
}

# --- App Server (port 3000) ---
$appRunning = $false
try {
    $null = Invoke-WebRequest "http://localhost:3000" -UseBasicParsing -TimeoutSec 5
    Write-Log "App Server OK (puerto 3000)" "Green"
    $appRunning = $true
} catch {
    Write-Log "App Server not running. Auto-starting..." "Yellow"
    $appDir = $PSScriptRoot | Split-Path -Parent
    if (Test-Path "$appDir\package.json") {
        Start-Process powershell -ArgumentList "-NoProfile -Command cd '$appDir'; npm run dev" -WindowStyle Minimized
        Write-Log "Launched: npm run dev (airtech-app)" "Cyan"
    } else {
        Write-Log "ERROR: Cannot find app at $appDir" "Red"
    }
    # Wait up to 30s for it to come up
    for ($w = 1; $w -le 15; $w++) {
        Start-Sleep -Seconds 2
        try {
            $null = Invoke-WebRequest "http://localhost:3000" -UseBasicParsing -TimeoutSec 3
            Write-Log "App Server is now running" "Green"
            $appRunning = $true
            break
        } catch {
            if ($w % 5 -eq 0) { Write-Log "Waiting for App Server... ($w/15)" "DarkGray" }
        }
    }
    if (-not $appRunning) {
        Write-Log "App Server failed to start after 30s. Continuing anyway..." "Red"
    }
}

Write-Host ""
Write-Host "  >> Make sure Copilot Chat is visible in VS Code" -ForegroundColor Yellow
Write-Host "     The script will open new conversations automatically (Ctrl+L)" -ForegroundColor Yellow
Write-Host ""

for ($i = $CountdownSeconds; $i -gt 0; $i--) {
    Write-Host "  Starting in $i..." -ForegroundColor DarkYellow
    Start-Sleep -Seconds 1
}

# ============================================
# RUN SUITES IN CHAIN
# ============================================

$results = @{}
$suiteIndex = 0

foreach ($suiteNum in $Suites) {
    $suiteIndex++
    $remaining = $Suites[($suiteIndex)..($Suites.Count - 1)]
    
    Write-Host ""
    Write-Host "  ================================================" -ForegroundColor Magenta
    $suiteLabel = $suiteNum.ToString("D2")
    $sName = $suiteNames[$suiteNum]
    Write-Host "    SUITE $suiteIndex/$($Suites.Count): #$suiteLabel - $sName" -ForegroundColor Magenta
    Write-Host "  ================================================" -ForegroundColor Magenta

    # Check time
    if (-not (Test-TimeRemaining -MinMinutes 5)) {
        Write-Log "Not enough time. Skipping remaining suites." "Red"
        foreach ($s in @($suiteNum) + $remaining) {
            $results[$s] = "SKIPPED"
        }
        break
    }

    # Run suite with crash protection — retry up to 3 times on unhandled exceptions
    $suiteAttempt = 0
    $maxSuiteAttempts = 3
    $result = "ERROR"
    while ($suiteAttempt -lt $maxSuiteAttempts) {
        $suiteAttempt++
        try {
            $result = Run-Suite -SuiteNum $suiteNum -IsComplete $CompleteMode.IsPresent -Remaining $remaining
            break  # Success, exit retry loop
        } catch {
            Write-Log "CRASH in suite $suiteLabel (attempt $suiteAttempt/$maxSuiteAttempts): $($_.Exception.Message)" "Red"
            if ($suiteAttempt -lt $maxSuiteAttempts) {
                Write-Log "Recovering in 10 seconds..." "Yellow"
                Start-Sleep -Seconds 10
                # Re-focus and open new chat
                try {
                    Focus-VSCode | Out-Null
                    Start-Sleep -Milliseconds 500
                    [System.Windows.Forms.SendKeys]::SendWait("^l")
                    Start-Sleep -Milliseconds 1500
                } catch {
                    Write-Log "Could not refocus VS Code for retry" "Red"
                }
            } else {
                Write-Log "Suite $suiteLabel failed after $maxSuiteAttempts attempts" "Red"
                $result = "CRASHED"
            }
        }
    }
    $results[$suiteNum] = $result

    $suiteLabel2 = $suiteNum.ToString("D2")
    $logColor = if ($result -eq "DONE") { "Green" } elseif ($result -eq "CRASHED") { "Red" } else { "Yellow" }
    Write-Log "Suite $suiteLabel2 finished with: $result" $logColor

    # Brief pause between suites for Copilot to stabilize
    if ($suiteIndex -lt $Suites.Count) {
        Write-Log "3 sec pause before next suite..." "DarkGray"
        Start-Sleep -Seconds 3
    }
}

# ============================================
# RESUMEN FINAL
# ============================================

$elapsed = [math]::Round(((Get-Date) - $StartTime).TotalMinutes, 1)

Write-Host ""
Write-Host "  +------------------------------------------------------+" -ForegroundColor Green
Write-Host "  |          CHAIN RUNNER - FINAL SUMMARY                  |" -ForegroundColor Green
Write-Host "  +------------------------------------------------------+" -ForegroundColor Green
Write-Host ""
Write-Host "  Total time: $elapsed minutes" -ForegroundColor White

foreach ($suiteNum in $Suites) {
    $res = $results[$suiteNum]
    $color = switch ($res) {
        "DONE" { "Green" }
        "SKIPPED" { "DarkGray" }
        "TIME_LIMIT" { "Red" }
        "MAX_LOOPS" { "Yellow" }
        default { "White" }
    }
    $label = $suiteNames[$suiteNum]
    $suiteLabel3 = $suiteNum.ToString("D2")
    Write-Host "  Suite $suiteLabel3 ($label): $res" -ForegroundColor $color
}

Write-Host ""
Write-Host "  Full log at: $LogFile" -ForegroundColor DarkGray
Write-Host ""

# Keep window open
Write-Host ""
Write-Host "  Script completed. Window will stay open." -ForegroundColor DarkGray
Write-Host "  Press any key to close..." -ForegroundColor DarkGray
try { $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown') } catch { Start-Sleep -Seconds 30 }
