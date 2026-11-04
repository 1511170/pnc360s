// Uso: node recargar_uno.js <IMEI> [full-feature|PTT-Premium-Lic]
// Recarga UNA tarjeta anual (cantidad 1) a la cuenta del IMEI en Device List > Recharge > Annual Card.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');
const imei = process.argv[2], tipo = process.argv[3] || 'full-feature';
const shot = n => path.join(__dirname, 'capturas', n);

(async () => {
  if (!/^\d{15}$/.test(imei || '')) { console.log('IMEI invalido'); process.exit(4); }
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await browser.newContext({ viewport: { width: 1700, height: 900 }, storageState: path.join(__dirname, 'sesion.json') });
  const page = await ctx.newPage();
  await page.goto(process.env.PANEL_URL + '/terminal/list.action', { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  if (await page.$('#loginsubmit')) { console.log('SESION_EXPIRADA'); await browser.close(); process.exit(2); }
  const saldo = t => (t.replace(/\s+/g, ' ').match(/AVL\. Terminal.{0,70}/) || [''])[0];
  console.log('SALDO_ANTES', saldo(await page.evaluate(() => document.body.innerText)));

  const row = page.locator('tbody tr', { hasText: imei }).first();
  await row.getByText('Annual Card', { exact: true }).first().click({ timeout: 8000 });
  await page.waitForTimeout(3000);
  const fr = page.frames().find(f => /renew\.action/.test(f.url()) && f.url().includes(imei));
  if (!fr) { console.log('NO_ABRIO_DIALOGO'); await browser.close(); process.exit(3); }

  const opciones = await fr.$$eval('#serverCardId option', os => os.map(o => ({ v: o.value, t: o.text })));
  const op = opciones.find(o => o.t.trim().toLowerCase().startsWith(tipo.toLowerCase() + '('));
  if (!op) { console.log('NO_HAY_TARJETA', tipo, JSON.stringify(opciones)); await browser.close(); process.exit(5); }
  await fr.selectOption('#serverCardId', op.v);
  await fr.fill('#number', '1');
  await page.waitForTimeout(800);
  await page.screenshot({ path: shot('14-recarga_antes_submit.png') });
  await fr.click('#save');
  await page.waitForTimeout(2500);
  // Confirmación "Confirm the account numbers【IMEI】Renewal  Yes / No": solo se acepta si nombra este IMEI.
  const conf = page.locator('.layui-layer', { hasText: 'Renewal' }).filter({ hasText: imei }).last();
  if (await conf.count()) {
    await page.screenshot({ path: shot('14b-confirmacion.png') });
    await conf.locator('.layui-layer-btn0').click({ timeout: 5000 });
    console.log('CONFIRMADO_YES');
  } else { console.log('SIN_CONFIRMACION'); }
  await page.waitForTimeout(4000);
  await page.screenshot({ path: shot('15-recarga_resultado.png') });
  const capas = await page.evaluate(() => [...document.querySelectorAll('.layui-layer')].map(e => e.innerText.replace(/\s+/g, ' ').slice(0, 300)));
  console.log('CAPAS', JSON.stringify(capas));

  await page.goto(process.env.PANEL_URL + '/terminal/list.action', { waitUntil: 'networkidle' });
  await page.waitForTimeout(2500);
  console.log('SALDO_DESPUES', saldo(await page.evaluate(() => document.body.innerText)));
  const fila = await page.locator('tbody tr', { hasText: imei }).first().innerText();
  console.log('FILA', fila.replace(/\s+/g, ' ').replace(/ 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20/, ''));
  await page.screenshot({ path: shot('16-device_list_tras_recarga.png') });
  await browser.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
