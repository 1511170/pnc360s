# Validacion sim_radio.json (2026-11-03)

Fuentes: sanmartin_parejas_sim_radio.pdf (lote 1, 1 pagina) y sanmartin_parejas_sim_radio_lote2.pdf (lote 2, 1 pagina).
Extraccion: texto vectorial del PDF decodificado via ToUnicode (sin OCR); los digitos son texto real, no imagen.

Columnas reales del PDF: #, Serial radio PNC360S, ICCID SIM (Alai), IMEI radio, N.º activo cliente, Probado.

## Conteo
- Lote 1: 15 filas (radios 1-15). Lote 2: 23 filas (radios 16-38). Total: 38. Cuadra con lo esperado (38).
- Numeracion del PDF coincide con el consecutivo global en las 38 filas.

## Validaciones
- IMEI: NO CUMPLE. La columna "IMEI radio" esta vacia en las 38 filas (ambos PDFs; el lote 2 dice "Completar el IMEI de cada radio"). imei = null en todas. No se pudo validar 15 digitos ni Luhn.
- ICCID: 38/38 con 19 digitos y empiezan por 89 (8957287071...). Luhn (informativo): 38/38 validos.
- Serial: 38/38 con formato 25N22A + 4 digitos. Sin duplicados.
- ICCID: sin duplicados.
- IMEI: sin duplicados (no aplica, todos vacios).
- Campos vacios: imei (38/38), "N.º activo cliente" (38/38), "Probado" (38/38; si el PDF tiene marcas graficas no son texto).

## Filas con dudas
- Todas: IMEI ausente.
- Fila 3 (lote 1, serial 25N22A0354, ICCID 8957287071300034780): marcada con asterisco; el PDF indica que es de otro rango (...003478) que las demas y que hay que verificar que sea del mismo lote y plan.
- Observacion: en el lote 1 el PDF muestra la fila 11 con "1" y "1" separados por kerning; se transcribio como 11 (confirmado por secuencia).

## Radio de prueba
- Serial cb52d27a: NO aparece en ningun PDF (los seriales de los PDFs tienen formato 25N22A####, distinto).
- IMEI 865418052180187: NO aparece (los PDFs no traen IMEI).
- ICCID 8957287071300004858 SI aparece: fila 1 (lote 1), asociado al serial 25N22A0316 en el PDF. Es decir, la SIM de prueba figura emparejada con otro radio (25N22A0316), no con cb52d27a; el serial del PDF podria ser otro identificador del equipo, pero no hay IMEI para confirmarlo. No asumir equivalencia.

## Notas del PDF (lote 2)
- SIM sobrantes del lote 2: ...2673 a ...2694, ...2698 y ...2699; no aparecen ...2695, ...2696 ni ...2697.
