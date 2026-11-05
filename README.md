# Despliegue de radios Hytera PNC360S — SEGURIDAD SAN MARTIN LTDA

Automatización determinista para dejar 38 radios PNC360S (Android 7.1.2) listos para PTT sobre la plataforma
**PocStars**: app SSAPP instalada y configurada por adb, APN de Alai, wifi, alta completa en el panel web
(cuenta de agente + cuenta de empresa, tarjeta anual y grupo) y verificación de que la app queda en línea.

**Estado al 2026-11-04 17:41: 38 de 38 radios LISTOS** (27 full-feature + 11 PTT-Premium-Lic, todos en el grupo GENERAL).
Ver `REPORTE.md` / `reporte.html` (regenerar con `reporte.ps1`).

> ⚠ Este repositorio contiene IMEI, ICCID y seriales (`data\`, `inventario.*`, `REPORTE.md`). Es solo local:
> **no subirlo a ningún remoto**. Las credenciales y el wifi viven en `.env`, que no se versiona.

## Requisitos (PC Windows)
- adb: `%USERPROFILE%\platform-tools\adb.exe` (platform-tools 37.0.1).
- Node portable: `%USERPROFILE%\nodejs\node.exe` + Playwright 1.64 (usa Microsoft Edge instalado, `channel: 'msedge'`).
- `.env` en la raíz con: `PANEL_URL, PANEL_USER, PANEL_PASS` (empresa), `AGENT_URL, AGENT_USER, AGENT_PASS` (agente), `WIFI_SSID, WIFI_PASS`.
- APK `apk\SSAPP_2.9.5.7.apk` (no versionado; SHA256 `128F98434727F73C44EA6A16D18167AD8B55E1B2DF1C9B5BF0AE64E0D0478692`).
- En cada radio: **USB debugging** activo (Settings → About phone → Build number ×7 → Developer options → USB debugging).

## Uso rápido
```powershell
# varios radios a la vez (recomendado): un proceso por radio conectado, hasta 14
powershell -ExecutionPolicy Bypass -File .\desplegar.ps1 -Paralelo 14 -PanelParalelo 3
# interfaz de avance (progreso.html, se abre en Edge y se actualiza cada 5 s)
powershell -ExecutionPolicy Bypass -File .\ver_progreso.ps1 -Max 14
# monitor: termina y avisa ante fallas, sesiones vencidas, desconexiones; resumen cada 10 min
powershell -ExecutionPolicy Bypass -File .\monitor.ps1 -Resumen 10
# reporte para imprimir
powershell -ExecutionPolicy Bypass -File .\reporte.ps1
```
Otros modos de `desplegar.ps1`: sin opciones (un radio), `-SoloSerial <s>`, `-Forzar`, `-SoloVerificar`, `-Continuo` (uno tras otro),
`-Omitir <s>`, `-Tarjeta <tipo>`, `-SinPanel`, `-RehacerApn`, `-PruebaCruce`.
Una sola automatización suelta: `.\paso.ps1 -Serial <s> -Paso Wifi|Apn|Panel|App`.

## Flujo por radio (`desplegar.ps1`)
1. Lee modelo, IMEI, ICCID e IMSI (espera hasta 90 s si el radio está recién encendido) y los **cruza con `data\radios.json`**: si la SIM no corresponde al radio, PARA sin tocarlo.
2. Instala SSAPP 2.9.5.7 (si adb pierde la respuesta, comprueba la versión instalada y reintenta), concede 7 permisos + 3 appops, lista blanca de batería, launcher PocStars y desactiva HyTalk (`pm enable com.hytera.ocean` lo revierte).
3. **APN** `alai` (MCC 732 / MNC 111) por la interfaz (`lib\apn.ps1`): shell no puede escribir APN en Android 7.1. Revisa los campos antes de guardar y exige la confirmación del sistema en logcat.
4. Hora automática + **wifi** de `.env` por la interfaz (`lib\wifi.ps1`): `svc wifi enable` no funciona en este radio.
5. **Panel PocStars** (`lib\panel.ps1` → `panel\alta_panel.js`), en dos tramos con turno propio:
   - Agente (de a un radio): Add Terminal con *Company Administrator Binding* → Test → Test End. Nunca "Fault machine".
   - Empresa (de a un radio): Terminal Activation → 1 tarjeta anual (reservada por IMEI en `data\reservas_tarjeta.json`) → Join Group GENERAL.
   - Cada paso revisa antes de actuar: repetir nunca duplica ni gasta otra tarjeta. Tiempo máximo 4 min por tramo.
6. Relanza la app y verifica **EN LÍNEA** y grupo **GENERAL**. Registra en `inventario.csv/md`, `radios.json`, `ESTADO.md` (bloque AUTO) y logs.

`LISTO` solo si app, permisos, launcher, APN, wifi y panel están OK y la app está en línea en GENERAL.

## Paralelo y robustez
- Coordinador (`-Paralelo N`): un proceso hijo por radio (`-SoloSerial X -Hijo`); reintenta automáticamente una vez si un radio termina con fallas; no duplica radios que ya tienen proceso.
- Candados entre procesos (`lib\base.ps1`: `Con-Candado` / `Con-Cupo`, Mutex/Semaphore con nombre `Global\pnc360s_*`): inventario, tarjetas, panel_agente, panel_empresa.
- Escrituras seguras (temporal + reemplazo) para inventario y reservas: un corte de luz no los deja vacíos.
- Log general `logs\desplegar_AAAAMMDD.log` (cada línea con `[#n serial]`), detalle por radio `logs\radio_<serial>_AAAAMMDD.log`, paso actual `logs\en_curso\<serial>.txt`, resultado `logs\resultados\<serial>.txt`.

## Estructura
| Ruta | Qué es |
|---|---|
| `desplegar.ps1` | Script mayor: un radio, bucle o coordinador paralelo |
| `lib\base.ps1` | Log, adb, candados, contexto por radio |
| `lib\ui.ps1` | Teclas, lectura de pantalla (uiautomator con reintentos), teclado, escala de pantalla |
| `lib\apn.ps1` / `lib\wifi.ps1` | APN y wifi por la interfaz |
| `lib\panel.ps1` | Tramos agente/empresa del panel |
| `paso.ps1` | Ejecuta una automatización suelta |
| `ver_progreso.ps1` | Interfaz `progreso.html` (qué conectar/retirar, radios sin depuración USB) |
| `monitor.ps1` | Vigilancia y avisos |
| `reporte.ps1` | `REPORTE.md` + `reporte.html` (imprimible) |
| `panel\alta_panel.js` | Alta en el panel (Playwright), `--parte=agente|empresa`, `--solo-ver` |
| `panel\login_*_remoto.js` | Login con captcha (agente / empresa) |
| `panel\verificar_sesiones.js` | ¿Sesiones del panel activas? |
| `data\radios.json` | Fuente de verdad de los 38: etiqueta, IMEI, ICCID, lote |
| `.claude\skills\` | Skills: `desplegar-radios`, `login-panel`, `estado-radios` |
| `CLAUDE.md`, `MEMORY.md`, `ESTADO.md` | Contexto, aprendizajes y avance |

## Copia en GitHub (subida puntual, sin dejar nada conectado)
El repositorio vive en este PC y **no tiene remote**. Para dejar una copia en GitHub se usa `subir_github.ps1`:
1. En github.com, crear un repositorio **privado y vacío**. Luego crear un *fine-grained token* que venza en 1 día, solo para ese repositorio, con **Contents: Read and write**.
2. En una ventana normal de PowerShell (el token no se pega en el chat):
   `powershell -ExecutionPolicy Bypass -File .\subir_github.ps1 -Repo https://github.com/<usuario>/pnc360s`
3. El script hace esto, en orden:
   - comprueba que no haya cambios sin commit;
   - comprueba que `.env`, las sesiones y el APK no estén versionados;
   - comprueba que el repositorio de GitHub sea **privado** (si es público, no sube nada);
   - hace el push con el token solo en memoria;
   - verifica que no quedaron ni remote ni credenciales guardadas.
4. Borrar el token en GitHub. Con `-QuitarGit` también se borra el git portátil del PC.

Para actualizar la copia más adelante se repite lo mismo con un token nuevo.

## Pendientes externos
- **SIM Alai sin servicio**: las líneas no están activas (APN `alai` ya configurado). Al activarlas, reiniciar los radios y comprobar registro.
- Radio #3: SIM de otro rango (…0034780); verificar que conecte al activar.
- Bloqueo de pantalla: sigue el de fábrica (deslizar); quitarlo solo es posible como "None" y no es reversible a deslizar.
