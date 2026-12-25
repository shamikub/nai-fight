// 對戰道具：scripts/item_fx.gd、scripts/ui/item_art.gd 和 ui/hud.gd 的 _draw_item() 的 JS 版，改外觀時要一起改。
// assets/items/ 有圖就用圖，沒有就用程式畫。
"use strict";

// 這幾個常數要和 scripts/sim.gd 一致（tests/test_spectate.py 會檢查）
const ITEM_R = 80, ITEM_PICK = 30, REACH_PERCENT = 50, REACH_MAX = 90;
const ITEM_TICKS = { range: 600, power: 480, invincible: 78 };
const ITEM_NAMES = { range: "範圍", power: "攻擊", invincible: "無敵" };
const ITEM_COLORS = { range: [64, 230, 255], power: [255, 107, 51], invincible: [255, 209, 77] };
const HOVER = 58, FALL = 24, BLADE_FADE = 8;  // 膠囊離地多高；落地前最後幾 tick 掉下來；打擊結束後光刃幾 tick 淡掉

// 範圍道具：打擊框往前加長（sim.gd 的 reach_box）
const reachBox = (box, buff) => (buff === "range" ? [box[0], box[1], box[2] + Math.min(Math.trunc((box[2] * REACH_PERCENT) / 100), REACH_MAX), box[3]] : box);

function itemImage(name) {  // 還沒有圖就回傳 null
  const tex = image(`items/${name}.png`);
  return tex.complete && tex.naturalWidth ? tex : null;
}

function capsule(kind, x, y, r) {
  const tex = itemImage(kind), col = ITEM_COLORS[kind];
  if (tex) { c.drawImage(tex, x - r * 1.3, y - r * 1.3, r * 2.6, r * 2.6); return; }  // 圖四周有留白
  gradient(hex(x, y, r, Math.PI / 6), "#d9ebff", "#4d6185");
  gradient(hex(x, y, r * 0.84, Math.PI / 6), rgb(darker(col, 0.35)), rgb(darker(col, 0.8)));
  poly(hex(x, y, r * 0.84, Math.PI / 6), null, rgb(col), Math.max(r * 0.07, 1.5));
  itemSymbol(kind, x, y, r * 0.5, rgb(mixColor(col, WHITE, 0.75)));
}

function itemSymbol(kind, x, y, s, style) {
  const at = (points) => points.map((p) => [x + p[0] * s, y + p[1] * s]);
  if (kind === "range") {  // 往前伸長的刀刃
    poly(at([[-0.4, -0.3], [0.5, -0.3], [1.05, 0], [0.5, 0.3], [-0.4, 0.3]]), style);
    for (const dx of [-0.65, -0.95]) line(x + dx * s, y - 0.42 * s, x + dx * s, y + 0.42 * s, style, Math.max(s * 0.14, 1.5));
  } else if (kind === "power") {
    const tex = image("icons/fist.svg"), r = s * 0.95 * 1.1;
    if (tex.complete && tex.naturalWidth) c.drawImage(tex, x - r, y - r, r * 2, r * 2);
  } else {  // 盾牌
    poly(at([[0, -0.95], [0.8, -0.62], [0.72, 0.25], [0, 1], [-0.72, 0.25], [-0.8, -0.62]]), style);
  }
}

// ---- 帶著道具時身上的特效 ----

const AURA_FOOT = [384, 720], AURA_FIT = [360, 430], AURA_BLINK = 6, EDGE_WIDTH = 3.5;
const EDGE = { range: [64, 242, 255], power: [255, 71, 20], invincible: [255, 184, 13] };

// 剩 1 秒內閃爍
function auraAlpha(f) {
  if (f.buff === "") return 0;
  return f.buff_t < TICKS && Math.trunc(f.buff_t / AURA_BLINK) % 2 === 0 ? 0.2 : 1;
}

// 光環，畫在兩隻角色後面
function drawAuras(snap, look) {
  if (snap.item.phase === 1) itemImage(`aura_${snap.item.kind}`);  // 預告時先下載
  snap.f.forEach((f, i) => {
    const a = auraAlpha(f), atlas = atlasOf(snap.chars[i]);
    if (a === 0 || atlas.still) return;
    const tex = itemImage(`aura_${f.buff}`);
    if (!tex) return;
    const body = atlas.part("idle_0").box, o = poseOf(snap, i, atlas, look, true), beat = Math.sin(look.clock * 6);
    let sx = Math.max(body[2] / AURA_FIT[0], body[3] / AURA_FIT[1]), sy = sx;
    if (f.buff === "power") sy *= 1 + 0.05 * beat;  // 火往上竄
    else sx = sy = sx * (1 + 0.025 * beat);
    if (f.act === "knockdown") sy *= 0.65;  // 躺著：壓扁
    within(f.x + o.x, FLOOR + f.y + o.y, sx * f.face, sy, () => {
      c.globalAlpha = a * (0.85 + 0.15 * beat);
      c.drawImage(tex, -AURA_FOOT[0], -AURA_FOOT[1]);
    });
  });
}

// 光柱和地上的圈（加色混合），畫在角色後面
function drawItemUnder(snap, clock) {
  const it = snap.item;
  if (it.phase === 0) return;
  const col = ITEM_COLORS[it.kind];
  if (it.phase === 1) {
    const a = 0.65 + 0.2 * Math.sin(clock * 10), tex = itemImage("beam");
    if (tex) {
      c.globalAlpha = a;
      c.drawImage(...tinted(tex, [0, 0, tex.naturalWidth, tex.naturalHeight], col.map((v) => v / 255)), it.x - 128, FLOOR - 720, 256, 720);
      c.globalAlpha = 1;
    } else {
      for (const [w, k] of [[78, 0.28], [30, 0.55]]) {
        const g = c.createLinearGradient(it.x - w, 0, it.x + w, 0);
        g.addColorStop(0, rgb(col, 0));
        g.addColorStop(0.5, rgb(col, a * k));
        g.addColorStop(1, rgb(col, 0));
        rect(it.x - w, FLOOR - 720, w * 2, 720, g);
      }
    }
  }
  within(it.x, FLOOR + 6, 1, 0.2, () => {
    circle(0, 0, ITEM_R, rgb(col, 0.16));
    arc(0, 0, ITEM_R, 0, TAU, rgb(col, 0.9), 6);
  });
  if (it.phase === 2) glow(it.x, FLOOR - HOVER, 86, 86, col, 0.55 + 0.15 * Math.sin(clock * 6));
}

// 膠囊，畫在角色後面
function drawItem(snap, clock) {
  const it = snap.item;
  let y = FLOOR - HOVER;
  if (it.phase === 1) {
    if (it.t > FALL) return;
    y -= 640 * Math.pow(it.t / FALL, 1.5);
  } else if (it.phase === 2) {
    if (it.t < 120 && Math.trunc(clock * 10) % 2 === 0) return;  // 快消失了：閃爍
    y += Math.sin(clock * 3) * 6;
  } else return;
  capsule(it.kind, it.x, y, 36);
}

// 最上層：預告的種類和倒數、搶奪、撿取進度圈
function drawItemTop(snap, clock) {
  const it = snap.item;
  if (it.phase === 0) return;
  const col = ITEM_COLORS[it.kind];
  if (it.phase === 1) {
    if (it.t <= FALL) return;  // 膠囊正在掉下來
    capsule(it.kind, it.x, FLOOR - 296, 24);
    text(`${ITEM_NAMES[it.kind]} ${Math.ceil(it.t / TICKS)}`, it.x, FLOOR - 242, 24, rgb(mixColor(col, WHITE, 0.5)), { align: "center", outline: 7 });
    return;
  }
  if (snap.f.filter((f) => f.y === 0 && f.down === 0 && f.out === 0 && Math.abs(f.x - it.x) <= ITEM_R).length > 1) {  // 兩人以上在圈內：誰都撿不到
    text("搶奪中！", it.x, FLOOR - 290 + Math.sin(clock * 14) * 3, 32, rgb(mixColor(HOT, WHITE, 0.4)), { align: "center", italic: true, outline: 8 });
  }
  for (const f of snap.f) {
    if (f.pick <= 0) continue;
    const y = FLOOR + f.y - 300;
    circle(f.x, y, 34, "rgba(0,5,15,.75)");
    arc(f.x, y, 34, 0, TAU, rgb(WHITE, 0.2), 8);
    arc(f.x, y, 34, -Math.PI / 2, -Math.PI / 2 + (TAU * f.pick) / ITEM_PICK, rgb(col), 8);
    itemSymbol(it.kind, f.x, y, 16, "#fff");
  }
}

// 範圍道具的光刃：前端就是實際打得到的地方（加色混合）
function drawBlade(f, mv, footY) {
  const after = f.move_t - mv.startup - mv.active, a = 1 - Math.max(after, 0) / BLADE_FADE;
  if (f.buff !== "range" || f.move_t < mv.startup || a <= 0 || mv.speed || !(mv.damage > 0) || mv.at_foe) return;
  const b = reachBox(mv.hitbox, f.buff), d = f.face, col = ITEM_COLORS.range;
  const from = f.x + d * 40, tip = f.x + d * ((mv.sweep || 0) * Math.min(f.move_t - mv.startup, mv.active - 1) + b[0] + b[2]);
  if ((tip - from) * d <= 0) return;
  const y = footY + b[1] + b[3] / 2, h = clamp(b[3] * 0.5, 10, 34), g = c.createLinearGradient(from, 0, tip, 0);
  g.addColorStop(0, rgb(col, 0));
  g.addColorStop(0.8, rgb(col, 0.55 * a));
  g.addColorStop(1, rgb(mixColor(col, WHITE, 0.7), a));
  poly([[from, y], [tip - d * 26, y - h], [tip, y], [tip - d * 26, y + h]], g);
  line(from, y, tip, y, rgb(WHITE, 0.55 * a), 3);
  line(tip, y - h, tip, y + h, rgb(mixColor(col, WHITE, 0.5), 0.9 * a), 3);
}

// 血條旁：帶著的道具、剩下幾秒，外圈是剩餘時間
function drawHeld(f, left) {
  if (f.buff === "") return;
  const x = left ? 500 : 780, y = 128, col = ITEM_COLORS[f.buff];
  glow(x, y, 44, 44, col, 0.5 + (f.buff_t < 90 ? 0.3 * Math.sin(view.clock * 16) : 0));
  circle(x, y, 20, "rgba(0,3,10,.85)");
  capsule(f.buff, x, y, 16);
  arc(x, y, 20, -Math.PI / 2, -Math.PI / 2 + (TAU * f.buff_t) / ITEM_TICKS[f.buff], rgb(col), 3.5);
  text((f.buff_t / TICKS).toFixed(1), left ? x + 26 : x - 26, y + 7, 19, "#fff", { align: left ? "left" : "right", outline: 5 });
}
