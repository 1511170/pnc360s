<#
.SYNOPSIS
  Ejecuta UNA automatización suelta en un radio (las mismas que usa desplegar.ps1, desde lib\).

.EXAMPLES
  .\paso.ps1 -Serial cb41d2b0 -Paso Wifi       # conecta al wifi de .env (WIFI_SSID / WIFI_PASS)
  .\paso.ps1 -Serial cb41d2b0 -Paso Apn        # crea y revisa el APN alai (MCC 732 / MNC 111)
  .\paso.ps1 -Serial cb41d2b0 -Paso Panel      # alta completa del IMEI en el panel (agente + empresa + GENERAL)
  .\paso.ps1 -Serial cb41d2b0 -Paso Panel -SoloVerificar   # solo revisa el panel, no cambia nada
  .\paso.ps1 -Serial cb41d2b0 -Paso App        # reinicia la app y muestra el grupo en pantalla
#>
param(
  [Parameter(Mandatory)][string]$Serial,
  [Parameter(Mandatory)][ValidateSet('Wifi','Apn','Panel','App')][string]$Paso,
  [string]$Tarjeta = 'full-feature',
  [switch]$SoloVerificar
)
$ErrorActionPreference = 'Stop'
$Raiz = $PSScriptRoot
$Pkg  = 'com.shanlitech.ptt'
. (Join-Path $Raiz 'lib\base.ps1')
. (Join-Path $Raiz 'lib\ui.ps1')
. (Join-Path $Raiz 'lib\apn.ps1')
. (Join-Path $Raiz 'lib\wifi.ps1')
. (Join-Path $Raiz 'lib\panel.ps1')
New-Item -ItemType Directory -Force $LogDir | Out-Null

Log "paso.ps1 -Serial $Serial -Paso $Paso" 'Cyan'
switch ($Paso) {
  'Wifi' { $r = Configurar-Wifi $Serial; Log "Wifi: $r" }
  'Apn'  { $r = Configurar-Apn $Serial;  Log "APN: $r" }
  'Panel' {
    $imei = ((A $Serial @('shell','service','call','iphonesubinfo','1')) | Select-String -Pattern "'([^']*)'" -AllMatches).Matches |
      ForEach-Object { $_.Groups[1].Value } | ForEach-Object { $_ -replace '[^0-9]', '' }
    $imei = -join $imei
    if ($imei -notmatch '^\d{15}$') { throw "No se pudo leer el IMEI ($imei)" }
    $r = Paso-Panel $imei $Tarjeta; Log "Panel: $($r.estado) $($r.detalle)"
  }
  'App' {
    [void](A $Serial @('logcat','-c'))
    [void](A $Serial @('shell','am','force-stop',$Pkg))
    [void](A $Serial @('shell','monkey','-p',$Pkg,'-c','android.intent.category.LAUNCHER','1'))
    Start-Sleep 20
    $foco = Foco $Serial
    $gm = [regex]::Matches((A $Serial @('logcat','-d')), 'setGroupName:(\S+)')
    $grupo = if ($gm.Count) { $gm[$gm.Count - 1].Groups[1].Value } else { '' }
    Log "Pantalla: $foco"
    Log "Grupo en pantalla: '$grupo'" $(if ($grupo -eq 'GENERAL') { 'Green' } else { 'Yellow' })
  }
}
