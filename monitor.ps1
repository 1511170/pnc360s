<#
.SYNOPSIS
  Monitor del despliegue en paralelo. Vigila y TERMINA (para avisar a quien lo lanzó) cuando:
    - un radio termina CON FALLAS o PARADO, o aparece un ERROR
    - una sesión del panel vence (SESION_*_VENCIDA)
    - un radio en proceso desaparece de "adb devices" (desconexión a mitad / hub sin energía)
    - el coordinador (desplegar.ps1 -Paralelo) deja de correr
    - o pasan -Resumen minutos (resumen periódico aunque todo vaya bien)
  Solo lee. Imprime un informe y sale con código: 0 resumen normal | 2 hay algo que atender.
  Uso: powershell -ExecutionPolicy Bypass -File .\monitor.ps1 [-Resumen 10]
#>
param([int]$Resumen = 10, [int]$Cada = 5)
$ErrorActionPreference = 'Continue'
$Raiz = $PSScriptRoot
$Adb  = Join-Path $env:USERPROFILE 'platform-tools\adb.exe'
$LogF = Join-Path $Raiz ("logs\desplegar_{0}.log" -f (Get-Date -Format 'yyyyMMdd'))
$EstF = Join-Path $Raiz 'logs\monitor_estado.json'   # posición leída del log entre ejecuciones
function Leer-Desde([string]$f, [long]$pos) {
  try {
    $fs = New-Object IO.FileStream($f, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try { if ($pos -gt $fs.Length) { $pos = 0 }; [void]$fs.Seek($pos, 'Begin'); $t = (New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)).ReadToEnd(); return @{ t = $t; pos = $fs.Length } } finally { $fs.Close() }
  } catch { return @{ t = ''; pos = $pos } }
}
function Conectados { $h = @{}; foreach ($l in @((& $Adb devices 2>$null) | Select-Object -Skip 1)) { if ($l -match '^(\S+)\s+(\S+)') { $h[$Matches[1]] = $Matches[2] } }; return $h }
function Coordinador-Vivo { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'desplegar\.ps1' -and $_.CommandLine -match '-Paralelo' }).Count -gt 0 }

$pos = 0
if (Test-Path $EstF) { try { $pos = [long]((Get-Content $EstF -Raw | ConvertFrom-Json).pos) } catch {} } else { if (Test-Path $LogF) { $pos = (Get-Item $LogF).Length } }
$inicio = Get-Date
$eventos = @(); $reintentos = @(); $listos = @(); $perdidos = @{}; $maxConectados = 0; $maxProceso = 0

while ($true) {
  $r = Leer-Desde $LogF $pos; $pos = $r.pos
  foreach ($l in ($r.t -split "`r?`n")) {
    if ($l -match 'terminó: LISTO') { $listos += $l }
    elseif ($l -match 'se reintenta automáticamente') { $reintentos += $l }   # el coordinador ya lo maneja: solo informativo
    elseif ($l -match 'terminó: (CON FALLAS|PARADO)') { $eventos += "FALLA: $l" }
    elseif ($l -match 'SESION_(AGENTE|EMPRESA)_VENCIDA') { $eventos += "SESION: $l" }
    elseif ($l -match '\] ERROR |ERROR procesando') { $eventos += "ERROR: $l" }
  }
  $con = Conectados
  $enCurso = @(Get-ChildItem (Join-Path $Raiz 'logs\en_curso') -Filter *.txt -ErrorAction SilentlyContinue | ForEach-Object BaseName)
  $maxConectados = [Math]::Max($maxConectados, $con.Count); $maxProceso = [Math]::Max($maxProceso, $enCurso.Count)
  foreach ($s in $enCurso) {
    if (-not $con.ContainsKey($s) -or $con[$s] -ne 'device') {
      if (-not $perdidos.ContainsKey($s)) { $perdidos[$s] = Get-Date }
      elseif (((Get-Date) - $perdidos[$s]).TotalSeconds -ge 20) { $eventos += "DESCONEXION: el radio $s estaba EN PROCESO y no aparece en adb hace 20 s ($(Get-Content (Join-Path $Raiz "logs\en_curso\$s.txt") -Raw -ErrorAction SilentlyContinue))"; $perdidos[$s] = (Get-Date).AddYears(1) }
    } else { $perdidos.Remove($s) }
  }
  if (-not (Coordinador-Vivo)) { $eventos += 'COORDINADOR: desplegar.ps1 -Paralelo no está corriendo' }

  $fin = ($eventos.Count -gt 0) -or (((Get-Date) - $inicio).TotalMinutes -ge $Resumen)
  if ($fin) {
    @{ pos = $pos } | ConvertTo-Json | Set-Content $EstF
    $inv = @(); if (Test-Path (Join-Path $Raiz 'inventario.csv')) { $inv = @(Import-Csv (Join-Path $Raiz 'inventario.csv') -Encoding UTF8) }
    $ok = @($inv | Where-Object { $_.panel -eq 'OK' -and $_.estado_app -eq 'EN_LINEA' -and $_.apn_ok -eq 'si' -and $_.wifi_ok -eq 'si' }).Count
    "=== MONITOR $(Get-Date -Format 'HH:mm:ss') (vigiló $([int]((Get-Date) - $inicio).TotalMinutes) min) ==="
    "LISTOS en total: $ok / 38 · terminados en este periodo: $($listos.Count) · reintentos automáticos: $($reintentos.Count)"
    "Conectados ahora: $($con.Count) (máx. visto: $maxConectados) · en proceso ahora: $($enCurso.Count) (máx. simultáneos: $maxProceso) · sin autorizar: $(@($con.Values | Where-Object { $_ -eq 'unauthorized' }).Count)"
    "Tarjetas: " + (($inv | Group-Object tarjeta | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ' ')
    foreach ($s in $enCurso) { "  en proceso: " + (Get-Content (Join-Path $Raiz "logs\en_curso\$s.txt") -Raw -ErrorAction SilentlyContinue) }
    if ($eventos.Count) { "EVENTOS A ATENDER:"; $eventos | Select-Object -Unique | ForEach-Object { "  - $_" }; exit 2 }
    "Sin novedades: todo en orden."; exit 0
  }
  Start-Sleep -Seconds $Cada
}
