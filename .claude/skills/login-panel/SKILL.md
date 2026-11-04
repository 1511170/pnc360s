---
name: login-panel
description: Renueva las sesiones del panel PocStars (manage.pocstar.com) de la cuenta de agente o de empresa de SEGURIDAD SAN MARTIN, leyendo el captcha del pantallazo. Usar cuando verificar_sesiones.js o desplegar.ps1 digan SESION_AGENTE_VENCIDA / SESION_EMPRESA_VENCIDA / VENCIDA, o el usuario pida entrar al panel.
---

# Login al panel PocStars (captcha leído por Claude)

El usuario autorizó que Claude lea el captcha del pantallazo y lo escriba (no hay que esperar a que lo dicte).

## Pasos (deterministas)
1. Ver qué sesión falta:
   ```powershell
   Set-Location "C:\Users\Invitado Q&P\pnc360s\panel"; & "$env:USERPROFILE\nodejs\node.exe" verificar_sesiones.js
   ```
2. Lanzar el login que corresponda **en segundo plano** (sin `| Out-String`):
   - Agente: `Remove-Item capturas\agente-captcha.png -ErrorAction SilentlyContinue; & "$env:USERPROFILE\nodejs\node.exe" login_agente_remoto.js`
   - Empresa: `Remove-Item capturas\empresa-captcha.png -ErrorAction SilentlyContinue; & "$env:USERPROFILE\nodejs\node.exe" login_empresa_remoto.js`
3. Esperar a que exista `capturas\agente-captcha.png` o `capturas\empresa-captcha.png` (bucle de hasta 30 s con `Test-Path`).
4. Leer la imagen con Read. El código son 4–5 letras a la derecha de "Verification Code". Ojo con l/I, o/0.
5. Escribir el código, sin salto de línea:
   `Set-Content -Path captcha.txt -Value '<codigo>' -NoNewline -Encoding ascii`
6. Esperar en la salida del proceso `LOGIN OK` (sesión guardada en `sesion_agente.json` / `sesion.json`).
   - Si sale `LOGIN_FALLO`, el script refresca el captcha y deja un pantallazo nuevo: volver al paso 3.
   - Si sale `ERROR ... #jcaptchaCode`, la página cambió: relanzar desde el paso 2.
7. Confirmar con `verificar_sesiones.js` y volver a lo que se estaba haciendo (p. ej. `desplegar.ps1 -Forzar -SoloSerial <s>`).

## Reglas
- Credenciales solo en `..\.env` (PANEL_* empresa, AGENT_* agente). Nunca imprimirlas.
- La cuenta de agente ve todas las empresas: solo se trabaja en SEGURIDAD SAN MARTIN LTDA.
