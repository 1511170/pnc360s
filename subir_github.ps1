<#
.SYNOPSIS
  Sube este repositorio a GitHub UNA sola vez, sin dejar nada conectado en este PC.
  - No agrega "remote", no guarda usuario ni token (ni en git, ni en el Administrador de credenciales, ni en el historial).
  - El token se pide oculto y solo vive en memoria mientras dura el "push".
  - Antes de subir comprueba que el repositorio de GitHub sea PRIVADO (este repo contiene IMEI/ICCID): si es público, no sube.

.PREPARACIÓN (en github.com, desde cualquier navegador)
  1. Crear un repositorio nuevo, PRIVADO y vacío (sin README ni .gitignore). Ej.: https://github.com/<usuario>/pnc360s
  2. Settings → Developer settings → Personal access tokens → Fine-grained tokens → Generate new token:
       - Expiration: 1 día · Repository access: Only select repositories → ese repo
       - Permissions → Repository → Contents: Read and write (Metadata: Read queda solo)
  3. Copiar el token.

.USO (en una ventana normal de PowerShell, no por Claude: el token no debe pasar por el chat)
  powershell -ExecutionPolicy Bypass -File .\subir_github.ps1 -Repo https://github.com/<usuario>/pnc360s
  Opcional: -QuitarGit borra al final el git portátil (%USERPROFILE%\mingit). La carpeta .git con el historial se queda.

.DESPUÉS
  En GitHub, borrar el token (o dejar que venza). En este PC no queda nada que desconectar.
#>
param(
  [Parameter(Mandatory = $true)][string]$Repo,
  [switch]$QuitarGit
)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$git = Join-Path $env:USERPROFILE 'mingit\cmd\git.exe'
if (-not (Test-Path $git)) { throw "No está el git portátil en $git" }

if ($Repo -notmatch '^https://github\.com/([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+?)(\.git)?/?$') {
  throw 'El repositorio debe tener la forma https://github.com/<usuario>/<repo>'
}
$dueno = $Matches[1]; $nombre = $Matches[2]
$url = "https://github.com/$dueno/$nombre.git"

# 1. Todo con commit y nada sensible dentro del repo
$sucio = & $git status --porcelain
if ($sucio) { $sucio | Write-Host; throw 'Hay cambios sin commit: haz commit antes de subir.' }
$prohibidos = @(& $git ls-files | Where-Object { $_ -match '(^|/)\.env$|sesion(_agente)?\.json$|captcha\.txt$|\.apk$' })
if ($prohibidos.Count) { throw "Archivos que no deben subirse están versionados: $($prohibidos -join ', ')" }
$rama = (& $git rev-parse --abbrev-ref HEAD).Trim()
$commits = (& $git rev-list --count HEAD).Trim()
Write-Host "Se subirá la rama '$rama' ($commits commits) a $url" -ForegroundColor Cyan

# 2. Token oculto (Read-Host no queda en el historial de PowerShell)
$seguro = Read-Host 'Pega el token de GitHub (no se ve al escribir)' -AsSecureString
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($seguro)
try { $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
if (-not $token) { throw 'No se ingresó token.' }

$claves = 'GIT_CONFIG_COUNT', 'GIT_CONFIG_KEY_0', 'GIT_CONFIG_VALUE_0', 'GIT_TERMINAL_PROMPT'
try {
  # 3. El repositorio debe existir y ser PRIVADO
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $enc = @{ Authorization = "Bearer $token"; 'User-Agent' = 'pnc360s-subida'; Accept = 'application/vnd.github+json' }
  try { $info = Invoke-RestMethod -Uri "https://api.github.com/repos/$dueno/$nombre" -Headers $enc }
  catch { throw "No se pudo leer $dueno/$nombre (¿existe? ¿el token tiene acceso a ese repo?): $($_.Exception.Message)" }
  if (-not $info.private) { throw "El repositorio $dueno/$nombre es PÚBLICO. Contiene IMEI/ICCID: ponlo privado y vuelve a correr. No se subió nada." }
  Write-Host "Repositorio privado confirmado." -ForegroundColor Green

  # 4. Push con el token solo en variables de entorno de este proceso: sin remote, sin credenciales guardadas
  $basic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("x-access-token:$token"))
  # (en PowerShell una variable de entorno vacía se borra: por eso credential.helper va con -c y no por entorno)
  $env:GIT_CONFIG_COUNT = '1'
  $env:GIT_CONFIG_KEY_0 = 'http.https://github.com/.extraheader'; $env:GIT_CONFIG_VALUE_0 = "AUTHORIZATION: basic $basic"
  $env:GIT_TERMINAL_PROMPT = '0'
  & $git -c credential.helper= push $url "$($rama):$($rama)" --tags   # helper vacío = ningún almacén de credenciales
  if ($LASTEXITCODE -ne 0) { throw "git push falló (código $LASTEXITCODE). No quedó nada guardado; revisa el token y el repo." }
  Write-Host "Subido: https://github.com/$dueno/$nombre" -ForegroundColor Green
}
finally {
  foreach ($c in $claves) { Remove-Item "Env:$c" -ErrorAction SilentlyContinue }
  $token = $null; $basic = $null; $enc = $null
}

# 5. Comprobar que no quedó nada conectado
$rem = & $git remote
$cfg = & $git config --show-origin --get-regexp '^(credential|http)\.' 2>$null | Where-Object { $_ -notmatch 'mingit/etc/gitconfig' }   # el "manager" de fábrica de MinGit no guarda nada
if ($rem -or $cfg) { Write-Host "Atención, hay configuración remota/credenciales: $rem $cfg" -ForegroundColor Yellow }
else { Write-Host 'Comprobado: sin remote y sin credenciales guardadas en este PC.' -ForegroundColor Green }

if ($QuitarGit) {
  Remove-Item -Recurse -Force (Join-Path $env:USERPROFILE 'mingit')
  Write-Host 'Git portátil borrado (para volver a usarlo, reinstalar MinGit; el historial sigue en .git).' -ForegroundColor Green
}
Write-Host 'Último paso: en GitHub borra el token (Settings → Developer settings → Fine-grained tokens) o déjalo vencer.' -ForegroundColor Cyan
