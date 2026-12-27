// 角色動作圖：讀 assets/chars/<代號>.webp + .json 圖集，選格規則照 scripts/sprite_atlas.gd 和 scripts/arena.gd。
// 兩邊選的格子由 tests/test_web_view.js 逐格比對。換圖只要換圖集檔案，這裡不用改。
"use strict";

const ATLAS_SCALE = 2 / 3;  // 素材是遊戲內的 1.5 倍
const LAND_TIME = 0.1, TURN_TIME = 0.12;
// 圖集還沒讀完（或沒有圖集）時，單張圖要當成哪些動作
const STILL = { idle: 4, walk: 8, jump: 3, fall: 1, flip: 4, crouch: 1, turn: 2, guard: 1, block: 1,
  broken: 4, hurt: 3, knockdown: 2, lie: 1, rise: 1, win: 3 };
const STILL_PART = { src: [0, 0, 768, 768], box: [-256, -480, 512, 512], mouth: [0, -100] };
const RETRY_MS = 4000, RETRIES = 5;

const mod = (a, n) => ((a % n) + n) % n;
const smoothstep = (lo, hi, x) => {
  const t = Math.max(0, Math.min(1, (x - lo) / (hi - lo)));
  return t * t * (3 - 2 * t);
};

class Atlas {
  constructor(code) {
    this.code = code;
    this.still = true;
    this.texture = null;
    this.counts = STILL;
    this.frames = null;
    this.since = performance.now();
  }

  use(table, texture) {
    const frames = {}, counts = {};
    for (const [name, v] of Object.entries(table)) {
      frames[name] = { src: v.slice(0, 4), box: [v[4], v[5], v[2], v[3]].map((n) => n * ATLAS_SCALE), mouth: [v[6] * ATLAS_SCALE, v[7] * ATLAS_SCALE] };
      const act = name.slice(0, name.lastIndexOf("_"));
      counts[act] = (counts[act] || 0) + 1;
    }
    this.frames = frames;
    this.counts = counts;
    this.texture = texture;
    this.still = false;
  }

  async load(tries = RETRIES) {
    try {
      const response = await fetch(`/assets/${this.code}.json`);
      if (response.status === 404) return;  // 這隻沒有圖集：一直用單張圖
      if (!response.ok) throw new Error(response.status);
      const texture = new Image();
      texture.src = `/assets/${this.code}.webp`;
      const [table] = await Promise.all([response.json(), texture.decode()]);
      this.use(table, texture);
    } catch (e) {
      if (tries > 0 && atlases[this.code] === this) setTimeout(() => this.load(tries - 1), RETRY_MS);
    }
  }

  has(act) { return own(this.counts, act); }
  at(act, u) { return `${act}_${Math.max(0, Math.min(this.counts[act] - 1, Math.trunc(u * this.counts[act])))}`; }
  loop(act, t) { return `${act}_${mod(Math.floor(t), this.counts[act])}`; }
  part(name) { return this.still ? STILL_PART : this.frames[name] || this.frames.idle_0; }
}

const atlases = {};
function atlasOf(code) {
  if (!atlases[code]) {
    atlases[code] = new Atlas(code);
    atlases[code].load();
  }
  return atlases[code];
}

// 只留這一場的角色，先載好，換人時才不會等
function keepAtlases(codes) {
  for (const code of Object.keys(atlases)) if (!codes.includes(code)) delete atlases[code];
  codes.forEach(atlasOf);
}

// ---- 招式資料 ----

const moveOf = (code, id) => (own(moves, code) && own(moves[code], id) ? moves[code][id] : null);
const airborne = (mv) => mv.command.startsWith("j.");

// [0 起手｜1 判定｜2 收招, 該段進度 0～1]
function phase(f, mv) {
  const t = f.move_t;
  if (t < mv.startup) return [0, t / mv.startup];
  if (t < mv.startup + mv.active) return [1, (t - mv.startup) / mv.active];
  return [2, (t - mv.startup - mv.active) / Math.max(mv.recovery, 1)];
}

// ---- 選格：arena.gd 的 _frame()。look = {clock, endT, turn: [..], land: [..]} ----

function hop(look, i) { return mod(look.clock * 1.7 + i * 0.3, 1); }

function frameOf(snap, i, atlas, look) {
  const f = snap.f[i];
  const mv = f.move === "" ? null : moveOf(snap.chars[i], f.move);
  if (mv) {
    let ph = phase(f, mv);
    // 打擊只有三、四格，收招前段多停一下打擊的圖，才看得清楚拳腳
    if (ph[0] === 2 && /punch|kick/.test(f.move)) ph = ph[1] < 0.4 ? [1, 0.99] : [2, (ph[1] - 0.4) / 0.6];
    const act = f.move + ["_s", "_a", "_r"][ph[0]];
    if (atlas.has(act)) return atlas.at(act, ph[1]);
    return airborne(mv) ? "jump_2" : "idle_0";
  }
  switch (f.act) {
    case "walk":
      return atlas.loop("walk", look.clock * 13 * Math.sign(f.vx !== 0 ? f.vx * f.face : 1));
    case "jump":
      if (f.vx !== 0 && Math.abs(f.vy) < 1100) {  // 往前後跳：在最高點附近空翻
        const u = (f.vy + 1100) / 2200;
        return atlas.at("flip", f.vx * f.face > 0 ? u : 1 - u);
      }
      if (f.vy < -1500) return "jump_0";
      return f.vy < -500 ? "jump_1" : f.vy < 500 ? "jump_2" : "fall_0";
    case "guard":
    case "block":
      return `${f.act}_0`;
    case "broken":
      return atlas.at("broken", Math.sin(look.clock * 6) >= 0 ? 0 : 1);  // 身體往哪邊晃就用哪張（liveOf）
    case "hurt":
      return f.stun > 7 ? "hurt_0" : f.stun > 3 ? "hurt_1" : "hurt_2";
    case "knockdown":
      if (snap.winner !== -2) return look.endT < 0.1 ? "knockdown_0" : look.endT < 0.25 ? "knockdown_1" : "lie_0";
      if (f.y < 0 || f.t < 5) return "knockdown_0";
      if (f.t < 11) return "knockdown_1";
      return f.hp > 0 && f.stun < 9 ? "rise_0" : "lie_0";
    case "swap":
    case "enter": {  // 從上方落下，落地蹲一下
      const u = f.t / (SWAP_TICKS * 0.6);
      return u < 1 ? "fall_0" : u < 1.45 ? "crouch_0" : "idle_0";
    }
    case "win":
      return `win_${[0, 1, 2, 2, 2, 1][Math.trunc(hop(look, i) * 6)]}`;
  }
  if (look.turn[i] > 0) return look.turn[i] > TURN_TIME / 2 ? "turn_1" : "turn_0";
  if (look.land[i] > 0) return "crouch_0";
  return atlas.loop("idle", look.clock * 5 + i * 2);
}

// 圖以外的位移：落下、勝利跳、受擊抖動。沒有動作圖時才用整張圖傾斜代替（arena.gd 的 _pose()）
function poseOf(snap, i, atlas, look, drawn) {
  const f = snap.f[i], d = f.face, clock = look.clock;
  const o = { x: 0, y: 0, sx: 1, sy: 1, rot: 0, pivot: 0, lean: 0 };
  if (f.act === "hurt") o.x = Math.sin(f.t * 2.6) * 7 * clamp(1 - f.t / 18, 0, 1);
  else if (f.act === "knockdown") {
    if (snap.winner !== -2) o.y = -f.y * clamp(look.endT * 4, 0, 1);
  } else if (f.act === "swap" || f.act === "enter") {
    const k = clamp(f.t / (SWAP_TICKS * 0.6), 0, 1);
    o.y = -300 * (1 - k * k);
  } else if (f.act === "win") o.y = -Math.sin(clamp((hop(look, i) - 0.16) / 0.68, 0, 1) * Math.PI) * 46;
  if (atlas.still) {
    if (f.act === "walk") o.y = -Math.abs(Math.sin(clock * 13)) * 10;
    else if (f.act === "knockdown") {
      const k = clamp(snap.winner !== -2 ? look.endT * 4 : f.t / 12, 0, 1);
      o.rot = -d * 1.45 * k; o.pivot = 60 * k; o.y -= 30 * k;
    } else if (f.act === "guard" || f.act === "block") { o.sx = 1.06; o.sy = 0.93; }
    else if (f.act === "hurt" || f.act === "broken") o.rot = -d * 0.18;
  } else liveOf(snap, i, look, o);
  const mv = f.move === "" || drawn ? null : moveOf(snap.chars[i], f.move);
  if (!mv) return o;
  const ph = phase(f, mv);
  const wind = ph[0] === 0 ? ph[1] : 0, go = ph[0] === 1 ? 1 : ph[0] === 2 ? 1 - ph[1] : 0;
  const power = ["punch3", "kick2", "sk1", "sk2", "ult"].includes(f.move) ? 1.6 : 1;
  const kick = mv.command.endsWith("K");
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
  } else if (airborne(mv)) o.rot = d * (kick ? -0.5 : 0.3) * Math.max(go, wind);
  return o;
}

// 一張圖停很久時身體繼續動：腳不動，上半身前後傾、壓扁拉長（arena.gd 的 _live()）
function liveOf(snap, i, look, o) {
  const f = snap.f[i], clock = look.clock, mv = f.move === "" ? null : moveOf(snap.chars[i], f.move);
  let lean = 0, tall = 0;
  if (mv) {
    const power = ["ult", "sk1", "sk2", "kick2", "punch3"].includes(f.move) ? 1 : 0.75;
    if (f.move_t < mv.startup) {
      const left = 1 - f.move_t / mv.startup, u = 1 - left * left;
      lean = -0.24 * power * u;
      tall = -0.13 * power * u;
      if (mv.startup > 14) lean += 0.02 * Math.sin(f.move_t * 1.9) * u;
    } else {
      const since = f.move_t - mv.startup, back = 1 - smoothstep(0, 1, since / (mv.active + mv.recovery));
      lean = 0.27 * power * back * (0.75 + 0.25 * Math.cos(since * 0.55) * Math.exp(-since * 0.1));
      tall = 0.13 * power * Math.cos(since * 0.5) * Math.exp(-since * 0.14);
      if (mv.active > 14) lean += 0.05 * Math.sin(since * 0.45) * back;
    }
  } else if (f.act === "walk") {
    lean = 0.08 * Math.sign(f.vx * f.face);
    tall = 0.03 * Math.sin((clock * 13 * Math.PI) / 2);
  } else if (f.act === "jump") tall = 0.13 * clamp((Math.abs(f.vy) - 700) / 1000, 0, 1);
  else if (f.act === "hurt") {
    lean = -0.34 * Math.exp(-f.t * 0.13);
    tall = -0.12 * Math.exp(-f.t * 0.13) * Math.cos(f.t * 0.6);
  } else if (f.act === "block") {
    lean = -0.14 * Math.exp(-f.t * 0.2);
    tall = -0.09 * Math.exp(-f.t * 0.2);
  } else if (f.act === "broken") {
    lean = 0.16 * Math.sin(clock * 6);
    tall = 0.03 * Math.sin(clock * 12);
  } else if (f.act === "win") tall = 0.05 * Math.sin(hop(look, i) * TAU);
  else if (f.act === "idle") {
    lean = 0.015 * Math.sin(clock * 2.5 + i);
    tall = look.land[i] > 0 ? (-0.18 * look.land[i]) / LAND_TIME : 0.025 * Math.sin(clock * 5 + i);
  }
  o.lean = lean;
  o.sx = 1 - tall * 0.8;
  o.sy = 1 + tall;
}

// 嘴巴相對腳底的位置（正 x = 面對的方向），跟著身體動
function mouthOf(snap, i, look) {
  const atlas = atlasOf(snap.chars[i]), o = poseOf(snap, i, atlas, look, true), at = atlas.part(frameOf(snap, i, atlas, look)).mouth;
  return [at[0] * o.sx - o.lean * at[1] * o.sy, at[1] * o.sy];
}

// ---- 畫角色 ----

let brush = null;
// 整張圖乘上顏色（可以大於 1，和 Godot 的 modulate 一樣）。不用 ctx.filter：Safari 沒有
function tinted(texture, src, tint) {
  brush = brush || document.createElement("canvas");
  const w = Math.ceil(src[2]), h = Math.ceil(src[3]);
  if (brush.width < w || brush.height < h) {
    brush.width = Math.max(brush.width, w);
    brush.height = Math.max(brush.height, h);
  }
  const g = brush.getContext("2d");
  const stamp = () => g.drawImage(texture, ...src, 0, 0, w, h);
  const wash = (mode, value) => {
    const rgbs = tint.map(value);
    if (rgbs.every((v) => v === (mode === "multiply" ? 255 : 0))) return;
    g.globalCompositeOperation = mode;
    g.fillStyle = `rgb(${rgbs.join(",")})`;
    g.fillRect(0, 0, w, h);
  };
  g.globalCompositeOperation = "source-over";
  g.clearRect(0, 0, brush.width, brush.height);
  for (let k = 0; k < 3; k++) stamp();  // 疊幾次讓半透明的邊緣變實，上色才不會多一圈底色
  wash("multiply", (v) => Math.round(Math.min(v, 1) * 255));
  wash("color-dodge", (v) => Math.round(v > 1 ? (1 - 1 / v) * 255 : 0));
  g.globalCompositeOperation = "destination-in";
  stamp();
  return [brush, 0, 0, w, h];
}

// 道具的輪廓光：角色圖的形狀填成單一顏色，往八個方向各偏一點。同一格動作只算一次，換格才重畫
const edges = [];
function edgeOf(i, key, texture, src, col, width) {
  const m = Math.ceil(width) + 1, w = Math.ceil(src[2]), h = Math.ceil(src[3]);
  const e = edges[i] || (edges[i] = { key: "", canvas: document.createElement("canvas"), m: 0 });
  if (e.key === key) return e;
  e.key = key;
  e.m = m;
  e.canvas.width = w + m * 2;  // 設大小會順便清空
  e.canvas.height = h + m * 2;
  const g = e.canvas.getContext("2d");
  for (let k = 0; k < 8; k++) g.drawImage(texture, ...src, m + Math.cos((k * TAU) / 8) * width, m + Math.sin((k * TAU) / 8) * width, w, h);
  g.globalCompositeOperation = "source-in";
  g.fillStyle = rgb(col);
  g.fillRect(0, 0, e.canvas.width, e.canvas.height);
  return e;
}

// 倒下的人站的位置：畫面左右兩邊；鏡頭拉近時也留在畫面裡（arena.gd 的 _bench）
const benchAt = (f, cam) => [((f.x < 640 ? 70 : 1210) - cam.x) / cam.zoom, (400 - cam.y) / cam.zoom];

function drawFighter(snap, i, look, hurt) {
  const f = snap.f[i], code = snap.chars[i], atlas = atlasOf(code), d = f.face;
  let texture = atlas.texture;
  if (atlas.still) {
    // 圖集通常已在瀏覽器快取裡，很快就好；等超過一下才去下載單張圖
    if (performance.now() - atlas.since < 250) return;
    texture = image(`${code}_side.png`);
    if (!texture.complete || !texture.naturalWidth) return;
  }
  const name = frameOf(snap, i, atlas, look), part = atlas.part(name);
  const o = poseOf(snap, i, atlas, look, f.move !== "" && name.startsWith(`${f.move}_`));
  const mv = f.move === "" ? null : moveOf(code, f.move);
  const flip = f.act === "win" ? 1 : d, y = FLOOR + f.y - o.pivot + o.y;
  let alpha = f.act === "enter" ? 0.55 + 0.45 * (Math.trunc(look.clock * 14) % 2) : 1;  // 自動進場中打不到：閃爍
  if (mv) alpha *= bodyAlpha(code, f.move, phase(f, mv));
  let tint = hurt > 0 ? [2.2, 0.9, 0.9] : f.meter >= MAX_METER ? [1.12, 1.12, 1.18] : [1, 1, 1];
  if (f.slow > 0) tint = tint.map((v, k) => v * [0.62, 0.9, 0.55][k]);
  if (f.frozen > 0) tint = tint.map((v, k) => v * [0.55, 0.7, 1.5][k]);
  if (f.safe > 0 && f.act !== "knockdown") alpha *= 0.6 + 0.4 * (Math.trunc(look.clock * 14) % 2);  // 起身保護中打不到：閃爍
  let foot = [f.x + o.x, y];
  if (f.act === "out") {
    foot = benchAt(f, look.camera);
    o.sx = o.sy = 0.6 / look.camera.zoom;
    tint = [0.5, 0.55, 0.7];
    alpha = 0.85;
  }
  const place = (dx, a, paint) => {
    c.save();
    c.translate(foot[0] + dx, foot[1]);
    c.rotate(o.rot);
    c.transform(1, 0, -o.lean * d, 1, 0, 0);
    c.scale(o.sx * flip, o.sy);
    c.globalAlpha = clamp(a, 0, 1);
    paint();
    c.restore();
  };
  const [bx, by, bw, bh] = [part.box[0], part.box[1] + o.pivot, part.box[2], part.box[3]];
  const draw = (dx, a, colour) => {
    const from = colour.some((v) => v !== 1) ? tinted(texture, part.src, colour) : [texture, ...part.src];
    place(dx, a, () => c.drawImage(...from, bx, by, bw, bh));
  };
  if (["sk1", "ult", "sk2"].includes(f.move)) {  // 殘影
    for (const k of [2, 1]) draw(-d * 30 * k, (0.1 * alpha) / k, COLORS[code].map((v) => v / 255));
  }
  const glowing = alpha * auraAlpha(f);
  if (glowing > 0) {  // 畫在角色本身下面，只露出邊
    const e = edgeOf(i, [code, atlas.still, name, f.buff].join(), texture, part.src, EDGE[f.buff], EDGE_WIDTH / ATLAS_SCALE), m = e.m * ATLAS_SCALE;
    place(0, glowing, () => c.drawImage(e.canvas, bx - m, by - m, bw + m * 2, bh + m * 2));
  }
  draw(0, alpha, tint);
}
