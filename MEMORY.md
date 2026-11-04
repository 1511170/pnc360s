# Memoria del proyecto

## Decisiones
- 2026-11-03: se usa adb en Windows, no WSL. WSL requería admin, reinicio y usbipd para pasar el USB; adb de Windows reconoció el equipo a la primera.
- Los permisos se conceden por adb (`pm grant` + `appops`) en vez de aceptar los diálogos en cada celular.
- Launcher por defecto: `cmd package set-home-activity com.shanlitech.ptt/com.shanli.pocstar.SplashActivity` (funciona en Android 7.1.2).
- Node portable en `%USERPROFILE%\nodejs` (winget pedía UAC). Playwright usa Edge (`channel: 'msedge'`) porque la descarga de Chromium no avanzó. `npx` falla por el `&` de "Q&P": llamar `node.exe` directo.

## Fuente de verdad de los 38 radios
- `data\radios.json` (de `docs\sanmartin_38_radios_serial_imei_sim.pdf`, OC 26100109): por radio `serial_etiqueta`, `imei`, `sim_iccid`, `lote` y `serial_adb` (null hasta conectar el celular). Validado: 38 filas, IMEI Luhn OK, ICCID Luhn OK, sin repetidos, y los 38 pares serial↔ICCID coinciden con los PDFs anteriores (`data\sim_radio.json`, ya sin uso). Detalle en `data\radios_validacion.md`.
- Fila 1 = equipo de prueba: etiqueta 25N22A0316, adb cb52d27a, IMEI 865418052180187 (coincide con lo leído por adb).
- Fila 3 (25N22A0354): SIM ...0034780 de otro rango; si no conecta, cambiarla por una sobrante del lote 2 (...2673 a ...2694, ...2698, ...2699).
- Al conectar un celular: leer IMEI e ICCID por adb y buscarlos en `radios.json`; si IMEI e ICCID no apuntan a la misma fila, parar y avisar.
- Los tmpfiles.org dan HTML en la URL corta: el enlace real es el `/dl/<token>/...` de esa página.

## Aprendizajes
- El IMEI se lee sin root con `service call iphonesubinfo 1`; ICCID con `... 11`; IMSI con `... 7`. La MAC de wlan0 no se puede leer.
- El serial de adb (`cb52d27a`) NO es el serial de etiqueta de los PDFs (`25N22A####`); no hay forma de leer el de etiqueta por adb.
- Los PDFs (`docs\`) traen 38 pares serial etiqueta <-> ICCID, sin IMEI. La llave para emparejar es el **ICCID de la SIM puesta**: leerlo por adb y buscarlo en `data\sim_radio.json`. La fila 3 (ICCID ...034780) viene marcada: es de otro rango, verificar lote/plan.
- Panel manage.pocstar.com: login con captcha (lo escribe una persona; se guarda sesión en `panel\sesion.json`). Esta cuenta es de empresa (SMARTN), no de agente: no hay "Company List". Alta por IMEI = Equipment Management > Device List > "Terminal Activation" (textarea `imei`, un IMEI por línea, botón Save). Grupos: Group > Group list (grupo "test"), columna Operation > "Group User".
- 2026-11-03: Terminal Activation con 1 IMEI válido (Luhn OK, 15 dígitos) devolvió "Invalid IMEI". El formulario solo tiene textarea `imei` y Save, sin elegir tarjeta; saldo Annual 39 sin cambios. No reintentar a ciegas; falta saber si el IMEI debe estar pre-asignado a la empresa por el agente.
- Flujo real de alta (confirmado 2026-11-03):
  1. Agente admin@QAPS: Terminal > Terminal List > Add Terminal (IMEI + Company Administrator Binding) o Import Account.
  2. Agente: Terminal Test > Test > Test End > Yes (o Batch Test). No tocar "Fault machine" ni recargar desde el agente.
  3. Empresa admin@SMARTN.QAPS: Device List > Terminal Activation, pegar los IMEI y Save. La cuenta queda "Unactivated" y **no gasta tarjeta**; la app pasa de 301 a "501 Account has been expired".
  4. Recargar en la fila del IMEI: Recharge > Annual Card > tarjeta full-feature, cantidad 1, Submit, y luego la confirmación "Confirm the account numbers【IMEI】Renewal" > **Yes**. Script: `panel\recargar_uno.js <IMEI> full-feature`. Resultado: estado Normal y 1 año de vigencia. La app entra sola y muestra "No Groups" hasta que se asigna el grupo.
- HyTalk de fábrica (`com.hytera.ocean`, Hytera_HyTalk_V3.2.00.210) es otra app PTT y se abría encima de PocStars. Se desactiva con `pm disable-user --user 0 com.hytera.ocean`; aguanta reinicios y se revierte con `pm enable`. `desplegar.ps1` ya lo hace.
- Pantalla de bloqueo (tipo deslizar) tras reiniciar:
  - No hay comando `lock_settings` en 7.1.
  - `settings put secure lockscreen.disabled 1` se vuelve a 0 al arrancar.
  - El menú (`am start -a android.app.action.SET_NEW_PASSWORD`) solo ofrece None/Keypad/Password, sin Swipe: elegir None no deja volver a "deslizar" desde el menú.
- SIM, diagnóstico por adb:
  - `gsm.sim.state` (READY/ABSENT), `gsm.operator.numeric`.
  - `dumpsys telephony.registry` → `mServiceState` (0 = en servicio, 1 = fuera).
  - En `logcat -b radio`, VOICE_REGISTRATION_STATE: 1 = registrado, 12 = buscando/solo emergencia.
  - El radio no detecta SIM en caliente: hay que reiniciarlo.
  - La SIM Alai (732111) sin servicio también en otro celular: es la línea, no el radio. Con Movistar el radio registra en LTE sin problema.
- Estados de la app según el log `slclient`: 301 = el IMEI no existe (falta el agente o la activación); 501 "Account has been expired" = falta recargar la tarjeta; MainActivity sin error = en línea.
- Estado de tarjetas: antes 0; ahora Annual 39 (27 full-feature + 11 PTT-Premium + 1 dispatcher-only según el aviso). Las cuentas ptt1..4 usan Monthly Card.
- Los permisos `POST_NOTIFICATIONS` y `BLUETOOTH_*` no existen en Android 7.1.2; no se intentan.
- La app es de Shanlitech/Pocstars (`com.shanlitech.ptt`); sin alta del IMEI en el panel da "301 account unexist".

## Pendiente por definir
- Quién carga tarjetas (Terminal/Annual) al panel y de qué tipo.
- Que los otros 37 equipos tengan depuración USB activa y autorizada en este PC.

## 2026-11-04 — Automatización completa por radio
- APN en PNC360S (Android 7.1): `content` de shell da "No permission to write APN settings". Se hace por la interfaz (teclas): en la lista, foco en "New APN" + OK; en el editor, OK sobre un campo abre menú Save/Update/Delete → "Update" abre el cuadro; escribir, tocar "Done" (145,95) y ENTER. Guardar = OK + "Save".
- La lista de APN NO muestra el APN de Alai mientras la SIM no esté registrada (filtra por numeric vacío). Confirmación real: logcat "getApnFound: Apn = ... alai".
- "Reset to default" en la lista restaura APN de fábrica SIN preguntar: el script solo pulsa OK si el foco está en `dream_apn_add`.
- uiautomator devuelve "null root node" tras cerrar un cuadro hasta la siguiente tecla.
- `input keyevent 19 19 19` (varias teclas en una llamada) funciona y acelera.
- Agente: Terminal List (`/inventory/list.action`) es el inventario de IMEIs de TODOS los clientes. Add Terminal (`#account`, `#bindType1` = Company Administrator Binding, `#save1`) no pide empresa; la empresa lo toma con Terminal Activation. Terminal Test: Pending test → Test → Testing → Test End (+confirmar). "Fault machine" nunca.
- Empresa: Join Group abre `/group/join.action?id=...`; fila GENERAL con botón "Join Group"/"Exit Group". La tabla tarda en refrescar: reabrir el diálogo para comprobar.
- dp1 es despachador: está en Dispatcher List (`/dispatcher/dispatcherList.action`), no en Device List.
- Radio #38 con SIM Alai lote 2 (…0026726): igual que la del radio 1, sin servicio con APN puesto. Las líneas Alai no están activas (pendiente Paola/Alai).
- Captcha: lo leo yo del pantallazo (autorizado por el usuario).
- Tarjetas: 27 full-feature + 11 PTT-Premium + 1 dispatcher al inicio. Usadas: radio 1 y #38 (full-feature), dp1 (dispatcher). Quedan 25 full-feature + 11 PTT-Premium = 36 para 36 radios.
- Wifi (2026-11-04): `svc wifi enable` NO enciende el wifi en el PNC360S; se hace en Ajustes (fila WLAN + OK). En la lista, OK sobre la red abre el cuadro de clave (campo `password`); escribir, "Done" (145,95) y ENTER. OK sobre una red guardada solo ofrece "Delete" (olvidar). Red y clave en `.env`.
- Sin red el radio queda con fecha 2019; con wifi + auto_time se corrige.
- Prueba completa radio #38 (2026-11-04 13:59): LISTO, EN_LINEA, grupo GENERAL, panel Online.
- Estructura: automatizaciones en `lib\*.ps1` (dot-source) + `paso.ps1` para correr una sola. Pedido del usuario: cada automatización como script reutilizable por el script mayor.
- PowerShell: `sc` es alias de Set-Content y los alias ganan a las funciones: no nombrar funciones como alias.
- Paralelo (2026-11-04): `desplegar.ps1 -Paralelo 10` = coordinador + 1 proceso hijo por radio (`-SoloSerial X -Hijo`). Candados con Mutex/Semaphore con nombre (`Global\pnc360s_*`, lib\base.ps1 `Con-Candado`/`Con-Cupo`): inventario, tarjetas (reserva en data\reservas_tarjeta.json) y panel (2 a la vez). Probado con 4 procesos: cupo respetado.
- PowerShell: `R` es alias de Invoke-History (igual que `sc`); variables NO distinguen mayúsculas ($reservas pisa $Reservas).
- Fallas vistas: Terminal Activation a veces tarda >15 s (ahora espera 40 s y relee la lista); el editor de APN a veces no abre (ahora 2 intentos).
- Radios 4 y 5 LISTOS en modo fila; #6 repetido en paralelo.
