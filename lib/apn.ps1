# APN por la interfaz (shell no puede escribir APN en Android 7.1). Requiere lib\base.ps1 y lib\ui.ps1.
# Usa $ApnNombre, $ApnMcc, $ApnMnc (por defecto alai / 732 / 111).
if (-not $ApnNombre) { $ApnNombre = 'alai'; $ApnMcc = '732'; $ApnMnc = '111' }

# Ajustes de este radio se manejan con teclas: OK(23) sobre un campo abre menú Save/Update/Delete;
# "Update" abre el cuadro de texto; se escribe, se toca "Done" del teclado (145,95) y ENTER(66) confirma.
function Apn-Campo([string]$s, [string]$titulo, [string]$valor) {
  Tecla $s 23; Start-Sleep 2
  $x = UiDump $s
  if ($x -notmatch 'text="Update"') { throw "APN: no apareció el menú Update en '$titulo'" }
  Tecla $s 20; Tecla $s 23; Start-Sleep 2
  $x = UiDump $s
  if ($x -notmatch "text=""$([regex]::Escape($titulo))"" resource-id=""com\.android\.settings:id/title""") { throw "APN: el cuadro abierto no es '$titulo'" }
  [void](A $s @('shell','input','text',$valor)); Start-Sleep 1
  $x = UiDump $s
  if ($x -notmatch "text=""$([regex]::Escape($valor))""[^>]*class=""android\.widget\.EditText""") { throw "APN: '$titulo' no quedó con '$valor'" }
  Tocar-Done $s; Start-Sleep 1
  Tecla $s 66; Start-Sleep 2
  # (no se lee la pantalla aquí: uiautomator da "null root" hasta la siguiente tecla; se verifica todo al final)
}
# Recorre el formulario de arriba abajo y devuelve @{ titulo = valor } (pulsar teclas entre lecturas evita el "null root").
function Apn-Leer([string]$s) {
  Tecla $s 19 22
  $v = @{}
  for ($i = 0; $i -lt 7; $i++) {
    $x = UiDump $s
    foreach ($m in [regex]::Matches($x, '<node index="\d+" text="([^"]*)" resource-id="" class="android\.widget\.TextView"[^>]*/><node index="\d+" text="([^"]*)" resource-id="com\.android\.settings:id/apn_\w+_summary"')) { $v[$m.Groups[1].Value] = $m.Groups[2].Value }
    Tecla $s 20 2; Start-Sleep -Milliseconds 500
  }
  return $v
}
function Configurar-Apn([string]$s) {
  $stay = A $s @('shell','settings','get','global','stay_on_while_plugged_in')
  [void](A $s @('shell','svc','power','stayon','true'))
  try {
    Tecla $s 224; Tecla $s 82; Start-Sleep 1
    Ajustes-Limpios $s   # sin cuadros a medio llenar de un intento anterior
    $ok = $false
    for ($i = 0; $i -lt 4 -and -not $ok; $i++) {
      [void](A $s @('shell','am','start','-a','android.settings.APN_SETTINGS')); Start-Sleep 3
      if ((Foco $s) -match 'DreamApnSettings') { $ok = $true } else { Tecla $s 4; Start-Sleep 1; Tecla $s 82 }  # cierra diálogos (USB, "SIM card info")
    }
    if (-not $ok) { throw "APN: no abrió la lista de APN ($(Foco $s))" }
    # Foco en "New APN" con flechas (más fiable que tocar la pantalla) y OK
    $abierto = $false
    for ($i = 0; $i -lt 6 -and -not $abierto; $i++) {
      $x = UiDump $s
      if ($x -match 'resource-id="com\.android\.settings:id/dream_apn_add"[^>]*focused="true"') {
        Tecla $s 23
        for ($w = 0; $w -lt 6 -and -not $abierto; $w++) { Start-Sleep 1; if ((Foco $s) -match 'ApnEditor') { $abierto = $true } }
      } elseif ($x -match 'resource-id="com\.android\.settings:id/dream_apn_reset"[^>]*focused="true"') { Tecla $s 19; Start-Sleep 1 }
      else { Tecla $s 20; Start-Sleep 1 }
    }
    if (-not $abierto) { throw "APN: no abrió el editor ($(Foco $s))" }
    Start-Sleep 1
    Tecla $s 19 3                                                     # foco en Name
    Apn-Campo $s 'Name' $ApnNombre
    Tecla $s 20; Start-Sleep 1; Apn-Campo $s 'APN' $ApnNombre
    Tecla $s 20 9; Start-Sleep 1                                      # APN -> MCC
    Apn-Campo $s 'MCC' $ApnMcc
    Tecla $s 20; Start-Sleep 1; Apn-Campo $s 'MNC' $ApnMnc
    $v = Apn-Leer $s
    $esperado = @{ 'Name' = $ApnNombre; 'APN' = $ApnNombre; 'MCC' = $ApnMcc; 'MNC' = $ApnMnc; 'Username' = 'Not set'; 'Password' = 'Not set' }
    foreach ($k in $esperado.Keys) { if ($v[$k] -ne $esperado[$k]) { throw "APN: '$k' quedó '$($v[$k])', se esperaba '$($esperado[$k])'" } }
    Log ("APN revisado: Name={0} APN={1} MCC={2} MNC={3} usuario/clave sin poner" -f $v['Name'], $v['APN'], $v['MCC'], $v['MNC'])
    Tecla $s 19 22                                                    # foco en Name para abrir el menú
    [void](A $s @('logcat','-c'))
    Tecla $s 23; Start-Sleep 2
    $x = UiDump $s
    if ($x -notmatch 'text="Save"[^>]*class="android\.widget\.RadioButton"[^>]*focused="true"') { throw 'APN: el menú no tiene Save seleccionado' }
    Tecla $s 23; Start-Sleep 3
    $lg = A $s @('logcat','-d')
    if ($lg -notmatch "getApnFound: Apn = \w+ $([regex]::Escape($ApnNombre))|Found default APN: default $([regex]::Escape($ApnNombre))") { throw 'APN: el sistema no confirmó el APN guardado' }
    [void](A $s @('shell','svc','data','enable'))
    Tecla $s 3
    return $true
  } finally {
    if ($stay -ne '0' -and $stay) { } else { [void](A $s @('shell','svc','power','stayon','false')) }
  }
}
