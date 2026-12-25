// 網頁觀戰。畫法照 scripts/arena.gd 和 scripts/ui/hud.gd：只根據伺服器送來的 snapshot 畫圖。
// 暱稱是使用者輸入：一律用 textContent / fillText，不組 HTML。
"use strict";

// 這幾個常數要和 scripts/sim.gd 一致（tests/test_spectate.py 會檢查）
const TICKS = 60, ROUND_TICKS = 5940, DUO_TICKS = 9000, SWAP_CD = 300, SWAP_TICKS = 30, MAX_HP = 180, METER_STOCK = 100, MAX_METER = 300, GUARD_MAX = 1000;

// 配色和 scripts/ui/kit.gd 一致
const FLOOR = 600, CYAN = [69, 230, 255], WHITE = [255, 255, 255], GOLD = [255, 204, 82], PINK = [255, 77, 148], HOT = [255, 92, 51];
const CHAR_NAMES = { xiao: "小奶蛙", wa: "奶蛙", dan: "奶蛋", shu: "奶鼠", ba: "奶霸", shi: "奶屎", gema: "奶格瑪", dou: "奶豆" };
const COLORS = { xiao: [255, 153, 41], wa: [61, 255, 148], dan: [255, 219, 64], shu: [255, 92, 194], ba: [178, 115, 255], shi: [237, 153, 61], gema: [82, 168, 255], dou: [184, 242, 51] };
const STAGES = ["bg_hangar", "bg_reactor", "bg_rooftop"];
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
  source.onopen = () => status("即時更新中");
  source.onerror = () => {
    status("連線中斷，重新連線中…");
    if (source.readyState === EventSource.CLOSED) setTimeout(connect, 3000);
  };
  const on = (name, fn) => source.addEventListener(name, (e) => fn(JSON.parse(e.data)));
  on("list", showList);
  on("state", showState);
  on("end", (msg) => { showState(msg); finish(msg.end || "", 4000); });
  on("gone", () => { view.note = "這場對戰已經結束"; finish("", 2000); });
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
    const mid = el("span", "mid", m.paused ? "斷線暫停中" : m.duo ? "雙人換角" : `回合 ${m.round}`);
    mid.prepend(el("b", "", m.duo ? "VS" : `${m.wins[0]} : ${m.wins[1]}`));
    button.append(sides[0], mid, sides[1]);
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
    hold: null, ghost: [1, 1], shown: [1, 1], hit: [0, 0], hurt: [0, 0], comboDamage: [0, 0], ult: null, palette: "gold", bannerMax: 1, banner: "", bannerT: 0, comboShow: [0, 0], comboT: [0, 0],
    shake: 0, clock: 0, zoom: 1, camX: 640, endT: 0, parts: [],
  };
}

function cards(msg) {
  const s = msg.s;
  const key = JSON.stringify([msg.names, s.chars, s.round, s.f[0].wins, s.f[1].wins]);
  if (key === view.cards) return;
  view.cards = key;
  const duo = s.teams.length > 0;
  $("versus").textContent = duo ? "雙人換角" : `回合 ${s.round}　${s.f[0].wins} : ${s.f[1].wins}`;
  $("cards").replaceChildren(...[0, 1].map((i) => {
    const box = el("div", "", msg.names[i] || "？");
    box.style.borderColor = rgb(COLORS[s.chars[i]]);
    const who = duo ? s.teams[i].map((code) => CHAR_NAMES[code]).join("＋") : `${CHAR_NAMES[s.chars[i]]}・勝 ${s.f[i].wins}`;
    box.append(el("span", "", who));
    return box;
  }));
}

function showState(msg) {
  const s = msg.s;
  if (!s.teams || ![...s.chars, ...s.teams.flat()].every((code) => own(COLORS, code))) return;
  const now = performance.now();
  view.gap = clamp(now - view.at, 16, 100);
  view.at = now;
  view.names = msg.names;
  view.stage = msg.stage;
  view.prev = view.snap;
  view.snap = s;
  view.hold = msg.hold ? { away: msg.hold[0], until: now + msg.hold[1], span: Math.max(msg.hold[1], view.hold && view.hold.away === msg.hold[0] ? view.hold.span : 0) } : null;
  cards(msg);
  if (!view.prev || view.prev.round !== s.round) {
    if (s.freeze > 0) banner(`ROUND ${s.round}`, 1.1, "ice");
    view.comboDamage = [0, 0];
  }
  if (!view.prev) return;
  for (let i = 0; i < 2; i++) events(i, s.f[i], view.prev.f[i]);
  const p = view.prev;
  if ((s.round === p.round && s.pause > 0 && p.pause === 0) || (s.winner !== -2 && p.winner === -2)) {
    const ko = Math.min(...s.f.map((f) => f.hp + f.bench_hp)) <= 0;  // 雙人換角：全隊都倒才算
    // 離線判勝時兩邊都還有血
    banner(ko ? "K.O." : s.time <= 0 ? "TIME UP" : "勝負已分", 2.2, "pink");
    view.shake = 22;
  }
  if (s.freeze > 0 && s.freeze <= 28 && p.freeze > 28) banner("READY", 0.5, "ice");
  if (s.freeze === 0 && p.freeze > 0) banner("FIGHT!", 0.8);
  if (s.round !== p.round) {
    view.ghost = [1, 1];
    view.parts = [];
  }
}

function banner(text, time, palette = "gold") {
  view.banner = text;
  view.palette = palette;
  view.bannerT = view.bannerMax = time;
}

function events(i, f, p) {
  const s = view.snap, at = [f.x, FLOOR + f.y - 110], foe = s.chars[1 - i];
  if (f.slot !== p.slot) {  // 換人上場：血量和招式是另一隻的，不和上一格比
    view.shown[i] = view.ghost[i] = f.hp / MAX_HP;
    view.comboDamage[1 - i] = 0;
    add("ring", f.x, FLOOR - 110, COLORS[s.chars[i]], 220, 0.45);
    return;
  }
  if (f.down > 0 && p.down === 0) banner("K.O.", 0.8, "pink");
  if (f.hp < p.hp) {
    const lost = p.hp - f.hp;
    if (f.act === "block") {
      impact(at[0] + f.face * 55, at[1], CYAN, false);
      view.shake = Math.max(view.shake, 3);
    } else {
      impact(at[0] + f.face * 25, at[1] + rand(-30, 30), COLORS[foe], lost >= 10);
      add("text", at[0] - 20, at[1] - 90, WHITE, 30 + lost, 0.7, rand(-40, 40), -260, lost);
      view.shake = Math.max(view.shake, lost * 1.1);
      view.hurt[i] = 0.16;
    }
    view.hit[i] = 1;
    if (f.combo <= 1) view.comboDamage[1 - i] = 0;
    view.comboDamage[1 - i] += p.hp - f.hp;
    if (f.combo >= 2) {
      view.comboShow[1 - i] = f.combo;
      view.comboT[1 - i] = 1.5;
    }
  }
  if (f.act === "broken" && p.act !== "broken") {
    impact(at[0] + f.face * 40, at[1], WHITE, true);
    banner("破防！", 0.9, "ice");
    view.shake = Math.max(view.shake, 14);
  }
  if (f.shot_t === 0 && p.shot_t > 0 && f.hp === p.hp) impact(p.shot_x + p.shot_dir * 60, FLOOR - 100, COLORS[s.chars[i]], false);
  if (f.move !== "" && (p.move !== f.move || f.move_t < p.move_t)) {
    if (f.move === "ult") {
      const mv = moveOf(s.chars[i], "ult");
      view.ult = { code: s.chars[i], name: (mv && mv.name) || "必殺", side: i, t: 0 };
      view.shake = 10;
      add("ring", at[0], at[1], COLORS[s.chars[i]], 420, 0.6);
    } else if (["sk1", "sk2", "shot"].includes(f.move)) {
      add("ring", at[0], at[1], COLORS[s.chars[i]], 140, 0.35);
    }
  }
  if ((p.y === 0 && f.y < 0) || (p.y < 0 && f.y === 0)) {
    for (let k = 0; k < 7; k++) add("dust", f.x + rand(-45, 45), FLOOR - 4, [153, 204, 255], rand(8, 18), 0.35, rand(-90, 90), -30);
  }
  if (Math.floor(f.meter / METER_STOCK) > Math.floor(p.meter / METER_STOCK)) add("ring", at[0], at[1], CYAN, 200, 0.5);
}

// ---- 特效（fx.gd） ----

function add(kind, x, y, color, size, life, vx = 0, vy = 0, angle = 0) {
  if (view.parts.length < 260) view.parts.push({ kind, x, y, vx, vy, life, max: life, color, size, angle });
}

function impact(x, y, color, heavy) {
  for (let i = 0; i < (heavy ? 34 : 16); i++) {
    const dir = rand(0, TAU), speed = (heavy ? 900 : 560) * rand(0.3, 1.3), mix = Math.random() * 0.6;
    add("spark", x, y, color.map((v) => Math.round(lerp(v, 255, mix))), rand(2, 6), rand(0.18, 0.48), Math.cos(dir) * speed, Math.sin(dir) * speed);
  }
  add("flash", x, y, color, heavy ? 90 : 52, 0.14);
  add("ring", x, y, color, heavy ? 170 : 90, 0.3);
  add("star", x, y, WHITE, heavy ? 120 : 70, 0.16, 0, 0, rand(0, TAU));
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

function drawStage(snap) {
  const tex = image(`${STAGES[view.stage % STAGES.length] || STAGES[0]}.jpg`);
  const drift = clamp((snap.f[0].x + snap.f[1].x) / 2 - 640, -500, 500) * -0.06;
  if (tex.complete && tex.naturalWidth) c.drawImage(tex, -190 + drift, -120, 1660, 949);
  rect(-260, -200, 1800, 1100, "rgba(0,4,20,.2)");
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
    const col = COLORS[snap.chars[i]], fade = clamp(1 + f.y / 400, 0.3, 1);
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

// ---- 角色：整張圖做位移、縮放、旋轉 ----

const moveOf = (code, id) => (moves[code] && own(moves[code], id) ? moves[code][id] : null);

function phase(f, mv) {
  const t = f.move_t;
  if (t < mv.startup) return [0, t / mv.startup];
  if (t < mv.startup + mv.active) return [1, (t - mv.startup) / mv.active];
  return [2, (t - mv.startup - mv.active) / Math.max(mv.recovery, 1)];
}

function pose(snap, i) {
  const f = snap.f[i], d = f.face, clock = view.clock;
  const o = { x: 0, y: 0, sx: 1, sy: 1, rot: 0, pivot: 0 };
  if (f.act === "idle") {
    const b = Math.sin(clock * 5 + i * 2);
    o.sx = 1 - 0.018 * b; o.sy = 1 + 0.025 * b;
  } else if (f.act === "walk") {
    o.y = -Math.abs(Math.sin(clock * 13)) * 12;
    o.rot = d * (0.05 + 0.07 * Math.sin(clock * 13));
  } else if (f.act === "jump") {
    o.sx = 0.94; o.sy = 1.08; o.rot = d * 0.1;
  } else if (f.act === "guard" || f.act === "block") {
    o.rot = -d * 0.1; o.x = -d * 8; o.sx = 1.06; o.sy = 0.94;
  } else if (f.act === "broken") {
    o.rot = d * 0.16 * Math.sin(clock * 9); o.sx = 1.08; o.sy = 0.9;
  } else if (f.act === "hurt") {
    const k = clamp(1 - f.t / 18, 0, 1);
    o.rot = -d * (0.1 + 0.3 * k); o.x = Math.sin(f.t * 2.6) * 7 * k; o.sx = 1 + 0.1 * k; o.sy = 1 - 0.1 * k;
  } else if (f.act === "knockdown") {
    let k = clamp(f.t / 12, 0, 1);
    if (snap.winner !== -2) { k = clamp(view.endT * 4, 0, 1); o.y = -f.y * k; }
    o.rot = -d * 1.5 * k; o.y += -30 * k; o.pivot = 60 * k;
  } else if (f.act === "swap" || f.act === "enter") {  // 從上方落下，落地壓扁一下
    const k = clamp(f.t / (SWAP_TICKS * 0.6), 0, 1), squash = clamp(1 - Math.abs(f.t - SWAP_TICKS * 0.6) / 6, 0, 1);
    o.y = -300 * (1 - k * k);
    o.sx = k < 1 ? 0.92 : 1 + 0.14 * squash;
    o.sy = k < 1 ? 1.12 : 1 - 0.14 * squash;
  } else if (f.act === "win") {
    o.y = -Math.abs(Math.sin(clock * 7)) * 40; o.rot = 0.1 * Math.sin(clock * 7);
  }
  const mv = f.move === "" ? null : moveOf(snap.chars[i], f.move);
  if (!mv) return o;
  const ph = phase(f, mv);
  const wind = ph[0] === 0 ? ph[1] : 0, go = ph[0] === 1 ? 1 : ph[0] === 2 ? 1 - ph[1] : 0;
  const power = ["punch3", "kick2", "sk1", "sk2", "ult"].includes(f.move) ? 1.6 : 1;
  const kick = mv.command.endsWith("K") && mv.command !== "SK1" && mv.command !== "SK2";
  o.sx = 1 - 0.06 * wind + 0.14 * go;
  o.sy = 1 + 0.05 * wind - 0.09 * go;
  if (kick) {
    o.rot = d * (0.12 * wind - 0.38 * power * go);
    o.x = d * (-10 * wind + 34 * power * go); o.y = -18 * go; o.pivot = 70;
  } else {
    o.rot = d * (-0.2 * power * wind + 0.24 * power * go);
    o.x = d * (-16 * power * wind + 40 * power * go);
  }
  if (f.move === "sk2") {
    o.y = -90 * go; o.rot = d * go * 0.45;
    o.sx = go > 0 ? 0.9 : 1.1; o.sy = go > 0 ? 1.15 : 0.85;
  } else if (f.move === "ult") {
    o.y = -50 * (wind + go);
    o.sx = o.sy = 1 + 0.22 * Math.max(wind, go);
  } else if (mv.command.startsWith("j.")) {
    o.rot = d * (kick ? -0.5 : 0.3) * Math.max(go, wind);
  }
  return o;
}

function drawFighter(snap, i) {
  const f = snap.f[i], code = snap.chars[i], front = f.act === "win", d = f.face;
  const tex = image(`${code}_${front ? "front" : "side"}.png`);
  if (!tex.complete || !tex.naturalWidth) return;
  const o = pose(snap, i), flip = front ? 1 : d;
  const x = f.x + o.x, y = FLOOR + f.y - o.pivot + o.y;
  const draw = (dx, alpha, filter) => {
    c.save();
    c.translate(x + dx, y);
    c.rotate(o.rot);
    c.scale(o.sx * flip, o.sy);
    c.globalAlpha = alpha;
    if (filter) c.filter = filter;  // 不支援 filter 的瀏覽器就只是沒有受傷閃光
    c.drawImage(tex, -256, -480 + o.pivot, 512, 512);
    c.restore();
  };
  const blink = f.act === "enter" ? 0.55 + 0.45 * (Math.floor(view.clock * 14) % 2) : 1;  // 自動進場中打不到
  if (["sk1", "ult", "sk2"].includes(f.move)) for (const k of [2, 1]) draw(-d * 30 * k, 0.22 / k);
  draw(0, blink, view.hurt[i] > 0 ? "brightness(1.6) sepia(.4) hue-rotate(-30deg) saturate(2)" : f.meter >= MAX_METER ? "brightness(1.12)" : "");
}

// ---- 招式光效：位置取自判定框 ----

// 柔邊光束：中間最亮，往兩側淡掉；w0、w1 是兩端的半寬
function beam(from, to, w0, w1, col, a) {
  const dx = to[0] - from[0], dy = to[1] - from[1], len = Math.hypot(dx, dy);
  if (len < 2) return;
  const nx = -dy / len, ny = dx / len, w = Math.max(w0, w1);
  const g = c.createLinearGradient(from[0] - nx * w, from[1] - ny * w, from[0] + nx * w, from[1] + ny * w);
  g.addColorStop(0, rgb(col, 0));
  g.addColorStop(0.5, rgb(col, 0.9 * a));
  g.addColorStop(1, rgb(col, 0));
  poly([[from[0] + nx * w0, from[1] + ny * w0], [to[0] + nx * w1, to[1] + ny * w1],
    [to[0] - nx * w1, to[1] - ny * w1], [from[0] - nx * w0, from[1] - ny * w0]], g);
}

// 月牙刀光：兩端尖、中間厚
function slash(x, y, r, d, thick, col, a, half = 0.95) {
  const turn = d > 0 ? 0 : Math.PI;
  for (const [size, colour, alpha] of [[1, col, 0.8], [0.4, WHITE, 1]]) {
    const outer = [], inner = [];
    for (let k = 0; k <= 16; k++) {
      const u = k / 16, angle = turn + lerp(-half, half, u);
      const ri = r - Math.max(thick * size * Math.sin(u * Math.PI), 0.4);
      outer.push([x + Math.cos(angle) * r, y + Math.sin(angle) * r]);
      inner.unshift([x + Math.cos(angle) * ri, y + Math.sin(angle) * ri]);
    }
    poly(outer.concat(inner), rgb(colour, a * alpha * 0.75));
  }
}

// 拳的前端：弧形衝擊波
function impactHead(x, y, d, size, col, a) {
  glow(x - d * size * 0.4, y, size * 1.7, size * 1.5, col, a);
  glow(x - d * size * 0.3, y, size * 0.8, size * 0.8, WHITE, a);
  slash(x - d * size * 1.1, y, size * 1.3, d, size * 0.45, col, a, 1.15);
}

function bolt(from, to, col, width, jitter, a = 1) {
  const points = [from];
  for (let k = 1; k < 9; k++) {
    points.push([lerp(from[0], to[0], k / 9) + rand(-jitter, jitter), lerp(from[1], to[1], k / 9) + rand(-jitter, jitter)]);
  }
  points.push(to);
  path(points);
  c.strokeStyle = rgb(col, 0.55 * a); c.lineWidth = width * 2.2; c.stroke();
  c.strokeStyle = rgb(WHITE, 0.9 * a); c.lineWidth = width; c.stroke();
}

function drawShot(snap, i, col) {
  const f = snap.f[i];
  const mv = f.shot_t > 0 ? moveOf(f.shot_by, f.shot) : null;  // 換人後照原角色的招式飛
  if (!mv) return;
  const landed = f.shot_phase === 1 && mv.arc;
  const box = landed ? mv.burst : mv.hitbox, d = f.shot_dir;
  const x = f.shot_x + d * (box[0] + box[2] / 2), y = FLOOR + (f.shot_y || 0) + box[1] + box[3] / 2;
  if (landed && mv.trap > 30) {  // 陷阱：一灘貼在地上
    c.save();
    c.translate(x, FLOOR);
    c.scale(1, 0.25);
    circle(0, 0, box[2] / 2, rgb(col, 0.7));
    arc(0, 0, box[2] / 3, 0, TAU, rgb(WHITE, 0.5), 4);
    c.restore();
    return;
  }
  if (mv.fan) {  // 扇形三顆
    for (let k = 0; k < 3; k++) {
      if (f.shot_mask & (1 << k)) continue;
      const at = y + (k - 1) * mv.fan * (mv.life - f.shot_t);
      glow(x, at, box[3], box[3], col, 0.8);
      circle(x, at, box[3] * 0.4, rgb(col, 0.9));
    }
    return;
  }
  const rx = box[2] / 2, ry = box[3] / 2;
  glow(x, y, rx * 2.4, ry * 2.4, col, 0.8);
  for (let k = 0; k < 3; k++) circle(x - d * rx * (k + 1) * 0.7, y, ry * (0.8 - k * 0.2), rgb(col, 0.3 - k * 0.08));
  c.save();
  c.translate(x, y);
  c.scale(rx / ry, 1);
  circle(0, 0, ry, rgb(col, 0.55));
  circle(0, 0, ry * 0.55, rgb(WHITE, 0.9));
  arc(0, 0, ry, view.clock * 12, view.clock * 12 + 4, rgb(col), 4);
  c.restore();
}

function drawMove(snap, i) {
  const f = snap.f[i], col = COLORS[snap.chars[i]], d = f.face, fx = f.x, fy = FLOOR + f.y;
  drawShot(snap, i, col);
  if (f.act === "guard" || f.act === "block") {
    const t = f.guard / GUARD_MAX;
    const shield = [255, 64, 51].map((v, k) => Math.round(lerp(v, CYAN[k], t)));
    poly(hexagon(fx + d * 62, fy - 100, 46, 82), rgb(shield, 0.16), rgb(shield, 0.9), 5);
  }
  const mv = f.move === "" || f.move === "shot" && !(moveOf(snap.chars[i], "shot") || {}).ranged ? null : moveOf(snap.chars[i], f.move);
  if (!mv || !mv.damage || mv.counter) return;
  const ph = phase(f, mv), box = mv.hitbox, special = ["sk1", "sk2", "ult"].includes(f.move);
  const y = fy + box[1] + box[3] / 2, near = [fx + d * box[0], y], far = [fx + d * (box[0] + box[2]), y];
  if (mv.ranged || mv.sweep || mv.at_foe) {  // 打擊範圍不在身邊的招：直接畫判定框的位置
    if (ph[0] !== 1) return;
    let left = d > 0 ? fx + box[0] : fx - box[0] - box[2];
    if (mv.at_foe) left = f.aim / 100 + box[0];
    if (mv.sweep) left += d * mv.sweep * (f.move_t - mv.startup);
    glow(left + box[2] / 2, y, box[2] / 2, box[3] / 2, col, 0.9);
    return;
  }
  if (ph[0] === 0) {
    if (special) {
      const r = (f.move === "ult" ? 90 : 50) * (1.2 - ph[1]);
      arc(fx + d * 30, fy - 100, r, 0, TAU, rgb(col, ph[1]), 5);
      glow(fx + d * 30, fy - 100, 70 * ph[1], 70 * ph[1], col, 1);
    }
    return;
  }
  const a = ph[0] === 1 ? 1 : Math.max(0, 1 - ph[1] * 2.5);
  if (a <= 0) return;
  const reach = ph[0] === 1 ? Math.min(1, 0.45 + ph[1] * 2) : 1;
  const tip = [lerp(near[0], far[0], reach), y];
  if (f.move === "ult") {
    const h = (box[3] / 2) * (0.94 + 0.06 * Math.sin(view.clock * 60));
    glow(tip[0], y, h * 2.1, h * 2.1, col, 0.9 * a);
    glow(near[0], y, h * 1.3, h * 1.3, WHITE, 0.9 * a);
    beam(near, tip, h * 0.7, h * 1.15, col, 0.75 * a);
    beam(near, tip, h * 0.35, h * 0.62, mixColor(col, WHITE, 0.75), a);
    glow(tip[0], y, h * 0.9, h * 1.2, WHITE, 0.85 * a);
    for (let k = 0; k < 3; k++) {
      const u = (view.clock * 3 + k / 3) % 1;
      c.save();
      c.translate(lerp(near[0], tip[0], u), y);
      c.scale(0.3, 1);
      arc(0, 0, h * (0.7 + 0.5 * u), 0, TAU, rgb(WHITE, (1 - u) * 0.7 * a), 6);
      c.restore();
    }
    for (let k = 0; k < 3; k++) bolt(near, [tip[0], y + rand(-h, h)], col, 2.5, 24, a);
  } else if (f.move === "sk1") {
    const h = box[3] / 2;
    beam([near[0] - d * 60, y], tip, h * 0.15, h * 0.9, col, 0.8 * a);
    bolt(near, tip, col, 5, 10, a);
    impactHead(tip[0], y, d, 46, col, a);
  } else if (f.move === "sk2") {
    const bx = fx + d * (box[0] + box[2] / 2), top = fy + box[1], w = box[2] * 0.5;
    beam([bx, FLOOR], [bx, top], w * 1.25, w * 0.5, col, 0.6 * a);
    beam([bx, FLOOR], [bx, top], w * 0.4, w * 0.16, WHITE, 0.55 * a);
    const ring = (at, scaleY, r, from, to, style, width) => {
      c.save();
      c.translate(bx, at);
      c.scale(1, scaleY);
      arc(0, 0, r, from, to, style, width);
      c.restore();
    };
    ring(FLOOR, 0.24, w * 1.5, 0, TAU, rgb(col, a), 9);
    for (let k = 0; k < 5; k++) {
      const u = (view.clock * 2.6 + k / 5) % 1, turn = view.clock * 14 + k;
      ring(lerp(FLOOR, top, u), 0.3, w * (1.2 - 0.6 * u), turn, turn + 3.4, rgb(WHITE, (1 - u) * a), 6);
    }
    glow(bx, top, 80, 80, col, a);
    glow(bx, top, 34, 34, WHITE, a);
  } else {
    const size = f.move === "punch3" || f.move === "kick2" ? 30 : 21;
    if (mv.command.endsWith("K")) {
      slash(fx, y, Math.abs(tip[0] - fx), d, size * 1.5, col, a);
    } else {
      beam([near[0] - d * 20, y], tip, 2, size * 0.8, col, 0.75 * a);
      impactHead(tip[0], y, d, size * 1.25, col, a);
    }
  }
}

function drawParts() {
  for (const p of view.parts) {
    const k = p.life / p.max;
    if (p.kind === "spark") {
      let tx = p.vx * 0.035, ty = p.vy * 0.035;
      if (Math.hypot(tx, ty) < 4) { tx = 4; ty = 0; }
      line(p.x, p.y, p.x - tx, p.y - ty, rgb(p.color, k), p.size * k + 1);
    } else if (p.kind === "flash") {
      for (let j = 0; j < 4; j++) circle(p.x, p.y, p.size * (1 - j * 0.22), rgb(p.color, k * 0.22));
    } else if (p.kind === "ring") {
      arc(p.x, p.y, p.size * (1.15 - k), 0, TAU, rgb(p.color, k), 9 * k + 1);
    } else if (p.kind === "star") {
      for (let j = 0; j < 4; j++) {
        const a = p.angle + (j * Math.PI) / 4, dx = Math.cos(a) * p.size * k, dy = Math.sin(a) * p.size * k;
        line(p.x - dx, p.y - dy, p.x + dx, p.y + dy, rgb(p.color, k), 3 * k + 1);
      }
    } else if (p.kind === "dust") {
      circle(p.x, p.y, p.size * (1.6 - k), rgb(p.color, k * 0.35));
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
    c.strokeStyle = rgb(INK, 0.9);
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

// 必殺：斜向橫幅、角色特寫、招式名
function drawUlt() {
  if (!view.ult) return;
  const k = view.ult.t / 0.9, open = Math.min(1, k * 7) * Math.min(1, (1 - k) * 6);
  const col = COLORS[view.ult.code], d = view.ult.side === 0 ? 1 : -1, mid = 218, h = 62 * open;
  poly([[0, mid - h + 18 * d], [1280, mid - h - 18 * d], [1280, mid + h - 18 * d], [0, mid + h + 18 * d]], "rgba(3,3,13,.86)");
  for (const s of [-1, 1]) line(0, mid + s * h + 18 * d, 1280, mid + s * h - 18 * d, rgb(col), 5);
  for (let j = 0; j < 16; j++) {
    const y = mid - h + ((j * 37) % Math.max(h * 2, 1));
    let x = ((j * 211 + view.clock * 2600) % 1680) - 200;
    if (d < 0) x = 1280 - x;
    line(x, y, x - 190 * d, y + 5, rgb(col, 0.5 * open), 2);
  }
  if (open <= 0.1) return;
  const slide = Math.pow(1 - Math.min(1, k * 5), 2) * 420, px = d > 0 ? 330 - slide : 950 + slide;
  glow(px, mid, 190, 110, col, 0.5);
  const box = head(view.ult.code);
  if (box) {
    const sh = box.size * 0.62, w = (h * 2 * box.size) / sh;
    c.globalAlpha = open;
    c.drawImage(image(`${view.ult.code}_front.png`), box.x, box.y + box.size * 0.06, box.size, sh, px - w / 2, mid - h, w, h * 2);
    c.globalAlpha = 1;
  }
  text(view.ult.name, d > 0 ? 470 + slide * 0.7 : 810 - slide * 0.7, mid + 23, 64, rgb(mixColor(col, WHITE, 0.7), open),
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
  drawSide(snap, 0);
  drawSide(snap, 1);
  drawClock(snap);
  drawBanner();
}

// 有人斷線或正在倒數恢復（畫法照 scripts/ui/hold.gd）
function drawHold(snap, now) {
  const h = view.hold;
  if (!h || snap.winner !== -2) return;
  const left = Math.max(h.until - now, 0) / 1000, part = clamp(left * 1000 / Math.max(h.span, 1), 0, 1);
  const col = h.away ? "#ff5c33" : "#ffcc52";
  rect(0, 0, 1280, 720, "rgba(0,3,10,.66)");
  const names = [0, 1].filter((i) => h.away & (1 << i)).map((i) => view.names[i] || CHAR_NAMES[snap.chars[i]]);
  text(h.away === 3 ? "雙方斷線" : h.away ? "對戰暫停" : "即將繼續", 640, 214, 52, "#fff", { align: "center", italic: true, outline: 10 });
  text(h.away ? `等待 ${names.join("、")} 重新連線` : "雙方都連回來了", 640, 258, 24, "#99b9db", { align: "center", weight: 700, width: 900 });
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
    const old = p.f[i], out = { ...cur, x: lerp(old.x, cur.x, t), y: lerp(old.y, cur.y, t) };
    if (old.shot_t > 0 && cur.shot_t > 0) out.shot_x = lerp(old.shot_x, cur.shot_x, t);
    return out;
  });
  return { ...s, f };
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
  for (let i = 0; i < 2; i++) {
    view.hurt[i] = Math.max(view.hurt[i] - delta, 0);
    view.comboT[i] = Math.max(view.comboT[i] - delta, 0);
    const part = snap.f[i].hp / MAX_HP;
    view.shown[i] += clamp(part - view.shown[i], -delta * 2.4, delta * 2.4);
    view.ghost[i] = view.ghost[i] > part ? Math.max(part, view.ghost[i] - delta * 0.3) : part;
    view.hit[i] = Math.max(view.hit[i] - delta * 5, 0);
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

  const follow = Math.min(1, delta * 6), gap = Math.abs(snap.f[0].x - snap.f[1].x);
  view.zoom = lerp(view.zoom, clamp(1.45 - (gap - 200) / 900, 1, 1.45), follow);
  view.camX = lerp(view.camX, (snap.f[0].x + snap.f[1].x) / 2, follow);
  const half = 640 / view.zoom, cx = clamp(view.camX, half, 1280 - half);
  const camera = { zoom: view.zoom, x: 640 - cx * view.zoom + rand(-1, 1) * view.shake * 0.6, y: FLOOR * (1 - view.zoom) + rand(-1, 1) * view.shake * 0.6 };

  c.setTransform(camera.zoom, 0, 0, camera.zoom, camera.x, camera.y);
  drawStage(snap);
  c.globalCompositeOperation = "lighter";
  drawUnder(snap);
  c.globalCompositeOperation = "source-over";
  drawFighter(snap, 0);
  drawFighter(snap, 1);
  c.globalCompositeOperation = "lighter";
  drawMove(snap, 0);
  drawMove(snap, 1);
  drawParts();
  c.globalCompositeOperation = "source-over";
  c.setTransform(1, 0, 0, 1, 0, 0);
  drawHud(snap);
  drawHold(snap, now);
  if (view.note) label(view.note, 0, 460, 1280, 40, "#fff");
}

$("back").onclick = () => { location.hash = ""; };
window.addEventListener("hashchange", route);
route();
requestAnimationFrame(frame);
