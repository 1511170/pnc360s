// Solo lectura: abre el diálogo "Terminal Activation" para ver sus campos y tipos de tarjeta, y lo cierra SIN confirmar.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');

(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await browser.newContext({ viewport: { width: 1500, height: 900 }, storageState: path.join(__dirname, 'sesion.json') });
  const page = await ctx.newPage();
  await page.goto(process.env.PANEL_URL + '/terminal/list.action', { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  console.log('URL', page.url());
  await page.screenshot({ path: path.join(__dirname, 'capturas', '05-user_list_directo.png') });

  await page.getByText('Terminal Activation', { exact: false }).first().click({ timeout: 8000 });
  await page.waitForTimeout(2500);
  await page.screenshot({ path: path.join(__dirname, 'capturas', '06-terminal_activation.png') });

  for (const f of page.frames()) {
    const info = await f.evaluate(() => ({
      url: location.href,
      texto: document.body.innerText.replace(/\s+/g, ' ').slice(0, 1500),
      inputs: [...document.querySelectorAll('input,select,textarea')].filter(e => e.offsetParent).map(e => ({ t: e.type, n: e.name, id: e.id, ph: e.placeholder, v: e.tagName === 'SELECT' ? [...e.options].map(o => o.text) : undefined })),
      botones: [...document.querySelectorAll('button, input[type=button], input[type=submit], .btn')].filter(e => e.offsetParent).map(e => (e.innerText || e.value || '').trim()).filter(Boolean)
    })).catch(() => null);
    if (info) console.log('FRAME', JSON.stringify(info));
  }
  console.log('Diálogo abierto; NO se confirma. Cerrando navegador.');
  await browser.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
