# Proyecto PNC360S: despliegue masivo de SSAPP

## Objetivo
Instalar la app PoC SSAPP (`com.shanlitech.ptt`) en 38 radios PNC360S (1 de prueba + 37), con permisos ya concedidos y un inventario de IMEI/serial.

## Entorno
- PC Windows 11, PowerShell. WSL no está instalado ni hace falta: se trabaja con adb de Windows.
- adb: `C:\Users\Invitado Q&P\platform-tools\adb.exe` (platform-tools 37.0.1).
- APK: `apk\SSAPP_2.9.5.7.apk`, SHA256 `128F98434727F73C44EA6A16D18167AD8B55E1B2DF1C9B5BF0AE64E0D0478692`. Origen: https://short.do/t4FLx7 (redirige a un adjunto de WhatsApp Business).
- Equipo: Android 7.1.2 (SDK 25), armeabi-v7a, USB VID_05C6 PID_9039.

## Comandos que funcionan (sin tocar el celular)
- Serial: `adb get-serialno`
- IMEI: `adb shell service call iphonesubinfo 1` (el Parcel viene en UTF-16, un dígito cada dos bytes; ej. `865418052180187`).
- Instalar: `adb -s <serial> install -r apk\SSAPP_2.9.5.7.apk`
- Permisos runtime: `adb shell pm grant com.shanlitech.ptt <permiso>` para RECORD_AUDIO, CAMERA, ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION, READ_PHONE_STATE, READ/WRITE_EXTERNAL_STORAGE.
- Overlay y otros: `adb shell appops set com.shanlitech.ptt SYSTEM_ALERT_WINDOW allow` (igual WRITE_SETTINGS y GET_USAGE_STATS).
- Batería: `adb shell dumpsys deviceidle whitelist +com.shanlitech.ptt`

## Script de despliegue: `desplegar.ps1`
Se ejecuta con `powershell -ExecutionPolicy Bypass -File .\desplegar.ps1 [opciones]`.
- Sin opciones: procesa UN equipo y termina.
- `-SoloVerificar`: solo lee y compara, no cambia nada.
- `-Forzar`: reprocesa un equipo ya hecho.
- `-SoloSerial <serial adb>`: procesa solo ese equipo.
- `-Continuo`: bucle para los demás. **Solo con aprobación del usuario.**
- `-Paralelo N`: **varios radios a la vez** (aprobado por el usuario). Un proceso hijo por radio conectado, hasta N; el panel va en dos tramos (agente / empresa) de a un radio cada uno, con candados. Inventario y tarjetas con candado entre procesos; la tarjeta se reserva en `data\reservas_tarjeta.json`. Detalle por radio en `logs\radio_<serial>_AAAAMMDD.log`; paso actual en `logs\en_curso\<serial>.txt`.
- `-Omitir <serial>`: el bucle no toca ese radio.
- `-PruebaCruce`: prueba la lógica de cruce IMEI/ICCID.

- `-Tarjeta <tipo>`: tarjeta anual del panel (`full-feature` por defecto; `PTT-Premium-Lic` cuando se acaben las full-feature).
- `-SinPanel`: omite los pasos del panel. `-RehacerApn`: vuelve a crear el APN.

Automatizaciones en scripts separados (`lib\`), que `desplegar.ps1` carga y usa para cada radio:
- `lib\base.ps1`: log, pitido, llamada a adb.
- `lib\ui.ps1`: manejo de pantalla (teclas, lectura uiautomator con reintentos, despertar/restaurar pantalla).
- `lib\apn.ps1`: `Configurar-Apn` (APN alai por la interfaz, revisa campos y confirmación del sistema).
- `lib\wifi.ps1`: `Configurar-Wifi` (red/clave de `.env` WIFI_SSID/WIFI_PASS; enciende WLAN por la interfaz porque `svc wifi enable` no funciona en este radio).
- `lib\panel.ps1`: `Paso-Panel` → `panel\alta_panel.js`.
- `paso.ps1 -Serial <s> -Paso Wifi|Apn|Panel|App`: corre una sola automatización suelta.

Flujo por radio (todo completo y revisado, uno a uno):
1. Cruce IMEI/ICCID con `radios.json`.
2. APK + permisos + launcher + HyTalk desactivado.
3. APN `alai` (MCC 732 / MNC 111, sin usuario/clave) **por la interfaz** (shell no puede escribir APN). Se revisan los campos antes de guardar y el sistema debe confirmar el APN.
4. Panel: `panel\alta_panel.js <IMEI> <tarjeta>` → agente (Add Terminal con Company Administrator Binding, Test, Test End) + empresa (Terminal Activation, 1 tarjeta anual, grupo GENERAL). Cada paso revisa antes de actuar: se puede repetir sin duplicar.
5. Wifi de `.env` + hora automática.
6. Relanza la app y comprueba EN_LINEA y grupo GENERAL en pantalla.
- Resultado `LISTO` solo si app, permisos, launcher, APN, wifi y panel están OK y la app está EN LÍNEA en GENERAL.
- Si una sesión del panel vence (código 2 agente / 3 empresa): `node panel\login_agente_remoto.js` o `node panel\login_empresa_remoto.js`, leer el captcha de `panel\capturas\*-captcha.png`, escribirlo en `panel\captcha.txt` y repetir con `-Forzar`.

Funcionamiento:
- Cruza IMEI e ICCID con `data\radios.json` y PARA si la SIM no corresponde al radio.
- Escribe `inventario.csv/md`, la columna `serial_adb` de `radios.json`, el bloque AUTO de `ESTADO.md` y el log `logs\desplegar_AAAAMMDD.log`.
- Debe guardarse en UTF-8 **con BOM**; si no, PowerShell 5.1 rompe los acentos.

## Cuentas del panel (credenciales solo en `.env`)
- **Empresa:** `PANEL_USER`, admin de SEGURIDAD SAN MARTIN LTDA. Hace Terminal Activation, recargas y grupos. Sesión en `panel\sesion.json`.
- **Agente:** `AGENT_USER`. Ve **todas** las empresas. Sesión en `panel\sesion_agente.json`.
  - Solo se usa para Add Terminal / Import Account y Terminal Test / Batch Test.
  - **Solo** en SEGURIDAD SAN MARTIN LTDA. No se tocan las demás empresas, no se hacen recargas (las 39 tarjetas ya están en la empresa) y no se toca "Fault machine".

## Reglas
- Si un equipo ya tiene la app con otra firma (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`), no desinstalar sin preguntar: se pierde su configuración.
- Una fila por serial en `inventario.csv`, sin duplicados.
- Actualizar `ESTADO.md` e `inventario.md` tras cada equipo.
- Los IMEI/seriales no salen de esta carpeta.

## Archivos
- `inventario.csv` / `inventario.md`: listado de equipos.
- `ESTADO.md`: avance y pendientes.
- `MEMORY.md`: decisiones y aprendizajes.

## Git
- Repositorio local (contiene IMEI/ICCID): **no agregar remotos ni guardar credenciales**. La única salida es la copia puntual a un repo **privado** de GitHub con `subir_github.ps1`, que corre el usuario con su token. Claude nunca maneja el token.
- Git portátil: `%USERPROFILE%\mingit\cmd\git.exe` (MinGit 2.47.1, sin admin). Ej.: `& "$env:USERPROFILE\mingit\cmd\git.exe" status`.
- Commits en español, descriptivos, agrupados por tema; `.env`, sesiones, logs, capturas y el APK están en `.gitignore`.
