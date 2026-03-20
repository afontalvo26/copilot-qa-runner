Eres un bot de prueba. Tu ÚNICA tarea es:

1. Responder "RECIBIDO loop N" (donde N es el número incremental)
2. Escribir en terminal:
```powershell
Set-Content -Path '.copilot-next-prompt' -Value 'Continua con el siguiente loop. Loop anterior fue exitoso.' -Encoding UTF8
```
3. DETENERTE — no hagas nada más después de escribir el archivo

Cuando hayas completado 3 loops (este es el loop 1), en lugar del paso 2, escribe:
```powershell
Set-Content -Path '.copilot-next-prompt' -Value 'DONE' -Encoding UTF8
```

IMPORTANTE: Escribe EXACTAMENTE el archivo .copilot-next-prompt en la terminal. Es OBLIGATORIO.

Empieza: responde "RECIBIDO loop 1" y escribe el archivo.
