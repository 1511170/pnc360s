// Login de la CUENTA DE EMPRESA con captcha leído a distancia por una persona.
// 1. Abre el panel y llena usuario/clave (PANEL_* de ..\.env).
// 2. Guarda capturas\empresa-captcha.png (captcha ampliado) para enviársela a la persona.
// 3. Espera el archivo captcha.txt con el código que dicte la persona; lo escribe y pulsa Login.
// 4. Si entra: guarda sesion.json y captura del inicio. Si no: nuevo pantallazo y vuelve a esperar.
// No abre empresas ni hace clic en nada más. Máx. 60 minutos.
require('dotenv').config({ path: require('path').join(__dirname, '..', '.env'), quiet: true });
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const out = path.join(__dirname, 'capturas');
const codeFile = path.join(__dirname, 'captcha.txt');
fs.mkdirSync(out, { recursive: true });
try { fs.unlinkSync(codeFile); } catch {}

const sleep = ms => new Promise(r => setTimeout(r, ms));

(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: false });
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 800 } });
  const page = await ctx.newPage();
  await page.goto(process.env.PANEL_URL, { waitUntil: 'domcontentloaded' });
  await page.waitForTimeout(2000);
  const limite = Date.now() + 60 * 60 * 1000;

  for (let intento = 1; Date.now() < limite; intento++) {
    await page.fill('#username', process.env.PANEL_USER);
    await page.fill('#password', process.env.PANEL_PASS);
    await page.fill('#jcaptchaCode', '');
    // Captura del recuadro de login (incluye el captcha), ampliada para leerla en el celular
    const caja = page.locator('#jcaptchaCode').locator('xpath=ancestor::form[1]');
    const target = (await caja.count()) ? caja : page.locator('body');
    await target.screenshot({ path: path.join(out, 'empresa-captcha.png'), scale: 'device' });
    console.log(`CAPTCHA_LISTO intento=${intento}`);

    while (!fs.existsSync(codeFile) && Date.now() < limite) await sleep(1000);
    if (!fs.existsSync(codeFile)) break;
    const code = fs.readFileSync(codeFile, 'utf8').trim();
    fs.unlinkSync(codeFile);
    console.log('CODIGO_RECIBIDO', code);

    await page.fill('#jcaptchaCode', code);
    await page.click('#loginsubmit');
    await page.waitForTimeout(4000);

    if (!(await page.$('#loginsubmit'))) {
      await page.waitForLoadState('networkidle').catch(() => {});
      await page.waitForTimeout(2000);
      console.log('LOGIN OK, URL:', page.url());
      await page.screenshot({ path: path.join(out, 'empresa-01-inicio.png') });
      await ctx.storageState({ path: path.join(__dirname, 'sesion.json') });
      console.log('INICIO', (await page.evaluate(() => document.body.innerText.replace(/\s+/g, ' ').slice(0, 600))));
      await browser.close();
      process.exit(0);
    }
    const aviso = await page.evaluate(() => [...document.querySelectorAll('.layui-layer, .error, .tips, [class*=err], [class*=msg]')]
      .map(e => e.innerText.trim()).filter(Boolean).join(' | ').slice(0, 300));
    console.log('LOGIN_FALLO', aviso || '(sin mensaje visible)');
    await page.screenshot({ path: path.join(out, `empresa-fallo-${intento}.png`) });
    // refrescar el captcha haciendo clic en la imagen, si existe
    const img = page.locator('img[src*="captcha" i], img[src*="jcaptcha" i], #jcaptchaCode ~ img').first();
    if (await img.count()) { await img.click().catch(() => {}); await page.waitForTimeout(1500); }
  }
  console.log('TIEMPO_AGOTADO');
  await browser.close();
  process.exit(1);
})().catch(e => { console.error('ERROR', e.message); process.exit(1); });
