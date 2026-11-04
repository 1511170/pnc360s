<#
.SYNOPSIS
  Interfaz de avance del despliegue (progreso.html, se recarga sola cada 5 s). Pensada para trabajar con
  muchos radios conectados a la vez (desplegar.ps1 -Paralelo 14): dice, radio por radio, qué hacer
  (RETIRAR / NO RETIRAR / APARTAR / AUTORIZAR), cuántos más se pueden conectar y cuáles siguen.
  Solo lee: data\radios.json, inventario.csv, logs\en_curso\*.txt, logs\resultados\*.txt, el log del día y "adb devices".
  Uso: powershell -ExecutionPolicy Bypass -File .\ver_progreso.ps1 [-Max 14] [-NoAbrir]
#>
param([int]$Cada = 5, [int]$Max = 14, [switch]$UnaVez, [switch]$NoAbrir)
$ErrorActionPreference = 'Continue'
$Raiz = $PSScriptRoot
$Adb  = Join-Path $env:USERPROFILE 'platform-tools\adb.exe'
$Html = Join-Path $Raiz 'progreso.html'
$Utf8 = New-Object System.Text.UTF8Encoding $false
$MaxFull = 27
# Lee sin bloquear el archivo (desplegar.ps1 escribe en él al mismo tiempo)
function Leer-Compartido([string]$f) { try { $fs = New-Object IO.FileStream($f, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite); try { (New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)).ReadToEnd() } finally { $fs.Close() } } catch { '' } }
function E([string]$t) { [System.Net.WebUtility]::HtmlEncode($t) }
$Pasos = @('Identificar', 'App y permisos', 'APN', 'Wifi', 'Panel', 'Verificar')
function Paso-De([string]$m) {
  if ($m -match 'App configurada|App EN|Verificación|esperando el intento') { return 5 }
  if ($m -match 'Tarjeta|Panel|panel>|turno') { return 4 }
  if ($m -match 'Wifi|WIFI|Cuadro de clave') { return 3 }
  if ($m -match 'APN') { return 2 }
  if ($m -match 'Coincide|APK|AVISO') { return 1 }
  return 0
}
function Leer-Carpeta([string]$sub) {
  $h = @{}
  foreach ($fe in @(Get-ChildItem (Join-Path $Raiz "logs\$sub") -Filter *.txt -ErrorAction SilentlyContinue)) {
    $t = (Leer-Compartido $fe.FullName).Trim()
    if ($t) { $h[$fe.BaseName] = @{ partes = ($t -split '\|', 4); fecha = $fe.LastWriteTime } }
  }
  return $h
}

function Generar {
  $radios = @((Get-Content (Join-Path $Raiz 'data\radios.json') -Raw -Encoding UTF8 | ConvertFrom-Json).radios | Sort-Object { [int]$_.n })
  $inv = @(); if (Test-Path (Join-Path $Raiz 'inventario.csv')) { $inv = @(Import-Csv (Join-Path $Raiz 'inventario.csv') -Encoding UTF8) }
  $porImei = @{}; $nPorSerial = @{}
  foreach ($r in $inv) { $porImei[$r.imei] = $r; if ($r.serial_adb) { $nPorSerial[$r.serial_adb] = [int]$r.n } }
  foreach ($r in $radios) { if ($r.serial_adb) { $nPorSerial[$r.serial_adb] = [int]$r.n } }
  $porN = @{}; foreach ($r in $radios) { $porN[[int]$r.n] = $r }

  $enCurso = Leer-Carpeta 'en_curso'      # serial -> "#n serial|hora|msg"
  $result  = Leer-Carpeta 'resultados'    # serial -> "RES|n|hora|motivo"
  foreach ($k in $enCurso.Keys) { if ($enCurso[$k].partes[0] -match '^#(\d+)') { $nPorSerial[$k] = [int]$Matches[1] } }
  foreach ($k in $result.Keys)  { if ($result[$k].partes[1] -match '^\d+$') { $nPorSerial[$k] = [int]$result[$k].partes[1] } }

  $conectados = [ordered]@{}
  foreach ($l in @((& $Adb devices 2>$null) | Select-Object -Skip 1)) { if ($l -match '^(\S+)\s+(\S+)') { $conectados[$Matches[1]] = $Matches[2] } }

  # estado de cada radio de la lista
  $listo = @{}; $revisar = @{}
  foreach ($r in $radios) {
    $i = $porImei[$r.imei]
    if ($i) {
      if ($i.permisos_ok -eq 'si' -and $i.launcher_ok -eq 'si' -and $i.apn_ok -eq 'si' -and $i.wifi_ok -eq 'si' -and $i.panel -eq 'OK' -and $i.estado_app -eq 'EN_LINEA') { $listo[[int]$r.n] = 1 } else { $revisar[[int]$r.n] = $i.notas }
    }
  }
  $nEnProceso = @{}; foreach ($k in $enCurso.Keys) { if ($nPorSerial.ContainsKey($k)) { $nEnProceso[$nPorSerial[$k]] = 1 } }

  # ---- tarjetas de radios conectados ----
  $cards = @(); $cRetirar = 0; $cProceso = 0; $cApartar = 0
  foreach ($k in $conectados.Keys) {
    $st = $conectados[$k]
    $n = if ($nPorSerial.ContainsKey($k)) { $nPorSerial[$k] } else { 0 }
    $nombre = if ($n -and $porN.ContainsKey($n)) { "#$n · $($porN[$n].serial_etiqueta)" } else { 'Radio sin identificar' }
    if ($st -eq 'unauthorized') {
      $cards += "<div class='card aut'><div class='acc'>AUTORIZAR</div><div class='nom'>$(E $nombre)</div><div class='msg'>En el radio: acepta «Permitir depuración USB» y marca «permitir siempre».</div><div class='ser'>$k</div></div>"; continue
    }
    if ($enCurso.ContainsKey($k)) {
      $cProceso++
      $p = $enCurso[$k].partes; $msg = if ($p.Count -ge 3) { $p[2] } else { '' }
      $idx = Paso-De $msg
      $barra = ($Pasos | ForEach-Object -Begin { $j = 0 } -Process { $cl = if ($j -lt $idx) { 'h' } elseif ($j -eq $idx) { 'a' } else { '' }; "<span class='$cl' title='$_'>$_</span>"; $j++ }) -join ''
      $cards += "<div class='card run'><div class='acc'>EN PROCESO · NO RETIRAR</div><div class='nom'>$(E $nombre)</div><div class='pasos'>$barra</div><div class='msg'>$(E $p[1]) · $(E $msg)</div><div class='ser'>$k</div></div>"; continue
    }
    if ($result.ContainsKey($k)) {
      $p = $result[$k].partes; $res = $p[0]; $mot = if ($p.Count -ge 4) { $p[3] } else { '' }
      if ($res -in @('LISTO', 'YA_HECHO', 'VERIFICADO')) {
        $cRetirar++
        $cards += "<div class='card ok'><div class='acc'>✔ LISTO · RETIRAR</div><div class='nom'>$(E $nombre)</div><div class='msg'>En línea en GENERAL. Desconéctalo y conecta otro.</div><div class='ser'>$k · $(E $p[2])</div></div>"
      } elseif ($res -eq 'PARADO') {
        $cApartar++
        $cards += "<div class='card mal'><div class='acc'>⛔ NO SE TOCÓ · RETIRAR Y APARTAR</div><div class='nom'>$(E $nombre)</div><div class='msg'>$(E $mot)</div><div class='ser'>$k</div></div>"
      } else {
        $cApartar++
        $cards += "<div class='card mal'><div class='acc'>⚠ CON FALLAS · RETIRAR Y APARTAR</div><div class='nom'>$(E $nombre)</div><div class='msg'>$(E $mot)</div><div class='ser'>$k · se repite después</div></div>"
      }
      continue
    }
    $cards += "<div class='card cola'><div class='acc'>EN COLA / INICIANDO</div><div class='nom'>$(E $nombre)</div><div class='msg'>Esperando que el coordinador lo tome…</div><div class='ser'>$k</div></div>"
  }
  # ---- radios enchufados que Windows ve pero adb NO (depuración USB apagada): VID_05C6 con otro PID que 9091 ----
  # (se consulta cada 30 s porque Get-PnpDevice es lento)
  if (-not $script:sinAdbHora -or ((Get-Date) - $script:sinAdbHora).TotalSeconds -ge 30) {
    $script:sinAdb = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^USB\\VID_05C6&PID_(\w{4})\\([0-9A-Z]{8})$' -and $Matches[1] -ne '9091' } |
      ForEach-Object { if ($_.InstanceId -match '\\([0-9A-Z]{8})$') { $Matches[1].ToLower() } } | Where-Object { -not $conectados.Contains($_) } | Sort-Object -Unique)
    $script:sinAdbHora = Get-Date
  }
  foreach ($k in $script:sinAdb) {
    $cApartar++
    $cards += "<div class='card aut'><div class='acc'>ACTIVAR DEPURACIÓN USB</div><div class='nom'>Radio $k</div><div class='msg'>Enchufado pero sin depuración. En el radio: Settings → (al final) About phone → bajar a «Build number» y pulsar OK 7 veces hasta «You are now a developer!» → atrás → Developer options (sección System, encima de About phone) → bajar hasta «USB debugging» (después de «Demo mode») → OK para activarlo → aceptar «Allow USB debugging» marcando «Always allow».</div><div class='ser'>$k · no hace falta desconectarlo</div></div>"
  }
  $libres = [Math]::Max(0, $Max - $conectados.Count - $script:sinAdb.Count)

  # ---- siguientes por conectar ----
  $pend = @($radios | Where-Object { -not $listo.ContainsKey([int]$_.n) -and -not $nEnProceso.ContainsKey([int]$_.n) -and -not ($_.serial_adb -and $conectados.Contains($_.serial_adb)) })
  $sigHtml = ($pend | ForEach-Object { $c = if ($revisar.ContainsKey([int]$_.n)) { 'rv' } else { '' }; "<span class='$c'>#$($_.n) $(E $_.serial_etiqueta)</span>" }) -join ''

  # ---- mapa de los 38 ----
  $nFull = @($inv | Where-Object { $_.tarjeta -eq 'full-feature' }).Count; $nPrem = @($inv | Where-Object { $_.tarjeta -like 'PTT-Premium*' }).Count
  $mapa = ($radios | ForEach-Object {
    $n = [int]$_.n; $i = $porImei[$_.imei]
    $cl = if ($nEnProceso.ContainsKey($n)) { 'run' } elseif ($listo.ContainsKey($n)) { 'ok' } elseif ($revisar.ContainsKey($n)) { 'mal' } else { 'pend' }
    $tar = if ($i -and $i.tarjeta -like 'PTT-Premium*') { '<i>PREM</i>' } elseif ($i -and $i.tarjeta) { '<i>FULL</i>' } else { '' }
    $tit = if ($revisar.ContainsKey($n)) { E $revisar[$n] } else { '' }
    "<div class='t $cl' title='$tit'><b>#$n</b><span>$(E $_.serial_etiqueta)</span>$tar</div>"
  }) -join ''
  $nListos = $listo.Count; $pct = [int](100 * $nListos / 38)

  $logF = Join-Path $Raiz ("logs\desplegar_{0}.log" -f (Get-Date -Format 'yyyyMMdd'))
  $ult = @((Leer-Compartido $logF) -split "`r?`n" | Where-Object { $_ -match '^\d\d:\d\d:\d\d  ' -and $_ -notmatch 'panel> PASO [12] AGENTE (Test|OK)' } | Select-Object -Last 12)
  $logHtml = ($ult | ForEach-Object { $c = if ($_ -match 'LISTO|terminó: LISTO') { 'lg' } elseif ($_ -match 'FALL|PARADO|ERROR') { 'lr' } else { '' }; "<div class='$c'>$(E $_)</div>" }) -join ''
  $sigTar = if ($nFull -lt $MaxFull) { "full-feature ($($MaxFull - $nFull) quedan)" } else { 'PTT-Premium-Lic' }
  $aviso = if ($libres -gt 0 -and $pend.Count) { "Puedes conectar <b>$([Math]::Min($libres, $pend.Count))</b> radio(s) más" } elseif ($pend.Count) { 'Hub lleno: retira los que digan RETIRAR' } else { '¡No quedan radios por conectar!' }

  $page = @"
<!doctype html><html lang="es"><head><meta charset="utf-8"><meta http-equiv="refresh" content="$Cada">
<title>Avance radios PNC360S</title>
<style>
:root{--ok:#1a7f37;--mal:#c62828;--run:#1565c0;--pend:#9aa0a6;--aut:#ef6c00;--bg:#f4f6f8;--card:#fff;--tx:#1d2330}
*{box-sizing:border-box} body{font-family:Segoe UI,system-ui,sans-serif;background:var(--bg);color:var(--tx);margin:0;padding:16px 20px}
h1{font-size:19px;margin:0} .sub{color:#667;font-size:12px;margin:2px 0 12px}
.top{display:flex;gap:10px;flex-wrap:wrap;align-items:stretch;margin-bottom:10px}
.k{background:var(--card);border-radius:10px;padding:10px 14px;min-width:120px;box-shadow:0 1px 3px #0001}
.k b{display:block;font-size:24px} .k span{font-size:12px;color:#667}
.k.big{background:#0d47a1;color:#fff;min-width:260px} .k.big span{color:#cfe0ff} .k.big b{font-size:20px}
.bar{height:12px;background:#e3e6ea;border-radius:6px;overflow:hidden;margin:4px 0 14px} .bar div{height:100%;background:var(--ok);width:$pct%}
h2{font-size:15px;margin:14px 0 8px}
.cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(230px,1fr));gap:10px}
.card{border-radius:12px;padding:10px 12px;color:#fff;box-shadow:0 2px 5px #0002;min-height:118px}
.card .acc{font-weight:700;font-size:13px;letter-spacing:.3px} .card .nom{font-size:20px;font-weight:700;margin:2px 0}
.card .msg{font-size:12px;opacity:.95;min-height:30px} .card .ser{font-size:11px;opacity:.75;margin-top:4px;font-family:Consolas,monospace}
.card.ok{background:var(--ok)} .card.mal{background:var(--mal)} .card.run{background:var(--run)} .card.aut{background:var(--aut)} .card.cola{background:#607d8b}
.pasos{display:flex;gap:3px;margin:4px 0} .pasos span{flex:1;font-size:9px;text-align:center;background:#ffffff33;border-radius:3px;padding:2px 0;white-space:nowrap;overflow:hidden}
.pasos span.h{background:#ffffffb0;color:#0d47a1} .pasos span.a{background:#fff;color:#0d47a1;font-weight:700;animation:p 1.2s infinite}
@keyframes p{50%{opacity:.55}}
.vacio{color:#667;font-size:13px;padding:10px;background:#fff;border-radius:10px}
.sig{display:flex;flex-wrap:wrap;gap:6px} .sig span{background:#fff;border:1px solid #d5dae0;border-radius:6px;padding:3px 8px;font-size:12px} .sig span.rv{border-color:var(--mal);color:var(--mal)}
.mapa{display:grid;grid-template-columns:repeat(auto-fill,minmax(92px,1fr));gap:6px}
.t{border-radius:8px;padding:5px 7px;color:#fff;font-size:11px;position:relative} .t b{display:block;font-size:14px} .t i{position:absolute;right:6px;top:5px;font-style:normal;font-size:9px;opacity:.85}
.t.ok{background:var(--ok)} .t.mal{background:var(--mal)} .t.run{background:var(--run)} .t.pend{background:var(--pend)}
.log{background:#1d2330;color:#d7dae0;font-family:Consolas,monospace;font-size:11.5px;padding:10px;border-radius:10px;white-space:pre-wrap;word-break:break-word;margin-top:14px}
.log .lg{color:#7ee787} .log .lr{color:#ff7b72}
</style></head><body>
<h1>Radios PNC360S — SEGURIDAD SAN MARTIN</h1>
<div class="sub">Se actualiza cada $Cada s · $(Get-Date -Format 'HH:mm:ss') · hasta $Max radios a la vez</div>
<div class="top">
 <div class="k big"><b>$aviso</b><span>conectados $($conectados.Count) de $Max · en proceso $cProceso · para retirar $cRetirar · para apartar $cApartar</span></div>
 <div class="k"><b>$nListos / 38</b><span>LISTOS</span></div>
 <div class="k"><b>$(38 - $nListos)</b><span>faltan</span></div>
 <div class="k"><b>$nFull / $nPrem</b><span>full-feature / PTT-Premium</span></div>
 <div class="k"><b style="font-size:14px">$sigTar</b><span>próxima tarjeta</span></div>
</div>
<div class="bar"><div></div></div>
<h2>Radios conectados ($($conectados.Count))</h2>
$(if ($cards.Count) { "<div class='cards'>$($cards -join '')</div>" } else { "<div class='vacio'>No hay radios conectados. Conecta hasta $Max.</div>" })
<h2>Siguientes por conectar ($($pend.Count)) <span style="font-weight:400;font-size:12px;color:#667">— en rojo: ya pasaron y quedaron para revisar</span></h2>
<div class="sig">$sigHtml</div>
<h2>Los 38 radios</h2>
<div class="mapa">$mapa</div>
<div class="log">$logHtml</div>
</body></html>
"@
  [IO.File]::WriteAllText($Html, $page, $Utf8)
}

Generar
if ($UnaVez) { exit 0 }
# msedge.exe no está en el PATH de este PC: se busca la ruta completa; si no está, se abre con el navegador por defecto.
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($NoAbrir) { } elseif ($edge) { Start-Process -FilePath $edge -ArgumentList @('--new-window', ('"file:///' + ($Html -replace '\\', '/') + '"')) } else { Start-Process $Html }
while ($true) { Start-Sleep -Seconds $Cada; try { Generar } catch {} }
