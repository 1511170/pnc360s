// Solo lectura: busca dónde está la cuenta dp1 (Device List completo y menú Dispatcher). No hace clic en botones de acción.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');
const shot = n => path.join(__dirname, 'capturas', n);
(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await browser.newContext({ viewport: { width: 1700, height: 900 }, storageState: path.join(__dirname, 'sesion.json') });
  const page = await ctx.newPage();
  await page.goto(process.env.PANEL_URL + '/terminal/list.action', { waitUntil: 'networkidle' });
  await page.waitForTimeout(1500);
  if (await page.$('#loginsubmit')) { console.log('SESION_EXPIRADA'); await browser.close(); process.exit(2); }
  await page.locator('select[name$="_length"]').first().selectOption('100').catch(() => {});
  await page.waitForTimeout(2500);
  const cuentas = await page.$$eval('tbody tr', trs => trs.map(tr => tr.children[2] && tr.children[2].innerText.trim()).filter(Boolean));
  console.log('DEVICE_LIST', cuentas.length, JSON.stringify(cuentas));
  // menú Dispatcher
  await page.goto(process.env.PANEL_URL + '/index.action', { waitUntil: 'networkidle' });
  await page.waitForTimeout(1500);
  const links = await page.$$eval('a', as => as.map(a => ({ t: a.innerText.trim().replace(/\s+/g, ' '), h: a.getAttribute('href') || '', d: a.getAttribute('data-url') || a.getAttribute('lay-href') || a.getAttribute('_href') || '' })).filter(x => x.t));
  console.log('MENU', JSON.stringify(links.filter(l => /dispat|account|user|terminal|device/i.test(l.t + l.h + l.d))));
  await page.screenshot({ path: shot('dp1-explorar-menu.png') });
  await browser.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
