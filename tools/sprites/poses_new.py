"""第三階段四隻的姿勢：奶霸 ba、奶屎 shi、奶格瑪 gema、奶豆 dou。寫法同 poses.py。

奶霸有手有腳；奶豆只有腳；奶屎沒有手腳，靠整坨彎、甩、壓扁；奶格瑪的模型只有上半身、手黏在臉上，
所以整座一起動：用手肘、肩膀撞，「腳」是把底座甩出去。
"""
from math import cos, hypot, pi, sin

import numpy as np

from poses import cycle, egg, move
from rig import mix


def ba():
    # 近側是戴手套的手，原本就舉在胸前；遠側垂著。手臂方向 (前, 外, 上)
    up_, hang = (1, 0.2, 0.15), (0.3, 0.35, -1)
    bend = lambda a, o=0: (a, o, a * 1.7, -a * 0.8)
    out = {}
    out |= cycle("idle", 4, lambda a: {
        "chest": (2 + 1.5 * sin(a), 0, 0), "head": (-1 - 1.5 * sin(a), 0, 0), "leg_near": bend(5 + 3 * (1 - cos(a))), "leg_far": bend(5 + 3 * (1 - cos(a))),
        "near": (1, 0.2, 0.15 + 0.1 * sin(a)), "far": (0.3, 0.4 + 0.08 * sin(a), -1)})
    step = lambda a: (24 * sin(a), 0, 8 + 26 * max(0.0, cos(a)), -8 * max(0.0, cos(a)))
    out |= cycle("walk", 8, lambda a: {
        "yaw": 54, "chest": (5, 8 * sin(a), 5 * cos(a)), "head": (-3, -7 * sin(a), -4 * cos(a)), "leg_near": step(a), "leg_far": step(a + pi),
        "near": (1, 0.3, 0.1 - 0.35 * sin(a)), "far": (0.3 + 0.6 * sin(a), 0.4, -1)})
    out["jump_0"] = {"chest": (20, 0, 0), "head": (-12, 0, 0), "leg_near": bend(36, 6), "leg_far": bend(36, 6), "near": (0.7, 0.4, -0.7), "far": (-0.5, 0.6, -1)}
    out["jump_1"] = {"root": (6, 0, 0), "chest": (-6, 0, 0), "head": (-8, 0, 0), "leg_near": (-12, 0, 14, 36), "leg_far": (-20, 0, 20, 36), "near": (0.5, 0.5, 1), "far": (0.3, 1, 0.5)}
    out["jump_2"] = {"root": (6, 0, 0), "chest": (12, 0, 0), "head": (-4, 0, 0), "leg_near": (50, 8, 80, 10), "leg_far": (40, 8, 74, 10), "near": (0.8, 0.8, 0.2), "far": (0.3, 1, 0)}
    out["fall_0"] = {"chest": (6, 0, 0), "head": (6, 0, 0), "leg_near": (24, 6, 30, 14), "leg_far": (-4, 6, 24, 24), "near": (0.5, 0.8, 0.7), "far": (0.1, 1, 0.4)}
    for i in range(4):
        out[f"flip_{i}"] = {"yaw": 68, "center": 1.0, "root": (72 * (i + 1), 0, 0), "chest": (22, 0, 0), "head": (12, 0, 0), "leg_near": (68, 0, 90, 0), "leg_far": (68, 0, 90, 0), "near": (1, 0.2, -0.4), "far": (0.7, 0.4, -0.9)}
    out["crouch_0"] = {"chest": (18, 0, 0), "head": (-14, 0, 0), "leg_near": (52, 10, 96, -44), "leg_far": (52, 10, 96, -44), "near": (1, 0.3, -0.1), "far": (0.6, 0.5, -0.9)}
    out["turn_0"] = {"yaw": 0, "leg_near": bend(6), "leg_far": bend(6), "near": up_, "far": hang}
    out["turn_1"] = {"yaw": -38, "chest": (0, 10, 0), "leg_near": bend(6), "leg_far": bend(6), "near": up_, "far": hang}
    out["guard_0"] = {"yaw": 44, "chest": (10, 0, 0), "head": (4, 0, 0), "leg_near": (4, 4, 28, -24), "leg_far": (30, 2, 42, -12), "near": (1, 0.05, 0.45), "far": (1, 0.1, 0.0)}
    out["block_0"] = {"yaw": 44, "chest": (-10, 0, 0), "head": (-4, 0, 0), "leg_near": (-6, 4, 26, -20), "leg_far": (28, 2, 44, -16), "near": (1, 0.0, 0.7), "far": (1, 0.1, 0.25)}
    out |= cycle("broken", 4, lambda a: {
        "yaw": 30, "chest": (16 + 4 * cos(a), 0, 10 * sin(a)), "head": (16, 0, 11 * sin(a + 0.9)), "leg_near": bend(15, 4), "leg_far": bend(12, 4),
        "near": (0.6, 0.3, -0.8), "far": (0.4 + 0.15 * sin(a), 0.4, -1)})
    out["hurt_0"] = {"yaw": 36, "chest": (-22, 0, -5), "head": (-14, 0, -6), "leg_near": (4, 0, 20, -18), "leg_far": (26, 0, 24, 0), "near": (1, 0.6, 0.6), "far": (0.7, 0.8, -0.1)}
    out["hurt_1"] = {"yaw": 40, "chest": (26, 0, 0), "head": (14, 0, 0), "leg_near": (-6, 0, 24, -18), "leg_far": (22, 0, 36, -14), "near": (0.9, 0.1, -0.5), "far": (0.8, 0.2, -0.7)}
    out["knockdown_0"] = {"yaw": 54, "root": (-40, 0, 0), "chest": (10, 0, 0), "leg_near": (42, 0, 36, 0), "leg_far": (22, 0, 28, 0), "near": (1, 0.5, 0.8), "far": (0.8, 0.8, 0.3), "lift": 0.12}
    out["knockdown_1"] = {"yaw": 60, "root": (-68, 0, 0), "chest": (8, 0, 0), "head": (5, 0, 0), "leg_near": (48, 0, 44, 0), "leg_far": (28, 0, 32, 0), "near": (0.8, 0.8, 0.9), "far": (0.5, 1, 0.3), "lift": 0.05}
    out["lie_0"] = {"yaw": 62, "root": (-90, 0, 0), "head": (4, 0, 0), "leg_near": (18, 4, 30, 16), "leg_far": (4, 4, 8, 26), "near": (0.6, 1, 0.4), "far": (0.1, 1, -0.4)}
    out["rise_0"] = {"yaw": 50, "chest": (38, 0, 0), "head": (-22, 0, 0), "leg_near": (28, 4, 88, -50), "leg_far": (58, 4, 84, -26), "near": (0.9, 0.2, -0.6), "far": (0.7, 0.3, -1)}
    down = {"yaw": 14, "chest": (10, 0, 0), "leg_near": bend(26, 4), "leg_far": bend(26, 4), "near": (1, 0.5, -0.2), "far": (0.4, 0.8, -0.6)}
    roar = {"yaw": 14, "chest": (-8, 0, 0), "head": (-10, 0, 0), "leg_near": bend(6), "leg_far": bend(6), "near": (0.35, 0.6, 1), "far": (0.1, 1, 0.45)}
    out["win_0"], out["win_1"], out["win_2"] = down, mix(down, roar, 0.6), roar

    idle, crouch = out["idle_0"], out["crouch_0"]
    lunge = {"leg_far": (40, 0, 46, -6), "leg_near": (-26, 0, 10, 18)}
    # 拳：手套往後拉到底再整個人揮出去
    move(out, "punch", idle, [{"yaw": 40, "dx": -0.04, "chest": (-6, -20, 0), "head": (0, 16, 0), "near": (0.2, 0.9, 0.5), "far": (0.8, 0.4, -0.4), "leg_far": (18, 0, 24, -6)},
                              {"yaw": 28, "dx": -0.1, "chest": (-10, -34, -6), "head": (0, 30, 4), "near": (-0.5, 1, 0.5), "far": (1, 0.3, -0.1), "leg_far": (28, 0, 30, -4), "leg_near": (-6, 0, 16, -10)}],
         [{"yaw": 62, "dx": 0.26, "root": (8, 0, 0), "chest": (16, 28, 0), "head": (-12, -24, 0), "near": (1, 0.0, 0.12), "far": (-0.5, 0.7, -0.8), **lunge}])
    move(out, "punch2", idle, [{"yaw": 80, "chest": (6, 22, 0), "head": (0, -28, 0), "near": up_, "far": (1, -0.2, -0.3), "leg_far": (18, 0, 24, -6)}],
         [{"yaw": 8, "dx": 0.2, "root": (0, 0, 6), "chest": (0, 4, 14), "head": (0, 26, -10), "far": (0.1, 1, 0.15), "near": (0.8, 0.8, 0.1), "leg_near": (0, 18, 6, 0), "leg_far": (16, 8, 30, -12)}])
    # 腳：高抬腿往下踩
    lift = {"yaw": 58, "root": (-24, 0, 0), "chest": (6, 0, 0), "head": (6, 0, 0), "near": (0.8, 0.7, 0.5), "far": (0.1, 1, 0), "leg_far": (58, 0, 44, 10), "leg_near": (10, 0, 12, 4)}
    move(out, "kick", idle, [mix(idle, lift, 0.6), lift],
         [{"yaw": 56, "dx": 0.18, "root": (10, 0, 0), "chest": (18, 0, 0), "head": (-10, 0, 0), "near": (0.8, 0.6, -0.4), "far": (-0.3, 1, -0.2), "leg_far": (44, 0, 30, -6), "leg_near": (-24, 0, 16, 10)}])
    move(out, "kick2", idle, [{"yaw": 150, "chest": (10, 16, 0), "head": (0, -40, 0), "near": up_, "far": (0.3, 0.9, -0.3), "leg_near": bend(20), "leg_far": bend(20)}],
         [{"yaw": 14, "dx": 0.1, "root": (0, 0, -22), "chest": (0, 0, -8), "head": (0, 26, 16), "near": (0.7, 0.8, 0.3), "far": (0.1, 1, -0.4), "leg_far": (6, 58, 0, 0), "leg_near": (4, -14, 10, -4)}], [out["turn_0"]])
    move(out, "j_punch", idle, [out["jump_2"]],
         [{"yaw": 60, "root": (26, 0, 0), "chest": (12, 18, 0), "head": (-20, -14, 0), "near": (1, 0, -0.15), "far": (-0.4, 1, 0.1), "leg_near": (8, 0, 60, 20), "leg_far": (34, 0, 76, 10)}], [out["fall_0"]])
    move(out, "j_kick", idle, [out["jump_2"]],
         [{"yaw": 58, "root": (-14, 0, 0), "chest": (12, 0, 0), "head": (4, 0, 0), "near": (0.6, 0.8, 0.6), "far": (0.1, 1, 0.4), "leg_far": (66, 0, 6, 6), "leg_near": (18, 0, 80, 10)}], [out["fall_0"]])
    # 遠程：挺胸仰頭吸氣，再向前大吼
    inhale = {"yaw": 48, "chest": (-20, 0, 0), "head": (-20, 0, 0), "near": (0.3, 1, 0.1), "far": (-0.4, 1, -0.6), "leg_near": (2, 0, 18, -16), "leg_far": (22, 0, 26, -6)}
    move(out, "shot", idle, [mix(idle, inhale, 0.6), inhale],
         [{"yaw": 58, "dx": 0.08, "chest": (28, 0, 0), "head": (-8, 0, 0), "near": (0.2, 1, -0.3), "far": (-0.7, 0.9, -0.4), "leg_near": (-20, 0, 14, 6), "leg_far": (30, 0, 40, -10)}])
    # 技1：張雙臂抓住，轉身往後摔
    wide = {"yaw": 38, "chest": (-4, 0, 0), "near": (0.5, 1, 0.3), "far": (0.3, 1, 0.1), "leg_near": bend(14), "leg_far": bend(20)}
    hug = {"yaw": 60, "dx": 0.22, "chest": (18, 0, 0), "head": (-10, 0, 0), "near": (1, -0.25, 0.1), "far": (1, -0.2, 0.0), **lunge}
    move(out, "sk1", idle, [wide], [hug],
         [{"yaw": 130, "chest": (-6, 0, 0), "head": (-4, 0, 0), "near": (0.9, 0, 0.7), "far": (0.9, 0, 0.5), "leg_near": bend(16), "leg_far": bend(16)},
          {"yaw": 236, "chest": (30, 0, 0), "head": (6, 0, 0), "near": (1, 0, -0.5), "far": (1, 0, -0.6), "leg_near": bend(24), "leg_far": bend(24)},
          {"yaw": 300 - 360, "chest": (10, 0, 0), "near": up_, "far": hang, "leg_near": bend(10), "leg_far": bend(10)}])
    # 技2：雙手抱胸半蹲不動
    stance = lambda k: {"yaw": 16, "chest": (10 + k, 0, 0), "head": (4 - k, 6, 0), "near": (1, -0.6, -0.15), "far": (1, -0.45, -0.25), "leg_near": (46, 16, 84, -38), "leg_far": (46, 16, 84, -38)}
    move(out, "sk2", idle, [mix(idle, stance(0), 0.6)], [stance(0), stance(2)])
    # 必殺：高跳後砸下
    air = {"yaw": 48, "lift": 1.0, "chest": (-10, 0, 0), "head": (-8, 0, 0), "near": (0.3, 0.6, 1), "far": (0.1, 1, 0.7), "leg_near": (44, 4, 80, 10), "leg_far": (36, 4, 74, 10)}
    slam = {"yaw": 44, "chest": (34, 0, 0), "head": (-20, 0, 0), "near": (0.8, 0.25, -0.8), "far": (0.6, 0.5, -1), "leg_near": (56, 10, 100, -44), "leg_far": (56, 10, 100, -44)}
    move(out, "ult", idle, [crouch, air, air | {"lift": 1.8}], [slam, slam | {"chest": (26, 0, 0), "head": (-14, 0, 0)}], [crouch, mix(crouch, idle, 0.6)])
    # 垂著的手臂腋下和身側相連，抬過肩會拉出一片皮；往外張時壓在水平以下
    for p in out.values():
        f, o, u = np.ravel(p.get("far", hang))
        r = hypot(f, o)
        p["far"] = (f, o, min(u, -(0.1 + 0.3 * max(o, 0) / r) * r))
    return out


def shi():
    out = egg()
    out |= cycle("idle", 4, lambda a: {"squash": 1 - 0.03 * (1 - cos(a)), "chest": (0, 0, 4 * sin(a)), "head": (0, 0, 3 * sin(a - 0.8))})
    out |= cycle("walk", 8, lambda a: {"yaw": 48, "squash": 0.95 + 0.07 * cos(2 * a), "chest": (10 + 10 * sin(2 * a), 0, 6 * sin(a)), "head": (-6 * sin(2 * a), 0, 0), "lift": 0.03 * abs(sin(a))})
    out["jump_0"] = {"squash": 0.7, "chest": (8, 0, 0)}
    out["jump_1"] = {"squash": 1.22, "widen": 1.0, "chest": (-8, 0, 0), "head": (-6, 0, 0)}
    out["jump_2"] = {"squash": 0.92, "chest": (10, 0, 0), "head": (4, 0, 0)}
    out["fall_0"] = {"squash": 1.14, "chest": (8, 0, 0), "head": (10, 0, 0)}
    out["crouch_0"] = {"squash": 0.64, "chest": (6, 0, 0)}
    out["turn_1"] = {"yaw": -38, "squash": 0.97, "chest": (0, 14, 0)}
    out["guard_0"] = {"yaw": 52, "squash": 0.8, "chest": (18, 0, 0), "head": (6, 0, 0)}
    out["block_0"] = {"yaw": 52, "squash": 0.7, "chest": (-14, 0, 0), "head": (-6, 0, 0)}
    out |= cycle("broken", 4, lambda a: {"yaw": 26, "squash": 0.86, "chest": (8 * cos(a) + 6, 0, 20 * sin(a)), "head": (8, 0, 14 * sin(a + 0.9))})
    out["hurt_0"] = {"yaw": 40, "squash": 0.94, "chest": (-30, 0, -6), "head": (-14, 0, -6)}
    out["hurt_1"] = {"yaw": 38, "squash": 0.84, "chest": (28, 0, 0), "head": (14, 0, 0)}
    out["win_0"] = {"yaw": 10, "squash": 0.72}
    out["win_1"] = {"yaw": 10, "squash": 1.18, "chest": (0, 0, -8)}
    out["win_2"] = {"yaw": 10, "squash": 1.06, "chest": (0, 0, 14), "head": (0, 0, 10)}

    idle, crouch = out["idle_0"], out["crouch_0"]
    whip = {"yaw": 56, "dx": 0.16, "squash": 1.2, "widen": 1.2, "root": (12, 0, 0), "chest": (46, 0, 0), "head": (22, 0, 0)}
    move(out, "punch", idle, [{"yaw": 50, "dx": -0.05, "squash": 0.84, "chest": (-28, 0, 0), "head": (-12, 0, 0)}], [whip])
    move(out, "punch2", idle, [{"yaw": 30, "squash": 0.86, "chest": (0, 0, -30), "head": (0, 0, -12)}],
         [{"yaw": 14, "dx": 0.14, "squash": 1.2, "widen": 1.2, "root": (0, 0, 10), "chest": (6, 0, 48), "head": (0, 14, 18)}])
    slide = {"yaw": 62, "dx": 0.2, "squash": 0.46, "chest": (-6, 0, 0), "head": (-4, 0, 0)}
    move(out, "kick", idle, [{"yaw": 54, "squash": 0.6, "chest": (14, 0, 0)}], [slide, slide | {"dx": 0.28, "squash": 0.38}], [crouch])
    move(out, "kick2", idle, [{"yaw": 160, "squash": 0.78, "chest": (0, 0, -10)}],
         [{"yaw": 20, "dx": 0.16, "root": (0, 0, -44), "squash": 1.08, "chest": (0, 0, -22), "head": (0, 10, 20)}], [out["turn_0"]])
    move(out, "j_punch", idle, [out["jump_2"]], [{"yaw": 54, "root": (30, 0, 0), "squash": 1.12, "chest": (34, 0, 0), "head": (12, 0, 0)}], [out["fall_0"]])
    move(out, "j_kick", idle, [out["jump_2"]], [{"yaw": 60, "root": (-46, 0, 0), "squash": 1.1, "chest": (20, 0, 0), "head": (12, 0, 0)}], [out["fall_0"]])
    # 遠程：轉身翹屁股拋出
    bow = {"yaw": -112, "squash": 0.92, "root": (18, 0, 0), "chest": (24, 0, 0), "head": (-10, -30, 0)}
    move(out, "shot", idle, [{"yaw": -40, "squash": 0.84}, bow | {"squash": 0.76, "root": (6, 0, 0)}], [bow | {"root": (30, 0, 0), "squash": 1.04}], [bow, out["turn_1"]])
    # 技1：原地扭
    wring = lambda a: {"yaw": 24, "squash": 0.9 + 0.06 * cos(2 * a), "chest": (0, 30 * sin(a), 14 * sin(a)), "head": (0, -20 * sin(a), 10 * sin(a - 0.9))}
    move(out, "sk1", idle, [crouch, wring(0.6)], [wring(2 * pi * i / 6) for i in range(6)])
    # 技2：塌成一灘，臉沉進地裡，再冒出來
    melt = lambda s, d, w=0.7: {"yaw": 34, "squash": s, "widen": w, "sink": d}
    move(out, "sk2", idle, [{"yaw": 36, "squash": 0.62}, melt(0.34, 0.0), melt(0.2, 0.36, 0.6)], [melt(0.16, 0.66, 0.6), melt(0.16, 0.72, 0.64)],
         [melt(0.24, 0.3, 0.6), melt(0.5, 0.0), {"yaw": 38, "squash": 1.14}])
    move(out, "ult", idle, [{"yaw": 46, "squash": 0.72, "chest": (-14, 0, 0)}, {"yaw": 48, "squash": 0.92, "chest": (-32, 0, 0), "head": (-12, 0, 0)}],
         [whip | {"root": (6, 0, 0), "chest": (34, 0, 0), "head": (6, 0, 0)}, whip | {"root": (4, 0, 0), "squash": 1.12, "chest": (28, 0, 0), "head": (2, 0, 0)}])
    return out


def gema():
    out = egg()
    out |= cycle("idle", 4, lambda a: {"yaw": 34, "root": (1.5 * sin(a), 0, 0), "lift": 0.015 * (1 - cos(a))})
    # 沒有腳：一跳一跳往前
    out |= cycle("walk", 8, lambda a: {"yaw": 46, "root": (7 + 6 * cos(2 * a), 0, 6 * sin(a)), "lift": 0.09 * abs(sin(a))})
    out["jump_0"] = {"root": (16, 0, 0)}
    out["jump_1"] = {"root": (-10, 0, 0)}
    out["jump_2"] = {"root": (12, 0, 0)}
    out["fall_0"] = {"root": (16, 0, 0)}
    for i in range(4):
        out[f"flip_{i}"] = {"yaw": 72, "center": 1.0, "root": (72 * (i + 1), 0, 0)}
    out["crouch_0"] = {"yaw": 44, "root": (24, 0, 0)}
    out["turn_1"] = {"yaw": -38}
    out["guard_0"] = {"yaw": 14, "root": (12, 0, 0)}
    out["block_0"] = {"yaw": 14, "root": (-8, 0, -4)}
    out |= cycle("broken", 4, lambda a: {"yaw": 26, "root": (10 * cos(a) + 4, 0, 13 * sin(a))})
    out["hurt_0"] = {"yaw": 44, "root": (-24, 0, -4)}
    out["hurt_1"] = {"yaw": 36, "root": (16, 0, 6)}
    out["win_0"], out["win_1"], out["win_2"] = {"yaw": 0}, {"yaw": 16, "root": (-5, 0, -4)}, {"yaw": 26, "root": (-10, 0, -6)}

    idle, crouch = out["idle_0"], out["crouch_0"]
    move(out, "punch", idle, [{"yaw": 16, "dx": -0.1, "root": (-10, 0, -8)}], [{"yaw": 74, "dx": 0.3, "root": (20, 0, 0)}])
    move(out, "punch2", idle, [{"yaw": 104, "dx": -0.04, "root": (6, 0, 0)}], [{"yaw": -4, "dx": 0.32, "root": (0, 0, 20)}])
    sweep = lambda y, r, d=0.12: {"yaw": y, "dx": d, "lift": 0.1, "root": (0, 0, r)}
    move(out, "kick", idle, [{"yaw": 130, "root": (0, 0, 8)}], [sweep(30, -52), sweep(200, -58, 0.18)], [{"yaw": 290 - 360, "root": (0, 0, -16)}])
    move(out, "kick2", idle, [{"yaw": 170, "root": (0, 0, 14)}], [sweep(20, -76, 0.2)], [sweep(-50, -30, 0.05)])
    move(out, "j_punch", idle, [out["jump_2"]], [{"yaw": 70, "root": (42, 0, 0)}], [out["fall_0"]])
    move(out, "j_kick", idle, [out["jump_2"]], [{"yaw": 40, "root": (0, 0, -60)}], [out["fall_0"]])
    glare = {"yaw": 66, "root": (-10, 0, 0)}
    move(out, "shot", idle, [mix(idle, glare, 0.6), glare], [{"yaw": 62, "dx": 0.08, "root": (13, 0, 0)}])
    low = {"yaw": 66, "root": (44, 0, 0)}
    move(out, "sk1", idle, [mix(idle, low, 0.6), low], [{"yaw": 70, "dx": 0.2, "root": (30, 0, 0)}], [{"yaw": 50, "root": (10, 0, 0)}])
    chin = lambda k: {"yaw": 26, "root": (-13 - k, 0, 0), "lift": 0.05 + 0.02 * k}
    move(out, "sk2", idle, [mix(idle, chin(0), 0.6)], [chin(0), chin(1.5), chin(3), chin(1.5)])
    move(out, "ult", idle, [{"yaw": 20, "root": (-12, 0, 0)}],
         [{"yaw": 78, "dx": 0.24, "root": (36, 0, 0)}, {"yaw": -4, "dx": 0.36, "root": (0, 0, 20)}, sweep(30, -52, 0.3), {"yaw": 74, "dx": 0.42, "root": (22, 0, 0)}])
    return out


def dou():
    out = egg()
    out |= cycle("idle", 4, lambda a: {"squash": 1 - 0.03 * (1 - cos(a)), "root": (0, 0, 2 * sin(a))})
    out |= cycle("walk", 8, lambda a: {"yaw": 48, "root": (6, 0, 7 * cos(a)), "lift": 0.05 * abs(sin(a)), "leg_near": (38 * sin(a), 0), "leg_far": (-38 * sin(a), 0)})
    out["jump_1"] = {"squash": 1.1, "root": (-10, 0, 0), "leg_near": (-20, 0), "leg_far": (-30, 0)}
    out["jump_2"] = {"squash": 0.96, "root": (10, 0, 0), "leg_near": (40, 6), "leg_far": (34, 6)}
    out["fall_0"] = {"squash": 1.06, "root": (12, 0, 0), "leg_near": (16, 10), "leg_far": (-14, 10)}
    for i in range(4):
        out[f"flip_{i}"] = {"yaw": 74, "center": 1.0, "root": (72 * (i + 1), 0, 0), "squash": 0.92, "leg_near": (36, 0), "leg_far": (36, 0)}
    out["guard_0"] = {"yaw": 54, "squash": 0.86, "root": (22, 0, 0), "leg_near": (-16, 6), "leg_far": (14, 6)}
    out["block_0"] = {"yaw": 54, "squash": 0.8, "root": (6, 0, 0), "leg_near": (-22, 6), "leg_far": (18, 6)}
    out["hurt_0"] = {"yaw": 44, "squash": 0.94, "root": (-22, 0, -4), "leg_near": (26, 6), "leg_far": (10, 6)}
    for k, y, r in (("knockdown_0", 60, -48), ("knockdown_1", 66, -74), ("lie_0", 70, -96)):
        out[k] = out[k] | {"yaw": y, "root": (r, 0, 0), "leg_near": (30, 8), "leg_far": (10, 8)}
    out["rise_0"] = {"yaw": 60, "root": (-30, 0, 0), "squash": 0.92, "leg_near": (30, 4), "leg_far": (20, 4)}
    out["win_1"] = {"yaw": 10, "squash": 1.1, "root": (0, 0, -8), "leg_near": (0, 24)}
    out["win_2"] = {"yaw": 10, "squash": 1.02, "root": (0, 0, 14), "leg_far": (0, 30)}

    idle, crouch = out["idle_0"], out["crouch_0"]
    peck = lambda r, d, l: {"yaw": 58, "dx": d, "root": (r, 0, 0), "leg_near": (l, 0), "leg_far": (-l, 0)}
    # 拳：小碎步連刺三下
    move(out, "punch", idle, [peck(-14, -0.08, 14)], [peck(30, 0.22, -30), peck(12, 0.12, 26), peck(34, 0.28, -34)])
    move(out, "punch2", idle, [{"yaw": 100, "root": (0, 0, -10), "squash": 0.92}], [{"yaw": 6, "dx": 0.3, "root": (0, 0, 28), "leg_near": (0, 34)}])
    back = lambda a, **k: {"yaw": 74, "center": 1.05, "root": (a, 0, 0), "squash": 0.96, "leg_near": (58, 0), "leg_far": (44, 0)} | k
    move(out, "kick", idle, [crouch], [back(-62, dx=0.16), back(-130, dx=0.04)], [back(-220), back(-300)])
    move(out, "kick2", idle, [{"yaw": 150, "squash": 0.9, "root": (0, 0, 8)}], [{"yaw": 14, "dx": 0.18, "lift": 0.12, "root": (0, 0, -56), "leg_far": (0, 40), "leg_near": (0, 6)}], [out["turn_0"]])
    move(out, "j_punch", idle, [out["jump_2"]], [{"yaw": 56, "root": (46, 0, 0), "squash": 1.03, "leg_near": (-30, 0), "leg_far": (-44, 0)}], [out["fall_0"]])
    move(out, "j_kick", idle, [out["jump_2"]], [{"yaw": 66, "root": (-46, 0, 0), "leg_near": (56, 0), "leg_far": (14, 0)}], [out["fall_0"]])
    twist = {"yaw": 118, "squash": 0.92, "root": (0, 0, -8), "leg_far": (14, 0)}
    move(out, "shot", idle, [mix(idle, twist, 0.6), twist], [{"yaw": 16, "dx": 0.08, "root": (6, 0, 16), "leg_near": (0, 26)}])
    ball = lambda a, h, s: {"yaw": 74, "center": 0.86 + h, "root": (a, 0, 0), "squash": s, "leg_near": (62, 0), "leg_far": (62, 0)}
    move(out, "sk1", idle, [crouch, {"yaw": 60, "squash": 0.68, "root": (14, 0, 0)}],
         [ball(60, 0.3, 0.9), ball(140, 0.5, 0.94), ball(220, 0.3, 0.9), ball(300, 0.1, 0.84)], [crouch])
    # 技2：蹲下整顆壓在地上
    press = {"yaw": 50, "squash": 0.72, "root": (40, 0, 0), "leg_near": (-26, 6), "leg_far": (-10, 6)}
    move(out, "sk2", idle, [crouch, press | {"squash": 0.8, "root": (26, 0, 0)}, press], [press | {"squash": 0.66, "root": (46, 0, 0)}])
    toss = lambda k: {"yaw": 34, "squash": 1.08 - 0.05 * k, "lift": 0.16 * (1 - k), "root": (-26 + 6 * k, 0, 0), "leg_near": (10, 10), "leg_far": (-6, 10)}
    move(out, "ult", idle, [crouch, {"yaw": 40, "squash": 0.7, "root": (18, 0, 0)}], [toss(0), toss(1), toss(0.4), toss(1)])
    return out


def frames(code):
    """格名 -> 姿勢。"""
    out = {"ba": ba, "shi": shi, "gema": gema, "dou": dou}[code]()
    if code == "dou":  # 腳很短，抬太高根部會打摺
        for p in out.values():
            for k in ("leg_near", "leg_far"):
                if k in p:
                    p[k] = [max(-22, min(22, v)) for v in p[k]]
    if code == "gema":  # 只有整座轉動和位移；底座不壓扁
        out = {k: {a: b for a, b in p.items() if a != "squash"} for k, p in out.items()}
    return out
