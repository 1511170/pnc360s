<#
.SYNOPSIS
  Configura radios PNC360S por adb, uno a uno, siempre igual:
  lee serial adb / IMEI / ICCID, los cruza con data\radios.json, instala SSAPP,
  concede permisos, fija el launcher PocStars, verifica y registra en el inventario.

.EXAMPLES
  .\desplegar.ps1 -SoloVerificar -SoloSerial cb52d27a   # solo lee y compara, no cambia nada
  .\desplegar.ps1 -Forzar -SoloSerial cb52d27a          # reprocesa el equipo 1
  .\desplegar.ps1                                       # procesa UN equipo y termina
  .\desplegar.ps1 -Continuo                             # bucle para los demás, uno tras otro (solo con aprobación)
  .\desplegar.ps1 -Paralelo 10                          # varios radios a la vez: un proceso por radio (solo con aprobación)
  .\desplegar.ps1 -PruebaCruce                          # prueba la lógica de cruce IMEI/ICCID, sin adb
#>
param(
  [switch]$SoloVerificar,
  [switch]$Forzar,
  [string]$SoloSerial = '',
  [switch]$Continuo,
  [switch]$PruebaCruce,
  [string]$Tarjeta = 'auto',           # auto: full-feature hasta completar $MaxFull en el inventario, luego PTT-Premium-Lic
  [switch]$SinPanel,                   # no hace los pasos del panel (agente + empresa)
  [string[]]$Omitir = @(),            # seriales adb que el bucle no debe tocar (p. ej. un radio que se deja para después)
  [switch]$RehacerApn,                 # vuelve a crear el APN aunque el inventario diga que ya está
  [int]$Paralelo = 0,                  # >0: coordinador que lanza un proceso por radio conectado, hasta N a la vez
  [int]$PanelParalelo = 3,             # cuántos radios pueden estar en el paso del panel al mismo tiempo
  [switch]$Hijo                        # (interno) proceso lanzado por el coordinador para un solo radio
)

$ErrorActionPreference = 'Stop'
$Raiz      = $PSScriptRoot
$Adb       = Join-Path $env:USERPROFILE 'platform-tools\adb.exe'
$Apk       = Join-Path $Raiz 'apk\SSAPP_2.9.5.7.apk'
$ApkVer    = '2.9.5.7_POCSTARS_PNC360S_HW_3'
$Pkg       = 'com.shanlitech.ptt'
$HomeAct   = 'com.shanlitech.ptt/com.shanli.pocstar.SplashActivity'
$RadiosJs  = Join-Path $Raiz 'data\radios.json'
$Reservas  = Join-Path $Raiz 'data\reservas_tarjeta.json'   # IMEI -> tarjeta elegida (evita pasarse de 27 full-feature en paralelo)
$InvCsv    = Join-Path $Raiz 'inventario.csv'
$InvMd     = Join-Path $Raiz 'inventario.md'
$EstadoMd  = Join-Path $Raiz 'ESTADO.md'
$LogDir    = Join-Path $Raiz 'logs'
$LogFile   = Join-Path $LogDir ("desplegar_{0}.log" -f (Get-Date -Format 'yyyyMMdd'))
$Utf8      = New-Object System.Text.UTF8Encoding $false
$Permisos  = @('RECORD_AUDIO','CAMERA','ACCESS_FINE_LOCATION','ACCESS_COARSE_LOCATION','READ_PHONE_STATE','READ_EXTERNAL_STORAGE','WRITE_EXTERNAL_STORAGE')
$AppOps    = @('SYSTEM_ALERT_WINDOW','WRITE_SETTINGS','GET_USAGE_STATS')
$Columnas  = @('n','serial_etiqueta','serial_adb','imei','sim_iccid','imsi','modelo','android','apk_version','permisos_ok','launcher_ok','apn_ok','wifi_ok','grupo','panel','tarjeta','estado_app','fecha','notas')
# Reparto de tarjetas pedido por el usuario: 27 full-feature (radio 1, #38 y los 25 siguientes) y luego 11 PTT-Premium-Lic.
$MaxFull   = 27
$Node      = Join-Path $env:USERPROFILE 'nodejs\node.exe'
$PanelDir  = Join-Path $Raiz 'panel'
# APN de Alai (confirmado por Alai): nombre y APN "alai", sin usuario ni clave; MCC/MNC de la SIM Alai.
$ApnNombre = 'alai'; $ApnMcc = '732'; $ApnMnc = '111'


# Automatizaciones en scripts separados (lib\): base, pantalla, APN, wifi y panel.
. (Join-Path $Raiz 'lib\base.ps1')
. (Join-Path $Raiz 'lib\ui.ps1')
. (Join-Path $Raiz 'lib\apn.ps1')
. (Join-Path $Raiz 'lib\wifi.ps1')
. (Join-Path $Raiz 'lib\panel.ps1')
New-Item -ItemType Directory -Force $LogDir | Out-Null


# Decodifica la respuesta de "service call iphonesubinfo N" (Parcel con String16).
function Leer-Parcel([string]$texto) {
  $words = @()
  foreach ($l in ($texto -split "`n")) {
    if ($l -match '0x[0-9a-fA-F]{8}:\s+(.*?)\s+''') {
      foreach ($w in ($Matches[1] -split '\s+')) { if ($w -match '^[0-9a-fA-F]{8}$') { $words += [Convert]::ToUInt32($w, 16) } }
    }
  }
  if ($words.Count -lt 2 -or $words[0] -ne 0) { return '' }
  $len = [int]$words[1]
  if ($len -le 0 -or $len -gt 64) { return '' }
  $chars = New-Object System.Collections.Generic.List[char]
  for ($i = 2; $i -lt $words.Count; $i++) {
    $chars.Add([char]($words[$i] -band 0xFFFF)); $chars.Add([char](($words[$i] -shr 16) -band 0xFFFF))
  }
  return (-join $chars.GetRange(0, [Math]::Min($len, $chars.Count))).Trim()
}

function Cargar-Radios { (Get-Content $RadiosJs -Raw -Encoding UTF8) | ConvertFrom-Json }

# Cruce IMEI/ICCID contra radios.json. Devuelve @{ ok; fila; motivo; aviso }
function Cruzar($radios, [string]$imei, [string]$iccid) {
  $porImei  = @($radios.radios | Where-Object { $_.imei -eq $imei })
  $porIccid = @(if ($iccid) { $radios.radios | Where-Object { $_.sim_iccid -eq $iccid } })
  if ($porImei.Count -eq 0) {
    $extra = if ($porIccid.Count) { " (la SIM puesta es la de la fila #$($porIccid[0].n) $($porIccid[0].serial_etiqueta))" } else { '' }
    return @{ ok = $false; fila = $null; motivo = "IMEI $imei NO está en radios.json$extra"; aviso = $null }
  }
  $f = $porImei[0]
  if (-not $iccid) {
    return @{ ok = $true; fila = $f; motivo = 'OK'; aviso = "SIM ausente o no legible: se esperaba ICCID $($f.sim_iccid). Si la acabas de meter, REINICIA el radio (no detecta SIM en caliente)" }
  }
  if ($f.sim_iccid -ne $iccid) {
    $de = if ($porIccid.Count) { "pertenece a la fila #$($porIccid[0].n) $($porIccid[0].serial_etiqueta)" } else { 'no está en radios.json' }
    return @{ ok = $false; fila = $f; motivo = "SIM CRUZADA: el radio #$($f.n) $($f.serial_etiqueta) debe llevar ICCID $($f.sim_iccid), pero tiene $iccid, que $de"; aviso = $null }
  }
  return @{ ok = $true; fila = $f; motivo = 'OK'; aviso = $f.nota }
}

if ($PruebaCruce) {
  $r = Cargar-Radios
  $casos = @(
    @{ d = 'equipo 1 correcto';          imei = '865418052180187'; iccid = '8957287071300004858'; espera = $true  },
    @{ d = 'equipo 1 con SIM de fila 2'; imei = '865418052180187'; iccid = '8957287071300004874'; espera = $false },
    @{ d = 'equipo 1 sin SIM';           imei = '865418052180187'; iccid = '';                    espera = $true  },
    @{ d = 'IMEI desconocido';           imei = '111111111111111'; iccid = '8957287071300004858'; espera = $false },
    @{ d = 'fila 3 correcta (aviso)';    imei = '865418052180369'; iccid = '8957287071300034780'; espera = $true  }
  )
  $fallas = 0
  foreach ($c in $casos) {
    $x = Cruzar $r $c.imei $c.iccid
    $bien = ($x.ok -eq $c.espera)
    if (-not $bien) { $fallas++ }
    Write-Host ("[{0}] {1} -> ok={2} | {3}{4}" -f ($(if ($bien) { 'PASA' } else { 'FALLA' })), $c.d, $x.ok, $x.motivo, ($(if ($x.aviso) { " | aviso: $($x.aviso)" } else { '' })))
  }
  if ($fallas) { exit 1 } else { exit 0 }
}

# ---------- inventario / estado ----------
function Leer-Inventario {
  $filas = @()
  if (Test-Path $InvCsv) {
    foreach ($r in (Import-Csv $InvCsv -Encoding UTF8)) {
      $o = [ordered]@{}; foreach ($c in $Columnas) { $o[$c] = if ($r.PSObject.Properties[$c]) { $r.$c } else { '' } }
      if (-not $o.estado_app -and $r.PSObject.Properties['estado']) { $o.estado_app = $r.estado }
      $filas += [pscustomobject]$o
    }
  }
  return ,$filas
}
function Guardar-Inventario($filas) {
  $filas = @($filas | Sort-Object { [int]("0" + $_.n) })
  # escritura segura: temporal + reemplazo (un corte de luz a mitad no deja el inventario vacío)
  $tmpCsv = "$InvCsv.tmp"
  $filas | Select-Object $Columnas | Export-Csv $tmpCsv -NoTypeInformation -Encoding UTF8
  if (Test-Path $InvCsv) { [IO.File]::Replace($tmpCsv, $InvCsv, "$InvCsv.bak") } else { [IO.File]::Move($tmpCsv, $InvCsv) }
  $md = @('# Inventario PNC360S', '', 'Generado por `desplegar.ps1` desde `inventario.csv`. Referencia de los 38: `data\radios.json`.', '',
          '| # | Serial etiqueta | Serial adb | IMEI | ICCID SIM | Permisos | Launcher | APN | Wifi | Grupo | Panel | Tarjeta | Estado app | Fecha | Notas |',
          '|---|-----------------|------------|------|-----------|----------|----------|-----|------|-------|-------|---------|------------|-------|-------|')
  foreach ($f in $filas) { $md += "| $($f.n) | $($f.serial_etiqueta) | $($f.serial_adb) | $($f.imei) | $($f.sim_iccid) | $($f.permisos_ok) | $($f.launcher_ok) | $($f.apn_ok) | $($f.wifi_ok) | $($f.grupo) | $($f.panel) | $($f.tarjeta) | $($f.estado_app) | $($f.fecha) | $($f.notas) |" }
  [IO.File]::WriteAllText($InvMd, ($md -join "`r`n") + "`r`n", $Utf8)
  return $filas
}
function Actualizar-Radios([string]$imei, [string]$serialAdb) {
  $r = Cargar-Radios
  foreach ($x in $r.radios) { if ($x.imei -eq $imei) { $x.serial_adb = $serialAdb; $x.verificado_adb = $true } }
  [IO.File]::WriteAllText($RadiosJs, ($r | ConvertTo-Json -Depth 6), $Utf8)
}
function Actualizar-Estado($filas) {
  $total = 38
  $hechos = @($filas | Where-Object { $_.permisos_ok -eq 'si' -and $_.launcher_ok -eq 'si' })
  $completos = @($filas | Where-Object { $_.permisos_ok -eq 'si' -and $_.launcher_ok -eq 'si' -and $_.apn_ok -eq 'si' -and $_.panel -eq 'OK' -and $_.estado_app -eq 'EN_LINEA' }).Count
  $enLinea = @($filas | Where-Object { $_.estado_app -eq 'EN_LINEA' }).Count
  $sinRed = @($filas | Where-Object { $_.estado_app -eq 'SIN_RED' }).Count
  $pend = @($filas | Where-Object { $_.panel -ne 'OK' }).Count
  $bloque = @('<!-- AUTO:INICIO (lo escribe desplegar.ps1; no editar a mano) -->',
    "## Despliegue automático (actualizado $(Get-Date -Format 'yyyy-MM-dd HH:mm'))",
    "- COMPLETOS (adb + APN + wifi + panel + app en línea): **$completos de $total** · configurados por adb: $($hechos.Count)",
    "- En línea: $enLinea · Sin red (SIM Alai sin activar): $sinRed · Con panel pendiente: $pend",
    "- Ver detalle en `inventario.md`.",
    '<!-- AUTO:FIN -->') -join "`r`n"
  $txt = if (Test-Path $EstadoMd) { [IO.File]::ReadAllText($EstadoMd, $Utf8) } else { "# Estado`r`n" }
  if ($txt -match '(?s)<!-- AUTO:INICIO.*?<!-- AUTO:FIN -->') { $txt = [regex]::Replace($txt, '(?s)<!-- AUTO:INICIO.*?<!-- AUTO:FIN -->', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $bloque }) }
  else { $txt = $txt.TrimEnd() + "`r`n`r`n" + $bloque + "`r`n" }
  [IO.File]::WriteAllText($EstadoMd, $txt, $Utf8)
}


# ---------- proceso de un equipo ----------
function Procesar-Equipo([string]$s) {
  Fijar-Radio $s
  Log "==================== Equipo $s ====================" 'Cyan'
  $modelo  = A $s @('shell','getprop','ro.product.model')
  $android = A $s @('shell','getprop','ro.build.version.release')
  $imei    = Leer-Parcel (A $s @('shell','service','call','iphonesubinfo','1'))
  # Recién encendido, la telefonía tarda en entregar el IMEI/ICCID: esperar hasta 90 s antes de rendirse.
  for ($w = 0; $w -lt 18 -and $imei -notmatch '^\d{15}$'; $w++) {
    if ($w -eq 0) { Log 'IMEI aún no disponible (radio recién encendido?): esperando hasta 90 s...' 'Yellow' }
    Start-Sleep 5
    $imei = Leer-Parcel (A $s @('shell','service','call','iphonesubinfo','1'))
  }
  if ($imei -match '^\d{15}$') { Start-Sleep 3 }   # margen para que la SIM también quede legible
  $iccid   = (Leer-Parcel (A $s @('shell','service','call','iphonesubinfo','11'))) -replace '[fF]+$',''
  for ($w = 0; $w -lt 10 -and -not $iccid -and (A $s @('shell','getprop','gsm.sim.state')) -match 'READY'; $w++) {
    Start-Sleep 3
    $iccid = (Leer-Parcel (A $s @('shell','service','call','iphonesubinfo','11'))) -replace '[fF]+$',''
  }
  $imsi    = Leer-Parcel (A $s @('shell','service','call','iphonesubinfo','7'))
  Log "Leído: modelo=$modelo android=$android IMEI=$imei ICCID=$iccid IMSI=$imsi"

  if ($modelo -ne 'PNC360S') { Log "PARADO: el modelo es '$modelo', no PNC360S. No se toca el equipo." 'Red'; Pitar 3 400; return 'PARADO' }
  if ($imei -notmatch '^\d{15}$') { Log "PARADO: no se pudo leer un IMEI válido ('$imei')." 'Red'; Pitar 3 400; return 'PARADO' }

  $cruce = Cruzar (Cargar-Radios) $imei $iccid
  if (-not $cruce.ok) { Log "PARADO: $($cruce.motivo). No se toca el equipo." 'Red'; Pitar 3 400; return 'PARADO' }
  $f = $cruce.fila
  Fijar-Radio $s "#$($f.n)"
  Log "Coincide con radio #$($f.n) (lote $($f.lote)) etiqueta $($f.serial_etiqueta)" 'Green'
  if ($cruce.aviso) { Log "AVISO: $($cruce.aviso)" 'Yellow'; Pitar 1 700 }

  $inv = Leer-Inventario
  $previo = $inv | Where-Object { $_.serial_adb -eq $s } | Select-Object -First 1
  if ($previo -and -not $Forzar -and -not $SoloVerificar -and $previo.permisos_ok -eq 'si' -and $previo.launcher_ok -eq 'si' -and $previo.apn_ok -eq 'si' -and $previo.wifi_ok -eq 'si' -and $previo.estado_app -eq 'EN_LINEA' -and ($SinPanel -or $previo.panel -eq 'OK')) {
    Log "Ya estaba procesado completo ($($previo.estado_app), $($previo.fecha)). Usa -Forzar para repetir." 'Yellow'; return 'YA_HECHO'
  }
  $apnOk = ($previo -and $previo.apn_ok -eq 'si' -and -not $RehacerApn)
  # Si un proceso anterior (cortado) ya guardó el APN de este radio, su log de detalle lo dice: no crear un APN repetido.
  if (-not $apnOk -and -not $RehacerApn) {
    $detalles = @(Get-ChildItem $LogDir -Filter "radio_${s}_*.log" -ErrorAction SilentlyContinue)
    if ($detalles -and (Select-String -Path $detalles.FullName -Pattern 'APN guardado y confirmado por el sistema' -Quiet)) {
      $apnOk = $true; Log 'APN ya guardado en un intento anterior (según su log de detalle).'
    }
  }
  $panel = @{ estado = $(if ($previo -and $previo.panel) { $previo.panel } else { 'PENDIENTE' }); detalle = '' }

  if (-not $SoloVerificar) {
    $ver = A $s @('shell','dumpsys','package',$Pkg)
    if ($ver -notmatch "versionName=$([regex]::Escape($ApkVer))") {
      Log "Instalando APK..."
      $r = A $s @('install','-r',$Apk)
      if ($r -match 'INSTALL_FAILED_UPDATE_INCOMPATIBLE') { Log 'PARADO: ya hay otra SSAPP con firma distinta. No se desinstala sin autorización.' 'Red'; Pitar 3 400; return 'PARADO' }
      # Con muchos radios a la vez adb a veces pierde la respuesta ("failed to install" vacío) aunque la app SÍ quedó:
      # se mira la versión instalada y, si no está, se reintenta una vez.
      if ($r -notmatch 'Success') {
        $quedo = (A $s @('shell','dumpsys','package',$Pkg)) -match "versionName=$([regex]::Escape($ApkVer))"
        if (-not $quedo) {
          Log "La instalación respondió con error ($($r -replace '\s+',' ')); se reintenta una vez..." 'Yellow'
          Start-Sleep 5
          $r = A $s @('install','-r',$Apk)
          $quedo = ($r -match 'Success') -or ((A $s @('shell','dumpsys','package',$Pkg)) -match "versionName=$([regex]::Escape($ApkVer))")
        }
        if (-not $quedo) { Log "FALLA: la instalación falló: $($r -replace '\s+',' ')" 'Red'; Pitar 3 400; return 'FALLA' }
        Log 'APK instalada (adb perdió la respuesta, pero la versión instalada es la correcta).'
      }
    } else { Log 'APK ya instalada en la versión correcta.' }

    foreach ($p in $Permisos) { [void](A $s @('shell','pm','grant',$Pkg,"android.permission.$p")) }
    foreach ($o in $AppOps)   { [void](A $s @('shell','appops','set',$Pkg,$o,'allow')) }
    [void](A $s @('shell','dumpsys','deviceidle','whitelist',"+$Pkg"))
    [void](A $s @('shell','cmd','package','set-home-activity',$HomeAct))
    # HyTalk (PTT de fábrica de Hytera) compite con PocStars; se desactiva (reversible: pm enable com.hytera.ocean)
    if ((A $s @('shell','pm','list','packages','com.hytera.ocean')) -match 'com\.hytera\.ocean') {
      [void](A $s @('shell','pm','disable-user','--user','0','com.hytera.ocean'))
    }
    # APN Alai (por la interfaz). Si falla no se para el resto: queda apn_ok=no para repetir.
    if (-not $apnOk) {
      Log "Configurando APN '$ApnNombre' (MCC $ApnMcc / MNC $ApnMnc) por la interfaz..."
      for ($intento = 1; $intento -le 2 -and -not $apnOk; $intento++) {
        try { $apnOk = Configurar-Apn $s; Log 'APN guardado y confirmado por el sistema.' 'Green' }
        catch {
          $apnOk = $false
          Log "APN FALLÓ (intento $intento de 2): $($_.Exception.Message)" 'Red'
          Tecla $s 3; Start-Sleep 2   # a inicio; el siguiente intento abre la lista de APN desde cero
        }
      }
    } else { Log 'APN ya configurado (según inventario).' }
    # Hora automática (el radio arranca en 2019 sin red; con wifi la toma de internet)
    [void](A $s @('shell','settings','put','global','auto_time','1'))
    [void](A $s @('shell','settings','put','global','auto_time_zone','1'))
    # Wifi (lib\wifi.ps1, red y clave de .env): da red para comprobar la app mientras las SIM Alai no están activas
    try { $wifiOk = Configurar-Wifi $s }
    catch { $wifiOk = $false; Log "WIFI FALLÓ: $($_.Exception.Message)" 'Red'; Tecla $s 3 }
  } else {
    $wifiOk = Wifi-Conectado $s (Leer-Env 'WIFI_SSID')
  }

  # Panel: alta del IMEI (agente) + activación, tarjeta anual y grupo GENERAL (empresa)
  if (-not $SinPanel) {
    $tarj = $Tarjeta
    if ($tarj -eq 'auto') {
      # Con candado: lee inventario + reservas, elige y RESERVA la tarjeta de este IMEI (2 radios en paralelo no toman la full-feature nº 27).
      $elec = Con-Candado 'tarjetas' {
        $resv = @{}   # (ojo: no llamarla $reservas, PowerShell no distingue mayúsculas y pisaría la ruta $Reservas)
        if (Test-Path $Reservas) {
          try { (Get-Content $Reservas -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $resv[$_.Name] = $_.Value } }
          catch { Log "AVISO: $Reservas dañado (¿corte de luz?); se rehace desde el inventario." 'Yellow' }
        }
        $invAhora = Leer-Inventario
        $full = @{}
        foreach ($r in $invAhora) { if ($r.tarjeta -eq 'full-feature') { $full[$r.imei] = 1 } }
        foreach ($k in $resv.Keys) { if ($resv[$k] -eq 'full-feature') { $full[$k] = 1 } }
        $full.Remove($imei)
        $previoTar = ($invAhora | Where-Object { $_.imei -eq $imei } | Select-Object -First 1).tarjeta
        $t = if ($resv.ContainsKey($imei)) { $resv[$imei] } elseif ($previoTar) { $previoTar } elseif ($full.Count -lt $MaxFull) { 'full-feature' } else { 'PTT-Premium-Lic' }
        $resv[$imei] = $t
        # escritura segura: temporal + reemplazo (un corte a mitad no deja el archivo vacío)
        $tmp = "$Reservas.tmp"; [IO.File]::WriteAllText($tmp, ($resv | ConvertTo-Json), $Utf8)
        # (con respaldo .bak: pasar $null a Replace falla en PowerShell 5.1, lo convierte en ruta vacía)
        if (Test-Path $Reservas) { [IO.File]::Replace($tmp, $Reservas, "$Reservas.bak") } else { [IO.File]::Move($tmp, $Reservas) }
        return @{ t = $t; n = $full.Count }
      }
      $tarj = $elec.t
      Log "Tarjeta automática: $tarj (full-feature usadas/reservadas por otros radios: $($elec.n) de $MaxFull)"
    }
    Log "Panel PocStars para IMEI $imei (tarjeta $tarj); turno de panel: máx. $PanelParalelo radios a la vez..."
    $panel = Con-Cupo 'panel' $PanelParalelo { Paso-Panel $imei $tarj }
    Log "Panel: $($panel.estado)" $(if ($panel.estado -in @('OK','VERIFICADO')) { 'Green' } else { 'Red' })
  }

  if (-not $SoloVerificar) {
    [void](A $s @('logcat','-c'))
    Tecla $s 224; Tecla $s 82   # pantalla encendida y desbloqueada: con la pantalla bloqueada la app no queda al frente
    [void](A $s @('shell','am','force-stop',$Pkg))
    [void](A $s @('shell','monkey','-p',$Pkg,'-c','android.intent.category.LAUNCHER','1'))
    Log 'App configurada y relanzada; esperando el intento de login...'
  }

  # ---- verificación ----
  $dump   = A $s @('shell','dumpsys','package',$Pkg)
  $apkOk  = $dump -match "versionName=$([regex]::Escape($ApkVer))"
  $faltan = @($Permisos | Where-Object { $dump -notmatch "android\.permission\.$($_): granted=true" })
  $ops    = A $s @('shell','appops','get',$Pkg)
  $opsMal = @($AppOps | Where-Object { $ops -notmatch "$($_): allow" })
  $resHome = A $s @('shell','cmd','package','resolve-activity','--brief','-a','android.intent.action.MAIN','-c','android.intent.category.HOME')
  $homeOk  = $resHome -match [regex]::Escape($HomeAct)
  $hyTalk  = A $s @('shell','pm','list','packages','com.hytera.ocean')
  $hyOff   = (-not ($hyTalk -match 'com\.hytera\.ocean')) -or ((A $s @('shell','pm','list','packages','-d','com.hytera.ocean')) -match 'com\.hytera\.ocean')
  if (-not $hyOff) { $homeOk = $false; Log 'HyTalk (com.hytera.ocean) sigue activa.' 'Red' }

  $estadoApp = 'SIN_DATO'
  for ($i = 0; $i -lt 15; $i++) {
    Start-Sleep -Seconds 2
    $lg = A $s @('logcat','-d','-s','slclient:*')
    if ($lg -match 'ACCOUNT_UNEXISTS|301 Account unexist') { $estadoApp = 'PENDIENTE_ALTA_PANEL'; break }
    if ($lg -match 'AUTH_OUT_OF_SERVICE|501 Account has been expired') { $estadoApp = 'PENDIENTE_RECARGA'; break }
    if ($lg -match 'turn on mobile data|NETWORK_UNAVAILABLE|SLSE_NO_NETWORK') { $estadoApp = 'SIN_RED'; break }
    $foco = A $s @('shell','dumpsys','window','windows')
    if ($foco -match 'mCurrentFocus=.*com\.shanlitech\.ptt/.*MainActivity') { $estadoApp = 'EN_LINEA'; break }
  }
  if ($estadoApp -eq 'SIN_DATO') {
    $red = A $s @('shell','dumpsys','connectivity')
    $estadoApp = if ($red -match 'NetworkAgentInfo \[\w+ .*CONNECTED/CONNECTED') { 'SIN_ERROR (revisar en pantalla)' } else { 'SIN_RED' }
  }
  if ($estadoApp -eq 'SIN_RED') { Log 'El radio no tiene red (SIM Alai sin activar y sin wifi): la app no se puede comprobar en línea todavía.' 'Yellow' }
  # Grupo que muestra la app en pantalla (lo escribe en logcat al entrar)
  $grupo = ''
  for ($i = 0; $i -lt 5 -and -not $grupo; $i++) {
    $gm = [regex]::Matches((A $s @('logcat','-d')), 'setGroupName:(\S+)')
    if ($gm.Count) { $grupo = $gm[$gm.Count - 1].Groups[1].Value } else { Start-Sleep 2 }
  }
  # La app solo carga el grupo (setGroupName) después de entrar al servidor: si lo cargó y no hubo error, está en línea
  # aunque la pantalla se haya apagado y la app no esté al frente.
  if ($estadoApp -like 'SIN_ERROR*' -and $grupo) { $estadoApp = 'EN_LINEA' }
  if ($estadoApp -eq 'EN_LINEA') { Log "App EN LÍNEA, grupo en pantalla: '$grupo'" $(if ($grupo -eq 'GENERAL') { 'Green' } else { 'Yellow' }) }

  $permOk = ($faltan.Count -eq 0 -and $opsMal.Count -eq 0)
  $panelOk = $SinPanel -or ($panel.estado -in @('OK','VERIFICADO'))
  $appOk = ($estadoApp -eq 'EN_LINEA' -and ($SinPanel -or $grupo -eq 'GENERAL'))
  $todoOk = $apkOk -and $permOk -and $homeOk -and $apnOk -and $wifiOk -and $panelOk -and $appOk
  Log ("Verificación: APK={0} permisos={1} launcher={2} APN={3} wifi={4} panel={5} app={6} grupo={7}" -f $apkOk, $(if ($permOk) { 'OK' } else { "faltan: $($faltan + $opsMal -join ',')" }), $homeOk, $apnOk, $wifiOk, $panel.estado, $estadoApp, $grupo) $(if ($todoOk) { 'Green' } else { 'Red' })

  if ($SoloVerificar) { Log 'Modo -SoloVerificar: no se escribió nada.' 'Yellow'; return 'VERIFICADO' }

  $notas = @()
  if ($cruce.aviso) { $notas += $cruce.aviso }
  if (-not $apkOk) { $notas += 'APK no verificada' }
  if (-not $apnOk) { $notas += 'APN pendiente (repetir con -Forzar)' }
  if (-not $panelOk) { $notas += "panel: $($panel.detalle)" }
  if (-not $wifiOk) { $notas += 'wifi no conectado' }
  if ($estadoApp -eq 'EN_LINEA' -and $grupo -ne 'GENERAL') { $notas += "grupo en pantalla: '$grupo'" }
  if ($estadoApp -eq 'SIN_RED') { $notas += 'comprobar en línea cuando Alai active la SIM' }
  $fila = [pscustomobject][ordered]@{
    n = $f.n; serial_etiqueta = $f.serial_etiqueta; serial_adb = $s; imei = $imei; sim_iccid = $iccid; imsi = $imsi
    modelo = $modelo; android = $android; apk_version = $(if ($apkOk) { $ApkVer } else { '?' })
    permisos_ok = $(if ($permOk) { 'si' } else { 'no' }); launcher_ok = $(if ($homeOk) { 'si' } else { 'no' })
    apn_ok = $(if ($apnOk) { 'si' } else { 'no' }); wifi_ok = $(if ($wifiOk) { 'si' } else { 'no' }); grupo = $grupo; panel = $panel.estado; tarjeta = $(if ($panel.tipo) { $panel.tipo } elseif ($previo) { $previo.tarjeta } else { '' })
    estado_app = $estadoApp; fecha = (Get-Date -Format 'yyyy-MM-dd HH:mm'); notas = ($notas -join ' | ')
  }
  # Con candado y releyendo el inventario justo antes (otros radios en paralelo pueden haber escrito mientras tanto).
  [void](Con-Candado 'inventario' {
    $base = Leer-Inventario   # (devuelve la lista envuelta: asignarla primero para que se desenvuelva al filtrar)
    $invAhora = @($base | Where-Object { $_.serial_adb -ne $s -and $_.imei -ne $imei }) + $fila
    $invAhora = Guardar-Inventario $invAhora
    Actualizar-Radios $imei $s
    Actualizar-Estado $invAhora
  })

  if ($todoOk) {
    Log "LISTO #$($f.n) $($f.serial_etiqueta) - app, permisos, launcher, APN, wifi y panel OK; app EN LÍNEA en grupo $grupo. Desconecta y conecta el siguiente." 'Green'; Pitar 2 1200; return 'LISTO'
  } else {
    Log "TERMINÓ CON FALLAS #$($f.n) $($f.serial_etiqueta) - revisar el log: $LogFile" 'Red'; Pitar 3 400; return 'FALLA'
  }
}

# ---------- bucle principal ----------
if (-not (Test-Path $Adb)) { throw "No se encuentra adb en $Adb" }
if (-not (Test-Path $Apk)) { throw "No se encuentra el APK en $Apk" }
Log ("Inicio desplegar.ps1 (SoloVerificar={0} Forzar={1} SoloSerial='{2}' Continuo={3})" -f [bool]$SoloVerificar, [bool]$Forzar, $SoloSerial, [bool]$Continuo) 'Cyan'
[void](A '' @('start-server'))

# ---------- modo PARALELO: un proceso hijo por radio (mismo flujo de un radio, con candados para inventario/tarjetas/panel) ----------
if ($Paralelo -gt 0) {
  Log "Modo PARALELO: hasta $Paralelo radios a la vez (panel: $PanelParalelo a la vez). Detalle de cada radio en logs\radio_<serial>_AAAAMMDD.log" 'Cyan'
  $hijos = @{}; $vistos = @{}; $avisados = @{}; $reintentados = @{}
  # ¿ya hay un proceso hijo (de este u otro coordinador) trabajando en ese radio?
  function Hijo-Vivo([string]$serial) { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match "-SoloSerial $serial -Hijo" }).Count -gt 0 }
  $pasar = @('-Tarjeta', $Tarjeta, '-PanelParalelo', "$PanelParalelo")
  if ($Forzar) { $pasar += '-Forzar' }
  if ($SinPanel) { $pasar += '-SinPanel' }
  if ($RehacerApn) { $pasar += '-RehacerApn' }
  while ($true) {
    $conectados = @{}
    foreach ($l in ((A '' @('devices')) -split "`n" | Select-Object -Skip 1)) { if ($l -match '^(\S+)\s+(\S+)') { $conectados[$Matches[1]] = $Matches[2] } }
    foreach ($k in @($vistos.Keys)) { if (-not $conectados.ContainsKey($k) -and -not $hijos.ContainsKey($k)) { $vistos.Remove($k); Log "Equipo $k desconectado." } }
    # hijos que terminaron
    foreach ($k in @($hijos.Keys)) {
      $pr = $hijos[$k]
      if ($pr.HasExited) {
        $res = switch ($pr.ExitCode) { 0 { 'LISTO' } 3 { 'PARADO (no se tocó)' } default { 'CON FALLAS' } }
        $hijos.Remove($k)
        # Reintento automático UNA vez si terminó con fallas y sigue conectado (la mayoría son pasajeras: adb lento, panel lento).
        if ($pr.ExitCode -ne 0 -and $pr.ExitCode -ne 3 -and -not $reintentados.ContainsKey($k) -and $conectados.ContainsKey($k)) {
          $reintentados[$k] = 1; $vistos.Remove($k)
          Log "[$k] terminó: $res -> se reintenta automáticamente una vez" 'Yellow'
        } else {
          Log "[$k] terminó: $res" $(if ($pr.ExitCode -eq 0) { 'Green' } else { 'Red' })
        }
      }
    }
    # lanzar radios nuevos
    foreach ($k in $conectados.Keys) {
      if ($hijos.Count -ge $Paralelo) { break }
      $st = $conectados[$k]
      if ($Omitir -contains $k -or $vistos.ContainsKey($k)) { continue }
      if ($st -eq 'unauthorized') {
        if (-not $avisados.ContainsKey("unauth_$k")) { Log "Equipo $k sin autorizar: acepta 'Permitir depuración USB' en el celular." 'Yellow'; Pitar 1 600; $avisados["unauth_$k"] = 1 }
        continue
      }
      if ($st -ne 'device') { continue }
      $vistos[$k] = 1
      if (Hijo-Vivo $k) { Log "[$k] ya tiene un proceso trabajando (de antes); no se duplica." 'Yellow'; continue }
      Remove-Item (Join-Path $LogDir "resultados\$k.txt") -Force -ErrorAction SilentlyContinue   # resultado viejo de este serial
      $argsHijo = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-SoloSerial', $k, '-Hijo') + $pasar
      $pr = Start-Process powershell.exe -ArgumentList $argsHijo -PassThru -WindowStyle Hidden `
              -RedirectStandardOutput (Join-Path $LogDir "salida_$k.txt") -RedirectStandardError (Join-Path $LogDir "salida_${k}_err.txt")
      $null = $pr.Handle   # necesario para leer ExitCode al terminar
      $hijos[$k] = $pr
      Log "[$k] lanzado (radios en proceso: $($hijos.Count))" 'Cyan'
    }
    Start-Sleep -Seconds 3
  }
}

$vistos = @{}; $avisados = @{}
while ($true) {
  $lista = A '' @('devices')
  $conectados = @{}
  foreach ($l in ($lista -split "`n" | Select-Object -Skip 1)) {
    if ($l -match '^(\S+)\s+(\S+)') { $conectados[$Matches[1]] = $Matches[2] }
  }
  foreach ($k in @($vistos.Keys)) { if (-not $conectados.ContainsKey($k)) { $vistos.Remove($k); Log "Equipo $k desconectado." } }

  $objetivo = $null
  foreach ($k in $conectados.Keys) {
    $st = $conectados[$k]
    if ($SoloSerial -and $k -ne $SoloSerial) {
      if (-not $Hijo -and -not $avisados.ContainsKey("otro_$k")) { Log "Ignorando equipo $k (solo se procesa $SoloSerial)." 'Yellow'; $avisados["otro_$k"] = 1 }
      continue
    }
    if ($Omitir -contains $k) {
      if (-not $avisados.ContainsKey("omit_$k")) { Log "Omitiendo equipo $k (pedido: dejarlo para después)." 'Yellow'; $avisados["omit_$k"] = 1 }
      continue
    }
    if ($st -eq 'unauthorized') {
      if (-not $avisados.ContainsKey("unauth_$k")) { Log "Equipo $k sin autorizar: acepta 'Permitir depuración USB' en el celular." 'Yellow'; Pitar 1 600; $avisados["unauth_$k"] = 1 }
      continue
    }
    if ($st -ne 'device' -or $vistos.ContainsKey($k)) { continue }
    $objetivo = $k; break
  }

  if ($objetivo) {
    $vistos[$objetivo] = 1
    $script:UltimoError = ''
    try { $res = Procesar-Equipo $objetivo } catch { Log "ERROR procesando ${objetivo}: $($_.Exception.Message)" 'Red'; Pitar 3 400; $res = 'ERROR' }
    finally {
      # Resultado para la interfaz (ver_progreso.ps1): logs\resultados\<serial>.txt = "RESULTADO|#n|hora|motivo"
      $dirRes = Join-Path $LogDir 'resultados'; New-Item -ItemType Directory -Force $dirRes | Out-Null
      $nRadio = if ($script:Pref -match '#(\d+)') { $Matches[1] } else { '' }
      $motivo = if ($res -in @('LISTO','YA_HECHO','VERIFICADO')) { '' } else { $script:UltimoError }
      Escribir-Log ("{0}|{1}|{2}|{3}" -f $res, $nRadio, (Get-Date -Format 'HH:mm:ss'), $motivo) (Join-Path $dirRes "$objetivo.txt") -Reemplazar
      Soltar-Radio; $script:Pref = ''; $script:LogDetalle = ''; $script:EnCurso = ''
    }
    if (-not $Continuo) { Log "Fin $objetivo (resultado: $res)." 'Cyan'; if ($res -in @('LISTO','VERIFICADO','YA_HECHO')) { exit 0 } elseif ($res -eq 'PARADO') { exit 3 } else { exit 1 } }
    Log 'Esperando el siguiente equipo...' 'Cyan'
  }
  Start-Sleep -Seconds 3
}
