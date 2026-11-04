# Funciones base: log, pitido, llamada a adb y candados entre procesos. La cargan desplegar.ps1 y paso.ps1 (dot-source).
# Usa $Adb, $LogFile y $Utf8 si ya existen; si no, pone valores por defecto.
if (-not $Adb)     { $Adb = Join-Path $env:USERPROFILE 'platform-tools\adb.exe' }
if (-not $Utf8)    { $Utf8 = New-Object System.Text.UTF8Encoding $false }
if (-not $LogDir)  { $LogDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'logs' }
if (-not $LogFile) { $LogFile = Join-Path $LogDir ("desplegar_{0}.log" -f (Get-Date -Format 'yyyyMMdd')) }
$EnCursoDir = Join-Path $LogDir 'en_curso'

New-Item -ItemType Directory -Force $LogDir, $EnCursoDir | Out-Null

# Contexto del radio que procesa ESTE proceso (para trabajar varios radios en paralelo):
#   $script:Pref       prefijo de cada línea del log general, p. ej. "[#7 cb3dd3e0] "
#   $script:LogDetalle archivo con el detalle de comandos adb de ese radio (si no, van al log general)
#   $script:EnCurso    archivo logs\en_curso\<serial>.txt con el último paso (lo lee ver_progreso.ps1)
$script:Pref = ''; $script:LogDetalle = ''; $script:EnCurso = ''
function Fijar-Radio([string]$serial, [string]$etiqueta = '') {
  $script:Pref = if ($etiqueta) { "[$etiqueta $serial] " } else { "[$serial] " }
  $script:LogDetalle = Join-Path $LogDir ("radio_{0}_{1}.log" -f $serial, (Get-Date -Format 'yyyyMMdd'))
  $script:EnCurso = Join-Path $EnCursoDir "$serial.txt"
}
function Soltar-Radio { if ($script:EnCurso -and (Test-Path $script:EnCurso)) { Remove-Item $script:EnCurso -Force -ErrorAction SilentlyContinue } }

# Escribe en un archivo permitiendo que otros lo lean/escriban a la vez; si está ocupado reintenta y nunca rompe el proceso.
function Escribir-Log([string]$texto, [string]$archivo = $LogFile, [switch]$Reemplazar) {
  for ($i = 0; $i -lt 20; $i++) {
    try {
      $modo = if ($Reemplazar) { [IO.FileMode]::Create } else { [IO.FileMode]::Append }
      $fs = New-Object IO.FileStream($archivo, $modo, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
      try { $b = $Utf8.GetBytes($texto); $fs.Write($b, 0, $b.Length) } finally { $fs.Close() }
      return
    } catch { Start-Sleep -Milliseconds 100 }
  }
}
function Log([string]$msg, [string]$color = 'Gray') {
  if ($color -eq 'Red') { $script:UltimoError = $msg }
  $line = "{0}  {1}{2}" -f (Get-Date -Format 'HH:mm:ss'), $script:Pref, $msg
  Write-Host $line -ForegroundColor $color
  Escribir-Log ($line + "`r`n")
  if ($script:LogDetalle) { Escribir-Log ($line + "`r`n") $script:LogDetalle }
  if ($script:EnCurso) { Escribir-Log ("{0}|{1}|{2}" -f $script:Pref.Trim(' []'), (Get-Date -Format 'HH:mm:ss'), $msg) $script:EnCurso -Reemplazar }
}
function Pitar([int]$veces = 1, [int]$freq = 1000) { for ($i = 0; $i -lt $veces; $i++) { try { [Console]::Beep($freq, 250) } catch {} ; Start-Sleep -Milliseconds 120 } }

# Ejecuta adb y devuelve la salida como texto. El detalle va al log del radio (o al general si no hay radio fijado).
function A([string]$serial, [string[]]$argumentos) {
  $todos = @()
  if ($serial) { $todos += @('-s', $serial) }
  $todos += $argumentos
  $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  $out = & $Adb @todos 2>&1 | ForEach-Object { "$_" }
  $ErrorActionPreference = $prev
  $txt = ($out -join "`n").Trim()
  $destino = if ($script:LogDetalle) { $script:LogDetalle } else { $LogFile }
  Escribir-Log ("    > adb " + ($todos -join ' ') + "`r`n" + (($txt -split "`n" | Select-Object -First 15 | ForEach-Object { "      $_" }) -join "`r`n") + "`r`n") $destino
  return $txt
}

# Candado entre procesos (varios radios en paralelo): ejecuta el bloque con exclusión mutua y devuelve lo que devuelva el bloque.
function Con-Candado([string]$nombre, [scriptblock]$bloque) {
  $m = New-Object Threading.Mutex($false, "Global\pnc360s_$nombre")
  try { [void]$m.WaitOne() } catch [Threading.AbandonedMutexException] { }   # si otro proceso murió con el candado, se toma igual
  try { return (& $bloque) } finally { $m.ReleaseMutex(); $m.Dispose() }
}
# Semáforo entre procesos: deja pasar a lo más $cupos a la vez (se usa para el panel).
function Con-Cupo([string]$nombre, [int]$cupos, [scriptblock]$bloque) {
  $sem = New-Object Threading.Semaphore($cupos, $cupos, "Global\pnc360s_$nombre")
  [void]$sem.WaitOne()
  try { return (& $bloque) } finally { [void]$sem.Release(); $sem.Dispose() }
}
