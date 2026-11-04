<#
.SYNOPSIS
  Genera el reporte del despliegue desde data\radios.json + inventario.csv + data\reservas_tarjeta.json:
    - REPORTE.md   (tablas Markdown)
    - reporte.html (página para imprimir / guardar como PDF: Ctrl+P)
  Solo lee; se puede correr cuantas veces se quiera. Contiene IMEI e ICCID: NO sale de esta carpeta.
  Uso: powershell -ExecutionPolicy Bypass -File .\reporte.ps1
#>
$ErrorActionPreference = 'Stop'
$Raiz = $PSScriptRoot
$Utf8 = New-Object System.Text.UTF8Encoding $false
function E([string]$t) { [System.Net.WebUtility]::HtmlEncode($t) }

$radios = @((Get-Content (Join-Path $Raiz 'data\radios.json') -Raw -Encoding UTF8 | ConvertFrom-Json).radios | Sort-Object { [int]$_.n })
$inv = @{}; foreach ($r in @(Import-Csv (Join-Path $Raiz 'inventario.csv') -Encoding UTF8)) { $inv[$r.imei] = $r }
$resv = @{}
$fr = Join-Path $Raiz 'data\reservas_tarjeta.json'
if (Test-Path $fr) { try { (Get-Content $fr -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $resv[$_.Name] = $_.Value } } catch {} }

$filas = foreach ($r in $radios) {
  $i = $inv[$r.imei]
  $ok = $i -and $i.permisos_ok -eq 'si' -and $i.launcher_ok -eq 'si' -and $i.apn_ok -eq 'si' -and $i.wifi_ok -eq 'si' -and $i.panel -eq 'OK' -and $i.estado_app -eq 'EN_LINEA'
  $tar = if ($i -and $i.tarjeta) { $i.tarjeta } elseif ($resv.ContainsKey($r.imei)) { "$($resv[$r.imei]) (reservada)" } else { '' }
  $estado = if ($ok) { 'LISTO' } elseif ($i) { 'PENDIENTE' } else { 'SIN PROCESAR' }
  $falta = @()
  if ($i -and -not $ok) {
    if ($i.apn_ok -ne 'si') { $falta += 'APN' }
    if ($i.wifi_ok -ne 'si') { $falta += 'wifi' }
    if ($i.panel -ne 'OK') { $falta += 'panel' }
    if ($i.estado_app -ne 'EN_LINEA') { $falta += 'verificación en línea' }
  }
  [pscustomobject]@{
    n = [int]$r.n; etiqueta = $r.serial_etiqueta; adb = $(if ($i) { $i.serial_adb } else { $r.serial_adb }); imei = $r.imei; iccid = $r.sim_iccid; lote = $r.lote
    tarjeta = $tar; grupo = $(if ($i) { $i.grupo } else { '' }); app = $(if ($i) { $i.estado_app } else { '' })
    apn = $(if ($i) { $i.apn_ok } else { '' }); wifi = $(if ($i) { $i.wifi_ok } else { '' }); panel = $(if ($i) { $i.panel } else { '' })
    estado = $estado; falta = ($falta -join ', '); fecha = $(if ($i) { $i.fecha } else { '' }); nota = $(if ($i) { $i.notas } else { $r.nota })
  }
}
$nListo = @($filas | Where-Object estado -eq 'LISTO').Count
$nFull = @($filas | Where-Object { $_.tarjeta -like 'full-feature*' }).Count
$nPrem = @($filas | Where-Object { $_.tarjeta -like 'PTT-Premium*' }).Count
$pend = @($filas | Where-Object estado -ne 'LISTO')
$hoy = Get-Date -Format 'yyyy-MM-dd HH:mm'

# ---------------- Markdown ----------------
$md = @(
  '# Reporte de despliegue — Radios Hytera PNC360S',
  '',
  "**Cliente:** SEGURIDAD SAN MARTIN LTDA · **Generado:** $hoy · Fuente: ``data\radios.json`` + ``inventario.csv`` (regenerar con ``reporte.ps1``).",
  '',
  '## Resumen',
  '',
  '| Indicador | Valor |', '|---|---|',
  "| Radios LISTOS (app, permisos, launcher, APN, wifi, panel y en línea en GENERAL) | **$nListo de 38** |",
  "| Pendientes | $($pend.Count) |",
  "| Tarjetas anuales full-feature | $nFull (previstas 27) |",
  "| Tarjetas anuales PTT-Premium-Lic | $nPrem (previstas 11) |",
  '| Consola dp1 | dispatcher-only, vence 2027-12-02 |',
  '| Grupo de los radios | GENERAL |',
  '| APN configurado | `alai` (MCC 732 / MNC 111, sin usuario/clave) |',
  '| Estado de las SIM Alai | Sin servicio: líneas pendientes de activación por Alai (los radios se verificaron por wifi) |',
  ''
)
if ($pend.Count) {
  $md += @('## Pendientes', '', '| # | Etiqueta | Falta | Nota |', '|---|---|---|---|')
  foreach ($f in $pend) { $md += "| $($f.n) | $($f.etiqueta) | $(if ($f.falta) { $f.falta } else { 'procesar' }) | $($f.nota) |" }
  $md += ''
}
$md += @('## Radios', '', '| # | Etiqueta | Serial adb | IMEI | ICCID SIM | Lote | Tarjeta | Grupo | Estado | Fecha |', '|---|---|---|---|---|---|---|---|---|---|')
foreach ($f in $filas) { $md += "| $($f.n) | $($f.etiqueta) | $($f.adb) | $($f.imei) | $($f.iccid) | $($f.lote) | $($f.tarjeta) | $($f.grupo) | $(if ($f.estado -eq 'LISTO') { '✅ LISTO' } else { "⚠ $($f.estado)" }) | $($f.fecha) |" }
$md += @('', '## Radios con PTT-Premium-Lic', '', '| # | Etiqueta | Estado |', '|---|---|---|')
foreach ($f in ($filas | Where-Object { $_.tarjeta -like 'PTT-Premium*' })) { $md += "| $($f.n) | $($f.etiqueta) | $($f.estado) |" }
$md += @('', '## Notas', '',
  '- Cada radio quedó con: SSAPP 2.9.5.7 (PocStars) como pantalla principal, permisos concedidos, HyTalk desactivado (reversible), APN `alai`, wifi QUALITY CLARO y hora automática.',
  '- Panel PocStars: alta del IMEI en la cuenta de agente (Company Administrator Binding + Test), activación en la empresa, 1 tarjeta anual y grupo GENERAL.',
  '- Radio #3: su SIM (…0034780) es de otro rango; verificar que conecte cuando Alai active las líneas (si no, cambiarla por una sobrante del lote 2).',
  '- Este reporte contiene IMEI e ICCID: uso interno, no compartir fuera del proyecto.')
[IO.File]::WriteAllText((Join-Path $Raiz 'REPORTE.md'), ($md -join "`r`n") + "`r`n", $Utf8)

# ---------------- HTML para imprimir ----------------
$tr = ($filas | ForEach-Object {
  $cl = if ($_.estado -eq 'LISTO') { 'ok' } else { 'pe' }
  "<tr class='$cl'><td>$($_.n)</td><td>$(E $_.etiqueta)</td><td class='m'>$(E $_.adb)</td><td class='m'>$(E $_.imei)</td><td class='m'>$(E $_.iccid)</td><td>$(E $_.lote)</td><td>$(E ($_.tarjeta -replace ' \(reservada\)', '*'))</td><td>$(E $_.grupo)</td><td><b>$(E $_.estado)</b>$(if ($_.falta) { '<br><small>falta: ' + (E $_.falta) + '</small>' })</td><td><small>$(E $_.fecha)</small></td><td class='chk'></td></tr>"
}) -join "`n"
$html = @"
<!doctype html><html lang="es"><head><meta charset="utf-8"><title>Reporte radios PNC360S - SEGURIDAD SAN MARTIN</title>
<style>
@page { size: A4 landscape; margin: 10mm }
body{font-family:Segoe UI,Arial,sans-serif;color:#111;margin:16px;font-size:12px}
h1{font-size:18px;margin:0 0 2px} .sub{color:#555;margin-bottom:10px}
.res{display:flex;gap:10px;flex-wrap:wrap;margin:8px 0 12px} .res div{border:1px solid #bbb;border-radius:6px;padding:6px 10px} .res b{font-size:16px;display:block}
table{border-collapse:collapse;width:100%} th,td{border:1px solid #999;padding:3px 5px;text-align:left;vertical-align:top}
th{background:#e8e8e8} tr.ok td{background:#fff} tr.pe td{background:#fff4e5}
.m{font-family:Consolas,monospace;font-size:11px} .chk{width:22px} small{color:#555}
.notas{margin-top:10px;font-size:11px;color:#333} .firma{margin-top:24px;display:flex;gap:60px} .firma div{border-top:1px solid #333;padding-top:3px;width:220px;text-align:center}
.boton{margin:6px 0 10px} @media print{.boton{display:none} body{margin:0}}
</style></head><body>
<div class="boton"><button onclick="window.print()">Imprimir / Guardar PDF</button></div>
<h1>Reporte de despliegue — Radios Hytera PNC360S</h1>
<div class="sub">Cliente: <b>SEGURIDAD SAN MARTIN LTDA</b> · Generado: $hoy · Uso interno (contiene IMEI/ICCID)</div>
<div class="res">
 <div><b>$nListo / 38</b>radios LISTOS</div><div><b>$($pend.Count)</b>pendientes</div>
 <div><b>$nFull</b>full-feature</div><div><b>$nPrem</b>PTT-Premium-Lic</div>
 <div><b>GENERAL</b>grupo</div><div><b>alai</b>APN (732/111)</div>
</div>
<table><tr><th>#</th><th>Etiqueta</th><th>Serial adb</th><th>IMEI</th><th>ICCID SIM</th><th>Lote</th><th>Tarjeta anual</th><th>Grupo</th><th>Estado</th><th>Fecha</th><th>✓</th></tr>
$tr
</table>
<div class="notas">
• LISTO = SSAPP 2.9.5.7 como pantalla principal, permisos, HyTalk desactivado, APN alai, wifi QUALITY CLARO, alta completa en el panel PocStars (agente + empresa, tarjeta anual, grupo GENERAL) y app en línea.<br>
• Tarjeta con * = reservada, aún no cargada. Consola dp1: dispatcher-only (vence 2027-12-02).<br>
• Las SIM Alai aún no tienen servicio (líneas pendientes de activación). Radio #3: SIM de otro rango (…0034780), verificar al activar.
</div>
<div class="firma"><div>Entregado por</div><div>Recibido por</div><div>Fecha</div></div>
</body></html>
"@
[IO.File]::WriteAllText((Join-Path $Raiz 'reporte.html'), $html, $Utf8)
"REPORTE.md y reporte.html generados: $nListo de 38 LISTOS, $($pend.Count) pendientes, $nFull full-feature, $nPrem PTT-Premium."
