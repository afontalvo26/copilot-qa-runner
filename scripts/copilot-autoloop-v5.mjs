#!/usr/bin/env node
// ═══════════════════════════════════════════════════════════════════
//  Copilot Auto-Loop v5 — Extension Bridge + JSONL Verified Delivery
// ═══════════════════════════════════════════════════════════════════
//
//  CÓMO FUNCIONA:
//    1. Envía el bootstrap prompt a Copilot via Extension Bridge (:4568)
//       → Usa vscode API internamente (NO depende de foco de ventana)
//    2. Verifica delivery leyendo el JSONL del filesystem
//    3. Espera a que Copilot escriba .copilot-next-prompt
//    4. Lee, borra, y reenvía el contenido como nuevo prompt
//    5. Si el mensaje no llegó → reintenta con focus flash + SendKeys
//
//  VENTAJAS vs v4:
//    - Funciona con VS Code minimizado o en segundo plano
//    - Verifica que el mensaje realmente llegó (JSONL watcher)
//    - Auto-retry con escalamiento: API pura → focus flash → SendKeys
//    - Puedes usar el PC mientras corre
//
//  USO:
//    node copilot-autoloop-v5.mjs --bootstrap prompts/bootstrap-e2e-full.md
//    node copilot-autoloop-v5.mjs --bootstrap prompts/bootstrap-e2e-full.md --max-loops 1000
//    node copilot-autoloop-v5.mjs --bootstrap prompts/bootstrap-e2e-full.md --new-chat
//
// ═══════════════════════════════════════════════════════════════════

import fs from 'fs';
import path from 'path';
import { execSync, exec } from 'child_process';
import { fileURLToPath } from 'url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

// ── CONFIG ──────────────────────────────────────────────────────────
const BRIDGE_URL        = 'http://127.0.0.1:4568';
const BRIDGE_TIMEOUT    = 10_000;
const WORKSPACE_ROOT    = path.resolve(__dirname, '..', '..');  // airtech-app/
const NEXT_PROMPT_FILE  = path.join(WORKSPACE_ROOT, '.copilot-next-prompt');
const LOG_FILE          = path.join(WORKSPACE_ROOT, '.copilot-loop-v5.log');
const VSCODE_STORAGE    = path.join(process.env.APPDATA || '', 'Code', 'User', 'workspaceStorage');

// Defaults (overridden by CLI args)
let MAX_LOOPS           = 50;
let MIN_WAIT_SEC        = 15;
let MAX_WAIT_SEC        = 900;
let COUNTDOWN_SEC       = 5;
let BOOTSTRAP_FILE      = '';
let START_NEW_CHAT      = true;  // Default: always start fresh chat
let VERBOSE             = false;

// ── CLI ARGS ────────────────────────────────────────────────────────
{
  const args = process.argv.slice(2);
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if ((a === '--bootstrap' || a === '-b') && args[i+1])   { BOOTSTRAP_FILE = args[++i]; }
    else if ((a === '--max-loops' || a === '-m') && args[i+1]) { MAX_LOOPS = parseInt(args[++i], 10); }
    else if ((a === '--min-wait') && args[i+1])              { MIN_WAIT_SEC = parseInt(args[++i], 10); }
    else if ((a === '--max-wait') && args[i+1])              { MAX_WAIT_SEC = parseInt(args[++i], 10); }
    else if ((a === '--countdown') && args[i+1])             { COUNTDOWN_SEC = parseInt(args[++i], 10); }
    else if (a === '--new-chat')                             { START_NEW_CHAT = true; }
    else if (a === '--verbose' || a === '-v')                { VERBOSE = true; }
    else if (a === '--help' || a === '-h') {
      console.log(`
  Copilot Auto-Loop v5 — Extension Bridge Edition

  Usage:
    node copilot-autoloop-v5.mjs --bootstrap <file.md> [options]

  Options:
    --bootstrap, -b <file>   Bootstrap prompt file (required)
    --max-loops, -m <n>      Max iterations (default: 50)
    --min-wait <sec>         Min wait before polling (default: 15)
    --max-wait <sec>         Max wait for Copilot response (default: 900)
    --countdown <sec>        Countdown before start (default: 5)
    --new-chat               Create a new chat session first
    --verbose, -v            Verbose JSONL/bridge logging
    --help, -h               Show this help

  Examples:
    node copilot-autoloop-v5.mjs -b prompts/bootstrap-e2e-full.md -m 1000
    node copilot-autoloop-v5.mjs -b prompts/bootstrap-e2e-full.md --new-chat
`);
      process.exit(0);
    }
  }
}

// ── LOGGING ─────────────────────────────────────────────────────────

const COLORS = {
  reset: '\x1b[0m', red: '\x1b[31m', green: '\x1b[32m', yellow: '\x1b[33m',
  blue: '\x1b[34m', magenta: '\x1b[35m', cyan: '\x1b[36m', gray: '\x1b[90m',
  white: '\x1b[37m', bold: '\x1b[1m',
};

function log(msg, color = 'white') {
  const ts = new Date().toLocaleTimeString('en-US', { hour12: false });
  const c = COLORS[color] || COLORS.white;
  const line = `[${ts}] ${msg}`;
  console.log(`  ${c}${line}${COLORS.reset}`);
  try { fs.appendFileSync(LOG_FILE, line + '\n'); } catch {}
}

function logVerbose(msg) {
  if (VERBOSE) log(msg, 'gray');
}

// ── DELAY ───────────────────────────────────────────────────────────

function delay(ms) { return new Promise(r => setTimeout(r, ms)); }

// ── BRIDGE CLIENT ───────────────────────────────────────────────────

async function bridgeFetch(urlPath, options = {}) {
  const url = `${BRIDGE_URL}${urlPath}`;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), options.timeout || BRIDGE_TIMEOUT);
  try {
    const resp = await fetch(url, { ...options, signal: controller.signal });
    const data = await resp.json();
    return data;
  } finally {
    clearTimeout(timer);
  }
}

async function bridgePing() {
  try {
    const r = await bridgeFetch('/ping');
    return r?.ok === true;
  } catch { return false; }
}

async function bridgeNewChat(text) {
  return bridgeFetch('/new-chat', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(text ? { text } : {}),
    timeout: 30_000,
  });
}

async function bridgeSendToChat(text) {
  return bridgeFetch('/send-to-chat', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ text }),
    timeout: 30_000,
  });
}

async function bridgePollSendStatus(sendId, maxWaitMs = 30_000) {
  const start = Date.now();
  while (Date.now() - start < maxWaitMs) {
    await delay(500);
    try {
      const r = await bridgeFetch(`/send-status?id=${encodeURIComponent(sendId)}`);
      if (!r || r.status === 'none') continue;
      if (r.status === 'done') return r;
      if (r.status === 'error') return r;
    } catch {}
  }
  return { status: 'timeout' };
}

async function bridgeFocusChat() {
  return bridgeFetch('/focus-chat');
}

// ── JSONL WORKSPACE DISCOVERY ───────────────────────────────────────

function findCurrentWorkspaceSessionDir() {
  if (!fs.existsSync(VSCODE_STORAGE)) {
    log('WARNING: VS Code storage dir not found', 'yellow');
    return null;
  }

  const norm = p => p.replace(/\\/g, '/').replace(/\/$/, '').toLowerCase();
  const targetRoot = norm(WORKSPACE_ROOT);

  let bestMatch = null;
  let bestMtime = 0;

  for (const dir of fs.readdirSync(VSCODE_STORAGE)) {
    const wsJson = path.join(VSCODE_STORAGE, dir, 'workspace.json');
    const sessDir = path.join(VSCODE_STORAGE, dir, 'chatSessions');
    if (!fs.existsSync(wsJson) || !fs.existsSync(sessDir)) continue;

    try {
      const w = JSON.parse(fs.readFileSync(wsJson, 'utf-8'));
      const folder = w.folder
        ? decodeURIComponent(new URL(w.folder).pathname).replace(/^\/([A-Z]:)/, '$1')
        : '';
      if (norm(folder) === targetRoot) {
        const stat = fs.statSync(sessDir);
        if (stat.mtimeMs > bestMtime) {
          bestMatch = sessDir;
          bestMtime = stat.mtimeMs;
        }
      }
    } catch { /* skip */ }
  }

  return bestMatch;
}

// ── JSONL DELIVERY VERIFICATION ─────────────────────────────────────

function findLatestSessionFile(sessDir) {
  if (!sessDir || !fs.existsSync(sessDir)) return null;
  const files = fs.readdirSync(sessDir).filter(f => f.endsWith('.jsonl'));
  if (!files.length) return null;

  let latest = null;
  let latestMtime = 0;
  for (const f of files) {
    const fp = path.join(sessDir, f);
    try {
      const st = fs.statSync(fp);
      if (st.mtimeMs > latestMtime) {
        latestMtime = st.mtimeMs;
        latest = fp;
      }
    } catch {}
  }
  return latest;
}

function getFileSize(fp) {
  try { return fs.statSync(fp).size; } catch { return 0; }
}

/**
 * Wait for a JSONL file to grow (or a new one to appear), indicating Copilot
 * received and started processing. Re-scans for the latest file each iteration
 * to catch new-chat scenarios where a new JSONL file is created.
 * Returns true if file grew within timeout.
 */
async function waitForJSONLGrowth(sessDir, sizeBefore, timeoutMs = 15_000) {
  if (!sessDir) return false;
  const baselineFile = findLatestSessionFile(sessDir);
  logVerbose(`JSONL baseline: ${baselineFile ? path.basename(baselineFile) : 'none'}, size: ${sizeBefore}`);

  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    await delay(500);

    // Re-scan: catch both growth of existing file AND creation of new file
    const currentLatest = findLatestSessionFile(sessDir);
    if (!currentLatest) continue;

    const currentSize = getFileSize(currentLatest);

    // Case 1: A brand new JSONL file appeared (new-chat scenario)
    if (currentLatest !== baselineFile && currentSize > 100) {
      logVerbose(`New JSONL detected: ${path.basename(currentLatest)} (${currentSize} bytes)`);
      return true;
    }

    // Case 2: Existing file grew
    if (currentLatest === baselineFile && currentSize > sizeBefore) {
      logVerbose(`JSONL grew: ${sizeBefore} → ${currentSize} (+${currentSize - sizeBefore} bytes)`);
      return true;
    }
  }
  logVerbose(`JSONL no growth after ${timeoutMs}ms`);
  return false;
}

// ── SENDKEYS FALLBACK ───────────────────────────────────────────────

function runPSSync(script, timeoutMs = 20_000) {
  try {
    const b64 = Buffer.from(script, 'utf16le').toString('base64');
    return execSync(
      `powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand ${b64}`,
      { encoding: 'utf8', timeout: timeoutMs, windowsHide: true }
    ).trim();
  } catch (e) {
    return '';
  }
}

function focusVSCodeWin32() {
  const ps = `
Add-Type @"
using System; using System.Runtime.InteropServices;
public class WM5 {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool c);
}
"@
$hwnd=$null
foreach($n in @("Code","Code - Insiders")){
  $p=Get-Process -Name $n -EA 0|Where-Object{$_.MainWindowHandle -ne 0}|Select-Object -First 1
  if($p){$hwnd=$p.MainWindowHandle;break}
}
if(-not $hwnd){Write-Output "NOTFOUND";exit}
$fg=[WM5]::GetForegroundWindow()
if($fg -ne $hwnd){
  $fgPid=[uint32]0;$fgT=[WM5]::GetWindowThreadProcessId($fg,[ref]$fgPid);$myT=[WM5]::GetCurrentThreadId()
  $att=$false;if($fgT -ne $myT){$att=[WM5]::AttachThreadInput($myT,$fgT,$true)}
  [WM5]::ShowWindow($hwnd,9)|Out-Null;[WM5]::BringWindowToTop($hwnd)|Out-Null;[WM5]::SetForegroundWindow($hwnd)|Out-Null
  if($att){[WM5]::AttachThreadInput($myT,$fgT,$false)|Out-Null}
}
Write-Output "OK"`;
  return runPSSync(ps).includes('OK');
}

function restorePreviousWindow() {
  // Alt+Tab to go back to previous window
  runPSSync(`
Add-Type -AssemblyName System.Windows.Forms
Start-Sleep -Milliseconds 200
[System.Windows.Forms.SendKeys]::SendWait("%{TAB}")
`, 5000);
}

function sendViaKeysAndClipboard(text) {
  const tmpFile = path.join(WORKSPACE_ROOT, '.v5-clip-tmp');
  try {
    fs.writeFileSync(tmpFile, text, 'utf-8');
    const safePath = tmpFile.replace(/'/g, "''");
    const ps = `
Add-Type -AssemblyName System.Windows.Forms
$text = Get-Content -LiteralPath '${safePath}' -Raw -Encoding UTF8
[System.Windows.Forms.SendKeys]::SendWait("^a")
Start-Sleep -Milliseconds 100
[System.Windows.Forms.Clipboard]::SetText($text)
Start-Sleep -Milliseconds 100
[System.Windows.Forms.SendKeys]::SendWait("^v")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Write-Output "OK"`;
    return runPSSync(ps, 20_000).includes('OK');
  } finally {
    try { fs.unlinkSync(tmpFile); } catch {}
  }
}

// ── HYBRID SEND ─────────────────────────────────────────────────────

/**
 * Send a message to Copilot with 3-tier retry:
 *   1. Pure bridge API (no window focus needed)
 *   2. Focus flash (200ms focus) + bridge API
 *   3. Full SendKeys fallback
 *
 * Returns true if delivery verified via JSONL growth.
 */
async function hybridSend(text, sessDir, isNewChat = false) {
  const sessionFile = findLatestSessionFile(sessDir);
  const sizeBeforeSend = sessionFile ? getFileSize(sessionFile) : 0;

  // ── TIER 1: Pure Bridge API ──
  log('TIER 1: Enviando via Bridge API (sin foco)...', 'cyan');
  try {
    let result;
    if (isNewChat) {
      result = await bridgeNewChat(text);
    } else {
      result = await bridgeSendToChat(text);
    }

    if (result?.ok) {
      // If it's a deferred send (from extension.js), poll for completion
      if (result.sendId) {
        log('  Bridge aceptó (deferred), esperando completion...', 'gray');
        const status = await bridgePollSendStatus(result.sendId, 30_000);
        if (status?.status !== 'done') {
          log(`  Deferred send status: ${status?.status || 'unknown'}`, 'yellow');
        }
      }

      // Wait a moment then get latest session file (might be new if new-chat)
      await delay(2000);
      const sessionFileAfter = findLatestSessionFile(sessDir);
      const sizeCheck = sessionFileAfter ? getFileSize(sessionFileAfter) : 0;

      // Verify delivery via JSONL growth
      const verified = await waitForJSONLGrowth(sessDir,
        sessionFileAfter === sessionFile ? sizeBeforeSend : 0,
        12_000
      );

      if (verified) {
        log('  ✓ TIER 1 exitoso — mensaje verificado via JSONL', 'green');
        return true;
      }
      log('  TIER 1: JSONL no creció — escalando a TIER 2', 'yellow');
    } else {
      log(`  TIER 1 falló: ${result?.error || 'unknown error'}`, 'yellow');
    }
  } catch (e) {
    log(`  TIER 1 error: ${e.message}`, 'yellow');
  }

  // ── TIER 2: Focus Flash + Bridge API ──
  log('TIER 2: Focus flash (200ms) + Bridge API...', 'cyan');
  try {
    const focused = focusVSCodeWin32();
    if (focused) {
      await delay(300);

      let result;
      if (isNewChat) {
        result = await bridgeNewChat(text);
      } else {
        result = await bridgeSendToChat(text);
      }

      // Restore previous window quickly
      await delay(200);
      restorePreviousWindow();

      if (result?.ok) {
        if (result.sendId) {
          await bridgePollSendStatus(result.sendId, 30_000);
        }
        await delay(2000);
        const sessionFileAfter = findLatestSessionFile(sessDir);
        const verified = await waitForJSONLGrowth(sessDir,
          sessionFileAfter === sessionFile ? sizeBeforeSend : 0,
          12_000
        );
        if (verified) {
          log('  ✓ TIER 2 exitoso — mensaje verificado via JSONL', 'green');
          return true;
        }
      }
      log('  TIER 2: JSONL no creció — escalando a TIER 3', 'yellow');
    } else {
      log('  TIER 2: No se pudo enfocar VS Code — escalando a TIER 3', 'yellow');
    }
  } catch (e) {
    log(`  TIER 2 error: ${e.message}`, 'yellow');
    restorePreviousWindow();
  }

  // ── TIER 3: Full SendKeys (legacy) ──
  log('TIER 3: Focus + SendKeys (modo legacy)...', 'cyan');
  try {
    // Ensure chat input is focused via bridge first
    try { await bridgeFocusChat(); } catch {}
    await delay(500);

    const focused = focusVSCodeWin32();
    if (!focused) {
      log('  ✗ TIER 3: No se pudo enfocar VS Code', 'red');
      return false;
    }
    await delay(500);

    const sent = sendViaKeysAndClipboard(text);
    if (!sent) {
      log('  ✗ TIER 3: SendKeys falló', 'red');
      return false;
    }

    // Don't restore window — SendKeys needs focus for Enter to register
    await delay(3000);
    const sessionFileAfter = findLatestSessionFile(sessDir);
    const verified = await waitForJSONLGrowth(sessDir,
      sessionFileAfter === sessionFile ? sizeBeforeSend : 0,
      15_000
    );
    if (verified) {
      log('  ✓ TIER 3 exitoso — mensaje verificado via JSONL', 'green');
      return true;
    }

    // Even if JSONL didn't grow yet, SendKeys might still work (Copilot loading)
    log('  ⚠ TIER 3: JSONL no verificado pero SendKeys se ejecutó — continuando', 'yellow');
    return true; // optimistic — v4 never verified either
  } catch (e) {
    log(`  ✗ TIER 3 error: ${e.message}`, 'red');
    return false;
  }
}

// ── WAIT FOR NEXT PROMPT ────────────────────────────────────────────

async function waitForNextPrompt(maxWaitSec) {
  // Clean up old file
  if (fs.existsSync(NEXT_PROMPT_FILE)) {
    try { fs.unlinkSync(NEXT_PROMPT_FILE); } catch {}
  }

  log('Esperando .copilot-next-prompt...', 'cyan');

  await delay(MIN_WAIT_SEC * 1000);
  let elapsed = MIN_WAIT_SEC;

  while (elapsed < maxWaitSec) {
    if (fs.existsSync(NEXT_PROMPT_FILE)) {
      await delay(1000); // Let Copilot finish writing
      try {
        const content = fs.readFileSync(NEXT_PROMPT_FILE, 'utf-8').trim();
        fs.unlinkSync(NEXT_PROMPT_FILE);

        if (content.length < 5) {
          log('Archivo vacío o muy corto, ignorando...', 'yellow');
          await delay(2000);
          continue;
        }

        log(`Prompt recibido (${content.length} chars, ${elapsed}s)`, 'green');

        if (content === 'DONE' || content.startsWith('DONE')) {
          return { status: 'DONE', content };
        }
        return { status: 'CONTINUE', content };
      } catch (e) {
        log(`Error leyendo prompt file: ${e.message}`, 'yellow');
        await delay(2000);
        continue;
      }
    }

    await delay(2000);
    elapsed += 2;
    if (elapsed % 60 === 0) {
      log(`...esperando (${elapsed}s / ${maxWaitSec}s)`, 'gray');
    }
  }

  log(`TIMEOUT (${maxWaitSec}s)`, 'red');
  return { status: 'TIMEOUT', content: '' };
}

// ── MAIN ────────────────────────────────────────────────────────────

async function main() {
  console.log('');
  console.log(`  ${COLORS.bold}${COLORS.cyan}╔══════════════════════════════════════════════╗${COLORS.reset}`);
  console.log(`  ${COLORS.bold}${COLORS.cyan}║     COPILOT AUTO-LOOP v5  —  BRIDGE EDITION  ║${COLORS.reset}`);
  console.log(`  ${COLORS.bold}${COLORS.cyan}║  Sin foco • JSONL verified • Auto-retry      ║${COLORS.reset}`);
  console.log(`  ${COLORS.bold}${COLORS.cyan}╚══════════════════════════════════════════════╝${COLORS.reset}`);
  console.log('');

  // ── Validate bootstrap file ──
  if (!BOOTSTRAP_FILE) {
    log('ERROR: --bootstrap <file> es requerido', 'red');
    process.exit(1);
  }

  // Resolve bootstrap path relative to CWD
  const bootstrapPath = path.resolve(process.cwd(), BOOTSTRAP_FILE);
  if (!fs.existsSync(bootstrapPath)) {
    log(`ERROR: Bootstrap file no encontrado: ${bootstrapPath}`, 'red');
    process.exit(1);
  }

  const bootstrapContent = fs.readFileSync(bootstrapPath, 'utf-8');
  log(`Bootstrap: ${BOOTSTRAP_FILE} (${bootstrapContent.length} chars)`, 'yellow');
  log(`Max loops: ${MAX_LOOPS} | Min wait: ${MIN_WAIT_SEC}s | Max wait: ${MAX_WAIT_SEC}s`, 'yellow');
  log(`New chat: ${START_NEW_CHAT}`, 'yellow');
  log(`Workspace: ${WORKSPACE_ROOT}`, 'gray');

  // ── Verify extension bridge ──
  log('Verificando Extension Bridge (:4568)...', 'cyan');
  let bridgeAlive = false;
  for (let attempt = 0; attempt < 3; attempt++) {
    bridgeAlive = await bridgePing();
    if (bridgeAlive) break;
    log(`  Intento ${attempt + 1}/3 — bridge no responde, reintentando en 2s...`, 'yellow');
    await delay(2000);
  }

  if (!bridgeAlive) {
    log('ERROR: Extension Bridge no responde en :4568', 'red');
    log('Asegúrate de que la extensión copilot-mobile-bridge está instalada y activa en VS Code', 'red');
    log('Puedes verificar manualmente: curl http://127.0.0.1:4568/ping', 'yellow');
    process.exit(1);
  }
  log('  ✓ Extension Bridge activo', 'green');

  // ── Find JSONL session dir ──
  log('Buscando directorio de sesiones JSONL...', 'cyan');
  const sessDir = findCurrentWorkspaceSessionDir();
  if (sessDir) {
    log(`  ✓ Sessions: ${sessDir}`, 'green');
  } else {
    log('  ⚠ No se encontró sessDir — delivery no podrá ser verificado', 'yellow');
    log('    El script funcionará pero sin verificación JSONL', 'yellow');
  }

  // ── Clean up old files ──
  if (fs.existsSync(NEXT_PROMPT_FILE)) {
    fs.unlinkSync(NEXT_PROMPT_FILE);
    log('Archivo .copilot-next-prompt anterior eliminado', 'gray');
  }
  if (fs.existsSync(LOG_FILE)) {
    fs.unlinkSync(LOG_FILE);
  }

  // ── Countdown ──
  console.log('');
  log(`Iniciando en ${COUNTDOWN_SEC}s...`, 'yellow');
  for (let i = COUNTDOWN_SEC; i > 0; i--) {
    process.stdout.write(`  ${COLORS.yellow}${i}...${COLORS.reset}\r`);
    await delay(1000);
  }
  console.log('');

  // ── Main loop ──
  let currentPrompt = bootstrapContent;
  let loopCount = 0;
  let isFirstSend = true;

  while (loopCount < MAX_LOOPS) {
    loopCount++;
    console.log('');
    log(`═══ LOOP ${loopCount}/${MAX_LOOPS} ═══`, 'magenta');

    const preview = currentPrompt.length > 100
      ? currentPrompt.substring(0, 100).replace(/\n/g, ' ') + '...'
      : currentPrompt.replace(/\n/g, ' ');
    log(`Enviando: ${preview}`, 'white');

    // Send message
    const useNewChat = isFirstSend && START_NEW_CHAT;
    const delivered = await hybridSend(currentPrompt, sessDir, useNewChat);
    isFirstSend = false;

    if (!delivered) {
      log('CRITICAL: No se pudo entregar el mensaje después de 3 tiers', 'red');
      log('Esperando 30s y reintentando una vez más...', 'yellow');
      await delay(30_000);

      const retry = await hybridSend(currentPrompt, sessDir, false);
      if (!retry) {
        log('FATAL: Delivery fallido. Abortando loop.', 'red');
        break;
      }
    }

    log('Mensaje enviado ✓', 'green');

    // Wait for Copilot's next prompt
    const result = await waitForNextPrompt(MAX_WAIT_SEC);

    switch (result.status) {
      case 'DONE':
        log('🏁 COPILOT DIJO: DONE — Sesión completada', 'green');
        break;

      case 'TIMEOUT':
        log('TIMEOUT — Copilot no escribió .copilot-next-prompt', 'red');
        log('Enviando prompt de recovery...', 'yellow');
        currentPrompt = [
          'Parece que no escribiste tu siguiente prompt en .copilot-next-prompt.',
          'Recuerda: al terminar cada fase, debes ejecutar en terminal:',
          "Set-Content -Path '.copilot-next-prompt' -Value 'tu siguiente prompt' -Encoding UTF8",
          'Revisa las reglas en prompts/copilot-qa-rules.md y continúa donde te quedaste.',
        ].join('\n');
        continue;

      case 'CONTINUE':
        log('Copilot escribió su siguiente prompt ✓', 'cyan');
        currentPrompt = result.content;
        continue;
    }

    // If DONE, break
    break;
  }

  // ── Summary ──
  console.log('');
  console.log(`  ${COLORS.bold}${COLORS.green}══════════════════════════════════════════${COLORS.reset}`);
  console.log(`  ${COLORS.bold}${COLORS.green}  AUTO-LOOP v5 TERMINADO${COLORS.reset}`);
  console.log(`  ${COLORS.bold}${COLORS.green}  Total loops: ${loopCount}${COLORS.reset}`);
  console.log(`  ${COLORS.bold}${COLORS.green}  Log: ${LOG_FILE}${COLORS.reset}`);
  console.log(`  ${COLORS.bold}${COLORS.green}══════════════════════════════════════════${COLORS.reset}`);
  console.log('');
}

main().catch(e => {
  log(`FATAL: ${e.message}`, 'red');
  console.error(e);
  process.exit(1);
});
