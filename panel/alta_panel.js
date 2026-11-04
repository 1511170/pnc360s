// Uso: node alta_panel.js <IMEI> [full-feature|PTT-Premium-Lic] [--solo-ver]
// Alta COMPLETA de UN radio en el panel PocStars, paso a paso y re-ejecutable (cada paso revisa antes de actuar):
//   AGENTE  (sesion_agente.json, solo SEGURIDAD SAN MARTIN):
//     1. Terminal List: si el IMEI no existe -> Add Terminal con "Company Administrator Binding".
//     2. Terminal Test: si está "Pending test" -> Test; si está "Testing" -> Test End (+Yes). Nunca "Fault machine".
//   EMPRESA (sesion.json):
//     3. Device List: si el IMEI no está -> Terminal Activation.
//     4. Si no tiene tarjeta anual vigente -> Annual Card (1 del tipo pedido, por defecto full-feature).
//     5. Join Group -> GENERAL (solo GENERAL; el grupo "test" no se toca).
// Salida: líneas "PASO n ..." y al final "PANEL_RESULTADO OK|PARADO <motivo>".
// Códigos: 0 OK | 2 sesión de AGENTE vencida | 3 sesión de EMPRESA vencida | 4 parado (revisar) | 1 error.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const path = require('path');
const fs = require('fs');

const IMEI = process.argv[2];
const TIPO = (process.argv[3] && !process.argv[3].startsWith('--')) ? process.argv[3] : 'full-feature';
const SOLO_VER = process.argv.includes('--solo-ver');
// --parte agente | empresa | todo (por defecto). Con varios radios en paralelo, cada parte se hace de a UNA por cuenta:
// el panel rechaza formularios simultáneos de la misma sesión ("Please do not resubmit").
const PARTE = (process.argv.find(a => a.startsWith('--parte=')) || '--parte=todo').split('=')[1];
const GRUPO = 'GENERAL';
const dir = path.join(__dirname, 'capturas', 'alta', IMEI || 'x');
fs.mkdirSync(dir, { recursive: true });
const shot = (p, n) => p.screenshot({ path: path.join(dir, n + '.png') }).catch(() => {});
const sleep = ms => new Promise(r => setTimeout(r, ms));
const log = (...a) => console.log(...a);
class Parar extends Error { constructor(code, m) { super(m); this.code = code; } }

const limpio = s => (s || '').replace(/\s+/g, ' ').trim();
async function capas(p) { return p.$$eval('.layui-layer', ls => ls.map(l => l.innerText.replace(/\s+/g, ' ').trim()).filter(Boolean)); }

// ---------------- AGENTE ----------------
async function filaAgente(p) {
  await p.goto(process.env.AGENT_URL + '/inventory/list.action', { waitUntil: 'networkidle' });
  if (await p.$('#loginsubmit')) throw new Parar(2, 'SESION_AGENTE_VENCIDA');
  await p.fill('#account', IMEI);
  await p.locator('button', { hasText: 'Search For' }).first().click();
  await sleep(2500);
  const filas = await p.$$eval('tbody tr', (trs, imei) => trs.map(tr => [...tr.children].map(td => td.innerText.trim()))
    .filter(c => c[1] === imei), IMEI);
  if (filas.length > 1) throw new Parar(4, 'AGENTE_IMEI_DUPLICADO');
  if (!filas.length) return null;
  const c = filas[0]; // [chk, Terminal, Device Name, Binding Method, Test Status, Device Status, Binding Status, Account Status, Distribution, Expiration, Add Time, Op]
  return { binding: c[3], test: c[4], device: c[5], texto: limpio(c.join(' | ')) };
}

async function pasoAgente(browser) {
  const ctx = await browser.newContext({ viewport: { width: 1700, height: 900 }, storageState: path.join(__dirname, 'sesion_agente.json') });
  const p = await ctx.newPage();
  try {
    // 1. Add Terminal
    let f = await filaAgente(p);
    if (!f) {
      if (SOLO_VER) { log('PASO 1 AGENTE: falta Add Terminal (solo-ver)'); return; }
      await p.locator('a,button', { hasText: 'Add Terminal' }).first().click();
      await sleep(3000);
      const fr = p.frames().find(x => /inventory\/add\.action/.test(x.url()));
      if (!fr) throw new Parar(4, 'AGENTE_NO_ABRIO_ADD_TERMINAL');
      await fr.fill('#account', IMEI);
      await fr.check('#bindType1'); // Company Administrator Binding
      await sleep(500);
      if (!(await fr.isChecked('#bindType1'))) throw new Parar(4, 'AGENTE_NO_MARCO_COMPANY_BINDING');
      await shot(p, '1a-add-terminal-antes');
      const btn = (await fr.locator('#save1').isVisible()) ? '#save1' : '#save';
      await fr.click(btn);
      await sleep(3500);
      const cs = await capas(p);
      log('PASO 1 AGENTE respuesta:', JSON.stringify(cs));
      await shot(p, '1b-add-terminal-resultado');
      f = await filaAgente(p);
      if (!f) throw new Parar(4, 'AGENTE_ADD_TERMINAL_NO_QUEDO ' + JSON.stringify(cs));
    }
    log('PASO 1 AGENTE OK:', f.texto);
    if (!/Company Administrator Binding/i.test(f.binding)) throw new Parar(4, 'AGENTE_BINDING_NO_ES_COMPANY: ' + f.binding);

    // 2. Terminal Test
    for (let vuelta = 0; vuelta < 3 && !/Test finished/i.test(f.test); vuelta++) {
      if (/Fault/i.test(f.test)) throw new Parar(4, 'AGENTE_MARCADO_FAULT_MACHINE');
      if (SOLO_VER) { log('PASO 2 AGENTE: test pendiente (' + f.test + ') (solo-ver)'); return; }
      await p.locator('a,button', { hasText: 'Terminal Test' }).first().click();
      await sleep(3000);
      const fr = p.frames().find(x => /inventory\/testList\.action/.test(x.url()));
      if (!fr) throw new Parar(4, 'AGENTE_NO_ABRIO_TERMINAL_TEST');
      await fr.fill('#account', IMEI);
      await fr.click('#selectButton');
      await sleep(2500);
      const row = fr.locator('tbody tr').filter({ has: fr.locator('td', { hasText: new RegExp(`^\\s*${IMEI}\\s*$`) }) });
      if ((await row.count()) !== 1) throw new Parar(4, 'AGENTE_TEST_FILA_NO_UNICA');
      const rowTxt = limpio(await row.innerText());
      if (/Pending test/i.test(rowTxt)) {
        await row.locator('a', { hasText: /^\s*Test\s*$/ }).click();
        await sleep(3000);
        log('PASO 2 AGENTE Test:', JSON.stringify(await capas(p)));
        await shot(p, '2a-test');
      } else if (/Testing/i.test(rowTxt)) {
        await row.locator('a', { hasText: /^\s*Test End\s*$/ }).click();
        await sleep(1500);
        const conf = p.locator('.layui-layer', { hasText: 'finish the test' });
        if ((await conf.count()) !== 1) throw new Parar(4, 'AGENTE_SIN_CONFIRMACION_TEST_END');
        await shot(p, '2b-test-end-confirmar');
        await conf.locator('.layui-layer-btn0').click();
        await sleep(3000);
        log('PASO 2 AGENTE Test End:', JSON.stringify(await capas(p)));
      } else {
        throw new Parar(4, 'AGENTE_TEST_ESTADO_RARO: ' + rowTxt);
      }
      f = await filaAgente(p);
    }
    if (!/Test finished/i.test(f.test)) throw new Parar(4, 'AGENTE_TEST_NO_TERMINO: ' + f.test);
    log('PASO 2 AGENTE OK:', f.texto);
    await shot(p, '2c-agente-final');
  } finally { await ctx.close(); }
}

// ---------------- EMPRESA ----------------
async function listaEmpresa(p) {
  await p.goto(process.env.PANEL_URL + '/terminal/list.action', { waitUntil: 'networkidle' });
  if (await p.$('#loginsubmit')) throw new Parar(3, 'SESION_EMPRESA_VENCIDA');
  await sleep(1500);
}
async function filaEmpresa(p) {
  await listaEmpresa(p);
  await p.fill('#account', IMEI).catch(() => {});
  await p.locator('button,a', { hasText: 'Search For' }).first().click().catch(() => {});
  await sleep(2500);
  const row = p.locator('tbody tr').filter({ has: p.locator('td', { hasText: new RegExp(`^\\s*${IMEI}\\s*$`) }) });
  const n = await row.count();
  if (n > 1) throw new Parar(4, 'EMPRESA_IMEI_DUPLICADO');
  if (!n) return null;
  return { row, texto: limpio(await row.innerText()) };
}
const saldoTxt = async p => (limpio(await p.evaluate(() => document.body.innerText)).match(/AVL\. Annual Cards : \d+/) || [''])[0];

function tarjetaVigente(texto) {
  if (!/full-feature|PTT-Premium-Lic/i.test(texto)) return false;
  const fechas = [...texto.matchAll(/(\d{4}-\d{2}-\d{2})/g)].map(m => m[1]).sort();
  const hoy = new Date().toISOString().slice(0, 10);
  return fechas.length && fechas[fechas.length - 1] > hoy;
}

async function pasoEmpresa(browser) {
  const ctx = await browser.newContext({ viewport: { width: 1700, height: 900 }, storageState: path.join(__dirname, 'sesion.json') });
  const p = await ctx.newPage();
  try {
    // 3. Terminal Activation
    let f = await filaEmpresa(p);
    if (!f) {
      if (SOLO_VER) { log('PASO 3 EMPRESA: falta Terminal Activation (solo-ver)'); return; }
      await listaEmpresa(p);
      await p.getByText('Terminal Activation').first().click({ timeout: 8000 });
      await sleep(2500);
      const fr = p.frames().find(x => /toActivate/.test(x.url()));
      if (!fr) throw new Parar(4, 'EMPRESA_NO_ABRIO_TERMINAL_ACTIVATION');
      const resp = p.waitForResponse(r => /activate\.action/.test(r.url()), { timeout: 40000 }).catch(() => null);
      await fr.fill('#imei', IMEI);
      await shot(p, '3a-activation-antes');
      await fr.click('#save');
      const r = await resp;
      const body = r ? await r.text().catch(() => '') : '';
      await sleep(2500);
      log('PASO 3 EMPRESA respuesta:', body.slice(0, 200) || '(sin respuesta aún)', JSON.stringify(await capas(p)));
      await shot(p, '3b-activation-resultado');
      // el servidor a veces tarda: revisar la lista varias veces antes de dar por fallido
      for (let i = 0; i < 4 && !f; i++) { f = await filaEmpresa(p); if (!f) await sleep(6000); }
      if (!f) throw new Parar(4, 'EMPRESA_ACTIVATION_NO_QUEDO ' + body.slice(0, 200));
    }
    log('PASO 3 EMPRESA OK:', f.texto.slice(0, 250));

    // 4. Tarjeta anual
    if (!tarjetaVigente(f.texto)) {
      if (SOLO_VER) { log('PASO 4 EMPRESA: falta tarjeta anual (solo-ver)'); return; }
      log('PASO 4 SALDO_ANTES', await saldoTxt(p));
      await f.row.getByText('Annual Card', { exact: true }).first().click({ timeout: 8000 });
      await sleep(3000);
      const fr = p.frames().find(x => /renew\.action/.test(x.url()) && x.url().includes(IMEI));
      if (!fr) throw new Parar(4, 'EMPRESA_NO_ABRIO_RECARGA');
      const ops = await fr.$$eval('#serverCardId option', os => os.map(o => ({ v: o.value, t: o.text })));
      const op = ops.find(o => o.t.trim().toLowerCase().startsWith(TIPO.toLowerCase() + '('));
      if (!op) throw new Parar(4, `EMPRESA_NO_HAY_TARJETA_${TIPO} opciones=${JSON.stringify(ops.map(o => o.t))}`);
      await fr.selectOption('#serverCardId', op.v);
      await fr.fill('#number', '1');
      await shot(p, '4a-recarga-antes');
      await fr.click('#save');
      await sleep(2500);
      const conf = p.locator('.layui-layer', { hasText: 'Renewal' }).filter({ hasText: IMEI });
      if ((await conf.count()) !== 1) throw new Parar(4, 'EMPRESA_CONFIRMACION_NO_NOMBRA_IMEI ' + JSON.stringify(await capas(p)));
      await shot(p, '4b-recarga-confirmar');
      await conf.locator('.layui-layer-btn0').click();
      await sleep(4000);
      log('PASO 4 EMPRESA respuesta:', JSON.stringify(await capas(p)));
      f = await filaEmpresa(p);
      log('PASO 4 SALDO_DESPUES', await saldoTxt(p));
      if (!f || !tarjetaVigente(f.texto)) throw new Parar(4, 'EMPRESA_RECARGA_NO_QUEDO ' + (f && f.texto.slice(0, 250)));
    }
    log('PASO 4 EMPRESA OK:', f.texto.match(/\d{4}-\d{2}-\d{2} ?[-~] ?\d{4}-\d{2}-\d{2}.{0,60}/)?.[0] || f.texto.slice(0, 200));

    // 5. Grupo GENERAL (abre "Join Group" de la fila; el botón de la fila GENERAL dice "Join Group" o "Exit Group")
    const abrirGrupo = async () => {
      const ff = await filaEmpresa(p);
      await ff.row.getByText('Join Group', { exact: true }).click({ timeout: 8000 });
      await sleep(3500);
      const fr = p.frames().find(x => /group\/join\.action/.test(x.url()));
      if (!fr) throw new Parar(4, 'EMPRESA_NO_ABRIO_JOIN_GROUP');
      const gRow = fr.locator('tbody tr').filter({ has: fr.locator('td', { hasText: new RegExp(`^\\s*${GRUPO}\\s*$`) }) });
      if ((await gRow.count()) !== 1) throw new Parar(4, 'EMPRESA_GRUPO_GENERAL_NO_UNICO');
      return { gRow, gTxt: limpio(await gRow.innerText()) };
    };
    let { gRow, gTxt } = await abrirGrupo();
    if (!/Exit Group/.test(gTxt)) {
      if (SOLO_VER) { log('PASO 5 EMPRESA: falta unir a GENERAL (solo-ver)'); return; }
      await gRow.locator('button', { hasText: /^\s*Join Group\s*$/ }).first().click();
      await sleep(3000);
      log('PASO 5 EMPRESA respuesta:', JSON.stringify(await capas(p)));
      await shot(p, '5a-join-group');
      ({ gTxt } = await abrirGrupo());   // se vuelve a abrir desde cero para comprobar
    }
    if (!/Exit Group/.test(gTxt)) throw new Parar(4, 'EMPRESA_NO_QUEDO_EN_GENERAL: ' + gTxt);
    log('PASO 5 EMPRESA OK: en grupo', GRUPO, '|', gTxt);
    await shot(p, '5b-grupo-final');

    f = await filaEmpresa(p);
    log('ONLINE', /Online/i.test(f.texto) && !/Offline/i.test(f.texto) ? 'SI' : 'NO');
    await shot(p, '6-device-list-final');
  } finally { await ctx.close(); }
}

// Tiempo máximo: si algo se cuelga (p. ej. un clic que nunca termina), se sale para no retener el turno del panel
// y bloquear a los demás radios. Cada paso revisa antes de actuar, así que repetir después es seguro.
setTimeout(() => { log('PANEL_RESULTADO PARADO TIEMPO_AGOTADO (4 min sin terminar la parte ' + PARTE + ')'); process.exit(4); }, 4 * 60 * 1000);

(async () => {
  if (!/^\d{15}$/.test(IMEI || '')) { log('PANEL_RESULTADO PARADO IMEI_INVALIDO'); process.exit(4); }
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  try {
    if (PARTE !== 'empresa') await pasoAgente(browser);
    if (PARTE !== 'agente') await pasoEmpresa(browser);
    log(SOLO_VER ? 'PANEL_RESULTADO VERIFICADO' : 'PANEL_RESULTADO OK');
    await browser.close(); process.exit(0);
  } catch (e) {
    await browser.close().catch(() => {});
    if (e instanceof Parar) { log('PANEL_RESULTADO PARADO', e.message); process.exit(e.code); }
    log('PANEL_RESULTADO ERROR', e.message.split('\n')[0]); process.exit(1);
  }
})();
