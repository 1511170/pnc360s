// Uso: node verificar_sesiones.js
// Solo lectura. Comprueba si las sesiones guardadas del panel siguen activas.
// Salida: "AGENTE OK|VENCIDA" y "EMPRESA OK|VENCIDA". Código: 0 ambas OK | 2 agente vencida | 3 empresa vencida | 5 ambas vencidas.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');
const fs = require('fs');

async function probar(browser, archivo, url) {
  const f = path.join(__dirname, archivo);
  if (!fs.existsSync(f)) return false;
  const ctx = await browser.newContext({ storageState: f });
  const p = await ctx.newPage();
  await p.goto(url, { waitUntil: 'domcontentloaded' }).catch(() => {});
  await p.waitForTimeout(2000);
  const ok = !(await p.$('#loginsubmit'));
  await ctx.close();
  return ok;
}

(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: true });
  const ag = await probar(browser, 'sesion_agente.json', process.env.AGENT_URL + '/inventory/list.action');
  const em = await probar(browser, 'sesion.json', process.env.PANEL_URL + '/terminal/list.action');
  await browser.close();
  console.log('AGENTE', ag ? 'OK' : 'VENCIDA');
  console.log('EMPRESA', em ? 'OK' : 'VENCIDA');
  process.exit(ag && em ? 0 : (!ag && !em ? 5 : (!ag ? 2 : 3)));
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
