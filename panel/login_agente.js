// Prueba de acceso a la CUENTA DE AGENTE (AGENT_* en ..\.env).
// Abre el panel, llena usuario y clave y ESPERA a que una persona escriba el captcha y pulse Login.
// Luego solo toma una captura de la página de inicio, lista el menú y guarda la sesión en sesion_agente.json.
// No abre empresas ni hace clic en nada más.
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
  await page.goto(process.env.AGENT_URL, { waitUntil: 'domcontentloaded' });
  await page.fill('#username', process.env.AGENT_USER);
  await page.fill('#password', process.env.AGENT_PASS);
  await page.focus('#jcaptchaCode');
  console.log('ESPERANDO: escribe el código de verificación en la ventana y pulsa Login (máx. 5 min)...');

  await page.waitForFunction(() => !document.querySelector('#loginsubmit'), null, { timeout: 300000 });
  await page.waitForLoadState('networkidle').catch(() => {});
  await page.waitForTimeout(2000);
  console.log('LOGIN OK, URL:', page.url());
  await page.screenshot({ path: path.join(out, 'agente-01-inicio.png') });
  await ctx.storageState({ path: path.join(__dirname, 'sesion_agente.json') });

  const texto = await page.evaluate(() => document.body.innerText.replace(/\s+/g, ' ').slice(0, 800));
  console.log('INICIO', texto);
  await browser.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
