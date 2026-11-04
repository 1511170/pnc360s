// Uso: node activar_uno.js ver            -> muestra saldo y formulario de Terminal Activation (no guarda)
//      node activar_uno.js guardar <IMEI> -> pega UN IMEI y pulsa Save (solo después de revisar el formulario)
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');
const modo = process.argv[2], imei = process.argv[3];
const shot = n => path.join(__dirname, 'capturas', n);

(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await browser.newContext({ viewport: { width: 1500, height: 900 }, storageState: path.join(__dirname, 'sesion.json') });
  const page = await ctx.newPage();
  await page.goto(process.env.PANEL_URL + '/terminal/list.action', { waitUntil: 'networkidle' });
  await page.waitForTimeout(1500);
  if (/login/i.test(page.url()) || await page.$('#loginsubmit')) { console.log('SESION_EXPIRADA: hay que volver a correr login.js'); await browser.close(); process.exit(2); }
  const saldo = (await page.evaluate(() => document.body.innerText)).match(/AVL\. Terminal Cards[^\n]*\n?[^\n]*AVL\. Annual Cards[^\n]*\n?[^\n]*AVL\. Monthly Cards[^\n]*/);
  console.log('TEXTO_SALDO', JSON.stringify((await page.evaluate(() => document.body.innerText)).replace(/\s+/g, ' ').match(/AVL\..{0,200}/)?.[0]));
  await page.screenshot({ path: shot('07-saldo.png') });

  await page.getByText('Terminal Activation').first().click({ timeout: 8000 });
  await page.waitForTimeout(2500);
  const fr = page.frames().find(f => /toActivate/.test(f.url()));
  if (!fr) { console.log('NO_ABRIO_FORMULARIO'); await browser.close(); process.exit(3); }
  const form = await fr.evaluate(() => ({
    texto: document.body.innerText.replace(/\s+/g, ' ').trim(),
    campos: [...document.querySelectorAll('input,select,textarea')].map(e => ({ tag: e.tagName, type: e.type, name: e.name, id: e.id, value: e.value, checked: e.checked, visible: !!e.offsetParent,
      opciones: e.tagName === 'SELECT' ? [...e.options].map(o => o.text + (o.selected ? ' [sel]' : '')) : undefined,
      etiqueta: (e.closest('label') || e.parentElement || {}).innerText?.replace(/\s+/g, ' ').trim().slice(0, 80) }))
  }));
  console.log('FORM', JSON.stringify(form, null, 1));
  await page.screenshot({ path: shot('08-formulario.png') });

  if (modo === 'guardar') {
    if (!/^\d{15}$/.test(imei || '')) { console.log('IMEI invalido'); await browser.close(); process.exit(4); }
    await fr.fill('#imei', imei);
    await page.screenshot({ path: shot('09-antes_de_guardar.png') });
    await fr.click('#save');
    await page.waitForTimeout(4000);
    await page.screenshot({ path: shot('10-resultado.png') });
    for (const f of page.frames()) console.log('RESULTADO_FRAME', f.url(), JSON.stringify((await f.evaluate(() => document.body.innerText.replace(/\s+/g, ' ').slice(0, 600)).catch(() => ''))));
    await page.waitForTimeout(2000);
  }
  await browser.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
