// 招式特效：scripts/arena.gd 的 _draw_tongues()／_draw_over() 和 scripts/move_fx.gd 的 JS 版。
// 範圍一律取自招式資料的 hitbox。改那兩個檔案的外觀時要一起改這裡。
"use strict";

const GOO = [237, 158, 20], GOO_DARK = [158, 92, 13], STINK = [158, 199, 51], BEAN = [250, 204, 71], LEAF = [92, 199, 77];
const LASER = [115, 255, 128], FIRE = [255, 115, 31], SOIL = [89, 61, 36];
const ICE = [69, 230, 255];
const OWN_FX = ["ba", "shi", "gema", "dou"];  // 有專屬特效的角色
// 揮拳那格拳頭前緣的位置（相對腳底，面向右）；沒寫的角色用判定框前端
const FIST = { wa: [118, -153], xiao: [106, -68], shu: [106, -76], dan: [116, -96] };

const noise = (k) => mod(Math.sin(k * 127.1) * 43758.5, 1);  // 固定的假亂數，同一顆粒子每格位置一致
const darker = (col, k) => col.map((v) => Math.round(v * (1 - k)));
const polar = (angle, r = 1) => [Math.cos(angle) * r, Math.sin(angle) * r];

function within(x, y, sx, sy, fn, rot = 0) {
  c.save();
  c.translate(x, y);
  if (rot) c.rotate(rot);
  c.scale(sx, sy);
  fn();
  c.restore();
}

function strokePath(points, style, width) {
  path(points);
  c.strokeStyle = style;
  c.lineWidth = width;
  c.stroke();
}

const sweepArc = (x, y, r, a, b, style, width) => arc(x, y, r, Math.min(a, b), Math.max(a, b), style, width);
const ellipse = (x, y, rx, ry, style) => within(x, y, 1, ry / rx, () => circle(0, 0, rx, style));
const groundRing = (x, y, r, style, width = 4) => within(x, y, 1, 0.22, () => arc(0, 0, Math.max(r, 1), 0, TAU, style, width));

// ---- arena.gd 的共用零件 ----

// 柔邊光束：中間最亮，往兩側淡掉；w0、w1 是兩端的半寬
function beam(from, to, w0, w1, col, a) {
  const dx = to[0] - from[0], dy = to[1] - from[1], len = Math.hypot(dx, dy), w = Math.max(w0, w1);
  if (len < 2 || w <= 0 || a <= 0) return;
  const nx = -dy / len, ny = dx / len;
  const g = c.createLinearGradient(from[0] - nx * w, from[1] - ny * w, from[0] + nx * w, from[1] + ny * w);
  g.addColorStop(0, rgb(col, 0));
  g.addColorStop(0.5, rgb(col, 0.85 * a));
  g.addColorStop(1, rgb(col, 0));
  poly([[from[0] + nx * w0, from[1] + ny * w0], [to[0] + nx * w1, to[1] + ny * w1],
    [to[0] - nx * w1, to[1] - ny * w1], [from[0] - nx * w0, from[1] - ny * w0]], g);
}

// 月牙刀光：兩端尖、中間厚，外緣最亮
function slash(x, y, r, d, thick, col, a, half = 0.95) {
  const turn = d > 0 ? 0 : Math.PI;
  for (const [size, colour, alpha] of [[1, col, 0.8], [0.4, WHITE, 1]]) {
    const outer = [], inner = [], deep = Math.max(thick * size, 0.4);
    for (let k = 0; k <= 16; k++) {
      const u = k / 16, v = polar(turn + lerp(-half, half, u)), ri = r - Math.max(thick * size * Math.sin(u * Math.PI), 0.4);
      outer.push([x + v[0] * r, y + v[1] * r]);
      inner.unshift([x + v[0] * ri, y + v[1] * ri]);
    }
    const g = c.createRadialGradient(x, y, Math.max(r - deep, 0), x, y, Math.max(r, 0.1));
    g.addColorStop(0, rgb(colour, 0));
    g.addColorStop(1, rgb(colour, a * alpha));
    poly(outer.concat(inner), g);
  }
}

// 拳的前端：弧形衝擊波
function impactHead(x, y, d, size, col, a) {
  glow(x - d * size * 0.4, y, size * 1.7, size * 1.5, col, a);
  glow(x - d * size * 0.3, y, size * 0.8, size * 0.8, WHITE, a);
  slash(x - d * size * 1.1, y, size * 1.3, d, size * 0.45, col, a, 1.15);
}

// 動作後面的速度線：細、短，不蓋住角色
function speedLines(from, to, spread, col, a) {
  for (let k = 0; k < 3; k++) {
    const y = (k - 1) * spread, u = 0.35 + 0.12 * Math.abs(k - 1);
    line(lerp(from[0], to[0], u), lerp(from[1], to[1], u) + y, to[0], to[1] + y * 0.6, rgb(mixColor(col, WHITE, 0.5), a * (k === 1 ? 0.8 : 0.45)), 2);
  }
}

// 貼地的招：地面震波，寬度就是判定框
function quake(f, mv, ph, col, clock) {
  if (ph[0] !== 1 || f.move === "ult") return;
  const box = reachBox(mv.hitbox, f.buff), half = box[2] / 2;
  within(f.x + f.face * (box[0] + half), FLOOR, 1, 0.2, () => {
    for (let k = 0; k < 3; k++) {
      const u = (clock * 3 + k / 3) % 1;
      arc(0, 0, half * u, 0, TAU, rgb(col, 1 - u), 14);
    }
  });
}

// 小奶蛙震波：氣浪貼地往左右兩側推，推到底就是判定框的邊
function shockwave(box, x, reach, col, a, clock) {
  const white = mixColor(col, WHITE, 0.6), floor = box.y + box.h;
  within(x, floor, 1, 0.13, () => {
    for (let k = 0; k < 3; k++) arc(0, 0, box.w * 0.5 * reach * (1 - k * 0.24), 0, TAU, rgb(k === 0 ? white : col, (0.7 - k * 0.2) * a), 12 - k * 3);
  });
  for (const side of [-1, 1]) {
    const edge = side > 0 ? box.x + box.w : box.x, front = lerp(x, edge, reach);
    beam([x, floor - 7], [front, floor - 7], 5, 13, col, 0.7 * a);
    for (let k = 0; k < 8; k++) {  // 氣柱：越外側越高，浪頭剛到時最亮
      const u = ((k + 1) / 8) * 0.95;
      if (u > reach) break;
      const fresh = clamp(1 - (reach - u) * 1.3, 0.35, 1);
      const h = box.h * (0.4 + 0.55 * u) * (0.82 + 0.18 * Math.sin(clock * 34 + k * 2.1));
      const base = [lerp(x, edge, u) - side * 10, floor], top = [base[0] + side * 10, floor - h];
      beam(base, top, 20, 3, col, 0.85 * a * fresh);
      beam(base, [lerp(base[0], top[0], 0.75), lerp(base[1], top[1], 0.75)], 8, 1, white, 0.8 * a * fresh);
    }
    glow(front - side * 14, floor - 22, 34, 44, white, 0.7 * a);
    for (let k = 0; k < 6; k++) {  // 震起來的碎屑
      const u = 0.25 + 0.7 * noise(k + 11);
      if (u < reach) circle(lerp(x, edge, u), floor - box.h * (0.35 + 0.55 * noise(k + 3)), 1.8 + 2 * noise(k), rgb(white, 0.8 * a));
    }
  }
}

// 奶蛋大爆發：從身體往外炸開，外緣貼著判定框（四角磨圓）
function blast(box, heart, reach, col, a, clock) {
  const white = mixColor(col, WHITE, 0.7), mid = [box.x + box.w / 2, box.y + box.h / 2], half = [box.w / 2, box.h / 2];
  const rim = [], seen = [];  // 判定框的後緣在身體裡面：貼著身體的那段不畫
  for (let k = 0; k < 73; k++) {
    const v = polar((k * TAU) / 72), wave = 0.97 + 0.03 * Math.sin(((k * TAU) / 72) * 9 + clock * 20);
    const p = [0, 1].map((n) => lerp(heart[n], mid[n] + half[n] * wave * Math.sign(v[n]) * Math.pow(Math.abs(v[n]), 0.72), reach));
    rim.push(p);
    seen.push(smoothstep(0.95, 1.35, Math.hypot((p[0] - heart[0]) / 92, (p[1] - heart[1]) / 104)));
  }
  const toward = (p, u) => [lerp(heart[0], p[0], u), lerp(heart[1], p[1], u)];
  for (let k = 0; k < 72; k++) {  // 火球：靠身體的地方透明，角色才看得清楚
    const s = (seen[k] + seen[k + 1]) / 2, [p, q] = [rim[k], rim[k + 1]];
    // 漸層方向垂直於這一段外緣，相鄰兩段才接得起來，不會有鋸齒
    const nx = q[1] - p[1], ny = p[0] - q[0], far = ((p[0] - heart[0]) * nx + (p[1] - heart[1]) * ny) / (nx * nx + ny * ny || 1);
    if (s <= 0 || Math.abs(far) * Math.hypot(nx, ny) < 1) continue;
    const g = c.createLinearGradient(heart[0], heart[1], heart[0] + nx * far, heart[1] + ny * far);
    for (const [at, colour, alpha] of [[0.35, FIRE, 0], [0.7, FIRE, 0.6], [0.9, col, 0.8], [0.96, white, 0.8], [1, col, 0]]) g.addColorStop(at, rgb(colour, alpha * a * s));
    poly([toward(rim[k], 0.35), toward(rim[k + 1], 0.35), rim[k + 1], rim[k]], g);
  }
  for (let k = 0; k < 20; k++) {  // 放射的光芒：細、長短不一
    const n = Math.trunc(k * 3.6 + 2 * noise(k)) % 72;
    beam(toward(rim[n], 0.3), toward(rim[n], 0.7 + 0.24 * noise(k + 7)), 0.5, 4 + 5 * noise(k + 15), white, 0.55 * a * seen[n]);
  }
  for (let k = 0; k < 12; k++) {  // 外緣翻滾的火團
    const n = (k * 6 + 3) % 72, at = toward(rim[n], 0.82), size = (20 + 16 * noise(k + 40)) * (0.6 + 0.4 * reach);
    glow(at[0], at[1], size, size, mixColor(FIRE, col, noise(k + 2)), 0.75 * a * seen[n]);
  }
  if (reach < 0.8) glow(heart[0], heart[1], half[0] * 1.1, half[1] * 1.1, white, 0.8 * (1 - reach));
}

// 奶蛙的舌頭：從嘴巴伸到判定框前端
function tongue(f, mv, mouth) {
  const ph = phase(f, mv), box = reachBox(mv.hitbox, f.buff);
  const out = ph[0] === 1 ? Math.min(1, 0.5 + ph[1] * 2) : ph[0] === 2 ? 1 - ph[1] * 3 : 0;
  if (out <= 0) return;
  let tipY = FLOOR + f.y + box[1] + box[3] / 2, bend = -40;
  if (f.move === "ult") {  // 橫掃：由上往下甩
    tipY += lerp(-box[3], box[3], ph[0] === 1 ? ph[1] : 1) * 0.5;
    bend = -90;
  }
  const tip = [lerp(mouth[0], f.x + f.face * (box[0] + box[2]), out), lerp(mouth[1], tipY, out)];
  const top = [], low = [], mid = [];
  for (let k = 0; k <= 16; k++) {
    const u = k / 16, half = k === 16 ? 6 : lerp(8, 5.5, u) + 7 * smoothstep(0.82, 0.97, u);
    const p = [lerp(mouth[0], tip[0], u), lerp(mouth[1], tip[1], u) + bend * out * Math.sin(u * Math.PI) * (1 - u)];
    mid.push(p);
    top.push([p[0], p[1] - half]);
    low.unshift([p[0], p[1] + half]);
  }
  poly(top.concat(low), rgb([230, 107, 122]));
  circle(tip[0], tip[1], 9, rgb([230, 107, 122]));
  strokePath(mid, rgb([255, 173, 179], 0.8), 3);
}

// ---- 角色本身的透明度：瞬步消失再出現 ----

function bodyAlpha(code, move, ph) {
  if (code !== "gema" || move !== "sk1") return 1;
  return ph[0] === 0 ? 1 - smoothstep(0.6, 0.95, ph[1]) : ph[0] === 1 ? smoothstep(0, 0.7, ph[1]) : 1;
}

// ---- 專屬特效（move_fx.gd） ----

function shotInfo(snap, i, look) {
  const f = snap.f[i], o = snap.f[snap.f.length > 2 ? f.foe : 1 - i], code = snap.chars[i], mv = moveOf(code, f.move), b = reachBox(mv.hitbox, f.buff);
  const [part, u] = phase(f, mv), d = f.face, foot = [f.x, FLOOR + f.y], aim = f.aim / 100;
  const atlas = atlasOf(code), mouth = atlas.part(frameOf(snap, i, atlas, look)).mouth;
  const x = mv.at_foe ? aim : f.x + d * (mv.sweep || 0) * Math.max(0, f.move_t - mv.startup);
  const box = { x: x + (d > 0 ? b[0] : -b[0] - b[2]), y: foot[1] + b[1], w: b[2], h: b[3] };
  return {
    code, move: f.move, part, u, d, foot, box, aim, t: look.clock, col: COLORS[code], held: o.frozen > 0,
    a: part === 1 ? 1 : Math.max(0, 1 - u * 2.5), foe: [o.x, FLOOR + o.y], mouth: [foot[0] + mouth[0] * d, foot[1] + mouth[1]],
    front: (k = 1) => [box.x + box.w * (d > 0 ? k : 1 - k), box.y + box.h / 2],  // 判定框由近到遠
  };
}

// 發光的部分（加色混合）；表裡沒有的招用共用的拳腳特效
const GLOWS = {
  "ba kick"(s, white) {  // 重踏：腳下一圈裂震
    if (s.part === 0) return;
    const x = s.front(0.5)[0];
    groundRing(x, FLOOR, s.box.w * (0.3 + 0.3 * (s.part === 1 ? s.u : 1)), rgb(s.col, 0.8 * s.a));
    for (let k = 0; k < 5; k++) {
      const at = x + (k - 2) * s.box.w * 0.17;
      line(at, FLOOR, at + (k - 2) * 5, FLOOR - 12 - 14 * noise(k), rgb(white, 0.7 * s.a), 3);
    }
  },
  "ba shot"(s, white) {  // 霸氣吼：錐形聲波，一圈圈往前擴
    if (s.part === 0) return glow(s.mouth[0], s.mouth[1], 26 * s.u, 26 * s.u, s.col, 0.5 * s.u);
    const reach = Math.abs(s.front()[0] - s.mouth[0]), half = Math.atan2(s.box.h * 0.5, reach), mid = s.d > 0 ? 0 : Math.PI;
    for (let k = 0; k < 4; k++) {
      const u = mod(s.t * 3.2 + k / 4, 1);
      arc(s.mouth[0], s.mouth[1], reach * (0.2 + 0.8 * u), mid - half, mid + half, rgb(white, (1 - u) * 0.75 * s.a), 5 - 3 * u);
    }
  },
  "ba sk1"(s, white) {  // 熊抱：兩道弧往內夾
    if (!(s.part === 1 || (s.part === 2 && s.u < 0.4))) return;
    const at = s.front(0.65), r = s.box.h * (0.42 - 0.12 * (s.part === 1 ? s.u : 1));
    for (const side of [0, Math.PI]) arc(at[0], at[1], r, side - 0.7, side + 0.7, rgb(white, 0.6 * s.a), 5);
  },
  "ba sk2"(s, white) {  // 架式：身邊一層緩慢旋轉的護身光
    const a = s.part === 0 ? s.u : s.a;
    within(s.foot[0], s.foot[1] - 112, 0.78, 1, () => {
      for (let k = 0; k < 3; k++) {
        const from = s.t * 1.5 + (k * TAU) / 3;
        arc(0, 0, 134, from, from + 1.5, rgb(s.col, 0.65 * a), 4);
      }
      arc(0, 0, 126, 0, TAU, rgb(white, 0.22 * a), 2);
    });
  },
  "ba ult"(s, white) {  // 起跳時地上先出現落點，砸下後往兩側擴散
    const x = s.part === 0 ? s.aim : s.box.x + s.box.w / 2, wide = s.box.w * 0.5;
    if (s.part === 0) {
      groundRing(x, FLOOR, wide * (1 - 0.4 * s.u), rgb(s.col, 0.7 * s.u));
      groundRing(x, FLOOR, wide * 0.3, rgb(white, 0.6 * s.u), 3);
      return;
    }
    const u = s.part === 1 ? s.u : 1;
    for (let k = 0; k < 3; k++) groundRing(x, FLOOR, wide * clamp(u * 1.3 - k * 0.18, 0.05, 1), rgb(k === 0 ? white : s.col, 0.8 * s.a), 6 - k * 1.5);
    for (let k = 0; k < 10; k++) {
      const at = lerp(-1, 1, k / 9), h = (26 + 40 * noise(k)) * Math.sin(Math.min(u * 1.4, 1) * Math.PI * 0.8);
      line(x + at * wide * u, FLOOR, x + at * wide * (u + 0.06), FLOOR - h, rgb(white, 0.6 * s.a), 3);
    }
  },
  "gema punch"(s, white) {  // 冷面掌：小而硬的裂紋，表示削格擋
    if (s.part === 0) return;
    const at = s.front(0.8);
    impactHead(at[0], at[1], s.d, 9, s.col, 0.5 * s.a);
    for (let k = 0; k < 5; k++) {
      const angle = (k - 2) * 0.55 + (s.d > 0 ? 0 : Math.PI);
      strokePath([polar(angle, 8), polar(angle + 0.25, 19), polar(angle, 31)].map((v) => [at[0] + v[0], at[1] + v[1]]), rgb(white, 0.8 * s.a), 2);
    }
  },
  "gema kick"(s, white) {  // 迴旋踢：判定前後半各一道弧
    if (s.part === 0) return;
    const second = s.part === 2 || s.u >= 0.5, r = s.box.h * 0.7, far = s.front(), near = s.front(0.8);
    slash(far[0] - s.d * r, far[1] + (second ? 8 : -8), r, s.d, 9, s.col, 0.7 * s.a, 0.8);
    if (second) slash(near[0] - s.d * r, near[1] - 14, r * 0.9, s.d, 6, white, 0.45 * s.a, 0.7);
  },
  "gema shot"(s) {  // 凝視光束：起手眼睛聚光，判定瞬間一條細線，在對手身上剛好穿過判定框
    const eye = [s.mouth[0] - s.d * 16, s.mouth[1] - 26];
    if (s.part === 0) {
      const k = s.u * s.u;
      glow(eye[0], eye[1], 44 * k, 12 * k, LASER, k);
      glow(eye[0], eye[1], 10 * k, 26 * k, LASER, 0.8 * k);
      return;
    }
    const reach = Math.abs(s.front()[0] - eye[0]), to = (s.foe[0] - eye[0]) * s.d;
    const aim = [eye[0] + s.d * (to > 0 ? clamp(to, 60, reach) : reach), s.box.y + s.box.h / 2];
    const far = Math.min(reach / Math.abs(aim[0] - eye[0]), (FLOOR - eye[1]) / Math.max(aim[1] - eye[1], 1));
    const tip = [eye[0] + (aim[0] - eye[0]) * far, eye[1] + (aim[1] - eye[1]) * far];
    beam(eye, tip, 8 * s.a, 11 * s.a, LASER, 0.9 * s.a);
    beam(eye, tip, 2.5, 3, WHITE, s.a);
    glow(eye[0], eye[1], 34, 22, LASER, 0.9 * s.a);
  },
  "gema sk1"(s, white) {  // 瞬步：消失與現身處各留幾條直的殘線
    const show = s.part === 0 ? smoothstep(0.55, 0.9, s.u) : s.a;
    for (let k = 0; k < 7; k++) {
      const x = s.foot[0] + (k - 3) * 22;
      line(x, s.foot[1] - 20 - 50 * noise(k), x, s.foot[1] - 120 - 70 * noise(k + 3), rgb(white, 0.5 * show), 2.5);
    }
  },
  "gema sk2"(s) {  // 蓄氣：細線往身體上升
    const a = s.part === 0 ? s.u : s.a;
    groundRing(s.foot[0], FLOOR, 92 + 6 * Math.sin(s.t * 8), rgb(ICE, 0.6 * a));
    for (let k = 0; k < 10; k++) {
      const u = mod(s.t * 1.3 + noise(k), 1), x = s.foot[0] + (noise(k + 20) - 0.5) * 230 * (1 - 0.5 * u), y = s.foot[1] - 210 * u;
      line(x, y, x, y - 22, rgb(ICE, Math.sin(u * Math.PI) * 0.8 * a), 3);
    }
  },
  "gema ult"(s, white) {  // 時間凝結：定住對手時身後一面停住的鐘，追打時加短刀光；沒打中只有掌前的光
    if (!s.held) {
      const at = s.front(0.6);
      if (s.part < 2) impactHead(at[0], at[1], s.d, 14, ICE, 0.8 * (s.part === 0 ? s.u : 1));
      return;
    }
    const x = s.foe[0], y = s.foe[1] - 100;
    arc(x, y, 104, 0, TAU, rgb(ICE, 0.7), 3);
    for (let k = 0; k < 12; k++) {
      const v = polar((k * TAU) / 12), from = k % 3 === 0 ? 88 : 95;
      line(x + v[0] * from, y + v[1] * from, x + v[0] * 101, y + v[1] * 101, rgb(WHITE, 0.8), 3);
    }
    for (const v of [[0, -74], [44, 26]]) line(x, y, x + v[0], y + v[1], rgb(white, 0.55), 4);
    if (s.part === 1) slash(x - s.d * 46, s.foe[1] - 70 - 46 * noise(Math.trunc(s.u * 5)), 56, s.d, 12, s.col, 1 - mod(s.u * 5, 1));
  },
  "dou punch"(s) {  // 豆拳：三下各一個小光點，高低錯開
    if (s.part === 0) return;
    const n = s.part === 1 ? Math.min(Math.trunc(s.u * 3), 2) : 2, at = s.front(0.85);
    impactHead(at[0], at[1] + [-10, 12, 0][n], s.d, 8, s.col, 0.7 * s.a);
  },
  "dou kick"(s, white) {  // 翻滾踢：繞身體半圈
    if (s.part === 0) return;
    const turn = -2.4 * (s.part === 1 ? s.u : 1), y = s.foot[1] - 92, from = s.d > 0 ? 0.5 + turn : Math.PI - 0.5 - turn;
    sweepArc(s.foot[0], y, 104, from, from + s.d * 1.3, rgb(s.col, 0.65 * s.a), 6);
    sweepArc(s.foot[0], y, 104, from, from + s.d * 0.8, rgb(white, 0.7 * s.a), 2.5);
  },
  "dou sk1"(s) {  // 彈彈豆：身後的彈跳軌跡
    if (s.part === 0) return;
    for (let k = 0; k < 9; k++) {
      circle(s.foot[0] - s.d * (74 + k * 17), FLOOR - 18 - Math.abs(Math.sin(k * 0.62 + s.t * 9)) * 74, 6 - k * 0.5, rgb(s.col, (0.7 - k * 0.07) * s.a));
    }
  },
};
// 都是實體的東西，畫在 SOLIDS，不加共用特效
for (const key of ["shi ult", "shi shot", "shi sk1", "shi sk2", "shi kick", "dou shot", "dou sk2", "dou ult"]) GLOWS[key] = () => {};

function goo(s) {  // 甩出去的黏液
  if (s.part === 0) return;
  const at = s.front(0.7);
  for (let k = 0; k < 6; k++) {
    const u = (s.part === 1 ? s.u : 1 + s.u) * 0.5;
    blob(at[0] + s.d * (10 + 60 * noise(k)) * u, at[1] + (noise(k + 9) - 0.6) * 90 * u + 60 * u * u, 4 + 4 * noise(k + 5), s.a);
  }
}

// 不發光的部分（泥、豆、藤蔓），蓋在角色上
const SOLIDS = {
  "shi punch": goo,
  "shi punch2": goo,
  "shi kick"(s) {  // 滑過的地上一道黏液
    if (s.part === 0) return;
    for (let k = 0; k < 5; k++) ellipse(s.foot[0] - s.d * (60 + k * 28), FLOOR - 1, 24 - k * 3, 5, rgb(GOO, (0.75 - k * 0.12) * s.a));
  },
  "shi sk1"(s) {  // 臭氣罩：判定框多大霧就多大
    const show = s.part === 0 ? s.u : s.a, x = s.box.x + s.box.w / 2, y = s.box.y + s.box.h / 2, rx = s.box.w / 2, ry = s.box.h / 2;
    for (let k = 0; k < 16; k++) {
      const w = (k * TAU) / 16 + s.t * 1.4, ring = 0.72 + 0.2 * Math.sin(k * 2.3 + s.t * 3);
      circle(x + Math.cos(w) * rx * ring, y + Math.sin(w) * ry * ring, (15 + 11 * noise(k)) * (0.5 + 0.5 * show), rgb(STINK, 0.2 * show));
    }
    for (let k = 0; k < 3; k++) {  // 往上飄的三條臭味線
      const points = [];
      for (let j = 0; j < 12; j++) points.push([x + (k - 1) * rx * 0.6 + Math.sin(j * 0.8 + s.t * 7 + k) * 7, y - ry * 0.35 - j * 8]);
      strokePath(points, rgb(mixColor(STINK, WHITE, 0.25), 0.7 * show), 4);
    }
  },
  "shi sk2"(s) {  // 潛行：地上一灘，冒泡
    const size = s.part === 0 ? smoothstep(0.3, 1, s.u) : s.part === 2 ? 1 - smoothstep(0.2, 0.9, s.u) : 1;
    if (size > 0.02) puddle(s.foot[0], FLOOR, 96 * size, s.t, 1);
  },
  "shi ult"(s) {  // 大臭浪：前緣就是判定框前緣
    const h = 230;
    if (s.part === 1) {
      const x = s.front()[0];
      for (let k = 0; k < 12; k++) {
        const up = h + (s.box.h - h) * mod(noise(k) + s.t * 0.9, 1);
        blob(x - s.d * s.box.w * noise(k + 30), FLOOR - up, 4 + 5 * noise(k + 5), 0.9);
      }
      wave(x - s.d * h * 0.38, FLOOR, h, s.d, s.t, Math.min(1, (1 - s.u) * 5));
    } else if (s.part === 0 && s.u > 0.6) wave(s.front(0)[0], FLOOR, h * (s.u - 0.6) * 1.5, s.d, s.t, 1);
  },
  "dou sk2"(s) {  // 發芽：判定前地面鼓起，判定時藤蔓從出招當下對手的腳下竄出
    const x = s.box.x + s.box.w / 2;
    if (s.part === 0) {
      ellipse(x, FLOOR, 46 * s.u + 1, 9 * s.u + 1, rgb(SOIL, 0.9));
      if (s.u > 0.5) for (const lean of [-0.5, 0.5]) leaf(x, FLOOR - 6, -Math.PI / 2 + lean, 20 * (s.u - 0.5) * 2);
      return;
    }
    vine(x, FLOOR, (FLOOR - s.box.y) * (s.part === 1 ? Math.min(1, 0.4 + s.u * 1.6) : 1 - smoothstep(0.2, 0.7, s.u)), s.t);
  },
  "dou ult"(s) {  // 豆豆雨：只落在判定框的寬度內
    if (s.part === 1 || (s.part === 2 && s.a > 0)) {
      for (let k = 0; k < 18; k++) {
        const u = mod(s.t * 1.5 + noise(k), 1), x = s.front(noise(k + 40))[0] - s.d * (1 - u) * 50, y = lerp(FLOOR - 420, FLOOR - 8, u * u);
        if (u < 0.9) {
          line(x - s.d * 4, y - 26, x, y, rgb(BEAN, 0.35 * s.a), 4);
          bean(x, y, 9, k + s.t * 6, s.a);
        } else ellipse(x, FLOOR - 2, 18 * (u - 0.9) * 10 + 2, 5, rgb(BEAN, (1 - u) * 7 * s.a));
      }
    } else if (s.part === 0 && s.u > 0.5) {  // 往上拋
      for (let k = 0; k < 5; k++) bean(s.foot[0] + (k - 2) * 22 * s.u, s.foot[1] - 190 - 260 * (s.u - 0.5) * (1 + noise(k)), 9, k, 1);
    }
  },
};

function blob(x, y, r, a) {
  circle(x, y, r + 1.5, rgb(GOO_DARK, a));
  circle(x, y, r, rgb(GOO, a));
  circle(x - r * 0.32, y - r * 0.32, r * 0.3, rgb([255, 230, 153], 0.8 * a));
}

function bean(x, y, r, turn, a) {
  within(x, y, 1, 0.74, () => {
    circle(0, 0, r + 1.5, rgb([158, 107, 20], a));
    circle(0, 0, r, rgb(BEAN, a));
    circle(-r * 0.32, -r * 0.32, r * 0.28, rgb([255, 255, 217], 0.85 * a));
  }, turn);
}

function puddle(x, y, r, t, a) {
  ellipse(x, y + 1, r, r * 0.17, rgb(GOO_DARK, a));
  ellipse(x, y - 2, r * 0.93, r * 0.14, rgb(GOO, a));
  ellipse(x - r * 0.3, y - 4, r * 0.34, r * 0.035, rgb([255, 219, 115], 0.7 * a));
  for (let k = 0; k < 3; k++) {
    const u = mod(t * 1.2 + k / 3, 1);
    arc(x + (k - 1) * r * 0.5, y - 3 - 9 * u, 2 + 5 * u, 0, TAU, rgb([255, 204, 77], (1 - u) * a), 2);
  }
}

function leaf(x, y, angle, r) {
  if (r < 2) return;
  within(x, y, 1, 1, () => {
    const points = [];
    for (let k = 0; k < 12; k++) points.push([r * 0.5 + Math.cos((k * TAU) / 12) * r * 0.5, Math.sin((k * TAU) / 12) * r * 0.24]);
    poly(points, rgb(LEAF));
    line(0, 0, r * 0.85, 0, rgb(darker(LEAF, 0.3)), 1.5);
  }, angle);
}

function vine(x, y, height, t) {
  if (height < 6) return;
  const mid = [];
  for (let k = 0; k < 15; k++) {
    const u = k / 14;
    mid.push([x + Math.sin(u * 7 + t * 2) * 15 * u, y - height * u]);
  }
  strokePath(mid, rgb(darker(LEAF, 0.45)), 13);
  strokePath(mid, rgb(LEAF), 8);
  for (const k of [3, 6, 9, 12]) leaf(mid[k][0], mid[k][1], k % 2 ? -0.5 : Math.PI + 0.5, 30);
  for (const lean of [-0.4, 0.6]) leaf(mid[14][0], mid[14][1], -Math.PI / 2 + lean, 24);
  ellipse(x, y, 42, 8, rgb(SOIL, 0.9));
}

// 浪：前緣往前捲，後面拖成斜坡
function wave(x, y, height, d, t, a) {
  if (height < 8 || a <= 0) return;
  for (const [size, colour] of [[1, GOO_DARK], [0.93, GOO]]) {
    const h = height * size, points = [[x - d * h, y]];
    for (let k = 0; k < 13; k++) {  // 背坡
      const u = k / 12;
      points.push([x + d * h * lerp(-0.95, 0.12, u), y - h * u * u * (0.94 + 0.06 * Math.sin(t * 9 + k))]);
    }
    for (let k = 0; k < 9; k++) {  // 捲下來的浪頭
      const w = lerp(-Math.PI / 2, Math.PI * 0.45, k / 8);
      points.push([x + d * h * (0.12 + Math.cos(w) * 0.26), y - h * (0.76 - Math.sin(w) * 0.24)]);
    }
    for (let k = 0; k < 7; k++) {  // 凹進去的浪面
      const u = (k + 1) / 7;
      points.push([x + d * h * (0.24 - 0.2 * Math.sin(u * Math.PI) + 0.16 * u), y - h * 0.52 * (1 - u)]);
    }
    poly(points, rgb(colour, a));
  }
  for (let k = 0; k < 5; k++) {
    blob(x + d * height * (0.2 + 0.3 * noise(k)), y - height * (0.75 + 0.35 * noise(k + 4)) - 6 * Math.sin(t * 11 + k), 4 + 4 * noise(k + 7), a);
  }
}

// ---- 飛行道具：大小和位置就是判定框 ----

function shotPlace(f, mv) {  // 拋物線的落地後換成爆開的範圍
  const b = reachBox(f.shot_phase === 1 && mv.arc ? mv.burst : mv.hitbox, f.shot_buff);
  return { x: f.shot_x + (f.shot_dir > 0 ? b[0] : -b[0] - b[2]), y: FLOOR + f.shot_y + b[1], w: b[2], h: b[3] };
}

function solidShot(f, mv, clock) {  // 奶屎的屎彈與陷阱、奶豆的三連豆
  const box = shotPlace(f, mv), y = box.y + box.h / 2, rx = box.w / 2, ry = box.h / 2, d = f.shot_dir;
  // 範圍道具加長的是前端：彈體畫在打擊框最前面，尾巴拖在後面
  const x = box.x + rx + (f.shot_buff === "range" && f.shot_phase === 0 ? d * (rx - ry) : 0);
  if (mv.fan) {  // 每顆分開飛，打中的那顆不畫
    for (let k = 0; k < 3; k++) {
      if (f.shot_mask & (1 << k)) continue;
      const spread = (k - 1) * mv.fan, at = y + spread * (mv.life - f.shot_t);
      line(x - d * mv.speed * 5, at - spread * 5, x, at, rgb(BEAN, 0.35), ry * 0.7);
      bean(x, at, ry * 0.75, clock * 14 * d + k, 1);
    }
  } else if (f.shot_phase === 1) puddle(x, FLOOR, rx, clock, Math.min(1, (f.shot_t / mv.trap) * 4));  // 剩不多時變淡
  else {
    for (let k = 0; k < 3; k++) blob(x - d * (k + 1) * rx * 0.75, y + 3 * k, ry * (0.42 - k * 0.1), 0.8);
    blob(x, y, ry * (0.85 + 0.05 * Math.sin(clock * 20)), 1);
  }
}

function glowShot(f, mv, col, clock) {
  const box = shotPlace(f, mv), x = box.x + box.w / 2, y = box.y + box.h / 2, rx = box.w / 2, ry = box.h / 2;
  glow(x, y, rx * 2.4, ry * 2.4, col, 0.8);
  for (let k = 0; k < 3; k++) circle(x - f.shot_dir * rx * (k + 1) * 0.7, y, ry * (0.8 - k * 0.2), rgb(col, 0.3 - k * 0.08));
  within(x, y, rx / ry, 1, () => {
    circle(0, 0, ry, rgb(col, 0.55));
    circle(0, 0, ry * 0.55, rgb(WHITE, 0.9));
    arc(0, 0, ry, clock * 12, clock * 12 + 4, rgb(col), 4);
  });
}

// ---- 兩個圖層 ----

// 不發光、蓋在兩隻角色上面（一般混合）
function drawSolids(snap, look) {
  snap.f.forEach((f, i) => {
    const code = snap.chars[i], mv = f.move === "" ? null : moveOf(code, f.move);
    if (mv && code === "wa" && (f.move === "sk1" || f.move === "ult")) {
      const atlas = atlasOf(code), mouth = atlas.part(frameOf(snap, i, atlas, look)).mouth;
      tongue(f, mv, [f.x + mouth[0] * f.face, FLOOR + f.y + mouth[1]]);
    } else if (mv && own(SOLIDS, `${code} ${f.move}`)) SOLIDS[`${code} ${f.move}`](shotInfo(snap, i, look));
    const shot = f.shot_t > 0 && OWN_FX.includes(f.shot_by) ? moveOf(f.shot_by, f.shot) : null;
    if (shot) solidShot(f, shot, look.clock);
  });
}

// 招式光效（加色混合）
function drawGlows(snap, look) {
  snap.f.forEach((f, i) => drawGlow(snap, i, f, look));
}

function drawGlow(snap, i, f, look) {
  const code = snap.chars[i], col = COLORS[code], d = f.face, footY = FLOOR + f.y, clock = look.clock;
  const shot = f.shot_t > 0 && !OWN_FX.includes(f.shot_by) ? moveOf(f.shot_by, f.shot) : null;
  if (shot) glowShot(f, shot, col, clock);
  if (f.act === "guard" || f.act === "block") {  // 六角能量盾，越接近破防越紅
    const shield = mixColor([255, 64, 51], CYAN, f.guard / GUARD_MAX);
    poly(hexagon(f.x + d * 62, footY - 100, 46, 82), rgb(shield, 0.16), rgb(shield, 0.9), 5);
  }
  const mv = f.move === "" ? null : moveOf(code, f.move);
  if (!mv) return;
  drawBlade(f, mv, footY);
  const ph = phase(f, mv), special = ["sk1", "sk2", "ult"].includes(f.move);
  if (OWN_FX.includes(code)) {
    const key = `${code} ${f.move}`;
    if (own(GLOWS, key)) { GLOWS[key](shotInfo(snap, i, look), mixColor(col, WHITE, 0.6)); return; }
  } else if (f.move === "shot") return;
  else if (mv.low) quake(f, mv, ph, col, clock);
  const box = reachBox(mv.hitbox, f.buff), y = footY + box[1] + box[3] / 2;
  if (ph[0] === 0) {
    if (special) {  // 蓄力
      arc(f.x + d * 30, footY - 100, (f.move === "ult" ? 46 : 28) * (1.2 - ph[1]), 0, TAU, rgb(col, ph[1] * 0.6), 3);
      glow(f.x + d * 30, footY - 100, 34 * ph[1], 34 * ph[1], col, 0.6);
    }
    return;
  }
  const a = ph[0] === 1 ? 1 : Math.max(0, 1 - ph[1] * 2.5);
  if (a <= 0) return;
  const reach = ph[0] === 1 ? Math.min(1, 0.45 + ph[1] * 2) : 1;
  const tip = lerp(f.x + d * box[0], f.x + d * (box[0] + box[2]), reach);
  const area = { x: f.x + (d > 0 ? box[0] : -box[0] - box[2]), y: footY + box[1], w: box[2], h: box[3] };
  if (f.move === "ult") {
    if (code === "wa") impactHead(tip, y, d, 26, col, a * 0.7);
    else if (mv.low) shockwave(area, f.x, Math.min(1, reach + 0.25), col, a, clock);
    else blast(area, [f.x, footY - 100], Math.min(1, reach + 0.25), col, a, clock);
  } else if (f.move === "sk1") {
    if (code === "wa") impactHead(tip, y, d, 15, col, a * 0.7);  // 舌頭畫在角色上，這裡只留前端的光
    else speedLines([f.x - d * 190, y], [f.x - d * 66, y], box[3] * 0.4, col, 0.8 * a);  // 整個人衝出去：線拖在身體後面
  } else if (f.move === "sk2") {
    const x = f.x + d * (box[0] + box[2] / 2), top = footY + box[1], w = box[2] * 0.5;
    beam([x, FLOOR], [x, top], w * 0.5, w * 0.16, col, 0.3 * a);
    within(x, FLOOR, 1, 0.24, () => arc(0, 0, w * 0.95, 0, TAU, rgb(col, 0.6 * a), 4));
    for (let k = 0; k < 3; k++) {  // 螺旋上升的光弧
      const u = (clock * 2.6 + k / 3) % 1, turn = clock * 14 + k;
      within(x, lerp(FLOOR, top, u), 1, 0.3, () => arc(0, 0, w * (0.85 - 0.4 * u), turn, turn + 2.4, rgb(mixColor(col, WHITE, 0.5), (1 - u) * 0.6 * a), 3));
    }
  } else {
    const size = f.move === "punch3" || f.move === "kick2" ? 15 : 10;
    if (mv.command.endsWith("K")) slash(lerp(f.x, tip, 0.66) - d * size * 5, y, size * 5, d, size, col, a * 0.6, 0.5);  // 腳尖帶一小段弧光
    else {  // 拳頭前面一小點光，不畫在身上
      const fist = own(FIST, code) ? [f.x + FIST[code][0] * d, footY + FIST[code][1]] : [tip, y];
      impactHead(fist[0], fist[1], d, size, col, a * 0.65);
    }
  }
}
