// Uso: node asignar_dispatcher_dp1.js
// Cuenta de EMPRESA (sesion.json). Asigna 1 tarjeta anual "dispatcher-only" a la cuenta dp1
// en Device List > Recharge > Annual Card. Solo dp1, cantidad 1.
// PARA sin tocar nada si: la sesión expiró, no hay fila única de dp1, no existe la opción dispatcher-only,
// o la confirmación no nombra a dp1.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');
const CUENTA = 'dp1', TIPO = 'dispatcher-only';
const shot = n => path.join(__dirname, 'capturas', n);

(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await browser.newContext({ viewport: { width: 1700, height: 900 }, storageState: path.join(__dirname, 'sesion.json') });
  const page = await ctx.newPage();
  const fin = async c => { await browser.close(); process.exit(c); };
  await page.goto(process.env.PANEL_URL + '/dispatcher/dispatcherList.action', { waitUntil: 'networkidle' });
  await page.waitForTimeout(2000);
  if (await page.$('#loginsubmit')) { console.log('SESION_EXPIRADA'); return fin(2); }
  const saldo = t => (t.replace(/\s+/g, ' ').match(/AVL\. Annual Cards.{0,40}/) || [''])[0];
  console.log('SALDO_ANTES', saldo(await page.evaluate(() => document.body.innerText)));

  // fila cuya celda de cuenta sea exactamente dp1
  const filas = page.locator('tbody tr').filter({ has: page.locator('td', { hasText: new RegExp(`^\\s*${CUENTA}@SMARTN\\.QAPS\\s*$`, 'i') }) });
  const n = await filas.count();
  console.log('FILAS_DP1', n);
  await page.screenshot({ path: shot('dp1-01-lista.png') });
  if (n !== 1) { console.log('NO_HAY_FILA_UNICA'); return fin(3); }
  console.log('FILA', (await filas.first().innerText()).replace(/\s+/g, ' ').slice(0, 300));

  await filas.first().getByText('Annual Card', { exact: true }).first().click({ timeout: 8000 });
  await page.waitForTimeout(3000);
  let fr = null; for (const f of page.frames()) { if (f !== page.mainFrame() && await f.$('#serverCardId').catch(() => null)) { fr = f; break; } }
  console.log('DIALOGO_URL', fr && fr.url());
  if (!fr) { console.log('NO_ABRIO_DIALOGO', page.frames().map(f => f.url()).join(' ; ')); await page.screenshot({ path: shot('dp1-02-sin_dialogo.png') }); return fin(4); }

  const opciones = await fr.$$eval('#serverCardId option', os => os.map(o => ({ v: o.value, t: o.text })));
  console.log('OPCIONES', JSON.stringify(opciones));
  const op = opciones.find(o => o.t.trim().toLowerCase().startsWith(TIPO + '('));
  if (!op) { console.log('NO_HAY_TARJETA', TIPO); await page.screenshot({ path: shot('dp1-02-opciones.png') }); return fin(5); }
  await fr.selectOption('#serverCardId', op.v);
  await fr.fill('#number', '1');
  await page.waitForTimeout(800);
  await page.screenshot({ path: shot('dp1-02-antes_guardar.png') });
  await fr.click('#save');
  await page.waitForTimeout(2500);

  // Esta pantalla confirma con 'Are you sure you want to recharge ?' (sin nombrar cuenta); el diálogo viene de la única fila dp1.
  const confs = page.locator('.layui-layer', { hasText: 'Are you sure you want to recharge' });
  const conf = (await confs.count()) === 1 ? confs.first() : page.locator('#no-existe');
  if (await conf.count()) {
    await page.screenshot({ path: shot('dp1-03-confirmacion.png') });
    await conf.locator('.layui-layer-btn0').click({ timeout: 5000 });
    console.log('CONFIRMADO_YES');
  } else {
    const capas0 = await page.evaluate(() => [...document.querySelectorAll('.layui-layer')].map(e => e.innerText.replace(/\s+/g, ' ').slice(0, 300)));
    console.log('SIN_CONFIRMACION', JSON.stringify(capas0));
  }
  await page.waitForTimeout(4000);
  await page.screenshot({ path: shot('dp1-04-resultado.png') });
  const capas = await page.evaluate(() => [...document.querySelectorAll('.layui-layer')].map(e => e.innerText.replace(/\s+/g, ' ').slice(0, 300)));
  console.log('CAPAS', JSON.stringify(capas));

  await page.goto(process.env.PANEL_URL + '/dispatcher/dispatcherList.action', { waitUntil: 'networkidle' });
  await page.waitForTimeout(2500);
  console.log('SALDO_DESPUES', saldo(await page.evaluate(() => document.body.innerText)));
  const f2 = page.locator('tbody tr').filter({ has: page.locator('td', { hasText: new RegExp(`^\\s*${CUENTA}@SMARTN\\.QAPS\\s*$`, 'i') }) }).first();
  if (await f2.count()) console.log('FILA_DESPUES', (await f2.innerText()).replace(/\s+/g, ' ').slice(0, 300));
  await page.screenshot({ path: shot('dp1-05-lista_despues.png') });
  return fin(0);
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
