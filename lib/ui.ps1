# Manejo de la pantalla del radio por adb (teclas y lectura con uiautomator). Requiere lib\base.ps1.
# Ajustes de este radio se manejan con teclas: OK(23), flechas 19/20, BACK(4), HOME(3).

function UiDump([string]$s) {
  # uiautomator a veces devuelve "null root node" justo tras cerrar un cuadro: se reintenta.
  for ($i = 0; $i -lt 5; $i++) {
    [void](A $s @('shell','rm','-f','/sdcard/u.xml'))
    $r = A $s @('shell','uiautomator','dump','/sdcard/u.xml')
    if ($r -match 'dumped to') { $x = A $s @('shell','cat','/sdcard/u.xml'); if ($x -match '<hierarchy') { return $x } }
    Start-Sleep -Milliseconds 1200
  }
  return ''
}
function Tecla([string]$s, [int]$k, [int]$veces = 1) { [void](A $s (@('shell','input','keyevent') + @(1..$veces | ForEach-Object { "$k" }))) }
function Foco([string]$s) { return (A $s @('shell','dumpsys','window')) -split "`n" | Where-Object { $_ -match 'mCurrentFocus' } | Select-Object -First 1 }
# ¿Está el teclado en pantalla?
function Teclado-Visible([string]$s) { return ((A $s @('shell','dumpsys','input_method')) -match 'mInputShown=true') }
# Toca "Done" del teclado SOLO cuando el teclado ya está en pantalla y comprueba que se cerró
# (si se toca antes de que aparezca, el ENTER siguiente escribe una letra de más: pasó en el #36).
function Tocar-Done([string]$s) {
  for ($w = 0; $w -lt 10 -and -not (Teclado-Visible $s); $w++) { Start-Sleep -Milliseconds 500 }
  # "Done" está en (145,95) con la pantalla normal de 160x128. Algunos radios tienen el tamaño de pantalla cambiado
  # ("Override size", p. ej. 240x320 en el #36): se escala el toque según "wm size".
  $wm = A $s @('shell','wm','size')
  $fx = 1.0; $fy = 1.0
  if ($wm -match 'Override size: (\d+)x(\d+)') { $a = [int]$Matches[1]; $b = [int]$Matches[2]; $ancho = [Math]::Max($a, $b); $alto = [Math]::Min($a, $b); $fx = $ancho / 160; $fy = $alto / 128 }
  $tx = [int](145 * $fx); $ty = [int](95 * $fy)
  for ($t = 0; $t -lt 3; $t++) {
    [void](A $s @('shell','input','tap',"$tx","$ty"))
    for ($w = 0; $w -lt 6; $w++) { Start-Sleep -Milliseconds 500; if (-not (Teclado-Visible $s)) { return } }
  }
  throw 'No se pudo cerrar el teclado con "Done"'
}
# Cierra Ajustes para empezar limpio (sin cuadros a medio llenar de un intento anterior).
function Ajustes-Limpios([string]$s) { [void](A $s @('shell','am','force-stop','com.android.settings')); Start-Sleep 1 }

# Enciende y desbloquea la pantalla (bloqueo por deslizamiento) y la deja encendida mientras esté en USB. Devuelve el valor previo.
function Despertar([string]$s) {
  $prev = A $s @('shell','settings','get','global','stay_on_while_plugged_in')
  [void](A $s @('shell','svc','power','stayon','true'))
  Tecla $s 224; Tecla $s 82; Start-Sleep 1
  return $prev
}
function Restaurar-Pantalla([string]$s, [string]$prev) { if (-not $prev -or $prev -eq '0') { [void](A $s @('shell','svc','power','stayon','false')) } }
