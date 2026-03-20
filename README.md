# Copilot QA Runner

Sistema de QA autónomo — Copilot se ejecuta a sí mismo en loop para correr suites de testing.

## Estructura

```
scripts/            Scripts de auto-loop
  copilot-autoloop-v4.ps1      Loop principal (PowerShell, v4)
  copilot-autoloop-chain.ps1   Ejecuta múltiples suites en cadena
  copilot-autoloop.ps1         Loop v3 (deprecated, usa v4)
  copilot-autoloop-node.mjs    Loop v5 en Node.js

prompts/            Reglas, prompts y tareas para el QA autónomo
  copilot-qa-rules.md          Reglas de operación (protocolo de señal, modos, dependencias)
  copilot-qa-mega-prompt.md    Prompt maestro para generar checklists QA
  copilot-qa-tasks.txt         Lista de tareas para autoloop v3
  copilot-tasks.txt            Tareas genéricas (build/lint)

evidence/           Capturas, reportes e informes de ejecuciones QA
```

## Cómo funciona

1. El script envía un prompt bootstrap a Copilot (via SendKeys + clipboard)
2. Copilot ejecuta **UNA sola fase** de la suite QA
3. Copilot escribe su siguiente prompt en `.copilot-next-prompt`
4. El script detecta el archivo → lo reenvía como nuevo mensaje
5. Repite hasta recibir `DONE`

## Dependencias externas

- **Puerto 4568** (copilot-bridge extension) — para focus/send al chat
- **Puerto 4446** (airtech-qa dashboard) — para reportar resultados
- **qa-checklist/** (en airtech-app/) — las 14 suites de tests

## Uso

```powershell
# Menú interactivo (recomendado)
.\scripts\copilot-autoloop-v4.ps1

# Suite específica en modo rápido
.\scripts\copilot-autoloop-v4.ps1 -Suite 1

# Suite en modo completo
.\scripts\copilot-autoloop-v4.ps1 -Suite 1 -Complete

# Cadena de suites
.\scripts\copilot-autoloop-chain.ps1 -Suites 1,2,6,9,14

# Node.js (v5)
node scripts/copilot-autoloop-node.mjs --suite 1
```
