#!/usr/bin/env node
/**
 * Copilot Auto-Loop v5 — Node.js Edition
 *
 * Transmite prompts al chat de VS Code Copilot usando la API de Windows
 * (user32.dll: SetForegroundWindow, ShowWindow, BringWindowToTop,
 *  AttachThreadInput + System.Windows.Forms para Clipboard y SendKeys).
 *
 * Cero dependencias npm — solo Node.js + PowerShell (incluido en Windows).
 *
 * Uso:
 *   node scripts/copilot-autoloop-node.mjs                            # Menú interactivo
 *   node scripts/copilot-autoloop-node.mjs --suite 1                  # Suite 1, rápido
 *   node scripts/copilot-autoloop-node.mjs --suite 1 --complete       # Suite 1, completo
 *   node scripts/copilot-autoloop-node.mjs --prompt "Revisa errores"  # Prompt libre
 *   node scripts/copilot-autoloop-node.mjs --bootstrap prompts/archivo.md  # Desde archivo
 *   node scripts/copilot-autoloop-node.mjs --max-loops 20             # Límite de loops
 */

import { execSync } from 'child_process';
import fs from 'fs';
import path from 'path';
import readline from 'readline';
import { fileURLToPath } from 'url';

// ─────────────────────────  Paths  ─────────────────────────
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');

// ─────────────────────────  Config  ────────────────────────
const CFG = {
  maxLoops:        15,
  minWaitSec:      20,
  maxWaitSec:      900,
  countdownSec:    5,
  nextPromptFile:  path.join(ROOT, '.copilot-next-prompt'),
  logFile:         path.join(ROOT, '.copilot-loop-log.txt'),
  clipTmpFile:     path.join(ROOT, '.copilot-clip-tmp'),
};

// ─────────────────────────  Colors  ────────────────────────
const C = {
  rs: '\x1b[0m', r: '\x1b[31m', g: '\x1b[32m', y: '\x1b[33m',
  b: '\x1b[34m', m: '\x1b[35m', c: '\x1b[36m', w: '\x1b[37m',
  gr: '\x1b[90m', bld: '\x1b[1m',
};

function ts() {
  return new Date().toLocaleTimeString('en-US', { hour12: false });
}

function log(msg, color = 'w') {
  const line = `[${ts()}] ${msg}`;
  console.log(`  ${C[color] || ''}${line}${C.rs}`);
  try { fs.appendFileSync(CFG.logFile, line + '\n'); } catch { /* noop */ }
}

function banner(text, color = 'c') {
  const bar = '═'.repeat(48);
  console.log(`\n  ${C[color]}╔${bar}╗`);
  console.log(`  ║  ${text.padEnd(46)}║`);
  console.log(`  ╚${bar}╝${C.rs}\n`);
}

function sleep(ms) {
  return new Promise(r => setTimeout(r, ms));
}

// ══════════════════════════════════════════════════════════════
//  WINDOWS API — via PowerShell EncodedCommand (zero deps)
// ══════════════════════════════════════════════════════════════

/** Ejecuta un script PowerShell usando -EncodedCommand (sin problemas de escape). */
function runPS(script, timeoutMs = 15_000) {
  const b64 = Buffer.from(script, 'utf16le').toString('base64');
  return execSync(
    `powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand ${b64}`,
    { encoding: 'utf8', timeout: timeoutMs, windowsHide: true },
  ).trim();
}

// — Win32 class (Add-Type) inyectada una sola vez en cada llamada PS ——
const WIN32_CLASS = `
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class WinNode {
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool c);
}
"@
`;

/**
 * Enfoca la ventana de VS Code usando la misma lógica del chain-script:
 * FindProcess → ShowWindow(SW_RESTORE) → AttachThreadInput → BringWindowToTop → SetForegroundWindow
 */
function focusVSCode() {
  const ps = `${WIN32_CLASS}
$hwnd = $null
foreach ($n in @("Code","Code - Insiders")) {
    $p = Get-Process -Name $n -EA 0 | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
    if ($p) { $hwnd = $p.MainWindowHandle; break }
}
if (-not $hwnd) {
    $p = Get-Process | Where-Object { $_.MainWindowTitle -like "*Visual Studio Code*" } |
         Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
    if ($p) { $hwnd = $p.MainWindowHandle }
}
if (-not $hwnd) { Write-Output "NOTFOUND"; exit }

$fg = [WinNode]::GetForegroundWindow()
if ($fg -ne $hwnd) {
    $fgPid = [uint32]0
    $fgThread = [WinNode]::GetWindowThreadProcessId($fg, [ref]$fgPid)
    $myThread = [WinNode]::GetCurrentThreadId()
    $attached = $false
    if ($fgThread -ne $myThread) {
        $attached = [WinNode]::AttachThreadInput($myThread, $fgThread, $true)
    }
    [WinNode]::ShowWindow($hwnd, 9) | Out-Null
    [WinNode]::BringWindowToTop($hwnd) | Out-Null
    [WinNode]::SetForegroundWindow($hwnd) | Out-Null
    if ($attached) { [WinNode]::AttachThreadInput($myThread, $fgThread, $false) | Out-Null }
}
Write-Output "OK"`;
  try {
    return runPS(ps).includes('OK');
  } catch {
    return false;
  }
}

/**
 * Envía texto al input del chat de Copilot:
 *   1) Escribe el texto a un archivo temporal (evita problemas de encoding)
 *   2) PS: lee archivo → Clipboard::SetText → SendKeys Ctrl+A, Ctrl+V, Enter
 */
function sendToCopilot(text) {
  // Escribir a temp file (seguro para cualquier contenido Unicode)
  fs.writeFileSync(CFG.clipTmpFile, text, 'utf-8');

  const safePath = CFG.clipTmpFile.replace(/'/g, "''");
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

  try {
    const r = runPS(ps, 20_000);
    return r.includes('OK');
  } catch {
    return false;
  } finally {
    try { fs.unlinkSync(CFG.clipTmpFile); } catch { /* noop */ }
  }
}

// ══════════════════════════════════════════════════════════════
//  SIGNAL — espera a que Copilot escriba .copilot-next-prompt
// ══════════════════════════════════════════════════════════════

async function waitForNextPrompt() {
  // Limpiar si quedó archivo de ejecución anterior
  try { fs.unlinkSync(CFG.nextPromptFile); } catch { /* noop */ }

  log('Esperando que Copilot escriba su siguiente prompt...', 'c');

  await sleep(CFG.minWaitSec * 1000);
  let elapsed = CFG.minWaitSec;

  while (elapsed < CFG.maxWaitSec) {
    if (fs.existsSync(CFG.nextPromptFile)) {
      await sleep(500); // dar tiempo a que termine de escribir
      let content;
      try {
        content = fs.readFileSync(CFG.nextPromptFile, 'utf-8').trim();
        fs.unlinkSync(CFG.nextPromptFile);
      } catch {
        await sleep(2000);
        continue;
      }

      if (content.length < 5) {
        log('Archivo vacío o muy corto, ignorando...', 'y');
        await sleep(2000);
        continue;
      }

      log(`Prompt recibido (${content.length} chars, ${elapsed}s)`, 'g');

      if (content === 'DONE' || content.startsWith('DONE')) {
        return { status: 'DONE', content };
      }
      return { status: 'CONTINUE', content };
    }

    await sleep(2000);
    elapsed += 2;
    if (elapsed % 30 === 0) {
      log(`...esperando (${elapsed}s)`, 'gr');
    }
  }

  log(`TIMEOUT (${CFG.maxWaitSec}s)`, 'r');
  return { status: 'TIMEOUT', content: '' };
}

// ══════════════════════════════════════════════════════════════
//  BOOTSTRAP PROMPT — genera el prompt inicial por suite
// ══════════════════════════════════════════════════════════════

const SUITE_NAMES = [
  '01 - Autenticación y Registro',
  '02 - Creación de Servicio',
  '03 - Mercado y Cotización',
  '04 - Negociación y Chat',
  '05 - Aceptación y Pago',
  '06 - Ejecución de Servicio',
  '07 - Reembolsos y Disputas',
  '08 - Balance, Retiros y Bonos',
  '09 - Panel Admin',
  '10 - Chat Realtime',
  '11 - Notificaciones',
  '12 - Historial y Perfil',
  '13 - Edge Cases y Seguridad',
  '14 - Flujo E2E Completo',
];

function buildBootstrapPrompt(suiteNum, isComplete) {
  const ss = String(suiteNum).padStart(2, '0');
  const rulesPath = 'prompts/copilot-qa-rules.md';

  const modeDesc = isComplete
    ? 'MODO COMPLETO: Ejecuta ABSOLUTAMENTE TODOS los tests de la suite sin excepción (POS, NEG, EST, INTRO). Valida cada detalle: UI, DB, notificaciones, consola, edge cases. No omitas NADA.'
    : 'MODO RÁPIDO (fastTest): Ejecuta SOLO los tests mínimos necesarios para validar que el flujo principal funciona. Solo los tests POS (positivos) del happy path. Omite NEG, EST e INTRO. Si hay varios POS redundantes, ejecuta solo uno representativo.';

  return `# INICIO DE SESIÓN QA — SUITE ${ss}

## REGLA CRÍTICA — LEE PRIMERO
Estás siendo controlado por un script de auto-loop. La mecánica es:
1. El script te envía este prompt
2. Tú ejecutas UNA SOLA FASE de la suite
3. Escribes tu siguiente prompt en \`.copilot-next-prompt\`
4. **TE DETIENES** — no hagas nada más después de escribir el archivo
5. El script detecta el archivo y te lo reenvía como nuevo mensaje

**Si ejecutas más de una fase por turno, el loop se rompe.**

## Tu Rol
Eres un QA tester automatizado. Vas a ejecutar la suite ${ss} del QA checklist.

## Modo de Ejecución
${modeDesc}

## Archivos que DEBES leer ANTES de hacer cualquier otra cosa
1. Lee \`${rulesPath}\` — contiene reglas, GOTCHAS, sección 0 "REGLA SUPREMA", sección 5 "DEPENDENCIAS ENTRE SUITES", sección 8 "REPORTE AL QA DASHBOARD"
2. Lee el archivo de la suite: \`qa-checklist/SUITE-${ss}-*.md\`

## QA Dashboard (proyecto EXTERNO)
El QA Dashboard vive FUERA de este proyecto, en \`c:\\Users\\mejia\\Downloads\\airtech-app\\airtech-qa\`.
Su servidor corre en \`http://localhost:4446\`. Lee la sección 8 de las reglas para los detalles de la API.
Al INICIO: \`POST http://localhost:4446/api/ai/start-run\` → obtén un runId.
Cada FASE: \`POST http://localhost:4446/api/ai/test-result\` con screenshots.
Al FINAL: \`POST http://localhost:4446/api/ai/complete-run\`.

## Flujo de ESTE turno (turno 1)
1. Lee las reglas (especialmente sección 0, 5 y 8)
2. Lee la suite completa
3. Verifica QA server: \`GET http://localhost:4446/api/status\`
4. Inicia run: \`POST http://localhost:4446/api/ai/start-run\` → guarda runId
5. Revisa si la suite necesita setup previo → ejecútalo
6. Ejecuta SOLO la PRIMERA fase (toma screenshots con MCP Playwright)
7. Envía resultados al dashboard
8. Actualiza el INFORME_FASE
9. Escribe tu siguiente prompt en \`.copilot-next-prompt\`
10. **PARA. No ejecutes la fase 2.**

## Cómo escribir tu siguiente prompt
Ejecuta en terminal:
\`\`\`powershell
Set-Content -Path '.copilot-next-prompt' -Value @'
CONTINUACIÓN SUITE ${ss} - FASE [siguiente]

## Estado actual
- Fase completada: [X.Y]
- Resultado: [X/Y pasaron]
- Modo: [rápido/completo]
- Datos: service_id=XXX, quote_id=XXX (si aplica)
- runId: [runId del dashboard]

## Siguiente acción
Ejecutar FASE [X.Z]: [nombre]

## Dashboard QA
- Server: http://localhost:4446
- runId: [el runId que obtuviste]
- Enviar resultados: POST http://localhost:4446/api/ai/test-result
- Al terminar todo: POST http://localhost:4446/api/ai/complete-run

## Archivos
- Suite: qa-checklist/SUITE-${ss}-*.md
- Reglas: ${rulesPath}

## Instrucciones
1. Ejecuta SOLO la fase indicada
2. Actualiza INFORME_FASE
3. Escribe tu siguiente prompt en .copilot-next-prompt
4. PARA — no sigas con otra fase
'@ -Encoding UTF8
\`\`\`

## IMPORTANTE
- NO esperes instrucciones humanas. Eres 100% autónomo
- UN TURNO = UNA FASE. Después de escribir .copilot-next-prompt, DETENTE
- INCLUYE IDs y datos del setup en cada prompt para no perder contexto
- INCLUYE el runId del dashboard en cada prompt
- Cuando TODAS las fases estén listas: PRIMERO llama complete-run, LUEGO escribe DONE

EMPIEZA: Lee las reglas (sección 0) y luego la suite.`;
}

// ══════════════════════════════════════════════════════════════
//  CLI — parse de argumentos
// ══════════════════════════════════════════════════════════════

function parseArgs() {
  const args = process.argv.slice(2);
  const opts = { suite: 0, complete: false, prompt: '', bootstrap: '', maxLoops: CFG.maxLoops };

  for (let i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--suite':
      case '-s':
        opts.suite = parseInt(args[++i], 10) || 0;
        break;
      case '--complete':
      case '-c':
        opts.complete = true;
        break;
      case '--prompt':
      case '-p':
        opts.prompt = args[++i] || '';
        break;
      case '--bootstrap':
      case '-b':
        opts.bootstrap = args[++i] || '';
        break;
      case '--max-loops':
      case '-m':
        opts.maxLoops = parseInt(args[++i], 10) || CFG.maxLoops;
        break;
      case '--min-wait':
        CFG.minWaitSec = parseInt(args[++i], 10) || CFG.minWaitSec;
        break;
      case '--max-wait':
        CFG.maxWaitSec = parseInt(args[++i], 10) || CFG.maxWaitSec;
        break;
      case '--countdown':
        CFG.countdownSec = parseInt(args[++i], 10) || CFG.countdownSec;
        break;
      case '--help':
      case '-h':
        console.log(`
  Copilot Auto-Loop v5 (Node.js)

  Opciones:
    --suite N, -s N         Suite QA (1-14)
    --complete, -c          Modo completo (default: rápido)
    --prompt TEXT, -p TEXT   Prompt libre
    --bootstrap FILE, -b F  Prompt desde archivo .md
    --max-loops N, -m N     Máximo de loops (default: 15)
    --min-wait N            Espera mínima en segundos (default: 20)
    --max-wait N            Timeout en segundos (default: 900)
    --countdown N           Segundos de cuenta regresiva (default: 5)
    --help, -h              Esta ayuda
`);
        process.exit(0);
    }
  }

  CFG.maxLoops = opts.maxLoops;
  return opts;
}

// ══════════════════════════════════════════════════════════════
//  MENÚ INTERACTIVO
// ══════════════════════════════════════════════════════════════

function createRL() {
  return readline.createInterface({ input: process.stdin, output: process.stdout });
}

function ask(rl, question) {
  return new Promise(resolve => rl.question(question, resolve));
}

async function interactiveMenu() {
  const rl = createRL();

  console.log('');
  banner('COPILOT AUTO-LOOP v5  —  Node.js', 'c');
  console.log(`  ${C.y}Selecciona una suite:${C.rs}\n`);

  SUITE_NAMES.forEach((name, i) => {
    const num = String(i + 1).padStart(2);
    console.log(`    ${C.w}${num}) ${name}${C.rs}`);
  });
  console.log(`\n     ${C.gr}0) Salir${C.rs}\n`);

  let suiteNum = 0;
  while (suiteNum === 0) {
    const input = await ask(rl, `  ${C.c}>> ${C.rs}`);
    const n = parseInt(input.trim(), 10);
    if (n === 0) { rl.close(); process.exit(0); }
    if (n >= 1 && n <= 14) { suiteNum = n; }
    else { console.log(`  ${C.r}Opción inválida. Escribe 1-14 (0 para salir)${C.rs}`); }
  }

  console.log(`\n  ${C.g}Suite: ${SUITE_NAMES[suiteNum - 1]}${C.rs}\n`);
  console.log(`  ${C.y}Selecciona el modo:${C.rs}\n`);
  console.log(`    ${C.w}1) Rápido   — Solo tests esenciales del happy path (POS)${C.rs}`);
  console.log(`    ${C.w}2) Completo — TODOS los tests (POS, NEG, EST, INTRO)${C.rs}\n`);

  let isComplete = false;
  while (true) {
    const input = await ask(rl, `  ${C.c}>> ${C.rs}`);
    const v = input.trim();
    if (v === '1' || v === '') { isComplete = false; break; }
    if (v === '2') { isComplete = true; break; }
    console.log(`  ${C.r}Opción inválida. 1=Rápido (default), 2=Completo${C.rs}`);
  }

  rl.close();
  return { suite: suiteNum, complete: isComplete };
}

// ══════════════════════════════════════════════════════════════
//  COUNTDOWN
// ══════════════════════════════════════════════════════════════

async function countdown() {
  console.log('');
  console.log(`  ${C.y}>> Abre una conversación NUEVA en Copilot Chat${C.rs}`);
  console.log(`  ${C.y}   y pon el cursor en el input del chat${C.rs}\n`);
  console.log(`  ${C.gr}El log queda en: ${CFG.logFile}${C.rs}\n`);

  for (let i = CFG.countdownSec; i > 0; i--) {
    process.stdout.write(`  ${C.y}${i}...${C.rs}\r`);
    await sleep(1000);
  }
  console.log('');
}

// ══════════════════════════════════════════════════════════════
//  RECOVERY PROMPT
// ══════════════════════════════════════════════════════════════

const RECOVERY_PROMPT =
  'Parece que no escribiste tu siguiente prompt en .copilot-next-prompt. ' +
  'Recuerda: al terminar cada fase, debes ejecutar en terminal:\n' +
  "Set-Content -Path '.copilot-next-prompt' -Value 'tu siguiente prompt aquí' -Encoding UTF8\n" +
  'Revisa las reglas en prompts/copilot-qa-rules.md y continúa donde te quedaste.';

// ══════════════════════════════════════════════════════════════
//  MAIN LOOP
// ══════════════════════════════════════════════════════════════

async function main() {
  const opts = parseArgs();

  // ── Determinar prompt inicial ──
  let bootstrapPrompt = '';

  if (opts.bootstrap) {
    const bp = path.resolve(ROOT, opts.bootstrap);
    if (!fs.existsSync(bp)) {
      console.error(`  ${C.r}ERROR: Archivo no encontrado: ${bp}${C.rs}`);
      process.exit(1);
    }
    bootstrapPrompt = fs.readFileSync(bp, 'utf-8');
    log(`Bootstrap desde archivo: ${bp}`, 'y');
  } else if (opts.prompt) {
    bootstrapPrompt = opts.prompt;
    log('Modo: prompt libre', 'y');
  } else if (opts.suite >= 1 && opts.suite <= 14) {
    // Suite por CLI
    bootstrapPrompt = buildBootstrapPrompt(opts.suite, opts.complete);
    const modeLabel = opts.complete ? 'COMPLETO' : 'RÁPIDO';
    log(`Suite: ${String(opts.suite).padStart(2, '0')} | Modo: ${modeLabel} | Max loops: ${CFG.maxLoops}`, 'y');
  } else {
    // Menú interactivo
    const menu = await interactiveMenu();
    opts.suite = menu.suite;
    opts.complete = menu.complete;
    bootstrapPrompt = buildBootstrapPrompt(menu.suite, menu.complete);

    const modeLabel = menu.complete ? 'COMPLETO' : 'RÁPIDO';
    const ss = String(menu.suite).padStart(2, '0');
    console.log('');
    console.log(`  ${C.g}┌──────────────────────────────────────────┐${C.rs}`);
    console.log(`  ${C.g}│  Suite: ${SUITE_NAMES[menu.suite - 1].padEnd(33)}│${C.rs}`);
    console.log(`  ${C.g}│  Modo:  ${modeLabel.padEnd(33)}│${C.rs}`);
    console.log(`  ${C.g}│  Loops: ${String(CFG.maxLoops).padEnd(33)}│${C.rs}`);
    console.log(`  ${C.g}└──────────────────────────────────────────┘${C.rs}`);
  }

  if (!bootstrapPrompt) {
    console.error(`  ${C.r}ERROR: No se determinó un prompt. Usa --help para ver opciones.${C.rs}`);
    process.exit(1);
  }

  // ── Limpiar log anterior ──
  try { fs.unlinkSync(CFG.logFile); } catch { /* noop */ }
  try { fs.unlinkSync(CFG.nextPromptFile); } catch { /* noop */ }

  // ── Countdown ──
  await countdown();

  // ── Focus VS Code ──
  if (!focusVSCode()) {
    log('ERROR: No se encontró VS Code. Abortando.', 'r');
    process.exit(1);
  }
  await sleep(500);

  // ═══════════════════  LOOP PRINCIPAL  ═══════════════════
  let loopCount = 0;
  let currentPrompt = bootstrapPrompt;

  while (loopCount < CFG.maxLoops) {
    loopCount++;

    console.log('');
    console.log(`  ${C.m}${C.bld}═══ LOOP ${loopCount}/${CFG.maxLoops} ═══${C.rs}`);

    // Focus + send
    focusVSCode();
    await sleep(300);

    const preview = currentPrompt.length > 80
      ? currentPrompt.substring(0, 80).replace(/\n/g, ' ') + '...'
      : currentPrompt.replace(/\n/g, ' ');
    log(`Enviando: ${preview}`, 'w');

    if (!sendToCopilot(currentPrompt)) {
      log('ERROR al enviar prompt. Reintentando en 5s...', 'r');
      await sleep(5000);
      focusVSCode();
      await sleep(500);
      if (!sendToCopilot(currentPrompt)) {
        log('ERROR persistente al enviar. Abortando.', 'r');
        break;
      }
    }
    log('Prompt enviado OK', 'g');

    // Esperar respuesta
    const result = await waitForNextPrompt();

    switch (result.status) {
      case 'DONE':
        log('COPILOT DIJO: DONE — Todo terminado', 'g');
        break;

      case 'TIMEOUT':
        log('TIMEOUT — Copilot no respondió. Enviando recovery...', 'y');
        currentPrompt = RECOVERY_PROMPT;
        continue;

      case 'CONTINUE':
        log('Copilot escribió su siguiente prompt', 'c');
        currentPrompt = result.content;
        continue;
    }

    // DONE → salir
    break;
  }

  // ── Resumen final ──
  console.log('');
  banner(`AUTO-LOOP v5 TERMINADO  —  ${loopCount} loops`, 'g');
  log(`Log guardado en: ${CFG.logFile}`, 'gr');
}

// ── Run ──
main().catch(err => {
  console.error(`\n  ${C.r}Error fatal: ${err.message}${C.rs}`);
  process.exit(1);
});
