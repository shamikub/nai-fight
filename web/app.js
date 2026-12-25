// 網頁觀戰。畫法照 scripts/arena.gd 和 scripts/ui/hud.gd：只根據伺服器送來的 snapshot 畫圖。
// 角色動作圖在 sprites.js、招式特效在 effects.js、道具在 items.js、聲音在 sound.js；這個檔案最後載入。
// 暱稱是使用者輸入：一律用 textContent / fillText，不組 HTML。
"use strict";

// 這幾個常數要和 scripts/sim.gd 一致（tests/test_spectate.py 會檢查）
const TICKS = 60, ROUND_TICKS = 5940, DUO_TICKS = 9000, SWAP_CD = 300, SWAP_TICKS = 30, MAX_HP = 180, METER_STOCK = 100, MAX_METER = 300, GUARD_MAX = 1000;

// 配色和 scripts/ui/kit.gd 一致
const FLOOR = 600, CYAN = [69, 230, 255], WHITE = [255, 255, 255], GOLD = [255, 204, 82], PINK = [255, 77, 148], HOT = [255, 92, 51];
const CHAR_NAMES = { xiao: "小奶蛙", wa: "奶蛙", dan: "奶蛋", shu: "奶鼠", ba: "奶霸", shi: "奶屎", gema: "奶格瑪", dou: "奶豆" };
const COLORS = { xiao: [255, 153, 41], wa: [61, 255, 148], dan: [255, 219, 64], shu: [255, 92, 194], ba: [178, 115, 255], shi: [237, 153, 61], gema: [82, 168, 255], dou: [184, 242, 51] };
// 大亂鬥各座位的顏色：三人選同一隻也分得出來
const SEATS = [[77, 184, 255], [255, 92, 107], [255, 214, 64]];
const STAGES = ["bg_hangar", "bg_reactor", "bg_rooftop", "bg_datacenter", "bg_orbital", "bg_milkplant"];
const FONT = '"Game", "Noto Sans CJK TC", "Noto Sans TC", "PingFang TC", "Microsoft JhengHei", sans-serif';
const TAU = Math.PI * 2;

const $ = (id) => document.getElementById(id);
const canvas = $("stage"), c = canvas.getContext("2d");
const rgb = (col, a = 1) => `rgba(${col[0]},${col[1]},${col[2]},${Math.max(0, Math.min(1, a))})`;
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
const lerp = (a, b, t) => a + (b - a) * t;
const rand = (lo, hi) => lo + Math.random() * (hi - lo);
const own = (o, k) => Object.prototype.hasOwnProperty.call(o, k);

const images = {};
function image(name) {
  if (!images[name]) {
    images[name] = new Image();
    images[name].src = `/assets/${name}`;
  }
  return images[name];
}
let moves = {};
fetch("/moves.json").then((r) => r.json()).then((m) => { moves = m; });

// ---- 連線：一次只開一條串流，看清單或看某一場 ----

let source = null, watching = null, leaveTimer = 0;

function connect() {
  if (source) source.close();
  source = new EventSource(watching === null ? "/events" : `/events?match=${watching}`);
  source.onopen = () => {
    status("即時更新中");
    view.cut = true;  // 重新連上：中間漏掉的不補播
  };
  source.onerror = () => {
    status("連線中斷，重新連線中…");
    if (source.readyState === EventSource.CLOSED) setTimeout(connect, 3000);
  };
  const on = (name, fn) => source.addEventListener(name, (e) => fn(JSON.parse(e.data)));
  on("list", showList);
  on("state", showState);
  on("end", (msg) => {
    if (showState(msg)) endSounds(msg.s.chars, msg.s.winner, msg.end);
    finish(msg.end || "", 4000);
  });
  on("gone", () => { quietSounds(); view.note = "這場對戰已經結束"; finish("", 2000); });
  on("full", () => { source.close(); status("觀戰人數已滿，10 秒後再試"); setTimeout(connect, 10000); });
}

const status = (text) => { $("status").textContent = text; };

function finish(reason, delay) {
  if (leaveTimer) return;
  view.note = reason || view.note;
  source.close();
  leaveTimer = setTimeout(() => { location.hash = ""; }, delay);
}

function route() {
  const found = /^#m(\d{1,9})$/.exec(location.hash);
  watching = found ? Number(found[1]) : null;
  clearTimeout(leaveTimer);
  leaveTimer = 0;
  resetView();
  quietSounds();
  $("lobby").hidden = watching !== null;
  $("watch").hidden = watching === null;
  $("versus").textContent = "";
  $("cards").replaceChildren();
  connect();
}

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function showList(list) {
  const rows = list.map((m) => {
    const button = el("button", "match");
    button.type = "button";
    const sides = m.chars.map((code, i) => {
      if (!own(CHAR_NAMES, code)) code = "xiao";
      const box = el("span", "side");
      const img = el("img");
      img.src = `/assets/${code}_front.png`;
      img.alt = "";
      const who = el("span", "char", CHAR_NAMES[code]);
      who.style.color = rgb(COLORS[code]);
      const pic = el("span", "pic");
      pic.append(img);
      box.append(pic, el("span", "name", m.names[i] || "？"), who);
      return box;
    });
    const mid = el("span", "mid", m.paused ? "斷線暫停中" : m.duo ? "雙人換角" : m.melee ? `三人大亂鬥・回合 ${m.round}` : `回合 ${m.round}`);
    mid.prepend(el("b", "", m.duo ? "VS" : m.wins.join(" : ")));
    if (m.melee) button.classList.add("three");
    button.append(sides[0], mid, ...sides.slice(1));
    button.onclick = () => { location.hash = `m${m.id}`; };
    const li = el("li");
    li.append(button);
    return li;
  });
  $("matches").replaceChildren(...rows);
  $("empty").hidden = list.length > 0;
}

// ---- 狀態與事件：比較前後兩個快照 ----

let view;
function resetView() {
  view = {
    snap: null, prev: null, at: 0, gap: 33, names: ["", ""], stage: 0, note: "", cards: "",
    hold: null, ghost: [1, 1, 1], shown: [1, 1, 1], hit: [0, 0, 0], hurt: [0, 0, 0], comboDamage: [0, 0, 0], ult: null, palette: "gold", bannerMax: 1, banner: "", bannerT: 0, comboShow: [0, 0, 0], comboT: [0, 0, 0],
    shake: 0, clock: 0, cut: true, catching: false, cast: "", front: [0, 0, 0], land: [0, 0, 0], turn: [0, 0, 0], camera: { zoom: 1, x: 0, y: 0 }, zoom: 1, camX: 640, endT: 0, parts: [], bursts: [],
  };
}

const melee = (s) => s.f.length > 2;
const seatColor = (s, i) => (melee(s) ? SEATS[i] : COLORS[s.chars[i]]);  // 單挑用角色的顏色

function cards(msg) {
  const s = msg.s;
  const key = JSON.stringify([msg.names, s.chars, s.round, s.f.map((f) => [f.wins, f.gone])]);
  if (key === view.cards) return;
  view.cards = key;
  const duo = s.teams.length > 0;
  $("versus").textContent = duo ? "雙人換角" : `${melee(s) ? "三人大亂鬥　" : ""}回合 ${s.round}　${s.f.map((f) => f.wins).join(" : ")}`;
  $("cards").classList.toggle("three", melee(s));
  $("cards").replaceChildren(...s.f.map((f, i) => {
    const box = el("div", "", msg.names[i] || "？");
    box.style.borderColor = rgb(seatColor(s, i));
    const who = duo ? s.teams[i].map((code) => CHAR_NAMES[code]).join("＋") : `${CHAR_NAMES[s.chars[i]]}・勝 ${f.wins}${f.gone ? "・已離開" : ""}`;
    box.append(el("span", "", who));
    return box;
  }));
}

// 中途進來、斷線重連、分頁剛切回來、網路卡住後一次湧進來：只接上目前畫面，不補播中間的動作和聲音
function skipped(now) {
  const cut = view.cut || document.hidden || now - view.at > 400 || (view.catching && now - view.at < 8);
  view.cut = document.hidden;
  view.catching = cut;
  return cut;
}

function showState(msg) {
  const s = msg.s;
  if (!s.teams || !s.item || s.f.length < 2 || s.f.length > 3 || ![...s.chars, ...s.teams.flat()].every((code) => own(COLORS, code))) return false;
  const now = performance.now(), cut = skipped(now), old = view.snap, held = view.hold;
  view.gap = clamp(now - view.at, 16, 100);
  view.at = now;
  view.names = msg.names;
  view.stage = msg.stage;
  view.prev = cut ? null : old;
  view.snap = s;
  view.hold = msg.hold ? { away: msg.hold[0], until: now + msg.hold[1], span: Math.max(msg.hold[1], held && held.away === msg.hold[0] ? held.span : 0) } : null;
  cards(msg);
  const cast = s.teams.length ? s.teams.flat() : s.chars;
  if (view.cast !== cast.join()) {
    view.cast = cast.join();
    keepAtlases(cast);
    warmFx(cast);
    ["range", "power", "invincible", "beam"].forEach(itemImage);  // 先載好，道具第一次出現才不會閃出替代圖
    castSounds(cast, msg.stage);
  }
  const busy = s.f.map((f) => (f.move !== "" ? 1 : 0));
  if (busy.includes(0) && busy.includes(1)) view.front = busy;  // 出招的人畫在前面，拳腳才不會被對手擋住
  if (!old || old.round !== s.round) {
    if (s.freeze > 0) banner(`ROUND ${s.round}`, 1.1, "ice");
    view.comboDamage = [0, 0, 0];
    view.ghost = [1, 1, 1];
    view.parts = [];
    view.bursts = [];
  }
  const p = view.prev;
  if (!p) {
    view.parts = [];
    view.bursts = [];
    view.ult = null;
    view.land = [0, 0, 0];
    view.turn = [0, 0, 0];
    return true;
  }
  for (let i = 0; i < s.f.length; i++) events(i, s.f[i], p.f[i]);
  for (const [key, gap] of soundsOf(s, p)) play(key, gap);
  if (held && !view.hold && s.winner === -2) play("go");  // 暫停結束
  if (roundOver(s, p)) {
    const ko = s.f.filter((f) => f.hp + f.bench_hp > 0).length <= 1;  // 雙人換角：全隊都倒才算
    // 離線判勝時兩邊都還有血
    banner(ko ? "K.O." : s.time <= 0 ? "TIME UP" : "勝負已分", 2.2, "pink");
    view.shake = 12;
    const down = s.f[0].hp <= s.f[1].hp ? 0 : 1;  // 時間到也一樣：閃在輸的那邊
    burst("ko_flash", s.f[down].x, FLOOR - 110, 720, 0.35);
  }
  if (s.freeze > 0 && s.freeze <= 28 && p.freeze > 28) banner("READY", 0.5, "ice");
  if (s.freeze === 0 && p.freeze > 0) banner("FIGHT!", 0.8);
  return true;
}

function banner(text, time, palette = "gold") {
  view.banner = text;
  view.palette = palette;
  view.bannerT = view.bannerMax = time;
}

const nameOf = (s, i) => view.names[i] || CHAR_NAMES[s.chars[i]];

function events(i, f, p) {
  const s = view.snap, at = [f.x, FLOOR + f.y - 110], by = attacker(s, i), foe = s.chars[by];
  if (f.buff_t > p.buff_t) for (const r of [120, 220]) add("ring", at[0], at[1], ITEM_COLORS[f.buff], r, 0.45);  // 撿到道具
  if (f.slot !== p.slot) {  // 換人上場：血量和招式是另一隻的，不和上一格比
    view.shown[i] = view.ghost[i] = f.hp / MAX_HP;
    view.comboDamage[by] = 0;
    add("ring", f.x, FLOOR - 110, COLORS[s.chars[i]], 220, 0.45);
    view.turn[i] = 0;
    return;
  }
  if (f.face !== p.face) view.turn[i] = TURN_TIME;
  if (f.down > 0 && p.down === 0) banner("K.O.", 0.8, "pink");
  if (f.hp < p.hp) {
    const lost = p.hp - f.hp;
    if (f.act === "block") {
      impact(at[0] + f.face * 55, at[1], CYAN, false);
      burst("block_spark", at[0] + f.face * 55, at[1], 120, 0.18);
      view.shake = Math.max(view.shake, 3);
    } else {
      const heavy = lost >= 10, x = at[0] + f.face * 48, y = at[1] + rand(-14, 14);
      impact(x, y, COLORS[foe], heavy);
      burst(heavy ? "hit_heavy" : "hit_light", x, y, heavy ? 130 : 84, heavy ? 0.18 : 0.13);
      add("text", at[0] - 20, at[1] - 90, WHITE, 30 + lost, 0.7, rand(-40, 40), -260, lost);
      view.shake = Math.max(view.shake, Math.min(lost * 0.5, 9));
      view.hurt[i] = 0.16;
    }
    view.hit[i] = 1;
    if (f.combo <= 1) view.comboDamage[by] = 0;
    view.comboDamage[by] += p.hp - f.hp;
    if (f.combo >= 2) {
      view.comboShow[by] = f.combo;
      view.comboT[by] = 1.5;
    }
  }
  if (f.out > 0 && p.out === 0) {  // 大亂鬥有人倒下，其他人還在打
    banner(`${nameOf(s, i)} ${f.gone ? "離開" : "倒下"}`, 1.2, "pink");
    view.shake = Math.max(view.shake, 10);
  }
  if (f.act === "broken" && p.act !== "broken") {
    impact(at[0] + f.face * 40, at[1], WHITE, true);
    burst("guard_break", at[0] + f.face * 40, at[1], 200, 0.4);
    banner("破防！", 0.9, "ice");
    view.shake = Math.max(view.shake, 8);
  }
  if (f.shot_t === 0 && p.shot_t > 0 && f.hp === p.hp) {
    impact(p.shot_x + p.shot_dir * 60, FLOOR - 100, COLORS[s.chars[i]], false);
    burst("hit_light", p.shot_x + p.shot_dir * 60, FLOOR - 100, 90, 0.13);
  }
  if (started(f, p)) {
    if (f.move === "ult") {
      const mv = moveOf(s.chars[i], "ult");
      view.ult = { code: s.chars[i], name: (mv && mv.name) || "必殺", side: i, t: 0 };
      view.shake = 4;
      add("ring", at[0], at[1], COLORS[s.chars[i]], 170, 0.4);
    } else if (["sk1", "sk2", "shot"].includes(f.move)) {
      add("ring", at[0], at[1], COLORS[s.chars[i]], 80, 0.25);
    }
  }
  if (p.y < 0 && f.y === 0) view.land[i] = LAND_TIME;
  if ((p.y === 0 && f.y < 0) || (p.y < 0 && f.y === 0)) burst("dust", f.x, FLOOR - 22, 150, 0.3);
  if (Math.floor(f.meter / METER_STOCK) > Math.floor(p.meter / METER_STOCK)) add("ring", at[0], at[1], CYAN, 200, 0.5);
}

// ---- 特效（fx.gd） ----

function add(kind, x, y, color, size, life, vx = 0, vy = 0, angle = 0) {
  if (view.parts.length < 260) view.parts.push({ kind, x, y, vx, vy, life, max: life, color, size, angle });
}

function impact(x, y, color, heavy) {
  for (let i = 0; i < (heavy ? 14 : 7); i++) {
    const dir = rand(0, TAU), speed = (heavy ? 520 : 360) * rand(0.3, 1.3), mix = Math.random() * 0.6;
    add("spark", x, y, color.map((v) => Math.round(lerp(v, 255, mix))), rand(2, 6), rand(0.18, 0.48), Math.cos(dir) * speed, Math.sin(dir) * speed);
  }
  add("ring", x, y, color, heavy ? 66 : 38, 0.2);
}

// 一次性的特效圖（arena.gd 的 _bursts）
function burst(name, x, y, width, life) {
  if (view.bursts.length < 24) view.bursts.push({ name, x, y, width, life, max: life, flip: Math.random() < 0.5 });
}

function drawBursts() {
  for (const b of view.bursts) {
    const k = b.life / b.max;
    around(b.name, b.x, b.y, b.width * (1.25 - 0.35 * k), Math.min(1, k * 1.8), b.flip);
  }
}

// ---- 基本圖形 ----

function line(x1, y1, x2, y2, style, width) {
  c.strokeStyle = style;
  c.lineWidth = width;
  c.beginPath();
  c.moveTo(x1, y1);
  c.lineTo(x2, y2);
  c.stroke();
}

function circle(x, y, r, style) {
  c.fillStyle = style;
  c.beginPath();
  c.arc(x, y, Math.max(0, r), 0, TAU);
  c.fill();
}

function arc(x, y, r, from, to, style, width) {
  c.strokeStyle = style;
  c.lineWidth = width;
  c.beginPath();
  c.arc(x, y, Math.max(0, r), from, to);
  c.stroke();
}

function path(points, close) {
  c.beginPath();
  points.forEach((p, i) => (i ? c.lineTo(p[0], p[1]) : c.moveTo(p[0], p[1])));
  if (close) c.closePath();
}

function poly(points, fill, stroke, width) {
  path(points, true);
  if (fill) { c.fillStyle = fill; c.fill(); }
  if (stroke) { c.strokeStyle = stroke; c.lineWidth = width; c.stroke(); }
}

const rect = (x, y, w, h, style) => { c.fillStyle = style; c.fillRect(x, y, w, h); };
const hexagon = (x, y, rx, ry) => [0, 1, 2, 3, 4, 5].map((k) => [x + Math.cos(k * TAU / 6) * rx, y + Math.sin(k * TAU / 6) * ry]);

function label(text, x, y, width, size, style, align = "center") {
  c.font = `bold ${size}px ${FONT}`;
  c.textAlign = align;
  c.lineJoin = "round";
  c.lineWidth = 8;
  c.strokeStyle = "rgba(0,8,20,.9)";
  const at = align === "center" ? x + width / 2 : align === "right" ? x + width : x;
  c.strokeText(text, at, y, width);
  c.fillStyle = style;
  c.fillText(text, at, y, width);
}

function gradient(points, top, bottom) {
  const ys = points.map((p) => p[1]), g = c.createLinearGradient(0, Math.min(...ys), 0, Math.max(...ys) + 0.01);
  g.addColorStop(0, top);
  g.addColorStop(1, bottom);
  poly(points, g);
}

function glow(x, y, rx, ry, col, a) {
  if (rx < 1 || ry < 1) return;
  c.save();
  c.translate(x, y);
  c.scale(rx, ry);
  const g = c.createRadialGradient(0, 0, 0, 0, 0, 1);
  g.addColorStop(0, rgb(col, 0.9 * a));
  g.addColorStop(0.35, rgb(col, 0.3 * a));
  g.addColorStop(1, rgb(col, 0));
  c.fillStyle = g;
  c.fillRect(-1, -1, 2, 2);
  c.restore();
}

const mixColor = (a, b, t) => a.map((v, k) => Math.round(lerp(v, b[k], t)));

// ---- 場地 ----

// 還在場上的人最左和最右的位置
function ends(snap) {
  const xs = snap.f.filter((f) => f.out === 0).map((f) => f.x);
  return xs.length ? [Math.min(...xs), Math.max(...xs)] : [640, 640];
}
const middle = (snap) => (ends(snap)[0] + ends(snap)[1]) / 2;

function drawStage(snap) {
  const tex = image(`${STAGES[view.stage % STAGES.length] || STAGES[0]}.jpg`);
  const drift = clamp(middle(snap) - 640, -500, 500) * -0.06;
  if (tex.complete && tex.naturalWidth) c.drawImage(tex, -190 + drift, -120, 1660, 949);
  c.globalCompositeOperation = "multiply";
  rect(-260, -200, 1800, 1100, "rgb(199,204,230)");
  c.globalCompositeOperation = "source-over";
  rect(-260, FLOOR, 1800, 160, "rgba(5,13,26,.55)");
  line(-260, FLOOR, 1540, FLOOR, rgb(CYAN, 0.9), 3);
  for (let k = 0; k < 6; k++) {
    const y = FLOOR + Math.pow(k / 6, 1.6) * 130 + (view.clock * 6) % 4;
    line(-260, y, 1540, y, rgb(CYAN, 0.16), 1.5);
  }
  for (let k = -12; k < 13; k++) line(640 + k * 90 + drift, FLOOR, 640 + k * 190 + drift, 760, rgb(CYAN, 0.16), 1.5);
}

function drawUnder(snap) {
  for (let k = 0; k < 26; k++) {
    const x = (k * 197 + view.clock * (8 + (k % 5) * 5)) % 1340 - 30;
    const y = 560 - (k * 83 + view.clock * (14 + (k % 7) * 4)) % 520;
    circle(x, y, 1.5 + (k % 3), rgb(CYAN, 0.28));
  }
  snap.f.forEach((f, i) => {
    if (f.act === "out") return;
    const col = seatColor(snap, i), fade = clamp(1 + f.y / 400, 0.3, 1);
    c.save();
    c.translate(f.x, FLOOR + 4);
    c.scale(1, 0.2);
    circle(0, 0, 80 * fade, rgb(col, 0.16));
    arc(0, 0, 76 * fade, 0, TAU, rgb(col, 0.55), 5);
    arc(0, 0, 92 * fade, view.clock * 2 + i, view.clock * 2 + i + 2.2, rgb(col, 0.6), 4);
    c.restore();
    if (f.meter >= MAX_METER) {
      for (let k = 0; k < 9; k++) {
        const h = (view.clock * 160 + k * 47) % 220, x = f.x + Math.sin(k * 2.4) * 62;
        line(x, FLOOR + f.y - h, x, FLOOR + f.y - h - 26, rgb(col, 0.7 * (1 - h / 220)), 4);
      }
    }
  });
}

function drawParts() {
  for (const p of view.parts) {
    const k = p.life / p.max;
    if (p.kind === "spark") {
      let tx = p.vx * 0.035, ty = p.vy * 0.035;
      if (Math.hypot(tx, ty) < 4) { tx = 4; ty = 0; }
      line(p.x, p.y, p.x - tx, p.y - ty, rgb(p.color, k), p.size * k + 1);
    } else if (p.kind === "ring") {
      arc(p.x, p.y, p.size * (1.15 - k), 0, TAU, rgb(p.color, k), 5 * k + 1);
    } else {
      c.font = `italic 900 ${Math.round(p.size * 1.25)}px ${FONT}`;
      c.textAlign = "left";
      c.fillStyle = rgb(p.color, k);
      c.fillText(String(p.angle), p.x, p.y);
    }
  }
}

// ---- HUD（ui/hud.gd） ----

const INK = [4, 9, 20], BAR_W = 452;
const hex = (x, y, r, turn = 0) => [0, 1, 2, 3, 4, 5].map((k) => [x + Math.cos(turn + k * TAU / 6) * r, y + Math.sin(turn + k * TAU / 6) * r]);
const slanted = (x, y, w, h, lean) => [[x + lean, y], [x + w, y], [x + w - lean, y + h], [x, y + h]];
const skew = (x, y, w, h, lean) => [[x + lean / 2, y], [x + w + lean / 2, y], [x + w - lean / 2, y + h], [x - lean / 2, y + h]];

function text(str, x, y, size, style, { align = "left", weight = 900, italic = false, outline = 0, width } = {}) {
  c.font = `${italic ? "italic " : ""}${weight} ${size}px ${FONT}`;
  c.textAlign = align;
  if (outline) {
    c.lineJoin = "round";
    c.lineWidth = outline;
    const alpha = /^rgba\((?:[^,]+,){3}([^)]+)\)$/.exec(style);  // 字淡出時黑邊一起淡
    c.strokeStyle = rgb(INK, 0.9 * (alpha ? Number(alpha[1]) : 1));
    c.strokeText(str, x, y + 2, width);
  }
  c.fillStyle = style;
  c.fillText(str, x, y, width);
}

const textWidth = (str, size, italic) => {
  c.font = `${italic ? "italic " : ""}900 ${size}px ${FONT}`;
  return c.measureText(str).width;
};

// 頭部裁切範圍（正方形）
const heads = {};
function head(code) {
  const tex = image(`${code}_front.png`);
  if (heads[code] || !tex.complete || !tex.naturalWidth) return heads[code];
  const off = document.createElement("canvas");
  off.width = tex.naturalWidth; off.height = tex.naturalHeight;
  const g = off.getContext("2d");
  g.drawImage(tex, 0, 0);
  const data = g.getImageData(0, 0, off.width, off.height).data;
  let left = off.width, top = off.height, right = 0;
  for (let y = 0; y < off.height; y++) {
    for (let x = 0; x < off.width; x++) {
      if (data[(y * off.width + x) * 4 + 3] > 0) { left = Math.min(left, x); right = Math.max(right, x + 1); top = Math.min(top, y); }
    }
  }
  const size = (right - left) * 0.94;
  heads[code] = { x: left + (right - left - size) / 2, y: top - size * 0.06, size };
  return heads[code];
}

function avatar(code, x, y, r, accent, flip) {
  const shape = hex(x, y, r, Math.PI / 6);
  glow(x, y, r * 1.7, r * 1.7, accent, 0.28);
  gradient(shape, rgb(mixColor(accent, INK, 0.35)), rgb(mixColor(accent, INK, 0.82)));
  const box = head(code);
  if (box) {
    c.save();
    path(shape, true);
    c.clip();
    c.translate(x, y);
    c.scale(flip ? -1 : 1, 1);
    const side = (r * 2) / 1.02;
    c.drawImage(image(`${code}_front.png`), box.x, box.y, box.size, box.size, -side / 2, -side / 2, side, side);
    c.restore();
  }
  poly(shape, null, rgb(INK), 7);
  poly(shape, null, rgb(accent), 3);
  poly(hex(x, y, r + 6, Math.PI / 6), null, rgb(accent, 0.35), 1.5);
}

// 靠頭像那側固定，扣血從中間那側開始
function fill(x, y, w, h, part, top, bottom, lean, left) {
  if (part <= 0.002) return;
  const size = w * Math.min(part, 1);
  gradient(skew(left ? x : x + w - size, y, size, h, lean), top, bottom);
}

function drawSide(snap, i) {
  const f = snap.f[i], code = snap.chars[i], col = COLORS[code], left = i === 0;
  const part = f.hp / MAX_HP, danger = part <= 0.25 && f.hp > 0;
  c.save();
  c.translate(Math.sin(view.clock * 90) * 5 * view.hit[i], Math.cos(view.clock * 70) * 5 * view.hit[i]);
  const x = left ? 118 : 1162 - BAR_W, y = 28, w = BAR_W, h = 32, lean = left ? -13 : 13;
  poly(skew(x - 7, y - 7, w + 14, h + 16, lean), "rgba(0,0,5,.6)");
  gradient(skew(x - 5, y - 5, w + 10, h + 10, lean), "#bfd6f2", "#334766");
  gradient(skew(x - 2, y - 2, w + 4, h + 4, lean), "#050812", "#141a2b");
  fill(x, y, w, h, view.ghost[i], "#ff2924", "#a60514", lean, left);
  let top = "#fff280", bottom = [255, 140, 13];
  if (danger) {
    const k = (0.5 + 0.5 * Math.sin(view.clock * 12)) * 0.6;
    top = rgb(mixColor([255, 128, 89], [255, 230, 204], k));
    bottom = [230, 20, 26];
  } else if (part > 0.55) {
    top = "#bfffb8";
    bottom = [13, 191, 107];
  }
  fill(x, y, w, h, view.shown[i], top, rgb(bottom), lean, left);
  fill(x, y + 3, w, 9, view.shown[i], rgb(WHITE, 0.55), rgb(WHITE, 0.12), lean * 0.28, left);
  for (let k = 1; k < 10; k++) {
    const at = x + (w * k) / 10;
    line(at + lean / 2, y, at - lean / 2, y + h, "rgba(0,0,8,.4)", 1.5);
  }
  if (view.hit[i] > 0) fill(x, y, w, h, view.shown[i], rgb(WHITE, view.hit[i] * 0.8), rgb(WHITE, view.hit[i] * 0.8), lean, left);
  if (part > 0) glow(left ? x + w * view.shown[i] : x + w - w * view.shown[i], y + h / 2, 16, 30, mixColor(bottom, WHITE, 0.4), 0.9);
  const g = f.guard / GUARD_MAX;
  if (g < 0.995) {  // 格擋耐久：用掉才顯示
    const gx = x + (left ? 0 : 14), width = w - 14;
    rect(gx, 69, width, 5, "rgba(0,0,8,.7)");
    rect(left ? gx : gx + width - width * g, 69, width * g, 5, rgb(g > 0.35 ? CYAN : mixColor(HOT, WHITE, 0.5 + 0.5 * Math.sin(view.clock * 16))));
  }
  text(view.names[i] || CHAR_NAMES[code], left ? 126 : 1154, 100, 23, "#fff", { align: left ? "left" : "right", outline: 7, width: 400 });
  for (let k = 0; k < snap.need; k++) {
    const px = left ? 556 - k * 32 : 724 + k * 32, won = k < f.wins;
    poly(hex(px, 92, 13), "rgba(0,3,10,.85)");
    if (won) {
      glow(px, 92, 26, 26, GOLD, 0.7);
      gradient(hex(px, 92, 10), "#fff5b3", "#ff8c1a");
    }
    poly(hex(px, 92, 13), null, won ? rgb(GOLD) : "rgba(140,166,204,.6)", 2);
  }
  avatar(code, left ? 64 : 1216, 66, 52, danger ? HOT : col, !left);
  c.restore();
  drawMeter(f, left);
  drawHeld(f, left);
  if (snap.teams.length) drawBench(snap, i, f, left);
  if (view.comboT[i] > 0) {
    const age = 1.5 - view.comboT[i], pop = 1 + 0.7 * Math.pow(Math.max(0, 1 - age * 8), 2), a = Math.min(1, view.comboT[i] * 3);
    c.save();
    c.translate(left ? 60 : 1220, 236);
    c.rotate(left ? -0.06 : 0.06);
    c.scale(pop, pop);
    glow(left ? 90 : -90, -10, 170, 70, HOT, 0.35 * a);
    const digits = String(view.comboShow[i]), dw = textWidth(digits, 84, true);
    text(digits, left ? 0 : -dw - 100, 18, 84, rgb(GOLD, a), { italic: true, outline: 14 });
    text("連擊", left ? dw + 12 : -92, 14, 40, rgb(WHITE, a), { italic: true, outline: 10 });
    text(`傷害 ${view.comboDamage[i]}`, 0, 50, 23, rgb([255, 217, 179], a), { align: left ? "left" : "right", weight: 700, outline: 7 });
    c.restore();
  }
}

// 大亂鬥：三個人並排，各一欄（頭像、名字、血條、怒氣、勝場、道具、連擊）
function drawColumn(snap, i) {
  const f = snap.f[i], col = SEATS[i], x = 18 + i * 422, down = f.hp <= 0, part = f.hp / MAX_HP, danger = part <= 0.25 && !down;
  c.save();
  c.translate(Math.sin(view.clock * 90) * 4 * view.hit[i], Math.cos(view.clock * 70) * 4 * view.hit[i]);
  const bx = x + 82, w = 308;
  poly(skew(bx - 5, 31, w + 10, 28, -9), "rgba(0,3,10,.85)");
  fill(bx, 36, w, 18, view.ghost[i], "#ff2924", "#a60514", -9, true);
  fill(bx, 36, w, 18, view.shown[i], rgb(danger ? [255, 128, 89] : mixColor(col, WHITE, 0.45)), rgb(danger ? [230, 20, 26] : darker(col, 0.1)), -9, true);
  poly(skew(bx - 4, 32, w + 8, 26, -9), null, rgb(col, 0.9), 2);
  const state = f.gone ? "　已離開" : down ? "　倒下" : "";
  text(nameOf(snap, i) + state, bx, 23, 20, rgb(mixColor(col, WHITE, 0.6)), { outline: 6, width: 240 });
  for (let k = 0; k < snap.need; k++) {
    const px = bx + w - 12 - k * 24, won = k < f.wins;
    poly(hex(px, 17, 9), won ? "#ff8c1a" : "rgba(0,3,10,.85)", won ? rgb(GOLD) : "rgba(140,166,204,.6)", 2);
  }
  avatar(snap.chars[i], x + 38, 46, 32, down ? [102, 115, 140] : col, false);
  if (down) poly(hex(x + 38, 46, 32, Math.PI / 6), "rgba(0,0,5,.6)");
  for (let k = 0; k < MAX_METER / METER_STOCK; k++) {
    const size = 60 * clamp((f.meter - k * METER_STOCK) / METER_STOCK, 0, 1);
    poly(slanted(bx + k * 68 - 2, 63, 64, 12, 4), "rgba(0,3,10,.85)");
    if (size > 0) poly(slanted(bx + k * 68, 65, Math.max(size, 5), 8, 4), rgb(PINK));
  }
  if (f.buff !== "") {
    capsule(f.buff, bx + 226, 72, 11);
    text((f.buff_t / TICKS).toFixed(1), bx + 242, 79, 17, "#fff", { outline: 5 });
  }
  c.restore();
  if (view.comboT[i] > 0) {
    const a = Math.min(1, view.comboT[i] * 3);
    text(`${view.comboShow[i]} 連擊`, x + 4, 116, 30, rgb(GOLD, a), { italic: true, outline: 8 });
    text(`傷害 ${view.comboDamage[i]}`, x + 4, 140, 18, rgb([255, 217, 179], a), { weight: 700, outline: 5 });
  }
}

// 大亂鬥：每個人頭上標名字，底色是座位的顏色；站得近時錯開高度（arena.gd 的 _draw_names）
function drawNames(snap) {
  const cam = view.camera, placed = [];
  const order = snap.f.map((_, i) => i).sort((a, b) => snap.f[a].x - snap.f[b].x || a - b);
  for (const i of order) {
    const f = snap.f[i], col = SEATS[i], str = nameOf(snap, i), w = textWidth(str, 19) + 26, a = f.act === "out" ? 0.55 : 1;
    let x = f.x, y = Math.max(FLOOR + f.y + atlasOf(snap.chars[i]).part("idle_0").box[1] - 36, (132 - cam.y) / cam.zoom);
    if (f.act === "out") {
      const at = benchAt(f, cam);
      x = clamp(at[0], (w / 2 + 8 - cam.x) / cam.zoom, (1272 - w / 2 - cam.x) / cam.zoom);
      y = at[1] - 178 / cam.zoom;
    }
    while (placed.some((p) => Math.abs(p[0] - x) < (p[2] + w) / 2 && Math.abs(p[1] - y) < 30)) y -= 32;
    placed.push([x, y, w]);
    poly(slanted(x - w / 2, y, w, 28, 7), rgb(darker(col, 0.72), 0.86 * a), rgb(col, a), 2);
    text(str, x, y + 21, 19, rgb(mixColor(col, WHITE, 0.65), a), { align: "center" });
  }
}

// 雙人換角：場下隊友的頭像、剩下的血和換人冷卻
function drawBench(snap, i, f, left) {
  const code = snap.teams[i][1 - f.slot], gone = f.bench_hp <= 0, col = gone ? [102, 115, 140] : COLORS[code];
  const x = left ? 62 : 1218, y = 164, bx = left ? 108 : 1022;
  avatar(code, x, y, 27, col, !left);
  if (gone) {
    poly(hex(x, y, 27, Math.PI / 6), "rgba(0,0,5,.62)");
    for (const s of [-1, 1]) line(x - 13, y - 13 * s, x + 13, y + 13 * s, rgb(HOT), 4);
  } else if (f.swap_cd > 0) {
    arc(x, y, 37, -Math.PI / 2, -Math.PI / 2 + TAU * (1 - f.swap_cd / SWAP_CD), rgb(WHITE), 3);
  }
  poly(slanted(bx - 3, 163, 156, 16, 6), "rgba(0,3,10,.85)");
  const size = (150 * clamp(f.bench_hp, 0, MAX_HP)) / MAX_HP;
  if (size > 0) poly(slanted(left ? bx : bx + 150 - size, 166, size, 10, 6), "#1ad980");
  text(CHAR_NAMES[code] + (gone ? "　倒下" : ""), left ? bx : bx + 150, 158, 16, rgb(mixColor(col, WHITE, 0.55)),
    { align: left ? "left" : "right", weight: 700, outline: 5, width: 150 });
}

// 怒氣：三格能量電池
function drawMeter(f, left) {
  const full = f.meter >= MAX_METER;
  for (let k = 0; k < MAX_METER / METER_STOCK; k++) {
    const part = clamp((f.meter - k * METER_STOCK) / METER_STOCK, 0, 1), x = left ? 126 + k * 92 : 1070 - k * 92;
    poly(slanted(x - 3, 109, 90, 21, 9), "rgba(0,3,10,.85)");
    if (part > 0) {
      const col = part >= 1 ? PINK : [128, 89, 217];
      if (part >= 1) glow(x + 42, 119.5, 66, 26, PINK, 0.35 + (full ? 0.25 * Math.sin(view.clock * 8 + k) : 0));
      const width = Math.max(84 * part, 9);
      gradient(slanted(left ? x : x + 84 - width, 112, width, 15, 8), rgb(mixColor(col, WHITE, 0.12)), rgb(mixColor(col, INK, 0.45)));
    }
    poly(slanted(x - 2, 110, 88, 19, 9), null, part >= 1 ? "rgba(255,179,217,.9)" : "rgba(128,153,199,.55)", 1.5);
  }
  const ix = left ? 110 : 1170, ready = f.meter >= METER_STOCK ? rgb(PINK) : "#8099c7";
  poly([[0.2, -1], [-0.58, 0.16], [-0.06, 0.16], [-0.22, 1], [0.6, -0.24], [0.08, -0.24]].map((v) => [ix + v[0] * 12, 120 + v[1] * 12]), ready);
  if (full) {
    text("MAX", left ? 408 : 872, 127, 20, rgb(mixColor(PINK, WHITE, 0.5 + 0.5 * Math.sin(view.clock * 9))), { align: left ? "left" : "right", italic: true, outline: 6 });
  }
}

function drawClock(snap) {
  const x = 640, y = 54, seconds = Math.ceil(snap.time / TICKS), hurry = seconds <= 10, col = hurry ? HOT : CYAN;
  glow(x, y, 90, 80, col, 0.28);
  gradient(hex(x, y, 58), "#bfd6f2", "#334766");
  gradient(hex(x, y, 53), "#12213d", "#03050f");
  arc(x, y, 41, -Math.PI / 2, -Math.PI / 2 + (TAU * snap.time) / (snap.teams.length ? DUO_TICKS : ROUND_TICKS), rgb(col), 4);
  const pop = 1 + (hurry ? 0.16 * (1 - ((snap.time / TICKS) % 1)) : 0);
  text(String(seconds), x, y + 17, Math.round(44 * pop), hurry ? "#ffbf99" : "#fff", { align: "center", italic: true, outline: 8 });
}

const CUTIN_W = 720;  // 必殺插圖在橫幅裡的寬度，原圖是 32:9

// 右緣淡出的必殺插圖；載好才做，做一次就留著
const cutins = {};
function cutinFaded(code) {
  const tex = cutinImage(code);
  if (cutins[code] || !tex.complete || !tex.naturalWidth) return cutins[code];
  const off = document.createElement("canvas");
  off.width = tex.naturalWidth; off.height = tex.naturalHeight;
  const g = off.getContext("2d"), fade = g.createLinearGradient(off.width * 0.82, 0, off.width, 0);
  g.drawImage(tex, 0, 0);
  fade.addColorStop(0, "#000");
  fade.addColorStop(1, "rgba(0,0,0,0)");
  g.globalCompositeOperation = "destination-in";
  g.fillStyle = fade;
  g.fillRect(0, 0, off.width, off.height);
  return (cutins[code] = off);
}

// 必殺：斜向橫幅、角色特寫、招式名
function drawUlt() {
  if (!view.ult) return;
  const k = view.ult.t / 0.9, open = Math.min(1, k * 7) * Math.min(1, (1 - k) * 6);
  const col = COLORS[view.ult.code], d = view.ult.side === 0 ? 1 : -1, mid = 218, h = 96 * open;
  poly([[0, mid - h + 18 * d], [1280, mid - h - 18 * d], [1280, mid + h - 18 * d], [0, mid + h + 18 * d]], "rgba(3,3,13,.86)");
  for (const s of [-1, 1]) line(0, mid + s * h + 18 * d, 1280, mid + s * h - 18 * d, rgb(col), 5);
  for (let j = 0; j < 16; j++) {
    const y = mid - h + ((j * 37) % Math.max(h * 2, 1));
    let x = ((j * 211 + view.clock * 2600) % 1680) - 200;
    if (d < 0) x = 1280 - x;
    line(x, y, x - 190 * d, y + 5, rgb(col, 0.5 * open), 2);
  }
  if (open <= 0.1) return;
  const slide = Math.pow(1 - Math.min(1, k * 5), 2) * 420;
  // 插圖貼著出招方的畫面邊、照原比例鋪進橫幅（跟著斜邊），靠中間那一側淡出；出招方在右就左右翻
  const tex = cutinFaded(view.ult.code);
  if (tex) {
    const part = Math.min(1, (h * 2) / (CUTIN_W * 0.28125)), sh = tex.height * part;
    c.save();
    c.translate(0, mid + 18 * d);
    c.transform(1, (-36 * d) / 1280, 0, 1, 0, 0);
    c.translate((d > 0 ? 0 : 1280) - slide * d, 0);
    c.scale(d, 1);
    c.globalAlpha = open;
    c.drawImage(tex, 0, (tex.height - sh) / 2, tex.width, sh, 0, -h, CUTIN_W, h * 2);
    c.restore();
  }
  text(view.ult.name, d > 0 ? 720 + slide * 0.7 : 560 - slide * 0.7, mid + 23, 64, rgb(mixColor(col, WHITE, 0.7), open),
    { align: d > 0 ? "left" : "right", italic: true, outline: 16, width: 560 });
}

const PALETTES = {
  ice: ["#ffffff", "#66e0ff", "#145cd9"],
  gold: ["#ffffe6", "#ffcc40", "#d9520d"],
  pink: ["#fff2ff", "#ff80bf", "#bf0d66"],
};

// 金屬質感大字（ui/metal_text.gd）
function drawBanner() {
  if (view.bannerT <= 0) return;
  const age = view.bannerMax - view.bannerT, scale = 1 + 1.6 * Math.pow(Math.max(0, 1 - age * 7), 2);
  const [light, middle, dark] = PALETTES[view.palette];
  c.save();
  c.translate(640, 315);
  c.scale(scale, scale);
  c.globalAlpha = Math.min(1, view.bannerT * 5);
  c.font = `italic 900 128px ${FONT}`;
  c.textAlign = "center";
  c.lineJoin = "round";
  for (const [width, style, dy] of [[26, "rgba(0,0,5,.75)", 11], [16, "#f5fcff", 0], [9, dark, 0]]) {
    c.lineWidth = width;
    c.strokeStyle = style;
    c.strokeText(view.banner, 0, 46 + dy, 1100);
  }
  const g = c.createLinearGradient(0, -64, 0, 59);
  g.addColorStop(0, light);
  g.addColorStop(0.5, middle);
  g.addColorStop(1, dark);
  c.fillStyle = g;
  c.fillText(view.banner, 0, 46, 1100);
  c.restore();
}

function drawHud(snap) {
  gradient([[0, 0], [1280, 0], [1280, 170], [0, 170]], "rgba(0,3,10,.72)", "rgba(0,3,10,0)");
  drawUlt();
  if (melee(snap)) {
    snap.f.forEach((f, i) => drawColumn(snap, i));
    c.save();  // 三個人排滿上面一列，時鐘移到下面
    c.translate(640 * 0.3, 78);
    c.scale(0.7, 0.7);
    drawClock(snap);
    c.restore();
  } else {
    drawSide(snap, 0);
    drawSide(snap, 1);
    drawClock(snap);
  }
  drawBanner();
}

// 有人斷線或正在倒數恢復（畫法照 scripts/ui/hold.gd）
function drawHold(snap, now) {
  const h = view.hold;
  if (!h || snap.winner !== -2) return;
  const left = Math.max(h.until - now, 0) / 1000, part = clamp(left * 1000 / Math.max(h.span, 1), 0, 1);
  const col = h.away ? "#ff5c33" : "#ffcc52";
  rect(0, 0, 1280, 720, "rgba(0,3,10,.66)");
  const all = (1 << snap.f.length) - 1, many = melee(snap);
  const names = snap.f.map((_, i) => i).filter((i) => h.away & (1 << i)).map((i) => view.names[i] || CHAR_NAMES[snap.chars[i]]);
  text(h.away === all ? (many ? "全部斷線" : "雙方斷線") : h.away ? "對戰暫停" : "即將繼續", 640, 214, 52, "#fff", { align: "center", italic: true, outline: 10 });
  text(h.away ? `等待 ${names.join("、")} 重新連線` : many ? "都連回來了" : "雙方都連回來了", 640, 258, 24, "#99b9db", { align: "center", weight: 700, width: 900 });
  circle(640, 380, 82, "rgba(0,3,10,.6)");
  arc(640, 380, 82, 0, Math.PI * 2, "rgba(255,255,255,.14)", 11);
  if (part > 0) arc(640, 380, 82, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * part, col, 11);
  text(String(Math.max(Math.ceil(left), h.away ? 0 : 1)), 640, 406, 74, "#fff", { align: "center", italic: true, outline: 8 });
}

// ---- 每一格畫面 ----

// 快照 30 Hz、畫面通常 60 Hz：位置在前後兩個快照之間內插
function smoothed(now) {
  const s = view.snap, p = view.prev;
  if (!p || p.round !== s.round) return s;
  const t = clamp((now - view.at) / view.gap, 0, 1);
  const f = s.f.map((cur, i) => {
    const old = p.f[i], out = { ...cur }, mix = (...keys) => keys.forEach((k) => { out[k] = lerp(old[k], cur[k], t); });
    if (cur.slot !== old.slot) return out;
    mix("x", "y");
    if (old.act === cur.act && old.move === cur.move && old.t <= cur.t) mix("t", "move_t", "vy");
    if (old.shot_t > 0 && cur.shot_t > 0 && old.shot_phase === cur.shot_phase) mix("shot_x", "shot_y", "shot_t");
    return out;
  });
  const item = { ...s.item };
  if (item.phase === p.item.phase && item.kind === p.item.kind) item.t = lerp(p.item.t, item.t, t);
  return { ...s, f, item };
}

let last = performance.now();
function frame(now) {
  requestAnimationFrame(frame);
  const delta = Math.min((now - last) / 1000, 0.1);
  last = now;
  if (watching === null) return;
  c.setTransform(1, 0, 0, 1, 0, 0);
  c.globalCompositeOperation = "source-over";
  rect(0, 0, 1280, 720, "#050d1a");
  if (!view.snap) {
    label(view.note || "讀取中…", 0, 370, 1280, 40, "#8cb8d9");
    return;
  }
  const snap = smoothed(now);
  view.clock += delta;
  view.endT = snap.winner !== -2 ? view.endT + delta : 0;
  view.bannerT = Math.max(view.bannerT - delta, 0);
  for (let i = 0; i < snap.f.length; i++) {
    view.hurt[i] = Math.max(view.hurt[i] - delta, 0);
    view.comboT[i] = Math.max(view.comboT[i] - delta, 0);
    const part = snap.f[i].hp / MAX_HP;
    view.shown[i] += clamp(part - view.shown[i], -delta * 2.4, delta * 2.4);
    view.ghost[i] = view.ghost[i] > part ? Math.max(part, view.ghost[i] - delta * 0.3) : part;
    view.hit[i] = Math.max(view.hit[i] - delta * 5, 0);
    view.land[i] = Math.max(view.land[i] - delta, 0);
    view.turn[i] = Math.max(view.turn[i] - delta, 0);
  }
  if (view.ult) {
    view.ult.t += delta;
    if (view.ult.t > 0.9) view.ult = null;
  }
  view.shake = Math.max(view.shake - delta * 60, 0);
  for (const p of view.parts) {
    p.life -= delta; p.x += p.vx * delta; p.y += p.vy * delta; p.vx *= 0.9; p.vy *= 0.9;
  }
  view.parts = view.parts.filter((p) => p.life > 0);
  for (const b of view.bursts) b.life -= delta;
  view.bursts = view.bursts.filter((b) => b.life > 0);

  const follow = Math.min(1, delta * 6), [from, to] = ends(snap), gap = to - from;
  view.zoom = lerp(view.zoom, clamp(1.45 - (gap - 200) / 900, 1, 1.45), follow);
  view.camX = lerp(view.camX, (from + to) / 2, follow);
  const half = 640 / view.zoom, cx = clamp(view.camX, half, 1280 - half);
  const camera = view.camera = { zoom: view.zoom, x: 640 - cx * view.zoom + rand(-1, 1) * view.shake * 0.6, y: FLOOR * (1 - view.zoom) + rand(-1, 1) * view.shake * 0.6 };

  c.setTransform(camera.zoom, 0, 0, camera.zoom, camera.x, camera.y);
  drawStage(snap);
  c.globalCompositeOperation = "lighter";
  drawUnder(snap);
  drawItemUnder(snap, view.clock);
  c.globalCompositeOperation = "source-over";
  drawItem(snap, view.clock);
  drawAuras(snap, view);
  for (const i of snap.f.map((_, k) => k).sort((a, b) => view.front[a] - view.front[b])) drawFighter(snap, i, view, view.hurt[i]);
  drawSolids(snap, view);
  drawBursts();
  c.globalCompositeOperation = "lighter";
  drawGlows(snap, view);
  drawParts();
  c.globalCompositeOperation = "source-over";
  drawItemTop(snap, view.clock);
  if (melee(snap)) drawNames(snap);
  c.setTransform(1, 0, 0, 1, 0, 0);
  drawHud(snap);
  drawHold(snap, now);
  if (view.note) label(view.note, 0, 460, 1280, 40, "#fff");
}

$("back").onclick = () => { location.hash = ""; };
window.addEventListener("hashchange", route);
document.addEventListener("visibilitychange", () => { view.cut = true; });
setupSound();
route();
requestAnimationFrame(frame);
