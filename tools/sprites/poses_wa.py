"""奶蛙的姿勢（SHAM-85 精修版）。寫法同 poses.py，多兩樣東西：

- stand()：先決定兩隻腳踩在哪裡、身體在哪裡，再反推膝蓋怎麼彎，重心移動時腳才不會跟著滑。
- strike()：只寫關鍵姿勢，中間格自動補：蓄力、打出、收招各有加減速。
"""
from math import acos, atan2, cos, hypot, pi, sin, degrees, radians

from rig import mix

THIGH, SHIN, HEEL = 0.33, 0.209, 16.7   # 大腿、小腿長度；站直時小腿往後斜的角度
HIP, ANKLE = 0.62, 0.09                 # 站直時髖、腳踝的高度
STEP, GROUND = 0.25, 0.36               # 走路：腳踩在身體前後多遠、一圈裡單腳踩地的比例
WALK_YAW = 62
WALK = 10


def leg(x, down, out=6, toe=0.0):
    """腳踝在髖部前方 x、下方 down。toe：腳尖往下壓的角度。回傳 rig.py 的腿部參數。"""
    d = min(hypot(x, down), THIGH + SHIN - 0.004)
    aim = atan2(x, down)
    a = aim + acos((THIGH ** 2 + d ** 2 - SHIN ** 2) / (2 * THIGH * d))
    k = pi - acos((THIGH ** 2 + SHIN ** 2 - d ** 2) / (2 * THIGH * SHIN))
    a, k = degrees(a), degrees(k) - HEEL
    return (a, out, k, a - k + toe, 0, out)


def stand(back, front, x=0.0, hip=0.57, yaw=38, out=6, heel=0.0, **pose):
    """back、front：近側、遠側的腳在地上的位置（往前為正）；x、hip：身體的位置與高度。heel：後腳跟抬起的角度。"""
    up = 0.13 * sin(radians(heel))
    return {"yaw": yaw, "dx": x * sin(radians(yaw)),
            "leg_near": leg(back - x, hip - ANKLE - up, out, heel), "leg_far": leg(front - x, hip - ANKLE, out)} | pose


def ease(t):
    return t * t * (3 - 2 * t)


def strike(out, name, idle, wind, hit, back=None, home=None):
    """wind：蓄力的關鍵姿勢；hit：打擊的每一格；back：收招途中的關鍵姿勢；home：收招後接的站姿。"""
    home = home or idle
    s = list(wind) + [mix(wind[-1], hit[0], 0.4)]
    if name.startswith("j_"):  # 空中招收招只有 0.1 秒
        r = [mix(hit[-1], home, 0.5)]
    elif back:
        r = list(back) + [mix(back[-1], home, 0.6)]
    else:
        r = [mix(hit[-1], home, t) for t in (0.22, 0.55, 0.85)]
    for part, poses in (("s", s), ("a", hit), ("r", r)):
        for i, q in enumerate(poses):
            out[f"{name}_{part}_{i}"] = q


def stride():
    """走一圈身體要前進多少像素（遊戲座標），腳才不會滑。scripts/arena.gd 的 STRIDE 要和這裡一樣。"""
    return 2 * STEP * sin(radians(WALK_YAW)) * 177 * 2 / 3 / GROUND


def walking(i):
    """小跑步：踩地時腳相對身體等速往後，離地時收腿往前跨。"""
    def foot(u):
        u %= 1.0
        if u < GROUND:
            k = u / GROUND
            return STEP - 2 * STEP * k, 0.0, 26 * max(0.0, k - 0.7) / 0.3
        k = (u - GROUND) / (1 - GROUND)
        return -STEP + 2 * STEP * ease(k), 0.20 * sin(pi * k ** 0.8), 26 * (1 - k) ** 2 - 14 * k * sin(pi * k)
    u = i / WALK
    a = 2 * pi * u
    hip = 0.565 + 0.025 * cos(2 * (a - 2 * pi * GROUND / 2) + pi)  # 踩到正下方時最低，騰空時最高
    legs, high = {}, []
    for name, shift in (("near", 0.0), ("far", 0.5)):
        x, lift, toe = foot(u + shift)
        rise = 0.13 * sin(radians(max(toe, 0)))
        legs["leg_" + name] = leg(x, hip - ANKLE - lift - rise, 4, toe)
        high.append(lift)
    s = cos(a - 0.3)  # 近側腳在前時，近側手在後
    arm = lambda k: [(0.75 * k, 0.32, -1), (0.75 + 0.55 * k, -0.05, 0.05 + 0.45 * k)]
    return {"yaw": WALK_YAW, "lift": min(high), "chest": (11, -9 * s, 2.5 * sin(a)), "head": (-8, 8 * s, 0),
            "near": arm(-s), "far": arm(s)} | legs


def frames():
    out = {}
    low, high = (0.1, 0.42, -1), (0.35, 0.35, -0.9)
    guard = lambda b: {"near": [low, (1.0, -0.12, 0.55 + 0.16 * b)], "far": [high, (1.0, -0.12, 0.85 + 0.16 * b)]}
    BACK, FRONT = -0.10, 0.10  # 站姿：後腳、前腳

    def idle(i):  # 拳擊手的小彈步：膝蓋先沉，胸口、頭、手依序慢半拍跟上
        a = 2 * pi * i / 8
        return stand(BACK, FRONT, 0.022 * sin(a), 0.545 + 0.034 * cos(a), 40,
                     chest=(6 - 3.6 * cos(a - 0.6), 0, 2 * sin(a)), head=(-4 + 3 * cos(a - 1.2), 0, -2 * sin(a - 0.4)), **guard(cos(a - 0.9)))
    for i in range(8):
        out[f"idle_{i}"] = idle(i)
    home = out["idle_0"]
    for i in range(WALK):
        out[f"walk_{i}"] = walking(i)

    # ---- 跳躍 ----
    swing, reach = [(-0.8, 0.4, -0.8), (-0.6, 0.2, -1)], [(0.35, 0.5, 1), (0.3, 0.1, 1)]
    deep = stand(-0.10, 0.10, 0.02, 0.36, 44, 12, chest=(26, 0, 0), head=(-18, 0, 0), near=swing, far=swing)
    off = {"yaw": 42, "root": (8, 0, 0), "chest": (-6, 0, 0), "head": (-8, 0, 0), "leg_near": (-16, 4, 8, 46), "leg_far": (-26, 4, 14, 48), "near": reach, "far": reach}
    tuck = {"yaw": 40, "root": (6, 0, 0), "chest": (16, 0, 0), "head": (-8, 0, 0), "leg_near": (66, 18, 108, 10), "leg_far": (54, 18, 98, 10), "near": [(0.4, 1, 0.1), (0.8, 0.6, 0.5)], "far": [(0.4, 1, 0.1), (0.8, 0.6, 0.5)]}
    fall = {"yaw": 40, "chest": (6, 0, 0), "head": (6, 0, 0), "leg_near": (30, 12, 36, 14), "leg_far": (-2, 12, 28, 24), "near": [(0.1, 1, 0.45), (0.2, 0.7, 0.9)], "far": [(0.1, 1, 0.45), (0.2, 0.7, 0.9)]}
    brace = {"yaw": 40, "chest": (2, 0, 0), "head": (10, 0, 0), "leg_near": (18, 10, 14, -4), "leg_far": (6, 10, 10, 2), "near": [(0.0, 1, 0.8), (0.1, 0.5, 1)], "far": [(0.0, 1, 0.8), (0.1, 0.5, 1)]}
    for i, q in enumerate((mix(deep, off, 0.45), off, mix(off, tuck, 0.55), tuck)):
        out[f"jump_{i}"] = q
    for i, q in enumerate((fall, brace)):
        out[f"fall_{i}"] = q
    for i in range(6):  # 一圈六格，接在收腿的姿勢上
        out[f"flip_{i}"] = {"yaw": 68, "center": 1.0, "root": (360 / 7 * (i + 1), 0, 0), "chest": (34, 0, 0), "head": (16, 0, 0), "leg_near": (86, 8, 114, 0), "leg_far": (80, 8, 108, 0), "near": [(0.8, 0.2, -0.7), (0.7, -0.2, -0.9)], "far": [(0.8, 0.2, -0.7), (0.7, -0.2, -0.9)]}
    crouch = stand(-0.10, 0.10, 0.02, 0.36, 42, 16, chest=(24, 0, 0), head=(-18, 0, 0), near=[(0.5, 0.5, -0.8), (1, 0, -0.1)], far=[(0.5, 0.5, -0.8), (1, 0, -0.1)])
    out["crouch_0"] = crouch
    # 落地：壓到最低，再彈回站姿
    for i, q in enumerate((mix(brace, crouch, 0.7), crouch, mix(crouch, home, 0.6))):
        out[f"land_{i}"] = q

    # ---- 轉身、格擋 ----
    for i, yaw in enumerate((14, -14, -40)):  # 遊戲在轉向後倒著播，圖已經左右翻過來
        out[f"turn_{i}"] = stand(-0.04, 0.04, 0, 0.53, yaw, 9, chest=(6, -yaw * 0.25, 0), head=(-3, -yaw * 0.3, 0), **guard(0))
    shell = stand(-0.17, 0.13, -0.05, 0.50, 52, 8, chest=(16, 0, 0), head=(8, 0, 0), near=[(0.75, 0.30, -0.45), (0.45, -0.18, 1)], far=[(0.9, 0.25, -0.25), (0.3, -0.18, 1)])
    jolt = stand(-0.17, 0.13, -0.13, 0.47, 52, 8, chest=(-12, 0, 0), head=(-6, 0, 0), near=[(0.9, 0.2, 0.0), (0.0, -0.2, 1)], far=[(0.95, 0.2, 0.15), (-0.1, -0.2, 1)])
    for i, q in enumerate((mix(home, shell, 0.6), shell)):
        out[f"guard_{i}"] = q
    for i, q in enumerate((jolt, mix(jolt, shell, 0.6))):
        out[f"block_{i}"] = q
    for i in range(6):  # 破防：腳釘在原地，上半身畫圈
        a = 2 * pi * i / 6
        out[f"broken_{i}"] = stand(-0.10, 0.10, 0.05 * cos(a), 0.52 + 0.015 * cos(2 * a), 30, 12, chest=(17 + 7 * cos(a), 0, 13 * sin(a)), head=(16 + 5 * cos(a - 0.8), 0, 15 * sin(a - 0.8)),
                                 near=[(0.3 + 0.3 * cos(a - 1), 0.15, -1), (0.4 + 0.5 * cos(a - 1.5), 0, -1)], far=[(0.3 + 0.3 * cos(a - 1), 0.15, -1), (0.4 + 0.5 * cos(a - 1.5), 0, -1)])

    # ---- 受擊、倒地 ----
    flung = [[(1, 0.4, 0.0), (1, 0.1, 0.45)], [(1, 0.4, 0.25), (1, 0.1, 0.6)]]
    snap_ = stand(-0.17, 0.10, -0.12, 0.52, 36, 6, chest=(-28, 0, -7), head=(-24, 0, -8), near=flung[0], far=flung[1])
    reel = stand(-0.17, 0.10, -0.15, 0.49, 38, 6, chest=(-10, 0, -4), head=(16, 0, -4), near=[(0.8, 0.5, -0.6), (1, 0, 0.0)], far=[(0.8, 0.5, -0.5), (1, 0, 0.1)])
    fold = stand(-0.17, 0.10, -0.09, 0.45, 40, 6, chest=(34, 0, 0), head=(12, 0, 0), near=[(0.6, 0.1, -0.9), (0.9, -0.6, -0.1)], far=[(0.6, 0.1, -0.9), (0.9, -0.6, -0.1)])
    for i, q in enumerate((snap_, reel, fold, mix(fold, home, 0.4), mix(fold, home, 0.78))):
        out[f"hurt_{i}"] = q
    k0 = {"yaw": 46, "root": (-24, 0, 0), "chest": (-10, 0, 0), "head": (-14, 0, 0), "leg_near": (34, 6, 24, 10), "leg_far": (12, 6, 18, 10), "near": [(1, 0.5, 0.1), (1, 0.1, 0.6)], "far": [(1, 0.5, 0.4), (1, 0.1, 0.8)], "lift": 0.10}
    k1 = {"yaw": 56, "root": (-54, 0, 0), "chest": (12, 0, 0), "head": (4, 0, 0), "leg_near": (56, 6, 42, 0), "leg_far": (28, 6, 32, 0), "near": [(1, 0.4, 0.4), (1, 0.1, 0.8)], "far": [(1, 0.4, 0.7), (1, 0.1, 1)], "lift": 0.12}
    k2 = {"yaw": 60, "root": (-78, 0, 0), "chest": (10, 0, 0), "head": (8, 0, 0), "leg_near": (64, 8, 46, 0), "leg_far": (40, 8, 38, 0), "near": [(0.6, 0.7, 0.8), (0.6, 0.3, 1)], "far": [(0.6, 0.7, 0.8), (0.6, 0.3, 1)], "lift": 0.04}
    lie = {"yaw": 62, "root": (-90, 0, 0), "head": (5, 0, 0), "leg_near": (22, 10, 36, 20), "leg_far": (4, 12, 8, 30), "near": [(0.2, 1, -0.1), (0.1, 1, 0.3)], "far": [(0.2, 1, -0.1), (0.1, 1, 0.3)]}
    for i, q in enumerate((k0, k1, k2)):
        out[f"knockdown_{i}"] = q
    out["lie_0"] = lie
    push = {"yaw": 54, "root": (-40, 0, 0), "chest": (34, 0, 0), "head": (10, 0, 0), "leg_near": (70, 10, 96, 0), "leg_far": (50, 10, 80, 0), "near": [(-0.4, 0.6, -0.8), (-0.3, 0.3, -1)], "far": [(-0.4, 0.6, -0.8), (-0.3, 0.3, -1)]}
    squat = stand(-0.12, 0.08, 0, 0.36, 48, 12, chest=(38, 0, 0), head=(-22, 0, 0), near=[(0.7, 0.2, -0.8), (0.3, 0, -1)], far=[(0.7, 0.2, -0.8), (0.6, 0, -0.8)])
    for i, q in enumerate((push, squat, mix(squat, home, 0.6))):
        out[f"rise_{i}"] = q

    # ---- 場上勝利：蹲、彈起、雙手指天，左右各一次 ----
    for i in range(8):
        a = 2 * pi * i / 8
        s, hop = sin(a), abs(sin(a))
        up, side_ = [(0.1, 0.55, 1), (0.1, 0.15, 1)], [(-0.1, 0.9, -0.6), (0.6, -0.5, -0.1)]
        arm = lambda t: [tuple(p * (1 - t) + q * t + b * 2 * t * (1 - t) for p, q, b in zip(u, v, (0.7, 0.7, 0))) for u, v in zip(up, side_)]
        t = 0.5 + 0.5 * max(-1, min(1, 1.5 * s))
        bend = 30 * (1 - hop)
        kick_ = lambda k: (8 + bend + 24 * k, 14, 1.9 * bend + 12 + 40 * k, -0.9 * bend + 24 * k)
        out[f"win_{i}"] = {"yaw": 12 + 10 * s, "chest": (4 - 8 * hop, 6 * s, -10 * s), "head": (-6, 0, 13 * s), "root": (0, 0, 5 * s),
                           "leg_near": kick_(max(0, s) * hop), "leg_far": kick_(max(0, -s) * hop), "near": arm(1 - t), "far": arm(t)}

    # ---- 招式 ----
    straight = lambda *d: [d, d]
    cocked, chin = [(-0.85, 0.35, -0.35), (0.75, 0.05, 0.35)], [(0.35, 0.3, -0.9), (0.9, -0.1, 0.75)]
    # 拳 長掌：重心壓後腳、拉弓，再蹬後腳把手掌推到底
    load = stand(-0.10, 0.12, -0.09, 0.50, 42, near=cocked, far=[(0.85, 0.2, -0.3), (0.85, 0, 0.6)], chest=(-4, -30, 0), head=(0, 26, 0))
    palm = lambda x, tw, up: stand(-0.12, 0.46, x, 0.46, 64, heel=28, chest=(16, tw, 0), head=(-10, -tw + 2, 0), near=straight(1, 0.02, up), far=[(-0.85, 0.5, -0.45), (-0.3, 0.2, -1)])
    strike(out, "punch", home, [load], [palm(0.32, 40, 0.13), palm(0.30, 34, 0.10)])
    # 拳2 回馬掌：身體扭到背後，反手甩出去
    coil = stand(-0.10, 0.12, 0.0, 0.50, 82, chest=(8, 24, 0), head=(0, -34, 0), far=[(0.8, -0.4, -0.3), (0.2, -1, 0.1)], near=chin)
    slap = lambda x, tw, up: stand(-0.12, 0.30, x, 0.48, 12, 20, chest=(2, tw, 10), head=(0, 28, -9), far=straight(0.05, 1, up + 0.12), near=[(-0.4, 0.8, -0.4), (0.2, 0.2, 1)])
    strike(out, "punch2", home, [coil], [q | {"dx": 0.24} for q in (slap(0.20, 0, 0.18), slap(0.20, 10, 0.10))])
    # 腳 長腿：先提膝，小跳往前送，再整條腿彈直；踢完提膝跳回來。判定框很遠，不往前跳會踢不到人
    knee = {"yaw": 50, "dx": 0.04, "chest": (-6, 0, -8), "head": (4, 0, 6), "near": chin, "far": chin, "leg_far": (112, 14, 118, 20), "leg_near": (10, 6, 20, -10)}
    side_kick = lambda o, dx, tilt: {"yaw": 12, "dx": dx, "chest": (0, 0, tilt), "head": (0, 30, -tilt * 0.55), "near": [(-0.1, 0.9, -0.5), (0.4, 0.4, 0.8)], "far": [(0.1, 0.5, -0.9), (0.3, 0.8, -0.5)], "leg_far": (6, o, 0, -8), "leg_near": (4, 10, 8, -4)}
    strike(out, "kick", home, [knee], [side_kick(94, 0.80, -30) | {"lift": 0.05}, side_kick(88, 0.78, -26)], [knee | {"dx": 0.34, "lift": 0.08}])
    # 腳2 掃長腿：蹲到底，腿貼地由後往前掃
    duck = {"yaw": 22, "chest": (24, 0, -14), "head": (-10, 20, 8), "near": [(0.2, 0.7, -0.9), (0.2, 0.2, -1)], "far": [(0.4, 0.5, -0.6), (1, 0, 0.2)], "leg_near": (72, 12, 128, -54)}
    sweep = lambda yaw, f, o, dx: duck | {"yaw": yaw, "dx": dx, "leg_far": (f, o, 4, 0)}
    strike(out, "kick2", home, [duck | {"yaw": 0, "leg_far": (66, 12, 118, -50)}], [sweep(-6, 6, 66, 0.58), sweep(14, 14, 68, 0.68), sweep(38, 28, 64, 0.70)], [crouch])
    # 空中拳、空中腳：打出後維持到落地
    dive = lambda r, up: {"yaw": 62, "dx": 0.12, "root": (r, 0, 0), "chest": (10, 30, 0), "head": (-24, -26, 0), "near": straight(1, 0.02, up), "far": cocked, "leg_near": (10, 6, 70, 20), "leg_far": (40, 6, 100, 10)}
    strike(out, "j_punch", tuck, [tuck | {"yaw": 44, "chest": (6, -28, 0), "head": (0, 24, 0), "near": cocked}], [dive(30, 0.06), dive(26, 0.0)], home=fall)
    air_kick = lambda o, k: {"yaw": 14, "dx": 0.30, "root": (0, 0, -4), "chest": (0, 0, -18), "head": (0, 30, 14), "near": [(-0.2, 1, 0.1), (0.2, 0.5, 0.8)], "far": [(0.1, 0.8, -0.4), (0.4, 0.7, 0.3)], "leg_far": (8, o, k, 6), "leg_near": (64, 10, 118, 10)}
    strike(out, "j_kick", tuck, [tuck | {"yaw": 28, "chest": (10, 0, -10), "leg_far": (70, 26, 118, 10)}], [air_kick(64, 0), air_kick(60, 0)], home=fall)
    # 遠程 水彈：吸氣後仰，整個上半身甩出去吐
    behind = [(-0.8, 0.5, -0.6), (-0.3, 0.2, -1)]
    inhale = stand(-0.13, 0.12, -0.11, 0.53, 48, chest=(-22, 0, 0), head=(-24, 0, 0), near=behind, far=behind)
    spit = stand(-0.20, 0.24, 0.12, 0.49, 60, heel=18, chest=(32, 0, 0), head=(-14, 0, 0), near=[(-1, 0.5, 0.0), (-1, 0.2, 0.2)], far=[(-1, 0.5, 0.0), (-1, 0.2, 0.2)])
    strike(out, "shot", home, [mix(home, inhale, 0.5), inhale], [spit])
    # 技1 鋼索舌：四肢著地似的伏低，頭往前探；收舌時往後一扯
    prowl = stand(-0.16, 0.16, 0.0, 0.36, 58, 18, chest=(30, 0, 0), head=(-30, 0, 0), near=[(0.6, 0.6, -0.8), (0.4, 0, -1)], far=[(0.6, 0.6, -0.8), (0.4, 0, -1)])
    dart = prowl | {"dx": 0.10, "chest": (44, 0, 0), "head": (-40, 0, 0)}
    yank = stand(-0.16, 0.16, -0.10, 0.42, 54, 14, chest=(-10, 0, 0), head=(-6, 0, 0), near=[(0.8, 0.3, -0.3), (0.2, -0.3, 1)], far=[(0.8, 0.3, -0.3), (0.2, -0.3, 1)])
    strike(out, "sk1", home, [prowl | {"dx": -0.08, "chest": (16, 0, 0)}], [dart, dart | {"dx": 0.08, "chest": (40, 0, 0), "head": (-36, 0, 0)}], [yank])
    # 技2 蛙跳頂：蹲到底、雙手往後擺，再全身拉直頂出去。升空由規則移動，圖不用抬高；整段收招都還在空中
    spring = stand(-0.10, 0.10, -0.02, 0.33, 56, 16, chest=(34, 0, 0), head=(-26, 0, 0), near=swing, far=swing)
    leap = {"yaw": 64, "lift": 0.05, "root": (30, 0, 0), "head": (-14, 0, 0), "near": straight(0.15, 0.3, 1), "far": straight(0.15, 0.3, 1), "leg_near": (-14, 6, 6, 50), "leg_far": (-26, 6, 12, 50)}
    strike(out, "sk2", home, [spring], [leap, leap | {"root": (42, 0, 0)}, leap | {"root": (58, 0, 0), "leg_near": (20, 8, 56, 40), "leg_far": (6, 8, 50, 40)}, leap | {"root": (70, 0, 0), "leg_near": (54, 10, 100, 20), "leg_far": (44, 10, 94, 20)}],
           [tuck | {"root": (24, 0, 0)}, fall], home=brace)
    # 必殺 巨舌橫掃：蓄滿力轉一整圈，舌頭跟著甩出去，最後往回扯
    spread = [(0.0, 1, -0.1), (0.2, 1, 0.25)]
    spin = lambda y, c=10: stand(-0.06, 0.06, 0, 0.50, y, 12, chest=(c, 0, 0), head=(-6, 0, 0), near=spread, far=spread)
    out |= {f"ult_s_{i}": q for i, q in enumerate((stand(BACK, FRONT, -0.04, 0.42, 30, 10, chest=(20, -26, 0), head=(-10, 18, 0), near=cocked, far=chin), spin(110), spin(195), spin(280)))}
    whip = lambda y, tw, x: stand(-0.20, 0.24, x, 0.46, y, 10, chest=(16, tw, 0), head=(-10, -tw * 0.6, 0), near=[(-0.5, 0.9, 0.2), (-0.6, 0.6, 0.5)], far=[(-0.5, 0.9, 0.2), (-0.6, 0.6, 0.5)])
    out |= {f"ult_a_{i}": q for i, q in enumerate((whip(22, -16, 0.02), whip(38, -4, 0.06), whip(54, 8, 0.10), whip(62, 16, 0.12)))}
    out |= {f"ult_r_{i}": q for i, q in enumerate((mix(whip(60, 14, 0.11), yank, 0.6), yank, mix(yank, home, 0.6)))}
    return out
