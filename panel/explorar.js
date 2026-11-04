// Solo lectura: entra al panel, guarda capturas y el texto de los menús. No crea nada.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env') });
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const out = path.join(__dirname, 'capturas');
fs.mkdirSync(out, { recursive: true });

(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const page = await browser.newPage({ viewport: { width: 1366, height: 800 } });
  await page.goto(process.env.PANEL_URL, { waitUntil: 'domcontentloaded' });
  await page.waitForTimeout(3000);
  await page.screenshot({ path: path.join(out, '01-login.png') });

  const inputs = await page.$$eval('input', els => els.map(e => ({ type: e.type, name: e.name, id: e.id, placeholder: e.placeholder })));
  console.log('INPUTS', JSON.stringify(inputs));
  const buttons = await page.$$eval('button, [role=button], input[type=submit]', els => els.map(e => (e.innerText || e.value || '').trim()).filter(Boolean));
  console.log('BOTONES', JSON.stringify(buttons));
  await browser.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
