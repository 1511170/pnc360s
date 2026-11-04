---
name: estado-radios
description: Resume el avance del despliegue de los 38 radios PNC360S de SAN MARTIN (cuántos LISTOS, en línea, con falla, faltantes, tarjetas usadas por tipo) desde inventario.csv y data\radios.json. Usar cuando el usuario pregunte cómo va, cuántos faltan, qué radios llevan PTT-Premium o pida un informe.
---

# Estado del despliegue (solo lectura)

Ejecutar desde `C:\Users\Invitado Q&P\pnc360s`:

```powershell
$inv = @(Import-Csv inventario.csv -Encoding UTF8)
$rad = (Get-Content data\radios.json -Raw -Encoding UTF8 | ConvertFrom-Json).radios
$ok  = @($inv | Where-Object { $_.permisos_ok -eq 'si' -and $_.launcher_ok -eq 'si' -and $_.apn_ok -eq 'si' -and $_.wifi_ok -eq 'si' -and $_.panel -eq 'OK' -and $_.estado_app -eq 'EN_LINEA' })
"LISTOS: $($ok.Count) de 38"
"Con falla/pendiente: " + (($inv | Where-Object { $ok.imei -notcontains $_.imei } | ForEach-Object { "#$($_.n) $($_.serial_etiqueta) ($($_.notas))" }) -join '; ')
"Sin procesar: " + (($rad | Where-Object { $inv.imei -notcontains $_.imei } | ForEach-Object { "#$($_.n)" }) -join ', ')
"Tarjetas: " + (($inv | Group-Object tarjeta | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ' ')
"PTT-Premium: " + (($inv | Where-Object { $_.tarjeta -eq 'PTT-Premium-Lic' } | ForEach-Object { "#$($_.n) $($_.serial_etiqueta)" }) -join ', ')
```

- El saldo real de tarjetas del panel aparece en el log del último radio recargado (`PASO 4 SALDO_DESPUES` en `logs\desplegar_*.log`).
- Reparto acordado: 27 full-feature (radio 1, #38 y los 25 siguientes) + 11 PTT-Premium-Lic (los últimos 11) + 1 dispatcher-only (dp1, ya asignada).
- Pendiente externo: las SIM Alai no tienen servicio (líneas sin activar); los radios se verifican en línea por wifi QUALITY CLARO.
- Presentar el resumen en español, breve, con tabla si hay varios radios.
