// Solo lectura: abre User List y Group list, captura pantalla y lista botones/encabezados/filas. No pulsa Add ni guarda nada.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');

(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await browser.newContext({ viewport: { width: 1500, height: 900 }, storageState: path.join(__dirname, 'sesion.json') });
  const page = await ctx.newPage();
  await page.goto(process.env.PANEL_URL + '/index.action?locale=en_US', { waitUntil: 'networkidle' });
  await page.waitForTimeout(1500);

  const click = (txt) => page.evaluate((txt) => {
    const els = [...document.querySelectorAll('body *')].filter(e => {
      const r = e.getBoundingClientRect();
      return r.left < 200 && r.top > 70 && r.width > 0 && e.innerText && e.innerText.replace(/[^\w ]/g, '').trim() === txt;
    });
    if (!els.length) return false; els[els.length - 1].click(); return true;
  }, txt);

  for (const [sec, item] of [['User', 'User List'], ['Group', 'Group list']]) {
    await click(sec); await page.waitForTimeout(700);
    console.log('==', item, await click(item));
    await page.waitForLoadState('networkidle').catch(() => {});
    await page.waitForTimeout(3000);
    await page.screenshot({ path: path.join(__dirname, 'capturas', `04-${item.replace(/\s+/g, '_')}.png`) });
    for (const f of page.frames()) {
      const info = await f.evaluate(() => ({
        url: location.href,
        botones: [...document.querySelectorAll('button, input[type=button], input[type=submit], a.btn, .btn')].filter(e => e.offsetParent).map(e => (e.innerText || e.value || e.title || '').trim()).filter(Boolean),
        encabezados: [...document.querySelectorAll('th')].filter(e => e.offsetParent).map(e => e.innerText.trim()).filter(Boolean),
        filas: [...document.querySelectorAll('tbody tr')].filter(e => e.offsetParent).slice(0, 8).map(e => e.innerText.replace(/\s+/g, ' ').trim())
      })).catch(() => null);
      if (info && (info.botones.length || info.encabezados.length)) console.log('  FRAME', JSON.stringify(info));
    }
  }
  await browser.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
