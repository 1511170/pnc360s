// Solo lectura: abre una sección del menú lateral a la vez y lista sus ítems.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');

(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await browser.newContext({ viewport: { width: 1500, height: 900 }, storageState: path.join(__dirname, 'sesion.json') });
  const page = await ctx.newPage();
  await page.goto(process.env.PANEL_URL + '/index.action?locale=en_US', { waitUntil: 'networkidle' });
  await page.waitForTimeout(1500);

  const clickSection = (sec) => page.evaluate((sec) => {
    const els = [...document.querySelectorAll('body *')].filter(e => {
      const r = e.getBoundingClientRect();
      return r.left < 200 && r.top > 70 && r.width > 0 && e.innerText && e.innerText.replace(/[^\w ]/g, '').trim() === sec;
    });
    if (!els.length) return false;
    els[els.length - 1].click(); return true;
  }, sec);
  const sidebarText = () => page.evaluate(() => {
    const e = document.elementFromPoint(100, 200);
    let n = e; for (let i = 0; i < 8 && n && n.innerText && n.innerText.length < 20; i++) n = n.parentElement;
    return (n ? n.innerText : '').replace(/\s*\n\s*/g, ' | ');
  });

  for (const sec of ['Org Mgmt', 'Dispatcher', 'Group', 'SOS alarm', 'User']) {
    const ok = await clickSection(sec);
    await page.waitForTimeout(900);
    console.log('==', sec, ok, '->', await sidebarText());
    await page.screenshot({ path: path.join(__dirname, 'capturas', `03-${sec.replace(/\s+/g, '_')}.png`) });
  }
  await browser.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
