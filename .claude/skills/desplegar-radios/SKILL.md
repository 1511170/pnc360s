---
name: desplegar-radios
description: Configura radios Hytera PNC360S de SEGURIDAD SAN MARTIN uno a uno con el script determinista desplegar.ps1 (app SSAPP, permisos, launcher, APN alai, wifi, alta completa en el panel PocStars con tarjeta anual y grupo GENERAL, verificación en línea). Usar cuando el usuario pida configurar, desplegar, procesar, repetir o revisar uno o varios radios PNC360S, o arrancar el modo continuo.
---

# Desplegar radios PNC360S (determinista)

Todo lo hace `desplegar.ps1` en la raíz del proyecto (`C:\Users\Invitado Q&P\pnc360s`). **No improvises pasos a mano**: si algo falla, se corrige el script y se repite. Las automatizaciones están en `lib\*.ps1` y `panel\alta_panel.js`.

## 0. Antes de empezar (siempre)
1. Sesiones del panel:
   ```powershell
   Set-Location "C:\Users\Invitado Q&P\pnc360s\panel"; & "$env:USERPROFILE\nodejs\node.exe" verificar_sesiones.js
   ```
   Si alguna sale `VENCIDA`, usa la skill **login-panel** antes de seguir.
2. Radios conectados: `& "$env:USERPROFILE\platform-tools\adb.exe" devices -l`

## 1. Ejecutar
Desde la raíz del proyecto:

| Caso | Comando |
|---|---|
| Un radio (el conectado) | `powershell -ExecutionPolicy Bypass -File .\desplegar.ps1` |
| Un radio concreto | `... .\desplegar.ps1 -SoloSerial <serial adb>` |
| Repetir uno ya hecho / que falló | `... .\desplegar.ps1 -Forzar -SoloSerial <serial>` |
| Solo revisar, sin cambiar nada | `... .\desplegar.ps1 -SoloVerificar -SoloSerial <serial>` |
| **Varios a la vez (recomendado)** | `... .\desplegar.ps1 -Paralelo 10` → un proceso por radio conectado; panel de a 2 (candados). Aprobado por el usuario el 2026-11-04 |
| Bucle para todos (uno tras otro) | `... .\desplegar.ps1 -Continuo` → **solo con aprobación explícita del usuario** (gasta tarjetas anuales) |

- Corre en primer plano con timeout 600000 para un radio; el modo continuo en segundo plano.
- Una sola automatización suelta: `.\paso.ps1 -Serial <s> -Paso Wifi|Apn|Panel|App`.

## 2. Leer el resultado
- `LISTO`: app, permisos, launcher, APN, wifi y panel OK, y la app EN LÍNEA en el grupo GENERAL. Pitido doble.
- `YA_HECHO`: ya estaba completo (usa `-Forzar` solo si hay que repetir).
- `PARADO`: el script no tocó el radio (SIM cruzada, IMEI fuera de `data\radios.json`, modelo distinto, otra firma de APK). Informa el motivo exacto al usuario; **no desinstales ni cambies SIM por tu cuenta**.
- `FALLA`: mira la línea `Verificación:` y las líneas `panel>`:
  - `panel=SESION_AGENTE_VENCIDA` / `SESION_EMPRESA_VENCIDA` → skill **login-panel** y repetir con `-Forzar`.
  - `panel=PARADO ... EMPRESA_NO_HAY_TARJETA_...` → se acabó ese tipo de tarjeta: **parar y preguntar al usuario**.
  - `APN FALLÓ` / `WIFI FALLÓ` → repetir con `-Forzar`. Si se repite, ver la pantalla: `adb -s <s> shell screencap -p /sdcard/s.png` + `adb -s <s> pull /sdcard/s.png <archivo>` y leer la imagen (no usar `exec-out >`, corrompe el PNG).
- Capturas del panel por IMEI: `panel\capturas\alta\<IMEI>\`. Log completo: `logs\desplegar_AAAAMMDD.log`.

## 3. Reglas que no se rompen
- Tarjetas: `-Tarjeta auto` (por defecto) = full-feature hasta 27 en el inventario (radio 1, #38 y los 25 siguientes), luego PTT-Premium-Lic (los últimos 11). Pedido del usuario: los últimos 11 son los premium.
- Cuenta de agente: solo SEGURIDAD SAN MARTIN LTDA; no recargas; nunca "Fault machine". No tocar ptt1-ptt4, dp1 ni el grupo "test".
- Credenciales y wifi solo en `.env`. Nunca en scripts ni `.md`.
- "Reset to default" en la lista de APN borra APN sin preguntar: no pulsarlo a mano.
- Tras cada radio, `inventario.csv/md`, `ESTADO.md` (bloque AUTO) y `data\radios.json` los actualiza el script; no editarlos a mano salvo corrección acordada.

## 4. Al terminar
Resume al usuario: radios LISTOS / con falla / parados, tarjetas usadas por tipo (columna `tarjeta` de `inventario.csv`) y pendientes. Para el resumen usa la skill **estado-radios**.
