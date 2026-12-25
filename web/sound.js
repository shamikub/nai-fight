// 聲音：什麼時候播照 scripts/arena.gd 的 show_state()／_sounds()，怎麼播照 scripts/sfx.gd、music.gd、audio.gd。
// 播放時機由 tests/test_web_view.js 和 arena.gd 逐格比對。
// 預設靜音；開了才下載聲音檔，而且只載這一場的角色。瀏覽器要使用者點過頁面才准出聲。
"use strict";

const VOICES = 16;     // 同時最多幾個聲音，超過就停掉最早的
const REPEAT_MS = 40;  // 同一個聲音這麼短的時間內不重疊播
const HURT_MS = 150;
const VOLUME = 0.8;    // App「設定」的預設值
const MUSIC_LEVEL = Math.pow(10, -6 / 20), MUSIC_FADE = 0.4;
const VOICE_KINDS = ["swing_l", "swing_h", "hit_l", "hit_h", "hurt", "cast", "ult", "win", "lose"];
const COMMON = ["block", "jump", "charge", "ko", "go", "item", "pickup"];  // web/sfx/，由 tools/audio/export_common.gd 從 sfx.gd 匯出
const TRACKS = ["hangar", "reactor", "rooftop"];         // 和 STAGES 同順序

// ---- 這兩個快照之間該播哪些聲音：回傳 [名稱, 不重複間隔 ms] ----

function heavyHit(mv, moveT) {  // 多段招：只有最後一下是重的
  return mv.hits > 1 ? moveT >= mv.startup + (mv.hits - 1) * mv.every : mv.damage >= 9 || !!mv.knockdown;
}

const started = (f, p) => f.move !== "" && (p.move !== f.move || f.move_t < p.move_t);

// 命中聲是打人那隻的：飛行道具算丟的人（換人後仍是原本那隻）
// 打中 i 的人（arena.gd 的 _attacker）
const attacker = (s, i) => (s.f.length < 3 ? 1 - i : s.f[i].by >= 0 ? s.f[i].by : s.f[i].foe);

function hitSound(s, p, i) {
  const by = attacker(s, i), a = s.f[by], pa = p.f[by];
  let code = s.chars[by], id = a.move !== "" ? a.move : pa.move, moveT = a.move !== "" ? a.move_t : pa.move_t;
  if (pa.shot_t > 0 && (a.shot_t === 0 || a.shot_mask !== pa.shot_mask)) {
    code = pa.shot_by; id = pa.shot; moveT = 0;
  }
  const mv = moveOf(code, id);
  return `${code}_${mv && heavyHit(mv, moveT) ? "hit_h" : "hit_l"}`;
}

function soundsOf(s, p) {
  const out = [], say = (key, gap = REPEAT_MS) => out.push([key, gap]);
  if (s.item.phase === 1 && p.item.phase !== 1) say("item");  // 道具預告
  for (let i = 0; i < s.f.length; i++) {
    const f = s.f[i], q = p.f[i], code = s.chars[i];
    if (f.buff_t > q.buff_t) say("pickup");
    if (f.slot !== q.slot) { say("jump"); continue; }
    const mv = f.move === "" ? null : moveOf(code, f.move);
    // 出招聲在第一個命中格播。快照每 2 tick 一次，同一招接同一招時可能沒看到起手，所以另外看 started
    if (mv && f.move_t >= mv.startup && (started(f, q) || q.move_t < mv.startup)) {
      const kind = f.move === "ult" ? "ult" : ["sk1", "sk2", "shot"].includes(f.move) ? "cast" : heavyHit(mv, mv.startup) ? "swing_h" : "swing_l";
      say(`${code}_${kind}`);
    }
    if (f.act === "block" && (q.act !== "block" || f.stun > q.stun)) say("block");
    else if (f.hp < q.hp && f.act !== "block") {
      say(hitSound(s, p, i));
      say(`${code}_hurt`, HURT_MS);
    }
    if (f.out > 0 && q.out === 0) say("ko");  // 大亂鬥有人倒下
    if (f.act === "broken" && q.act !== "broken") say(`${s.chars[attacker(s, i)]}_hit_h`);
    if (f.move === "ult" && started(f, q)) say("charge");
    if (q.y === 0 && f.y < 0) say("jump");
    if (Math.floor(f.meter / METER_STOCK) > Math.floor(q.meter / METER_STOCK)) say("go");
  }
  if (roundOver(s, p)) say("ko");
  if (s.freeze === 0 && p.freeze > 0) say("go");
  return out;
}

const roundOver = (s, p) => (s.round === p.round && s.pause > 0 && p.pause === 0) || (s.winner !== -2 && p.winner === -2);

// ---- 播放 ----

const sound = {
  on: false, ctx: null, out: null, music: null, buffers: new Map(), playing: [], last: {}, wanted: [], track: "", timer: 0,
  log: null,  // 測試用：設成陣列就記下實際播了什麼
};
try { sound.on = localStorage.getItem("sound") === "on"; } catch (e) { /* 無痕模式可能不給存 */ }

const audible = () => sound.on && sound.ctx !== null && sound.ctx.state === "running" && !document.hidden;

function openAudio() {  // 只能在使用者點擊時呼叫
  if (!sound.ctx) {
    const Context = window.AudioContext || window.webkitAudioContext;
    if (!Context) return;
    const ctx = sound.ctx = new Context();
    const limiter = ctx.createDynamicsCompressor();  // 很多聲音疊在一起也不爆音
    limiter.threshold.value = -3;
    limiter.knee.value = 0;
    limiter.ratio.value = 20;
    limiter.attack.value = 0.001;
    limiter.release.value = 0.1;
    sound.out = ctx.createGain();
    sound.out.gain.value = VOLUME;
    sound.out.connect(limiter).connect(ctx.destination);
    ctx.onstatechange = refreshSound;
  }
  if (!document.hidden) sound.ctx.resume().catch(() => {});
  refreshSound();
}

function loadSound(name) {
  if (sound.buffers.has(name)) return;
  const entry = { buffer: null };
  sound.buffers.set(name, entry);
  fetch(`/assets/${name}`).then((r) => {
    if (!r.ok) throw new Error(r.status);
    return r.arrayBuffer();
  }).then((data) => new Promise((ok, fail) => sound.ctx.decodeAudioData(data, ok, fail))).then((buffer) => {
    entry.buffer = buffer;
    refreshSound();
  }).catch(() => {  // 讀不到或瀏覽器不支援這個格式：安靜地少一個聲音，過一會可以再試
    setTimeout(() => { if (sound.buffers.get(name) === entry) sound.buffers.delete(name); }, 10000);
  });
}

const fileOf = (key) => (COMMON.includes(key) ? `sfx/common_${key}.wav` : `sfx/${key}.wav`);
const trackFile = (name) => `music/${name}.ogg`;

// 這一場要用的角色和場地；換場時放掉其他的
function castSounds(codes, stage) {
  sound.wanted = [...COMMON, ...codes.flatMap((code) => VOICE_KINDS.map((kind) => `${code}_${kind}`))].map(fileOf);
  sound.track = TRACKS[stage % TRACKS.length] || TRACKS[0];
  const keep = new Set([...sound.wanted, trackFile(sound.track)]);
  for (const name of sound.buffers.keys()) if (!keep.has(name)) sound.buffers.delete(name);
  refreshSound();
}

function start(name, gain, loop = false) {
  const entry = sound.buffers.get(name);
  if (!entry || !entry.buffer) return null;
  const node = sound.ctx.createBufferSource();
  node.buffer = entry.buffer;
  node.loop = loop;
  node.connect(gain);
  node.start();
  return node;
}

// 還沒讀好、沒開聲音、頁面在背景：直接略過，不留到之後補播
function play(key, gap = REPEAT_MS) {
  if (!audible()) return;
  const now = performance.now();
  if (now - (sound.last[key] || -1e9) < gap) return;
  const node = start(fileOf(key), sound.out);
  if (!node) return;
  sound.last[key] = now;
  if (sound.log) sound.log.push([Math.round(now), key]);
  sound.playing.push(node);
  node.onended = () => { sound.playing = sound.playing.filter((n) => n !== node); };
  if (sound.playing.length > VOICES) sound.playing.shift().stop();
}

function stopMusic() {
  if (!sound.music) return;
  const { node, gain } = sound.music, now = sound.ctx.currentTime;
  gain.gain.cancelScheduledValues(now);
  gain.gain.setValueAtTime(gain.gain.value, now);
  gain.gain.linearRampToValueAtTime(0, now + MUSIC_FADE);
  node.stop(now + MUSIC_FADE);
  sound.music = null;
}

// 依目前狀態決定要載什麼、音樂要不要播。重複呼叫沒關係
function refreshSound() {
  showSoundButton();
  if (!sound.ctx) return;
  const want = sound.on && sound.track !== "";
  if (want) [...sound.wanted, trackFile(sound.track)].forEach(loadSound);
  if (sound.music && (!want || sound.music.track !== sound.track)) stopMusic();
  if (want && audible() && !sound.music) {
    const gain = sound.ctx.createGain(), node = start(trackFile(sound.track), gain, true);
    if (!node) return;
    gain.gain.setValueAtTime(0, sound.ctx.currentTime);
    gain.gain.linearRampToValueAtTime(MUSIC_LEVEL, sound.ctx.currentTime + MUSIC_FADE);
    gain.connect(sound.out);
    sound.music = { node, gain, track: sound.track };
  }
}

// 分出勝負：音樂淡出，等 K.O. 看完播勝方的聲音（main.gd 的 _on_ended）
function endSounds(chars, winner, reason) {
  sound.track = "";
  refreshSound();
  clearTimeout(sound.timer);
  sound.timer = setTimeout(() => {
    if (winner >= 0) play(`${chars[winner]}_win`);
    else for (const code of chars) play(`${code}_lose`);
  }, reason ? 100 : 1700);
}

// 離開這一場：全部停掉，不留到下一場
function quietSounds() {
  clearTimeout(sound.timer);
  sound.track = "";
  sound.wanted = [];
  for (const node of sound.playing) node.stop();
  sound.playing = [];
  refreshSound();
}

function showSoundButton() {
  const button = $("sound"), waiting = sound.on && !audible();
  button.textContent = !sound.on ? "開啟聲音" : waiting ? "點這裡播放聲音" : "聲音：開";
  button.classList.toggle("off", !sound.on || waiting);
  button.setAttribute("aria-pressed", String(sound.on));
}

function setupSound() {
  $("sound").onclick = () => {
    // 記住「開」但瀏覽器還沒准許出聲時，這一下是准許，不是關掉
    if (!sound.on || (sound.ctx && sound.ctx.state === "running")) sound.on = !sound.on;
    try { localStorage.setItem("sound", sound.on ? "on" : "off"); } catch (e) { /* 存不了就只管這一次 */ }
    if (sound.on) openAudio();
    else {
      for (const node of sound.playing) node.stop();
      sound.playing = [];
      refreshSound();
    }
  };
  for (const kind of ["click", "keydown"]) {
    document.addEventListener(kind, (e) => {
      if (sound.on && !audible() && !$("sound").contains(e.target)) openAudio();
    });
  }
  // 切到背景時聲音停住，回來接著播（audio.gd 的 set_background）
  document.addEventListener("visibilitychange", () => {
    if (!sound.ctx) return;
    if (document.hidden) sound.ctx.suspend().catch(() => {});
    else if (sound.on) sound.ctx.resume().catch(() => {});
  });
  showSoundButton();
}
