// 網頁觀戰和手機畫面是否一致：把 tests/dump_view.gd 的紀錄餵給 web/*.js，逐格比對選的圖、位移和聲音，
// 再測中途進來、斷線、切分頁、暫停、換場。用法：node tests/test_web_view.js 紀錄檔（不需要瀏覽器）
const fs = require("fs"), path = require("path"), vm = require("vm");
const root = path.join(__dirname, "..");
const read = (file) => fs.readFileSync(path.join(root, file), "utf8");
let bad = 0;
const check = (ok, what) => { console.log((ok ? "PASS " : "FAIL ") + what); bad += ok ? 0 : 1; };

// 假的瀏覽器：畫圖指令全部吞掉，時間由測試控制
let now = 1000, sources = [], timers = [];
const nothing = new Proxy(function () {}, { get: (t, k) => (k === Symbol.toPrimitive ? () => 0 : nothing), set: () => true, apply: () => nothing });
const blank = () => nothing;
const node = () => ({ style: {}, classList: { toggle() {} }, append() {}, prepend() {}, replaceChildren() {}, setAttribute() {}, addEventListener() {}, contains: () => false, getContext: blank, width: 1, height: 1 });
const nodes = {};
const handlers = {};
const moves = {}, tables = {};
for (const file of fs.readdirSync(path.join(root, "data/moves"))) {
  const code = file.slice(0, -5);
  moves[code] = Object.fromEntries(JSON.parse(read(`data/moves/${file}`)).moves.map((m) => [m.id, m]));
  tables[code] = JSON.parse(read(`assets/chars/${code}.json`));
}
const page = vm.createContext({
  console, performance: { now: () => now }, location: { hash: "#m1" }, requestAnimationFrame() {},
  setTimeout: (fn, ms) => { timers.push({ fn, at: now + ms }); return timers.length; },
  clearTimeout: (id) => { if (timers[id - 1]) timers[id - 1].fn = null; },
  localStorage: { getItem: () => null, setItem() {} },
  fetch: () => new Promise(() => {}),
  Image: class { constructor() { this.complete = true; this.naturalWidth = 0; } },
  EventSource: class { constructor(url) { this.url = url; this.on = {}; sources.push(this); } addEventListener(k, fn) { this.on[k] = fn; } close() { this.closed = true; } },
  document: { hidden: false, getElementById: (id) => nodes[id] || (nodes[id] = node()), createElement: node, addEventListener: (k, fn) => (handlers[k] = handlers[k] || []).push(fn) },
  addEventListener() {},
});
page.window = page;
for (const file of ["sprites", "effects", "items", "sound", "app"]) vm.runInContext(read(`web/${file}.js`), page, { filename: `web/${file}.js` });
const run = (code) => vm.runInContext(code, page);
page.heard = [];
page.testMoves = moves;
page.testTables = tables;
run("moves = testMoves; play = (key) => heard.push(key); atlasOf = (code) => atlases[code] || (atlases[code] = new Atlas(code), atlases[code].use(testTables[code], {}), atlases[code]);");
// 畫圖指令每 8 格才真的跑一次（抓程式錯誤用），其他格略過，測試才不會太久
run("var painters = { drawStage, drawUnder, drawFighter, drawSolids, drawGlows, drawParts, drawHud, drawItemUnder, drawItem, drawItemTop, drawAuras }, none = () => {};");
const paint = (on) => run(`drawStage = ${on} ? painters.drawStage : none; ${["drawUnder", "drawFighter", "drawSolids", "drawGlows", "drawParts", "drawHud", "drawItemUnder", "drawItem", "drawItemTop", "drawAuras"].map((n) => `${n} = ${on} ? painters.${n} : none;`).join(" ")}`);
run("var probe = () => view.snap.f.map((_, i) => { const a = atlasOf(view.snap.chars[i]), n = frameOf(view.snap, i, a, view), o = poseOf(view.snap, i, a, view, view.snap.f[i].move !== '' && n.startsWith(view.snap.f[i].move + '_')); return [n, own(a.frames, n), [o.x, o.y, o.lean, o.sx, o.sy, ...mouthOf(view.snap, i, view)]]; });");
const stream = () => sources[sources.length - 1];
const send = (msg, kind = "state") => stream().on[kind]({ data: JSON.stringify(msg) });
const heard = () => { const out = [...new Set(page.heard)].sort(); page.heard.length = 0; return out; };
const enter = (id) => { page.location.hash = `#m${id}`; run("route()"); stream().onopen(); page.heard.length = 0; };

const games = [];
for (const text of fs.readFileSync(process.argv[2], "utf8").trim().split("\n")) {
  const row = JSON.parse(text);
  (games[row.game] = games[row.game] || []).push(row);
}

// ---- 逐格比對 ----
let frames = 0, sounds = 0;
const wrong = { 圖: [], 位移: [], 聲音: [] }, seen = {}, keys = new Set();
for (const rows of games) {
  enter(rows[0].msg.m);
  let clock = 0;
  rows.forEach((row, t) => {
    now += 1000 / 60;
    send(row.msg);
    if (t % 8 < 2) paint(t % 8 === 0);
    // 每格剛好 1/60 秒，時鐘和 arena.gd 同一個累加方式：沒有浮點誤差，可以要求完全相同
    page.exactClock = clock += 1 / 60;
    run(`view.gap = 1e-9; view.at = last = 0; frame(1000 / 60); view.at = ${now}; view.clock = exactClock`);
    const got = run("probe()"), voices = heard();
    got.forEach((g, i) => {
      frames++;
      (seen[row.msg.s.chars[i]] = seen[row.msg.s.chars[i]] || new Set()).add(g[0]);
      if (g[0] !== row.frames[i] || !g[1]) wrong.圖.push([row.game, t, row.msg.s.f[i].act, g[0], row.frames[i]]);
      // 位移和嘴巴是像素，傾斜和縮放是比例
      if (g[2].some((v, k) => !(Math.abs(v - row.poses[i][k]) <= (k > 1 && k < 5 ? 0.001 : 0.1)))) wrong.位移.push([row.game, t, row.msg.s.f[i].act, g[2], row.poses[i]]);
    });
    if (t > 0) {
      sounds += voices.length;
      voices.forEach((k) => keys.add(k));
      if (voices.join() !== row.sounds.join()) wrong.聲音.push([row.game, t, voices.join(), row.sounds.join()]);
    }
  });
}
check(wrong.圖.length === 0, `選的圖和手機一致：${frames} 格，不同 ${wrong.圖.length} ${JSON.stringify(wrong.圖.slice(0, 4))}`);
check(wrong.位移.length === 0, `位移和身體動態和手機一致：不同 ${wrong.位移.length} ${JSON.stringify(wrong.位移.slice(0, 3))}`);
check(wrong.聲音.length === 0 && sounds > 500, `聲音和手機一致：${sounds} 個、${keys.size} 種，不同 ${wrong.聲音.length} ${JSON.stringify(wrong.聲音.slice(0, 4))}`);
for (const code of Object.keys(moves)) {
  const missing = ["punch", "kick", "shot", "sk1", "sk2", "ult"].filter((id) => ![...(seen[code] || [])].some((n) => n.startsWith(`${id}_a`)));
  check(missing.length === 0, `${code} 六個按鍵的動作都出現過，共 ${(seen[code] || new Set()).size} 種格子 ${missing}`);
}

// ---- 實際是每 2 tick 送一次：聲音不能漏太多，也不能變多 ----
const count = (rows, step) => {
  enter(1);
  const total = {};
  for (let t = 0; t < rows.length; t += step) {
    now += (1000 / 60) * step;
    send(rows[t].msg);
    if (t > 0) heard().forEach((k) => { total[k] = (total[k] || 0) + 1; });
  }
  return total;
};
let every = 0, half = 0;
for (const rows of games) {
  every += Object.values(count(rows, 1)).reduce((a, b) => a + b, 0);
  half += Object.values(count(rows, 2)).reduce((a, b) => a + b, 0);
}
check(half <= every && half > every * 0.97, `30 Hz 快照播 ${half} 個聲音，60 Hz 是 ${every} 個`);

// ---- 中途進來、斷線、切分頁、卡住、暫停、換場 ----
const rows = games[0], loud = rows.findIndex((r, t) => t > 400 && r.sounds.some((k) => k.endsWith("_hurt")));
const tick = (t, ms = 1000 / 30) => { now += ms; send(rows[t].msg); };
enter(1);
tick(loud);
check(heard().length === 0, "中途進來的第一格不出聲");
tick(loud - 1); heard(); tick(loud);
check(heard().length > 0, "接著的動作正常出聲");
tick(loud);
check(heard().length === 0, "同一個快照重送不會再播一次");

tick(loud - 200); heard();
stream().onopen();
tick(loud);
check(heard().length === 0 && run("view.prev === null && view.parts.length === 0"), "重新連線：中間漏掉的不補播");
tick(loud - 200, 34); heard();
tick(loud, 1500);
check(heard().length === 0, "網路卡住 1.5 秒後不補播");
for (let k = 1; k < 40; k++) tick(loud + k, 1);
check(heard().length === 0, "卡住後一次湧進來的快照不連珠炮");
tick(loud - 1, 34); heard(); tick(loud, 34);
check(heard().length > 0, "恢復正常間隔後照常出聲");

tick(loud - 200, 34); heard();
page.document.hidden = true;
handlers.visibilitychange.forEach((fn) => fn());
for (let t = loud - 198; t <= loud; t += 2) tick(t, 34);
check(heard().length === 0 && run("view.parts.length") === 0, "分頁在背景時不出聲、不累積特效");
page.document.hidden = false;
handlers.visibilitychange.forEach((fn) => fn());
tick(loud + 2, 34);
check(heard().length === 0, "切回來的第一格不補播");

tick(loud - 1, 34); heard();
const held = (ms, away) => ({ ...rows[loud - 1].msg, hold: [away, ms] });
for (let k = 0; k < 60; k++) { now += 33; send(held(9000 - k * 33, 1)); }
for (let k = 0; k < 60; k++) { now += 33; send(held(3000 - k * 33, 0)); }
check(heard().length === 0, "斷線暫停和倒數期間不出聲");
tick(loud - 1, 34);
check(heard().join() === "go", "恢復時只播一次開始聲");

const last = rows[rows.length - 1].msg, final = rows.findIndex((r) => r.msg.s.winner !== -2);
tick(final - 1, 34); heard(); tick(final, 34);
const ko = heard();
now += 34; send({ ...last, end: "" }, "end");
check(ko.includes("ko") && !heard().includes("ko"), "K.O. 聲只播一次，結束訊息不重播");
const fire = (ms) => { now += ms; const due = timers.filter((x) => x.fn && x.at <= now); due.forEach((x) => { const fn = x.fn; x.fn = null; fn(); }); };
fire(1750);
check(heard().join() === `${last.s.chars[last.s.winner]}_win`, "K.O. 看完播勝方的聲音");

enter(1);
tick(final - 1, 34); tick(final, 34); send({ ...last, end: "" }, "end"); heard();
const old = stream();
enter(2);  // 馬上換到另一場：上一場還沒播的勝利聲要取消
fire(3000);
check(old.closed && heard().length === 0, "換場後不會冒出上一場的聲音");
send(games[1][0].msg);
check(run("Object.keys(atlases).sort().join()") === [...games[1][0].msg.s.chars].sort().join(), "換場後只留這一場的角色");
const duo = games.findIndex((g) => g[0].msg.s.teams.length);
enter(3);
send(games[duo][0].msg);
check(run("Object.keys(atlases).length") === 4 && run("sound.wanted.length") === 4 * 9 + 7, "雙人換角先載四隻");

const three = games.findIndex((g) => g[0].msg.s.f.length === 3), brawl = games[three];
const fallen = brawl.findIndex((r, t) => t > 0 && r.msg.s.f.some((f) => f.out > 0) && r.msg.s.winner === -2);
enter(4);
send(brawl[fallen - 1].msg); heard();
now += 34; send(brawl[fallen].msg);
paint(true);
run("last = 0; frame(20)");
check(run("view.banner").endsWith("倒下") && heard().includes("ko") && run("ends(view.snap)[1] - ends(view.snap)[0] <= 1280"), "三人大亂鬥：有人倒下看得到、聽得到");
send({ ...brawl[fallen].msg, hold: [0b110, 5000] });
run("frame(40)");
check(run("view.hold.away") === 6, "三人大亂鬥：兩人斷線的暫停畫面畫得出來");

console.log(`web view test ${bad ? "FAILED" : "OK"}`);
process.exit(bad ? 1 : 0);
