// 實際瀏覽器（headless Chromium）和一個原生客戶端打完一場。只用滑鼠和鍵盤操作，和真人一樣。
// 用法：GODOT=路徑 PLAYWRIGHT=playwright-core的路徑 node tests/web_e2e.js <網址> <原生客戶端連的位址:埠> [截圖資料夾] [solo|duo]
// 選填：CHROME=瀏覽器執行檔。自簽憑證會自動略過警告。
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright-core');
const { spawn } = require('child_process');
const path = require('path');
const [url, native, out = 'build', mode = 'solo'] = process.argv.slice(2);
const root = path.join(__dirname, '..');
const sleep = ms => new Promise(r => setTimeout(r, ms));
const need = (ok, what) => { console.log((ok ? 'PASS ' : 'FAIL ') + what); if (!ok) throw new Error(what); };

(async () => {
  const browser = await chromium.launch({
    executablePath: process.env.CHROME || undefined, headless: true,
    args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
  });
  const context = await browser.newContext({ viewport: { width: 1280, height: 720 }, ignoreHTTPSErrors: true });
  const page = await context.newPage();
  const errors = [];
  page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
  page.on('pageerror', e => errors.push(String(e)));
  const shot = name => page.screenshot({ path: path.join(out, `web_${mode}_${name}.png`) });
  const click = async (x, y) => { await page.mouse.move(x, y); await sleep(80); await page.mouse.down(); await sleep(80); await page.mouse.up(); await sleep(500); };
  const tap = async (key, ms = 70) => { await page.keyboard.down(key); await sleep(ms); await page.keyboard.up(key); };
  const load = async () => {
    const from = Date.now();
    await page.goto(url);
    await page.waitForFunction(() => { const s = document.getElementById('status'); return !s || getComputedStyle(s).visibility === 'hidden'; }, null, { timeout: 60000 });
    await sleep(1500);
    console.log(`  載入 ${Date.now() - from - 1500} ms`);
  };
  let bot;
  try {
    await load();
    need(await page.evaluate(() => isSecureContext), 'secure context');
    await shot('login');
    await click(426, 560);                      // 註冊新帳號
    const fill = async (x, y, text) => { await click(x, y); await page.keyboard.type(text, { delay: 60 }); };
    if (process.env.NAIJIA_PASSWORD) await fill(750, 266, process.env.NAIJIA_PASSWORD);
    await fill(750, 372, 'web01');
    await fill(680, 452, 'secret1');
    await shot('register');
    await click(804, 612);                      // 註冊（產生金鑰、算密碼）
    await sleep(6000);
    await shot('home');

    bot = spawn(process.env.GODOT || 'godot', ['--headless', '--path', root, '--', '--test-client', native, '--name', '手機', '--accept', '--home', '--password', process.env.NAIJIA_PASSWORD || '']);
    let log = '';
    bot.stdout.on('data', d => log += d);
    bot.stderr.on('data', d => log += d);
    const done = new Promise(r => bot.on('exit', r));
    await sleep(4000);
    await click(610, 627);                      // 戰鬥
    await sleep(1500);
    if (mode === 'duo') await click(220, 312);  // 雙人換角
    await click(92, 535);                       // 換成第二排第一隻（奶霸）
    await shot('lobby');
    for (let i = 0; i < 10 && !log.includes('started'); i++) {
      if (log.includes('test: pick')) {
        await shot('pick');
        await click(1094, 580);                 // 選角頁：鎖定
      } else await click(1140, 252);            // 邀請名單第一位
      await sleep(1000);
    }
    need(log.includes('test: names=web01,手機'), '網頁邀請、手機在首頁接受，雙方暱稱正確');
    await sleep(2500);
    await shot('fight1');
    await page.keyboard.down('s');
    await sleep(800);
    await shot('guard');
    await page.keyboard.up('s');
    // 沒有 GPU 的機器用軟體算圖很慢，對打時縮小視窗，才跑得到接近 60 tick
    await page.setViewportSize({ width: 320, height: 180 });
    const from = Date.now();
    let over = false, n = 0;
    done.then(() => { over = true; });
    while (!over && !log.includes('test: ended') && Date.now() - from < 170000) {
      await tap('d', 350);
      for (const key of ['j', 'k', 'l', 'u', 'i', 'o']) await tap(key);
      if (mode === 'duo' && n % 8 === 5) await tap('h');
      n++;
    }
    need(log.includes('test: ended winner=0'), '打完一場，兩邊都是網頁這方獲勝');
    await page.setViewportSize({ width: 1280, height: 720 });
    await sleep(3500);
    await shot('result');
    await Promise.race([done, sleep(15000)]);
    console.log(log.split('\n').filter(l => l.startsWith('test:')).map(l => '  手機端 ' + l).join('\n'));
    need(/resyncs=0/.test(log), '狀態一致，伺服器沒有修正過');
    need(!/SCRIPT ERROR|^ERROR/m.test(log), '手機端沒有錯誤');
    await sleep(5000);
    await shot('after');
    await load();                               // 重新整理：自動登入，直接到首頁
    await sleep(3000);
    await shot('reload');
    need(errors.length === 0, '瀏覽器沒有錯誤 ' + errors.slice(0, 5).join(' | '));
  } finally {
    if (bot) bot.kill();
    await browser.close();
  }
})().catch(e => { console.error(e.message); process.exit(1); });
