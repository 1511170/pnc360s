# Estado

Última actualización: 2026-11-03

## Avance: 1 de 38 equipos (equipo de prueba)

| Fase | Estado |
|------|--------|
| Instalar SSAPP + permisos por adb (equipo 1) | Hecho |
| Launcher por defecto = PocStars (equipo 1) | Hecho (falta probar tras reinicio) |
| Referencia de los 38 radios (`data\radios.json`: serial etiqueta, IMEI, ICCID) | Hecho y validado |
| Entrar al panel con Playwright | Hecho (login con captcha manual; sesión en `panel\sesion.json`) |
| Dar de alta IMEI en el panel | **BLOQUEADO: 0 tarjetas disponibles** |
| Script `desplegar.ps1` para los 37 restantes | Pendiente |

## Avance 2026-11-03 (paso 3 hecho con el equipo 1)
- El agente dio de alta el IMEI 865418052180187. En la empresa, Terminal Activation respondió "Saved successfully".
- En Device List el IMEI aparece como **Unactivated**, sin servicio. Saldo sin cambios: Annual 39.
- La app ya no da 301; ahora da **"501 Account has been expired"** porque la cuenta no tiene tarjeta.
- Siguiente paso, pendiente de autorización: Recharge > Annual Card > full-feature × 1 para ese IMEI.

## Bloqueo anterior (resuelto: IMEI no existía en el agente)
Tarjetas ya cargadas: el panel muestra Annual Cards 39 (Terminal 0, Monthly 0). Se intentó dar de alta SOLO el IMEI del equipo 1 (865418052180187) en Device List > Terminal Activation y el panel respondió **"Invalid IMEI:865418052180187"**. No se activó nada ni se gastó tarjeta (saldo sigue en 39; cuentas sin cambios: ptt1..4). Captura: `panel\capturas\10-resultado.png`. Causa por confirmar: el IMEI probablemente debe estar registrado/asignado a esta empresa desde la cuenta de agente antes de activarlo. El formulario no permite elegir tipo de tarjeta.

## Bloqueo anterior (resuelto: sin tarjetas)
En el panel de SEGURIDAD SAN MARTIN LTDA, Equipment Management > Device List muestra
`AVL. Terminal Cards: 0 | AVL. Annual Cards: 0 | AVL. Monthly Cards: 0`.
Terminal Activation (alta por IMEI) necesita tarjetas. No se activó ningún IMEI. Hay que cargar tarjetas desde la cuenta de agente o confirmar con quien administra las licencias.

## Estado del panel (empresa SMARTN)
- 5 cuentas: ptt1..ptt4 (prueba, PTT-ALL-Lic, Monthly Card, vigencia 2026-11-03 ~ 2026-12-03) y dp1 (consola).
- 1 grupo: "test" (4 usuarios).

## Equipo 1 (serial adb cb52d27a)
- IMEI 865418052180187, ICCID SIM 8957287071300004858 (= fila 1 de los PDFs, serial etiqueta 25N22A0316), IMSI 732111282012507, operador "Alai Secure".
- App instalada y con permisos; abre sin diálogos.
- La SIM no está registrada en la red móvil ahora (por wifi sí hay red).
- Configurado de nuevo con `desplegar.ps1 -Forzar -SoloSerial cb52d27a`: LISTO (APK, permisos y launcher verificados).
- 2026-11-03 19:12: recargado con Annual Card **full-feature x1**. La cuenta queda en estado Normal, vigencia 2026-11-03 ~ 2027-11-03. Saldo Annual: 38 (26 full-feature + 11 PTT-Premium + 1 dispatcher).
- **EN LÍNEA**: la app entra sola por IMEI y muestra "No Groups" (aún sin grupo).
- Falta: crear el grupo de radios y meterlo (después de los otros 37).
- **Prueba de SIM, 2026-11-03:**
  - La SIM Alai en otro celular tampoco tiene servicio, así que el problema es la línea o la SIM de Alai, no el radio.
  - Con una SIM de Movistar el radio, tras reiniciar, registra en LTE "TIGO" 732123 con -69 dBm y voz y datos OK. El radio y sus bandas están bien.
  - El radio no detecta una SIM cambiada en caliente: hay que reiniciarlo.
  - Pendiente: que Alai active las líneas o confirme su estado y el APN.
- (Antes) **Red móvil: sin servicio.** El radio ve celdas (estado de voz 12, "buscando, solo emergencia"), pero la SIM Alai (732111) no se registra: señal -120 y datos fuera de servicio. Hoy solo funciona por wifi. Pruebas pendientes: SIM Alai en otro celular, SIM conocida en este radio, y confirmar con Alai que las líneas estén activas y cuál es el APN.
- Tras reiniciar: aparece pantalla de bloqueo (deslizar), la app arranca sola y vuelve a entrar por wifi en ~1,5 min, y HOME abre PocStars.
- Encontrado: app de fábrica **HyTalk** de Hytera (`com.hytera.ocean`), otra app PTT que se abrió encima de PocStars. Por decidir si se desactiva (`pm disable-user`, reversible).

<!-- AUTO:INICIO (lo escribe desplegar.ps1; no editar a mano) -->
## Despliegue automático (actualizado 2026-11-04 17:41)
- COMPLETOS (adb + APN + wifi + panel + app en línea): **38 de 38** · configurados por adb: 38
- En línea: 38 · Sin red (SIM Alai sin activar): 0 · Con panel pendiente: 0
- Ver detalle en inventario.md.
<!-- AUTO:FIN -->

## 2026-11-04 — Prueba SIM Alai lote 2 (radio #38)
- Radio #38 (25N22A0239, adb cb41d2b0, IMEI 865418052181011) con su SIM 8957287071600026726 (coincide con radios.json). APN `alai` (MCC 732 / MNC 111) creado y reiniciado: sigue SIN SERVICIO (voz 12 / datos 2, sin operador). Igual que el radio 1 con SIM lote 1 (8957287071300004858).
- Conclusión: dos SIM de lotes distintos en dos radios fallan; la Movistar sí registra → líneas Alai no activas en red. Pasar ambos ICCID a Paola (Alai).
- dp1@SMARTN.QAPS recargado con dispatcher-only (vence 2027-12-02). Tarjetas anuales: 37.

## 2026-11-04 17:41 — DESPLIEGUE COMPLETO: 38 de 38 LISTOS
- Todos con SSAPP + permisos + launcher + APN alai + wifi QUALITY CLARO + panel (agente, activación, tarjeta anual, grupo GENERAL) y app EN LÍNEA.
- Tarjetas: 27 full-feature + 11 PTT-Premium-Lic (#17, #18, #25, #26, #27, #29, #30, #31, #33, #36, #37). Consola dp1: dispatcher-only.
- Modo paralelo: hasta 12 radios conectados y 9 procesándose a la vez sin desconexiones.
- Pendiente externo: activación de las líneas Alai (SIM sin servicio). Al activarlas: reiniciar radios y comprobar registro; revisar la SIM del #3 (otro rango).
- Reporte: REPORTE.md / reporte.html (regenerar con reporte.ps1). Repositorio git local creado (no subir a remotos: contiene IMEI/ICCID).
