# Panel PocStars: llama a panel\alta_panel.js para un IMEI. Requiere lib\base.ps1 (Log, Con-Candado).
# Usa $Node, $PanelDir y $SoloVerificar.
# Con varios radios en paralelo el panel rechaza formularios simultáneos de la MISMA sesión ("Please do not resubmit"),
# así que se hace en dos tramos, cada uno con su candado: AGENTE (de a uno) y EMPRESA (de a uno).
# Mientras un radio está en el tramo de empresa, otro puede avanzar en el de agente.
if (-not $Node) { $Node = Join-Path $env:USERPROFILE 'nodejs\node.exe' }
if (-not $PanelDir) { $PanelDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'panel' }

function Correr-AltaPanel([string]$imei, [string]$tarjeta, [string]$parte) {
  $args2 = @((Join-Path $PanelDir 'alta_panel.js'), $imei, $tarjeta, "--parte=$parte")
  if ($SoloVerificar) { $args2 += '--solo-ver' }
  Push-Location $PanelDir
  $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  $out = @(& $Node @args2 2>&1 | ForEach-Object { "$_" })
  $code = $LASTEXITCODE
  $ErrorActionPreference = $prev; Pop-Location
  foreach ($l in $out) { Log "  panel> $l" $(if ($l -match 'PARADO|ERROR') { 'Red' } elseif ($l -match ' OK') { 'Green' } else { 'Gray' }) }
  return @{ code = $code; out = $out }
}

function Paso-Panel([string]$imei, [string]$tarjeta) {
  Log 'Panel tramo AGENTE: esperando turno (de a un radio)...'
  $r = Con-Candado 'panel_agente' { Correr-AltaPanel $imei $tarjeta 'agente' }
  $out = $r.out; $code = $r.code
  if ($code -eq 0) {
    Log 'Panel tramo EMPRESA: esperando turno (de a un radio)...'
    $r2 = Con-Candado 'panel_empresa' { Correr-AltaPanel $imei $tarjeta 'empresa' }
    $out += $r2.out; $code = $r2.code
  }
  $estado = switch ($code) {
    0 { if ($SoloVerificar) { 'VERIFICADO' } else { 'OK' } }
    2 { 'SESION_AGENTE_VENCIDA' }
    3 { 'SESION_EMPRESA_VENCIDA' }
    default { 'PARADO' }
  }
  if ($code -eq 2) { Log 'Sesión de AGENTE vencida: correr panel\login_agente_remoto.js (captcha) y repetir con -Forzar.' 'Yellow' }
  if ($code -eq 3) { Log 'Sesión de EMPRESA vencida: correr panel\login_empresa_remoto.js (captcha) y repetir con -Forzar.' 'Yellow' }
  $motivo = ($out | Where-Object { $_ -match 'PANEL_RESULTADO' } | Select-Object -Last 1)
  # tarjeta que de verdad quedó en el panel (línea PASO 4 ... OK)
  $tipo = ''
  $l4 = $out | Where-Object { $_ -match '^PASO 4 EMPRESA OK' } | Select-Object -Last 1
  if ($l4 -match 'PTT-Premium-Lic|PTT-Premium') { $tipo = 'PTT-Premium-Lic' } elseif ($l4 -match 'full-feature') { $tipo = 'full-feature' }
  return @{ estado = $estado; detalle = "$motivo"; tipo = $tipo }
}
