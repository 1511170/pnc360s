// Abre el panel, llena usuario y clave y ESPERA a que una persona escriba el código de verificación
// (captcha) y pulse Login. Después guarda la sesión en sesion.json para reutilizarla (solo lectura).
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const out = path.join(__dirname, 'capturas');
fs.mkdirSync(out, { recursive: true });

(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 800 } });
  const page = await ctx.newPage();
  await page.goto(process.env.PANEL_URL, { waitUntil: 'domcontentloaded' });
  await page.fill('#username', process.env.PANEL_USER);
  await page.fill('#password', process.env.PANEL_PASS);
  await page.focus('#jcaptchaCode');
  console.log('ESPERANDO: escribe el código de verificación en la ventana y pulsa Login (máx. 5 min)...');

  await page.waitForFunction(() => !document.querySelector('#loginsubmit'), null, { timeout: 300000 });
  await page.waitForLoadState('networkidle').catch(() => {});
  await page.waitForTimeout(2000);
  console.log('LOGIN OK, URL:', page.url());
  await page.screenshot({ path: path.join(out, '02-home.png') });
  await ctx.storageState({ path: path.join(__dirname, 'sesion.json') });

  const menu = await page.$$eval('a, li, span, div', els =>
    [...new Set(els.map(e => (e.children.length === 0 ? e.innerText : '').trim()).filter(t => t && t.length < 40))].slice(0, 120));
  console.log('MENU', JSON.stringify(menu));
  await browser.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
