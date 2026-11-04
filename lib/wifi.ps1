# Wifi por la interfaz (en este radio "svc wifi enable" no enciende el wifi). Requiere lib\base.ps1 y lib\ui.ps1.
# Red y clave salen de .env (WIFI_SSID / WIFI_PASS); nunca se escriben en scripts ni en .md.
# Pasos probados en el radio #38: WLAN OFF -> OK la enciende; bajar con flechas hasta la red; OK abre el cuadro de clave;
# escribir, "Done" del teclado (145,95) y ENTER conecta.

function Leer-Env([string]$clave) {
  $f = Join-Path (Split-Path $PSScriptRoot -Parent) '.env'
  $l = (Get-Content $f -Encoding UTF8) | Where-Object { $_ -match "^$clave=" } | Select-Object -First 1
  if ($l) { return ($l -replace "^$clave=", '') } else { return '' }
}

function Wifi-Conectado([string]$s, [string]$ssid) {
  $w = A $s @('shell','dumpsys','wifi')
  return ($w -match "mNetworkInfo \[type: WIFI\[\], state: CONNECTED/CONNECTED[^\]]*extra: ""$([regex]::Escape($ssid))""")
}

# Título de la fila de la lista que tiene el foco.
function Wifi-FilaEnFoco([string]$s) {
  $x = UiDump $s
  $m = [regex]::Match($x, 'focused="true"[^>]*bounds="\[\d+,(\d+)\]\[\d+,(\d+)\]"')
  if (-not $m.Success) { return '' }
  $y1 = [int]$m.Groups[1].Value; $y2 = [int]$m.Groups[2].Value
  foreach ($t in [regex]::Matches($x, 'text="([^"]+)" resource-id="com\.android\.settings:id/item_title"[^>]*bounds="\[\d+,(\d+)\]')) {
    if ([int]$t.Groups[2].Value -ge $y1 -and [int]$t.Groups[2].Value -lt $y2) { return $t.Groups[1].Value }
  }
  return ''
}

function Configurar-Wifi([string]$s) {
  $ssid = Leer-Env 'WIFI_SSID'; $pass = Leer-Env 'WIFI_PASS'
  if (-not $ssid) { throw 'WIFI: falta WIFI_SSID en .env' }
  if (Wifi-Conectado $s $ssid) { Log "Wifi ya conectado a '$ssid'."; return $true }
  $prev = Despertar $s
  Ajustes-Limpios $s   # sin cuadros a medio llenar de un intento anterior
  try {
    # Si quedó abierto el cuadro de clave de un intento anterior, se usa ese mismo cuadro (BACK ahí borra letras, no cierra).
    $enDialogo = ((Foco $s) -match "Window\{\w+ u0 $([regex]::Escape($ssid))\}")
    $ok = $enDialogo
    for ($i = 0; $i -lt 4 -and -not $ok; $i++) {
      [void](A $s @('shell','am','start','-a','android.settings.WIFI_SETTINGS')); Start-Sleep 3
      $f = Foco $s
      if ($f -match 'WifiSettings') { $ok = $true }
      elseif ($f -match "Window\{\w+ u0 $([regex]::Escape($ssid))\}") { $ok = $true; $enDialogo = $true }
      else { Tecla $s 4; Start-Sleep 1; Tecla $s 82 }
    }
    if (-not $ok) { throw "WIFI: no abrió los ajustes de wifi ($(Foco $s))" }
    if ($enDialogo) { Log "Cuadro de clave de '$ssid' ya abierto: se reutiliza." 'Yellow' }

    # 1. Encender WLAN (interruptor en la primera fila)
    if (-not $enDialogo -and (A $s @('shell','settings','get','global','wifi_on')) -ne '1') {
      Tecla $s 19 5; Start-Sleep 1; Tecla $s 23
      $on = $false
      for ($w = 0; $w -lt 15 -and -not $on; $w++) { Start-Sleep 1; $on = ((A $s @('shell','settings','get','global','wifi_on')) -eq '1') }
      if (-not $on) { throw 'WIFI: no se pudo encender el WLAN' }
      Start-Sleep 6   # escaneo de redes
    }
    if (Wifi-Conectado $s $ssid) { Log "Wifi conectado a '$ssid' (red ya guardada)."; return $true }

    # 2. Buscar la red en la lista. Donde hay muchas redes (el #3 veía más de 30) la lista es larga y no va por señal:
    #    hasta 90 filas por pasada, 3 pasadas; se corta la pasada al llegar al final (misma fila 3 veces).
    #    Si la lectura falla ("null root" mientras la lista se refresca), una tecla ida y vuelta la destraba.
    $hallada = $enDialogo
    for ($pasada = 0; $pasada -lt 3 -and -not $hallada; $pasada++) {
      Tecla $s 19 90; Start-Sleep 1
      $ult = ''; $rep = 0
      for ($i = 0; $i -lt 90 -and -not $hallada; $i++) {
        $t = Wifi-FilaEnFoco $s
        if (-not $t) { Tecla $s 20; Tecla $s 19; Start-Sleep -Milliseconds 300; $t = Wifi-FilaEnFoco $s }
        if ($t -eq $ssid) { $hallada = $true; break }
        if ($t -and $t -eq $ult) { $rep++; if ($rep -ge 3) { break } } else { $rep = 0 }
        $ult = $t
        Tecla $s 20; Start-Sleep -Milliseconds 300
      }
      if (-not $hallada) { Start-Sleep 5 }
    }
    if (-not $hallada) { throw "WIFI: no aparece la red '$ssid'" }

    # 3. Clave
    if (-not $enDialogo) { Tecla $s 23; Start-Sleep 3 }
    if ((Foco $s) -notmatch [regex]::Escape($ssid)) { throw "WIFI: no se abrió el cuadro de '$ssid' ($(Foco $s))" }
    $x = UiDump $s
    if ($x -notmatch 'resource-id="com\.android\.settings:id/password"') { throw 'WIFI: el cuadro no pide clave (¿red guardada con otra clave?)' }
    # Largo real del campo de clave. El radio la oculta con puntos "•" al rato; la salida de adb llega con otra codificación
    # y cada "•" (3 bytes UTF-8) se ve como 3 caracteres raros: se cuentan los ASCII + (no-ASCII / 3).
    # Según cómo llegue la salida, cada "•" cuenta como 1 o como 3 caracteres: se devuelven las dos lecturas posibles.
    $largosCampo = {
      $v = [regex]::Match((UiDump $s), 'text="([^"]*)" resource-id="com\.android\.settings:id/password"').Groups[1].Value
      $ascii = @($v.ToCharArray() | Where-Object { [int]$_ -lt 128 }).Count
      $otros = $v.Length - $ascii
      @(($ascii + $otros), ($ascii + [int][Math]::Round($otros / 3)))
    }
    $largoCampo = { (& $largosCampo)[0] }   # para comprobar vacío (0 en cualquier lectura)
    $bien = $false
    for ($intento = 1; $intento -le 2 -and -not $bien; $intento++) {
      # vaciar el campo y COMPROBAR que quedó vacío (con varios radios a la vez adb va lento y quedaban restos)
      for ($b = 0; $b -lt 4; $b++) {
        Tecla $s 123; Tecla $s 67 50; Start-Sleep 1
        if ((& $largoCampo) -eq 0) { break }
      }
      $antes = & $largoCampo
      if ($antes -ne 0) { throw "WIFI: no se pudo vaciar el campo de clave (quedan $antes caracteres)" }
      [void](A $s @('shell','input','text',($pass -replace ' ', '%s'))); Start-Sleep 2
      $largos = & $largosCampo
      if ($largos -contains $pass.Length) { $bien = $true } else { Log "WIFI: la clave quedó con $($largos -join '/') caracteres (se esperaban $($pass.Length)); se borra y se reescribe." 'Yellow' }
    }
    if (-not $bien) { throw "WIFI: la clave no quedó bien escrita tras 2 intentos" }
    Tocar-Done $s; Start-Sleep 1
    Tecla $s 66

    # 4. Esperar la conexión
    $con = $false
    for ($w = 0; $w -lt 30 -and -not $con; $w++) { Start-Sleep 1; $con = Wifi-Conectado $s $ssid }
    if (-not $con) { throw "WIFI: no conectó a '$ssid' (¿clave incorrecta?)" }
    Log "Wifi conectado a '$ssid'." 'Green'
    Tecla $s 3
    return $true
  } finally { Restaurar-Pantalla $s $prev }
}
