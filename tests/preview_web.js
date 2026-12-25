// 用真的瀏覽器畫 tests/preview_web.gd 存下的同一刻，存成 <角色>_<招式>_web.png，並排看就知道網頁和手機差在哪。
// 用法：PLAYWRIGHT=playwright-core的路徑 [CHROME=執行檔] node tests/preview_web.js 目錄 [觀戰網址]（要先開 web/spectate.py）
const { chromium } = require(process.env.PLAYWRIGHT || "playwright-core");
const fs = require("fs"), path = require("path");
const [dir, url = "http://127.0.0.1:7778"] = process.argv.slice(2);

(async () => {
  const browser = await chromium.launch({ executablePath: process.env.CHROME || undefined });
  const page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(String(e)));
  await page.goto(url);
  await page.waitForFunction("Object.keys(moves).length > 0");
  await page.evaluate(() => document.fonts.load('900 20px "Game"', "奶甲乙"));
  await page.evaluate(() => {  // 不連線，自己餵快照；時間停住
    source.close();
    connect = () => {};
    requestAnimationFrame = () => 0;
    watching = 1;
  });
  for (const file of fs.readdirSync(dir).filter((f) => f.endsWith(".json"))) {
    const { look, msg } = JSON.parse(fs.readFileSync(path.join(dir, file), "utf8"));
    const data = await page.evaluate(async ([look, msg]) => {
      resetView();
      showState(msg);
      while (msg.s.chars.some((code) => atlasOf(code).still || !image(`${code}_front.png`).complete) || !image(`${STAGES[msg.stage]}.jpg`).complete || msg.s.f.some((f) => f.buff !== "" && !image(`items/aura_${f.buff}.png`).complete)) await new Promise((r) => setTimeout(r, 20));
      Object.assign(view, look);
      last = performance.now();
      frame(last);
      return canvas.toDataURL("image/png");
    }, [look, msg]);
    fs.writeFileSync(path.join(dir, file.replace(".json", "_web.png")), Buffer.from(data.split(",")[1], "base64"));
  }
  await browser.close();
  console.log(errors.length ? `FAIL ${errors}` : "preview web OK");
  process.exit(errors.length ? 1 : 0);
})();
