// SOLO LECTURA, cuenta de agente (sesion_agente.json). Lista menús, abre Terminal List / Terminal Test
// y busca el IMEI del radio 1. No pulsa botones de acción ni abre otras empresas.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');
const shot = n => path.join(__dirname, 'capturas', n);
const IMEI = process.argv[2] || '865418052180187';
const txt = p => p.evaluate(() => document.body.innerText.replace(/\s+/g, ' '));
(async () => {
  const b = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await b.newContext({ viewport: { width: 1700, height: 900 }, storageState: path.join(__dirname, 'sesion_agente.json') });
  const p = await ctx.newPage();
  await p.goto(process.env.AGENT_URL + '/index.action', { waitUntil: 'networkidle' });
  if (await p.$('#loginsubmit')) { console.log('SESION_EXPIRADA'); await b.close(); process.exit(2); }
  const menu = await p.$$eval('[data-url],[lay-href],[_href]', as => as.map(a => (a.innerText.trim() + ' => ' + (a.getAttribute('data-url') || a.getAttribute('lay-href') || a.getAttribute('_href')))));
  console.log('MENU\n' + menu.join('\n'));
  for (const m of menu) {
    const url = m.split(' => ')[1];
    if (!/terminal|test/i.test(m) || !url || url === 'null') continue;
    await p.goto(process.env.AGENT_URL + url, { waitUntil: 'networkidle' }).catch(() => {});
    await p.waitForTimeout(1500);
    const t = await txt(p);
    const nombre = m.split(' => ')[0].replace(/\W+/g, '_');
    await p.screenshot({ path: shot(`ag-${nombre}.png`) });
    console.log(`\n=== ${m}\n${t.slice(0, 1200)}`);
    const botones = await p.$$eval('button, a.layui-btn, input[type=button], .btn', bs => bs.map(x => (x.innerText || x.value || '').trim()).filter(Boolean));
    console.log('BOTONES', JSON.stringify([...new Set(botones)]));
    const inputs = await p.$$eval('input, select, textarea', is => is.map(i => `${i.tagName}#${i.id}[name=${i.name}]`).slice(0, 30));
    console.log('INPUTS', JSON.stringify(inputs));
    const fila = await p.$$eval('tbody tr', (trs, imei) => trs.filter(tr => tr.innerText.includes(imei)).map(tr => tr.innerText.replace(/\s+/g, ' ')), IMEI);
    console.log('FILA_IMEI', JSON.stringify(fila));
  }
  await b.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
