#!/usr/bin/env python3
"""合成全部角色音效和背景音樂。不用任何外部素材或人聲。

    python3 tools/audio/make_audio.py        # 需要 numpy、scipy、ffmpeg（libvorbis）

音效 -> assets/audio/sfx/<角色>_<種類>.wav（32kHz 單聲道，匯入時壓成 QOA）
音樂 -> assets/audio/music/<名稱>.ogg（32kHz 立體聲）

音樂的每個音符和殘響都繞回開頭（環狀），所以循環接點就是一般的相鄰取樣，沒有斷點。
"""
import os
import subprocess
import wave
import zlib

import numpy as np
from scipy.signal import butter, sosfilt

RATE = 32000
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "audio")
rng = np.random.default_rng(0)


def reseed(name):  # 每個檔案固定種子：改一個不影響其他
    global rng
    rng = np.random.default_rng(zlib.crc32(name.encode()))


# ---- 基本元件 ----

def times(sec):
    return np.arange(int(sec * RATE)) / RATE


def env(n, attack=0.003, power=2.0):
    """快起音、往下收到 0。"""
    x = np.arange(n) / max(n - 1, 1)
    return (1.0 - x) ** power * np.minimum(1.0, np.arange(n) / max(attack * RATE, 1))


def decay(n, tau, attack=0.002):
    t = np.arange(n) / RATE
    tail = np.minimum(1.0, (n - np.arange(n)) / (0.008 * RATE))
    return np.exp(-t / tau) * np.minimum(1.0, t / attack) * tail


def sweep(sec, f0, f1, curve=1.0):
    x = np.linspace(0.0, 1.0, int(sec * RATE))
    return f0 * (f1 / f0) ** (x ** curve)


def phase(freq):
    return 2 * np.pi * np.cumsum(freq) / RATE


def sine(freq):
    return np.sin(phase(freq))


def saw(freq, partials=40):
    """加法合成的鋸齒波：超過 Nyquist 的泛音不加，不會混疊。"""
    p = phase(freq)
    top = max(1, min(partials, int(RATE * 0.45 / max(np.max(freq), 1.0))))
    return sum(np.sin(k * p) / k for k in range(1, top + 1)) * 0.6


def square(freq, partials=20):
    p = phase(freq)
    top = max(1, min(partials, int(RATE * 0.45 / max(np.max(freq), 1.0))))
    return sum(np.sin(k * p) / k for k in range(1, top + 1, 2)) * 0.8


def noise(sec):
    return rng.uniform(-1.0, 1.0, int(sec * RATE))


def lp(x, f, order=2):
    return sosfilt(butter(order, f, "lowpass", fs=RATE, output="sos"), x)


def hp(x, f, order=2):
    return sosfilt(butter(order, f, "highpass", fs=RATE, output="sos"), x)


def bp(x, lo, hi, order=2):
    return sosfilt(butter(order, [lo, hi], "bandpass", fs=RATE, output="sos"), x)


def moving_bp(x, centre, q=4.0):
    """中心頻率會移動的帶通（狀態變數濾波器）。"""
    out = np.empty_like(x)
    low = band = 0.0
    f = 2 * np.sin(np.pi * np.minimum(centre, RATE / 7) / RATE)
    for i in range(len(x)):
        low += f[i] * band
        high = x[i] - low - band / q
        band += f[i] * high
        out[i] = band
    return out


def mix(*parts):
    """parts：(開始秒數, 訊號, 音量)。"""
    length = max(int(at * RATE) + len(sig) for at, sig, _ in parts)
    out = np.zeros(length)
    for at, sig, gain in parts:
        i = int(at * RATE)
        out[i:i + len(sig)] += sig * gain
    return out


def unit(x):
    return x / max(np.max(np.abs(x)), 1e-9)


# ---- 各角色的音色 ----

def bubble(f0, f1, sec):  # 泡泡／啾聲
    f = sweep(sec, f0, f1, 0.7)
    return (sine(f) + 0.25 * sine(f * 2)) * env(len(f), 0.003, 1.6)


def croak(f0, f1, sec, pulse=38.0):  # 蛙鳴：低鋸齒波被脈衝切開，再過兩個共鳴峰
    f = sweep(sec, f0, f1)
    gate = (0.5 + 0.5 * np.cos(phase(np.full(len(f), pulse)))) ** 3
    src = saw(f, 60) * gate
    body = bp(src, 350, 800) * 1.4 + bp(src, 900, 1700) + lp(src, 300) * 0.5
    return unit(body) * env(len(f), 0.004, 0.9)


def knock(freq, tau, sec=0.3):  # 陶瓷／蛋殼敲擊：不成整數比的共振
    n = int(sec * RATE)
    out = np.zeros(n)
    for ratio, gain, t in ((1, 1, 1), (2.32, 0.5, 0.6), (4.25, 0.3, 0.4), (6.63, 0.18, 0.25)):
        if freq * ratio < RATE * 0.45:
            out += gain * sine(np.full(n, freq * ratio)) * decay(n, tau * t, 0.0008)
    click = hp(noise(0.006), 2500) * env(int(0.006 * RATE), 0.0005)
    out[:len(click)] += click * 0.5
    return unit(out)


def crack(sec, count):  # 蛋殼裂開：一串很短的脆響
    out = np.zeros(int(sec * RATE))
    for k in range(count):
        at = int((k / count) ** 1.4 * (len(out) - 200))
        bit = hp(noise(0.005), 3000) * env(int(0.005 * RATE), 0.0003)
        out[at:at + len(bit)] += bit * rng.uniform(0.4, 1.0)
    return out


def squeak(f0, f1, sec, wobble=28.0):  # 老鼠吱聲
    f = sweep(sec, f0, f1) * (1 + 0.06 * sine(np.full(int(sec * RATE), wobble)))
    return (sine(f) + 0.18 * sine(f * 2)) * env(len(f), 0.004, 1.2)


def scratch(sec, f=4200):  # 爪子刮過
    n = bp(noise(sec), f * 0.7, f * 1.4)
    rasp = 0.6 + 0.4 * np.sign(sine(np.full(len(n), 190.0)))
    return unit(n * rasp) * env(len(n), 0.001, 1.8)


def brass(f0, f1, sec, bright=1400):  # 銅管
    f = sweep(sec, f0, f1, 1.3)
    src = saw(f, 40) + saw(f * 1.007, 40) + saw(f * 0.5, 40) * 0.6
    return unit(np.tanh(lp(src, bright) * 1.6)) * env(len(f), 0.008, 1.1)


def drum(f0, f1, sec):  # 大鼓
    f = sweep(sec, f0, f1, 0.4)
    body = sine(f) * env(len(f), 0.001, 2.2)
    click = lp(noise(0.02), 1800) * env(int(0.02 * RATE), 0.0005)
    body[:len(click)] += click * 0.7
    return unit(np.tanh(body * 1.8))


def squelch(sec, f0, f1, wob=14.0):  # 黏液：共鳴點上下晃的噪音
    n = int(sec * RATE)
    centre = sweep(sec, f0, f1) * (1 + 0.45 * sine(np.full(n, wob)))
    return unit(moving_bp(noise(sec), np.maximum(centre, 60), 6.0)) * env(n, 0.004, 1.2)


def blubs(sec, count, lo, hi):  # 冒泡
    out = np.zeros(int(sec * RATE) + int(0.08 * RATE))
    for k in range(count):
        d = rng.uniform(0.03, 0.07)
        f = rng.uniform(lo, hi)
        at = int(k / count * sec * RATE)
        b = bubble(f, f * rng.uniform(1.6, 2.4), d)
        out[at:at + len(b)] += b * rng.uniform(0.5, 1.0)
    return out


def bell(freq, sec, tau, index=2.0, ratio=3.53):  # FM 鐘聲
    n = int(sec * RATE)
    mod = sine(np.full(n, freq * ratio)) * index * decay(n, tau * 0.6)
    return np.sin(phase(np.full(n, float(freq))) + mod) * decay(n, tau, 0.001)


def tick(f=2600):  # 時鐘滴答
    n = int(0.025 * RATE)
    return unit(sine(np.full(n, float(f))) + hp(noise(0.025), 4000) * 0.6) * decay(n, 0.005, 0.0005)


def pluck(freq, sec=0.25, tau=0.07):  # 木琴／豆子彈撥
    n = int(sec * RATE)
    out = sine(np.full(n, float(freq))) * decay(n, tau, 0.001)
    out += 0.45 * sine(np.full(n, freq * 3.93)) * decay(n, tau * 0.25, 0.001) if freq * 3.93 < RATE * 0.45 else 0
    return out


def boing(freq, sec, depth=0.35, rate=17.0):  # 彈簧
    n = int(sec * RATE)
    t = np.arange(n) / RATE
    f = freq * (1 + depth * np.sin(2 * np.pi * rate * t) * np.exp(-t / (sec * 0.4)))
    return (sine(f) + 0.3 * sine(f * 2)) * env(n, 0.003, 1.3)


def rattle(sec, count, lo=2500, hi=6000):  # 種子沙沙
    out = np.zeros(int(sec * RATE))
    for k in range(count):
        at = int(rng.uniform(0, 1) ** 1.5 * (len(out) - 400))
        bit = bp(noise(0.012), lo, hi) * env(int(0.012 * RATE), 0.0005)
        out[at:at + len(bit)] += bit
    return out


def whoosh(sec, f0, f1, q=2.0):  # 揮擊的風聲：一開始就最大聲，對齊命中格
    n = int(sec * RATE)
    return unit(moving_bp(noise(sec), sweep(sec, f0, f1), q)) * env(n, 0.004, 1.5)


def notes(seq, voice):
    """seq：[(開始秒, 半音（0 = C4）, 長度秒)]。"""
    return mix(*[(at, voice(261.63 * 2 ** (n / 12), d), 1.0) for at, n, d in seq])


WIN = [(0.0, 0, 0.13), (0.13, 4, 0.13), (0.26, 7, 0.13), (0.39, 12, 0.28), (0.72, 7, 0.14), (0.9, 12, 0.6)]
LOSE = [(0.0, 7, 0.34), (0.34, 6, 0.34), (0.68, 5, 0.34), (1.02, 4, 0.9)]


def xiao():
    def voice(f, d):
        return bubble(f * 2 * 0.94, f * 2, d)
    return {
        "swing_l": mix((0, whoosh(0.09, 3200, 1500), 0.5), (0, bubble(700, 1300, 0.07), 0.7)),
        "swing_h": mix((0, whoosh(0.18, 2600, 700), 0.7), (0, bubble(420, 1100, 0.15), 0.8), (0.04, bubble(700, 1600, 0.1), 0.5)),
        "hit_l": mix((0, bubble(300, 1100, 0.08), 1.0), (0, knock(900, 0.02, 0.06), 0.5)),
        "hit_h": mix((0, bubble(160, 800, 0.16), 1.0), (0, drum(150, 60, 0.22), 0.9), (0.05, blubs(0.12, 4, 700, 1300), 0.5)),
        "hurt": mix((0, bubble(1500, 900, 0.09), 1.0), (0.09, bubble(1200, 600, 0.14), 0.8)),
        "cast": mix((0, bubble(500, 900, 0.09), 1.0), (0.07, bubble(650, 1200, 0.09), 1.0), (0.14, bubble(850, 1700, 0.14), 1.0)),
        "ult": mix((0, drum(120, 40, 0.7), 1.0), (0, blubs(0.6, 22, 300, 1500), 0.7), (0, bubble(200, 1400, 0.45), 0.8),
            (0.45, bubble(900, 2200, 0.2), 0.7)),
        "win": notes(WIN, voice),
        "lose": notes(LOSE, lambda f, d: bubble(f * 2, f * 1.6, d)),
    }


def wa():
    def voice(f, d):
        return croak(f * 0.5, f * 0.52, d, 46)
    return {
        "swing_l": mix((0, sine(sweep(0.09, 1700, 300)) * env(int(0.09 * RATE)), 0.6), (0, whoosh(0.08, 2000, 800), 0.5)),
        "swing_h": mix((0, sine(sweep(0.17, 2200, 180)) * env(int(0.17 * RATE), 0.003, 1.3), 0.6),
            (0, whoosh(0.18, 2400, 500), 0.6), (0.03, croak(130, 110, 0.14), 0.6)),
        "hit_l": mix((0, hp(noise(0.05), 1200) * env(int(0.05 * RATE), 0.0005, 3), 0.8), (0, croak(210, 150, 0.09, 55), 0.8)),
        "hit_h": mix((0, hp(noise(0.08), 900) * env(int(0.08 * RATE), 0.0005, 3), 0.8), (0, drum(130, 45, 0.25), 1.0),
            (0.02, croak(120, 70, 0.22, 30), 0.9)),
        "hurt": croak(260, 130, 0.2, 48),
        "cast": mix((0, croak(150, 190, 0.11), 1.0), (0.15, croak(170, 230, 0.16), 1.0)),
        "ult": mix((0, croak(70, 130, 0.45, 24), 1.0), (0.4, croak(160, 90, 0.4, 34), 1.0), (0, whoosh(0.6, 300, 2600), 0.4),
            (0.4, drum(100, 38, 0.5), 0.8)),
        "win": notes(WIN, voice),
        "lose": notes(LOSE, lambda f, d: croak(f * 0.5, f * 0.4, d, 26)),
    }


def dan():
    def voice(f, d):
        return knock(f * 1.5, d * 0.45, d + 0.08)
    return {
        "swing_l": mix((0, whoosh(0.1, 900, 400), 0.7), (0, knock(520, 0.02, 0.07), 0.6)),
        "swing_h": mix((0, whoosh(0.22, 700, 160), 0.9), (0, knock(260, 0.05, 0.16), 0.7)),
        "hit_l": knock(430, 0.05, 0.16),
        "hit_h": mix((0, knock(165, 0.11, 0.35), 1.0), (0, drum(110, 50, 0.2), 0.7), (0.01, crack(0.14, 9), 0.7)),
        "hurt": mix((0, boing(330, 0.2, 0.12, 22), 0.6), (0, knock(300, 0.04, 0.12), 0.8), (0.03, crack(0.06, 3), 0.4)),
        "cast": mix((0, knock(300, 0.05, 0.15), 1.0), (0.09, knock(400, 0.05, 0.15), 1.0), (0.18, knock(560, 0.08, 0.22), 1.0)),
        "ult": mix((0, crack(0.4, 26), 0.8), (0, knock(140, 0.15, 0.4), 0.8), (0.3, drum(90, 30, 0.7), 1.0),
            (0.3, lp(noise(0.6), 2400) * env(int(0.6 * RATE), 0.002, 2.5), 0.7), (0.4, crack(0.35, 18), 0.6)),
        "win": notes(WIN, voice),
        "lose": mix((0, notes(LOSE, voice), 1.0), (1.7, crack(0.25, 10), 0.6)),
    }


def shu():
    def voice(f, d):
        return squeak(f * 5.8, f * 6, d * 0.8, 34)
    return {
        "swing_l": mix((0, scratch(0.05, 5200), 0.8), (0, squeak(2300, 3000, 0.05), 0.35)),
        "swing_h": mix((0, scratch(0.06, 4200), 0.9), (0.045, scratch(0.06, 5000), 0.8), (0.09, scratch(0.07, 5800), 0.7),
            (0, squeak(1700, 3200, 0.15), 0.4)),
        "hit_l": mix((0, scratch(0.045, 3000), 1.0), (0, bell(2100, 0.09, 0.02, 1.2), 0.5)),
        "hit_h": mix((0, scratch(0.09, 2400), 1.0), (0, bell(1250, 0.25, 0.07, 2.5), 0.7), (0, drum(220, 90, 0.12), 0.7),
            (0.05, scratch(0.07, 4500), 0.6)),
        "hurt": mix((0, squeak(3300, 2500, 0.07), 1.0), (0.075, squeak(2900, 1700, 0.11), 0.9)),
        "cast": mix((0, sine(sweep(0.28, 900, 1900)) * (0.55 + 0.45 * sine(np.full(int(0.28 * RATE), 33.0))) * env(int(0.28 * RATE), 0.004, 0.8), 0.8),
            (0, scratch(0.08), 0.5)),
        "ult": mix(*[(k * 0.055, scratch(0.06, 3200 + 450 * (k % 5)), 0.9) for k in range(11)],
            (0, squeak(1600, 3600, 0.3), 0.6), (0.3, squeak(2400, 3800, 0.34, 46), 0.6), (0.6, bell(1900, 0.3, 0.09, 2.0), 0.7)),
        "win": notes(WIN, voice),
        "lose": notes(LOSE, lambda f, d: squeak(f * 6, f * 4.6, d, 9)),
    }


def ba():
    def voice(f, d):
        return brass(f * 0.5, f * 0.5, d, 1800)
    return {
        "swing_l": mix((0, whoosh(0.13, 500, 220, 1.5), 1.0), (0, brass(110, 90, 0.08, 700), 0.45)),
        "swing_h": mix((0, whoosh(0.28, 450, 90, 1.5), 1.0), (0, brass(95, 55, 0.24, 900), 0.7)),
        "hit_l": mix((0, drum(170, 55, 0.16), 1.0), (0, lp(noise(0.05), 2200) * env(int(0.05 * RATE), 0.001, 3), 0.6)),
        "hit_h": mix((0, drum(120, 30, 0.45), 1.0), (0, lp(noise(0.14), 1400) * env(int(0.14 * RATE), 0.001, 2.5), 0.8),
            (0, brass(55, 40, 0.3, 600), 0.6)),
        "hurt": brass(150, 82, 0.22, 800),
        "cast": mix((0, brass(131, 131, 0.14), 1.0), (0.13, brass(196, 196, 0.26), 1.0), (0.13, drum(100, 45, 0.25), 0.7)),
        "ult": mix(*[(k * 0.06, drum(90, 50, 0.13), 0.35 + 0.08 * k) for k in range(7)],
            (0.05, brass(65, 131, 0.4), 0.8), (0.44, brass(196, 196, 0.55), 0.9), (0.44, brass(131, 131, 0.55), 0.7),
            (0.44, drum(100, 26, 0.6), 1.0)),
        "win": mix((0, notes(WIN, voice), 1.0), (0, drum(110, 45, 0.3), 0.7), (0.9, drum(90, 35, 0.5), 0.9)),
        "lose": notes(LOSE, lambda f, d: brass(f * 0.25, f * 0.23, d, 900)),
    }


def shi():
    def voice(f, d):
        n = int(d * RATE)
        x = square(np.full(n, f * 0.5) * (1 + 0.03 * sine(np.full(n, 9.0))))
        return lp(x, 1200) * env(n, 0.01, 0.8)
    return {
        "swing_l": squelch(0.1, 500, 1600, 18),
        "swing_h": mix((0, squelch(0.24, 1500, 250, 11), 1.0), (0.02, blubs(0.14, 4, 180, 420), 0.5)),
        "hit_l": mix((0, squelch(0.09, 1800, 350, 26), 1.0), (0, bubble(220, 480, 0.07), 0.7)),
        "hit_h": mix((0, squelch(0.25, 1300, 130, 17), 1.0), (0, drum(140, 45, 0.2), 0.8), (0.08, blubs(0.18, 6, 150, 500), 0.7)),
        "hurt": mix((0, bubble(520, 190, 0.12), 1.0), (0.08, bubble(380, 140, 0.13), 0.8), (0, squelch(0.15, 700, 250), 0.4)),
        "cast": mix((0, blubs(0.26, 9, 200, 700), 1.0), (0, squelch(0.3, 300, 900, 9), 0.6)),
        "ult": mix((0, squelch(0.95, 150, 1400, 7), 1.0), (0, blubs(0.85, 34, 130, 800), 0.7), (0.3, drum(85, 30, 0.6), 0.8)),
        "win": mix((0, notes(WIN, voice), 1.0), (0.2, blubs(1.1, 14, 500, 1100), 0.3)),
        "lose": mix((0, notes(LOSE, voice), 1.0), (1.2, squelch(0.8, 600, 90, 8), 0.7)),
    }


def gema():
    def voice(f, d):
        return bell(f * 2, d + 0.25, d * 0.6, 1.0, 4.0)
    reverse = bell(880, 0.35, 0.12, 2.5)[::-1].copy()
    reverse[-200:] *= np.linspace(1, 0, 200)
    return {
        "swing_l": mix((0, tick(3100), 0.7), (0, bell(1760, 0.11, 0.03, 0.8), 0.6), (0, whoosh(0.08, 5000, 3000, 3), 0.4)),
        "swing_h": mix((0, tick(2000), 0.8), (0, bell(880, 0.25, 0.07, 1.8), 0.7), (0, whoosh(0.2, 4200, 1400, 4), 0.5)),
        "hit_l": mix((0, bell(1480, 0.18, 0.045, 3.0), 1.0), (0, tick(3600), 0.6)),
        "hit_h": mix((0, bell(330, 0.6, 0.17, 4.0, 1.41), 1.0), (0, bell(1975, 0.35, 0.09, 2.0), 0.5), (0, drum(130, 55, 0.18), 0.7)),
        "hurt": np.sin(phase(sweep(0.22, 1100, 620)) + 1.5 * sine(sweep(0.22, 2600, 1500))) * env(int(0.22 * RATE), 0.003, 1.4),
        "cast": mix((0, tick(), 0.8), (0, reverse, 0.8), (0.34, bell(2637, 0.25, 0.08, 0.7), 0.7)),
        "ult": mix((0, tick(), 1.0), (0.09, tick(2200), 0.9), (0.21, tick(), 0.9), (0.37, tick(2200), 0.9),
            *[(0.55, bell(f, 0.9, 0.35, 1.2, 2.0), 0.45) for f in (523, 622, 784, 1175)], (0.55, drum(70, 40, 0.5), 0.8)),
        "win": notes(WIN, voice),
        "lose": mix((0, notes(LOSE, voice), 0.9), *[(t, tick(1800), 0.6) for t in (0.0, 0.3, 0.68, 1.18, 1.85)]),
    }


def dou():
    def voice(f, d):
        return pluck(f * 2, d + 0.12, d * 0.45)
    return {
        "swing_l": mix((0, pluck(988, 0.09, 0.025), 0.8), (0, whoosh(0.07, 3800, 2200), 0.4)),
        "swing_h": mix((0, boing(300, 0.2, 0.5, 14), 0.8), (0, whoosh(0.18, 2200, 600), 0.6)),
        "hit_l": mix((0, pluck(659, 0.11, 0.03), 1.0), (0, rattle(0.07, 7), 0.6)),
        "hit_h": mix((0, pluck(196, 0.3, 0.09), 1.0), (0, boing(150, 0.28, 0.45, 19), 0.6), (0, rattle(0.16, 18), 0.6),
            (0, drum(140, 60, 0.15), 0.7)),
        "hurt": boing(620, 0.22, 0.3, 24) * np.linspace(1, 0.6, int(0.22 * RATE)),
        "cast": mix((0, pluck(523, 0.16, 0.045), 1.0), (0.075, pluck(659, 0.16, 0.045), 1.0), (0.15, pluck(880, 0.24, 0.07), 1.0)),
        "ult": mix(*[(k * 0.042, pluck(523 * 2 ** (rng.choice([0, 2, 4, 7, 9, 12, 14]) / 12), 0.2, 0.05), 0.8) for k in range(20)],
            (0, rattle(0.8, 60), 0.5), (0.82, boing(130, 0.45, 0.6, 12), 1.0)),
        "win": notes(WIN, voice),
        "lose": notes(LOSE, lambda f, d: boing(f, d, 0.18, 8)),
    }


# 各種類的峰值（dBFS）：出招比命中小聲，重的比輕的大聲
PEAK = {"swing_l": -13, "swing_h": -9, "hit_l": -8, "hit_h": -3, "hurt": -10, "cast": -8, "ult": -3, "win": -5, "lose": -6}


def save_wav(path, x):
    x = x.copy()
    fade = int(0.006 * RATE)
    x[-fade:] *= np.linspace(1, 0, fade)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((x * 32767).astype("<i2").tobytes())


# ---- 音樂 ----

class Loop:
    """固定長度的環狀音軌：超過結尾的部分接回開頭。"""

    def __init__(self, bpm, bars):
        self.beat = 60.0 / bpm
        self.n = int(round(bars * 4 * self.beat * RATE))
        self.dry = np.zeros((self.n, 2))
        self.send = np.zeros((self.n, 2))

    def add(self, beat, sig, gain=1.0, pan=0.0, wet=0.0):
        at = (np.arange(len(sig)) + int(round(beat * self.beat * RATE))) % self.n
        both = np.outer(sig * gain, [min(1.0, 1.0 - pan), min(1.0, 1.0 + pan)])
        np.add.at(self.dry, at, both)
        if wet:
            np.add.at(self.send, at, both * wet)

    def render(self, room=1.4, echo=0.75, peak=-7.0):
        ir = np.zeros((self.n, 2))
        m = int(room * RATE)
        for c in range(2):
            ir[:m, c] = lp(rng.standard_normal(m), 5000) * np.exp(-np.arange(m) / (m / 6.0))
            ir[:int(0.012 * RATE), c] = 0
            ir[:, c] /= np.sqrt(np.sum(ir[:, c] ** 2))
            ir[int(echo * self.beat * RATE), c] += 0.5 if c == 0 else 0.0
            ir[int(echo * 2 * self.beat * RATE), c] += 0.35 if c == 1 else 0.0
        # 整圈長度的 FFT = 環狀卷積，殘響尾巴自然接到開頭
        wet = np.fft.irfft(np.fft.rfft(self.send, axis=0) * np.fft.rfft(ir, axis=0), self.n, axis=0)
        out = self.dry + wet * 0.6
        # 低切也做成環狀，避免直流和超低頻
        spec = np.fft.rfft(out, axis=0)
        f = np.fft.rfftfreq(self.n, 1.0 / RATE)
        spec *= (f ** 2 / (f ** 2 + 35.0 ** 2))[:, None]
        out = np.fft.irfft(spec, self.n, axis=0)
        out = np.tanh(out / np.percentile(np.abs(out), 99.7)) / np.tanh(1.6)
        return out / np.max(np.abs(out)) * 10 ** (peak / 20)


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def kick_drum():
    return drum(150, 42, 0.22)


def snare():
    n = int(0.18 * RATE)
    return unit(bp(noise(0.18), 900, 7000) * decay(n, 0.045) + sine(sweep(0.18, 230, 150)) * decay(n, 0.035))


def hat(sec=0.05):
    return unit(hp(noise(sec), 7000)) * decay(int(sec * RATE), sec * 0.25, 0.001)


def bass_note(midi, sec, bright=600):
    f = np.full(int(sec * RATE), hz(midi))
    return unit(lp(saw(f, 30) + sine(f * 0.5) * 0.7, bright)) * decay(len(f), sec * 0.8, 0.006)


def pad_chord(midis, sec, bright=1800):
    n = int(sec * RATE)
    out = sum(saw(np.full(n, hz(m) * d), 16) for m in midis for d in (0.996, 1.004))
    fade = np.minimum(1.0, np.minimum(np.arange(n), n - np.arange(n)) / (0.18 * RATE))
    return unit(lp(out, bright)) * fade


def lead_note(midi, sec, kind="square"):
    n = int(sec * RATE)
    f = hz(midi) * (1 + 0.004 * sine(np.full(n, 5.5)) * np.minimum(1, np.arange(n) / (0.2 * RATE)))
    x = square(f, 9) if kind == "square" else saw(f, 14)
    return unit(lp(x, 3800)) * decay(n, sec * 1.1, 0.008)


def arrange(loop, chords, *, drums, bass, arp, lead, pad_gain=0.13, bright=1800):
    """chords：每小節一個 (根音 MIDI, [和弦音 MIDI])。其他是每小節 16 格的樣式。"""
    k, s, h = kick_drum(), snare(), hat()
    open_h = hat(0.16)
    for bar, (root, tones) in enumerate(chords):
        at = bar * 4
        loop.add(at, pad_chord(tones, loop.beat * 4.25, bright), pad_gain, wet=0.5)
        for step in range(16):
            b = at + step / 4
            if drums["k"][step] == "x":
                loop.add(b, k, 0.5)
            if drums["s"][step] == "x":
                loop.add(b, s, 0.24, wet=0.25)
            if drums["h"][step] in "xo":
                loop.add(b, open_h if drums["h"][step] == "o" else h, 0.09 if step % 4 == 2 else 0.06, 0.3)
            if bass[step] != ".":
                up = {"x": 0, "o": 12, "5": 7}[bass[step]]
                loop.add(b, bass_note(root + up, loop.beat * 0.45), 0.30)
            if arp[step] != ".":
                note = tones[int(arp[step]) % len(tones)] + 12 * (int(arp[step]) // len(tones))
                loop.add(b, pluck(hz(note + 12), 0.3, 0.08), 0.11, -0.35 if step % 8 < 4 else 0.35, wet=0.6)
    for bar, line in lead:
        for beat, midi, beats in line:
            loop.add(bar * 4 + beat, lead_note(midi, loop.beat * beats), 0.13, 0.1, wet=0.55)


def chord(root, kind="maj", base=60):
    shape = {"maj": [0, 4, 7], "min": [0, 3, 7], "maj7": [0, 4, 7, 11], "min7": [0, 3, 7, 10], "sus": [0, 5, 7], "7": [0, 4, 7, 10]}[kind]
    return (36 + root if root >= 4 else 48 + root, [base + root + i - (12 if root > 6 else 0) for i in shape])


def music_home():  # 明亮、輕快
    loop = Loop(112, 16)
    a = [chord(0), chord(7), chord(9, "min"), chord(5)]
    b = [chord(5), chord(7), chord(4, "min"), chord(9, "min"), chord(5), chord(7), chord(0), chord(7, "7")]
    tune = [[(0, 76, .5), (0.5, 79, .5), (1, 84, 1), (2.5, 83, .5), (3, 79, 1)], [(0, 74, 1), (1, 79, 1), (2, 83, 1.5)],
            [(0, 84, .5), (0.5, 83, .5), (1, 81, 1), (2.5, 76, 1.5)], [(0, 77, 1), (1, 81, .5), (1.5, 79, 2)]]
    answer = [[(0, 81, 1.5), (2, 84, 1), (3, 81, 1)], [(0, 79, 2), (2.5, 74, 1)], [(0, 76, 1), (1, 79, 1), (2, 83, 1.5)], [(0, 81, 3)],
              [(0, 77, .5), (.5, 81, .5), (1, 84, 2)], [(0, 83, 1), (1, 79, 1), (2, 86, 1.5)], [(0, 84, 3)], [(2, 79, .5), (2.5, 81, .5), (3, 83, 1)]]
    lead = [(i + 4, t) for i, t in enumerate(tune)] + [(i + 8, t) for i, t in enumerate(answer)]
    arrange(loop, a + a + b, drums={"k": "x.......x.x.....", "s": "....x.......x...", "h": "x.x.x.x.x.x.x.o."},
            bass="x..o..x.x..o..5.", arp="0.1.2.3.2.1.2.1.", lead=lead)
    return loop.render()


def music_lobby():  # 等人開打：放鬆但有脈動
    loop = Loop(94, 12)
    seq = [chord(9, "min7"), chord(5, "maj7"), chord(0, "maj7"), chord(7, "sus")] * 2 + [chord(2, "min7"), chord(4, "min7"), chord(5, "maj7"), chord(7, "sus")]
    lead = [(2, [(1, 76, 1), (2.5, 79, 1.5)]), (3, [(0, 81, 2.5)]), (6, [(1, 84, 1), (2.5, 83, 1.5)]), (7, [(0, 79, 2.5)]),
            (8, [(0, 81, 1), (1.5, 77, 2)]), (9, [(0, 79, 1), (1.5, 76, 2)]), (10, [(0, 81, 1), (1, 84, 2.5)]), (11, [(0, 86, 3)])]
    arrange(loop, seq, drums={"k": "x......x..x.....", "s": "....x.......x...", "h": "x.x.x.x.x.x.x.x."},
            bass="x.....x...x.....", arp="0..2..1..3..2...", lead=lead, pad_gain=0.2, bright=1400)
    return loop.render(room=2.0)


def music_hangar():  # 機庫：工業感、重鼓
    loop = Loop(138, 16)
    a = [chord(4, "min"), chord(4, "min"), chord(0), chord(2)]
    b = [chord(9, "min"), chord(0), chord(2), chord(11, "7")]
    riff = [(0, 76, .5), (.75, 76, .25), (1.5, 79, .5), (2, 78, .5), (2.75, 74, .25), (3, 71, 1)]
    high = [(0, 81, 1), (1.5, 79, .5), (2, 76, 1), (3, 79, 1)]
    lead = [(4, riff), (5, riff), (6, high), (7, [(0, 78, 1.5), (2, 81, 2)]), (12, riff), (13, high), (14, riff), (15, [(0, 83, 3.5)])]
    arrange(loop, a + a + b + a, drums={"k": "x..x..x.x..x..x.", "s": "....x.......x..x", "h": "xxoxxxoxxxoxxxox"},
            bass="x.x.o.x.x.x.o.5.", arp="..0...1...2...1.", lead=lead, pad_gain=0.11, bright=1500)
    return loop.render(room=1.0)


def music_reactor():  # 反應爐：快速琶音、緊張
    loop = Loop(150, 16)
    a = [chord(2, "min"), chord(2, "min"), chord(10), chord(0)]
    b = [chord(7, "min"), chord(10), chord(0), chord(9, "7")]
    up = [(0, 74, 1), (1, 77, 1), (2, 81, 2)]
    down = [(0, 82, 1.5), (1.5, 81, .5), (2, 77, 2)]
    lead = [(4, up), (5, [(0, 79, 1), (1, 77, .5), (1.5, 76, 2.5)]), (6, down), (7, [(0, 79, 2), (2, 76, 2)]),
            (8, [(0, 79, .75), (.75, 82, .75), (1.5, 86, 2.5)]), (9, down), (10, up), (11, [(0, 85, 3.5)])]
    arrange(loop, a + a + b + a, drums={"k": "x...x...x...x...", "s": "....x.......x...", "h": "x.o.x.o.x.o.x.oo"},
            bass="xxoxxxoxxxoxx5o5", arp="0123012301234321", lead=lead, pad_gain=0.1)
    return loop.render(room=1.2)


def music_rooftop():  # 屋頂夜景：合成器浪潮
    loop = Loop(124, 16)
    a = [chord(9, "min7"), chord(5, "maj7"), chord(0), chord(7)]
    b = [chord(2, "min7"), chord(4, "min7"), chord(5, "maj7"), chord(4, "7")]
    hook = [[(0, 81, .5), (.5, 84, .5), (1.5, 88, 1.5), (3.5, 86, .5)], [(0, 84, 1.5), (2, 81, 1.5)],
            [(0, 79, .5), (.5, 84, .5), (1.5, 88, 2)], [(0, 86, 2), (2.5, 83, 1)]]
    bridge = [[(0, 89, 2), (2, 86, 2)], [(0, 88, 2), (2, 83, 2)], [(0, 84, 1), (1, 88, 1), (2, 93, 2)], [(0, 92, 3.5)]]
    lead = [(i + 4, t) for i, t in enumerate(hook)] + [(i + 8, t) for i, t in enumerate(bridge)] + [(i + 12, t) for i, t in enumerate(hook)]
    arrange(loop, a + a + b + a, drums={"k": "x...x...x...x...", "s": "....x.......x...", "h": "..o...o...o...o."},
            bass="x.o.x.o.x.o.x.o.", arp="0.2.1.3.0.2.1.3.", lead=lead, pad_gain=0.17, bright=2200)
    return loop.render(room=1.8)


def save_ogg(path, x):
    pcm = (x * 32767).astype("<i2").tobytes()
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "2", "-i", "-",
                    "-c:a", "libvorbis", "-q:a", "3", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", path],
                   input=pcm, check=True)


NAMES = {"xiao": "小奶蛙", "wa": "奶蛙", "dan": "奶蛋", "shu": "奶鼠", "ba": "奶霸", "shi": "奶屎", "gema": "奶格瑪", "dou": "奶豆",
    "home": "首頁、設定、招式示範", "lobby": "大廳", "hangar": "場景：機庫", "reactor": "場景：反應爐", "rooftop": "場景：屋頂",
    "swing_l": "輕出招", "swing_h": "重出招", "hit_l": "輕命中", "hit_h": "重命中", "hurt": "受擊", "cast": "技能／遠程",
    "ult": "必殺", "win": "勝利", "lose": "落敗"}


def write_list():  # 每個檔案的用途、來源、授權、大小
    rows, total = [], {}
    for folder in ("music", "sfx"):
        for name in sorted(os.listdir(os.path.join(ROOT, folder))):
            if not name.endswith((".wav", ".ogg")):
                continue
            size = os.path.getsize(os.path.join(ROOT, folder, name))
            total[folder] = total.get(folder, 0) + size
            stem = name.rsplit(".", 1)[0]
            use = NAMES[stem] if folder == "music" else "%s %s" % (NAMES[stem.split("_", 1)[0]], NAMES[stem.split("_", 1)[1]])
            rows.append("| `%s/%s` | %s | 自行合成 | 本專案自有，無第三方素材 | %.1f KB |" % (folder, name, use, size / 1024))
    with open(os.path.join(ROOT, "README.md"), "w", encoding="utf-8") as f:
        f.write("# 聲音檔清單\n\n全部由 `tools/audio/make_audio.py` 用數學波形和噪音合成（這個檔案也是它產生的）："
                "沒有取樣、沒有下載素材、沒有人聲或模仿真人的聲音。\n\n"
                "原始檔合計：音樂 %.0f KB、音效 %.0f KB。音效匯入 Godot 時壓成 QOA，打進 APK 的大小約為原始檔的五分之一。\n\n"
                "| 檔案 | 用途 | 來源 | 授權 | 大小 |\n|---|---|---|---|---|\n" % (total["music"] / 1024, total["sfx"] / 1024))
        f.write("\n".join(rows) + "\n")


def main():
    os.makedirs(os.path.join(ROOT, "sfx"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "music"), exist_ok=True)
    for make in (xiao, wa, dan, shu, ba, shi, gema, dou):
        reseed(make.__name__)
        for kind, x in make().items():
            save_wav(os.path.join(ROOT, "sfx", "%s_%s.wav" % (make.__name__, kind)), unit(x) * 10 ** (PEAK[kind] / 20))
    for make in (music_home, music_lobby, music_hangar, music_reactor, music_rooftop):
        reseed(make.__name__)
        name = make.__name__[len("music_"):]
        x = make()
        save_ogg(os.path.join(ROOT, "music", name + ".ogg"), x)
        jump = np.max(np.abs(x[0] - x[-1]))
        usual = np.percentile(np.abs(np.diff(x, axis=0)), 99)
        print("%-8s %5.1fs  seam step %.4f (99th percentile step %.4f)" % (name, len(x) / RATE, jump, usual))


if __name__ == "__main__":
    main()
    write_list()
