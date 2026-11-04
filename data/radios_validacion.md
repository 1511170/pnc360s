# Validación de radios.json

Fuente: docs/sanmartin_38_radios_serial_imei_sim.pdf

- OK: filas leídas: 38 (se esperan 38)
- OK: numeración consecutiva 1..38
- OK: serial de etiqueta sin repetidos
- OK: IMEI sin repetidos
- OK: ICCID sin repetidos
- OK: los 38 IMEI tienen 15 dígitos y Luhn válido
- OK: los 38 ICCID tienen 19 dígitos, empiezan por 89 y Luhn válido
- OK: pares serial↔ICCID idénticos a los PDFs anteriores (38 de 38)
- OK: fila 1 (25N22A0316) coincide con el equipo leído por adb (cb52d27a): IMEI 865418052180187, ICCID ...4858
