// SOLO LECTURA (agente). Busca un IMEI en Terminal List y abre los diálogos Add Terminal y Terminal Test
// para ver sus campos. Cierra con Escape/recarga; NUNCA pulsa Save/OK/Submit.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');
const shot = n => path.join(__dirname, 'capturas', n);
const IMEI = process.argv[2] || '865418052181011';
const L = process.env.AGENT_URL + '/inventory/list.action';
async function dumpFrames(p, tag) {
  for (const f of p.frames()) {
    if (f === p.mainFrame()) continue;
    const info = await f.evaluate(() => ({
      t: document.body.innerText.replace(/\s+/g, ' ').slice(0, 1500),
      i: [...document.querySelectorAll('input,select,textarea,button')].map(e => `${e.tagName}#${e.id}[name=${e.name}][type=${e.type}] ${e.tagName === 'SELECT' ? JSON.stringify([...e.options].map(o => o.value + ':' + o.text)) : (e.value || e.innerText || '').slice(0, 40)}`)
    })).catch(() => null);
    if (info) console.log(`[${tag}] FRAME ${f.url()}\n  TEXTO ${info.t}\n  CAMPOS\n   ${info.i.join('\n   ')}`);
  }
  const capas = await p.$$eval('.layui-layer', ls => ls.map(l => l.innerText.replace(/\s+/g, ' ').slice(0, 800)));
  console.log(`[${tag}] CAPAS ${JSON.stringify(capas)}`);
}
(async () => {
  const b = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await b.newContext({ viewport: { width: 1700, height: 900 }, storageState: path.join(__dirname, 'sesion_agente.json') });
  const p = await ctx.newPage();
  await p.goto(L, { waitUntil: 'networkidle' });
  if (await p.$('#loginsubmit')) { console.log('SESION_EXPIRADA'); await b.close(); process.exit(2); }
  await p.fill('#account', IMEI); await p.getByText('Search For').first().click(); await p.waitForTimeout(2500);
  const filas = await p.$$eval('tbody tr', trs => trs.map(tr => tr.innerText.replace(/\s+/g, ' ')));
  console.log('BUSQUEDA', IMEI, JSON.stringify(filas));
  await p.screenshot({ path: shot('ag2-busqueda.png') });

  await p.goto(L, { waitUntil: 'networkidle' });
  await p.getByText('Add Terminal').first().click(); await p.waitForTimeout(3000);
  await p.screenshot({ path: shot('ag2-add-terminal.png') });
  await dumpFrames(p, 'ADD');

  await p.goto(L, { waitUntil: 'networkidle' });
  await p.getByText('Terminal Test').first().click(); await p.waitForTimeout(3000);
  await p.screenshot({ path: shot('ag2-terminal-test.png') });
  await dumpFrames(p, 'TEST');
  await b.close();
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
