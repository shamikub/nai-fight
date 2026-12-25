"""每隻角色每個動作的姿勢。單位是度；手臂方向是 (前, 外, 上)。說明見 README.md。

共通動作的格名：idle walk jump fall flip crouch turn guard block broken hurt knockdown lie rise win。
招式分三段：起手 <招式>_s、打擊 <招式>_a、收招 <招式>_r；遊戲依招式資料的時間平均分配每段的格數。
near 是靠近鏡頭的手腳，far 是另一側；yaw 0 面向鏡頭、90 面向畫面右、180 背對。
"""
from math import cos, pi, sin

from rig import mix


def cycle(name, n, f):
    return {f"{name}_{i}": f(2 * pi * i / n) for i in range(n)}


def move(out, name, idle, wind, hit, back=None):
    """wind、hit 是姿勢清單；沒給收招就用打擊到站立的中間格。"""
    for part, poses in (("s", wind), ("a", hit), ("r", back or [mix(hit[-1], idle, 0.5)])):
        for i, q in enumerate(poses):
            out[f"{name}_{part}_{i}"] = q


def small(near, far, lift=1.0):
    """小奶蛙、奶鼠：短手短腳。near、far 是站姿的手；lift 縮小遠側手往上抬的幅度（奶鼠垂著的手貼著身體，抬太高會變形）。"""
    def arm(a, f=0.0, o=0.0, u=0.0):
        return (a[0] + f, a[1] + o, a[2] + (u * lift if u > 0 and a is far else u))
    out = {}
    out |= cycle("idle", 4, lambda a: {
        "squash": 1 - 0.02 * (1 - cos(a)), "head": (2 * sin(a), 0, 0),
        "near": arm(near, u=0.18 * sin(a)), "far": arm(far, u=0.18 * sin(a))})
    out |= cycle("walk", 8, lambda a: {
        "yaw": 52, "lift": 0.05 * abs(sin(a)), "chest": (6, 10 * sin(a), 5 * cos(a)), "head": (-4, -8 * sin(a), -4 * cos(a)),
        "leg_near": (34 * sin(a), 0), "leg_far": (-34 * sin(a), 0),
        "near": arm(near, f=-0.7 * sin(a)), "far": arm(far, f=0.7 * sin(a))})
    out["jump_0"] = {"squash": 0.84, "chest": (16, 0, 0), "head": (-6, 0, 0), "near": arm(near, f=-0.5, u=-0.4), "far": arm(far, f=-0.5, u=-0.4)}
    out["jump_1"] = {"root": (8, 0, 0), "chest": (-8, 0, 0), "head": (-8, 0, 0), "near": arm(near, u=1.1), "far": arm(far, u=1.1), "leg_near": (-22, 6), "leg_far": (-34, 6)}
    out["jump_2"] = {"root": (4, 0, 0), "chest": (12, 0, 0), "near": arm(near, o=0.6, u=0.5), "far": arm(far, o=0.6, u=0.5), "leg_near": (48, 14), "leg_far": (40, 14)}
    out["fall_0"] = {"chest": (4, 0, 0), "head": (8, 0, 0), "near": arm(near, o=0.6, u=1.0), "far": arm(far, o=0.6, u=1.0), "leg_near": (16, 16), "leg_far": (-14, 16)}
    # 翻身：整隻往前翻一圈
    for i in range(4):
        out[f"flip_{i}"] = {"yaw": 68, "center": 1.0, "root": (72 * (i + 1), 0, 0), "squash": 0.9, "chest": (22, 0, 0), "head": (12, 0, 0), "near": arm(near, f=0.8), "far": arm(far, f=0.8), "leg_near": (62, 6), "leg_far": (62, 6)}
    out["crouch_0"] = {"squash": 0.76, "chest": (14, 0, 0), "head": (-8, 0, 0), "leg_near": (16, 16), "leg_far": (16, 16), "near": arm(near, f=0.4, u=-0.2), "far": arm(far, f=0.4, u=-0.2)}
    # 轉身：正面 -> 背面 -> 正面，照角度各一張
    out["turn_0"] = {"yaw": 0, "squash": 0.97}
    out["turn_1"] = {"yaw": -38, "squash": 0.97, "chest": (0, 10, 0)}
    out["guard_0"] = {"yaw": 46, "squash": 0.9, "chest": (12, 0, 0), "head": (4, 0, 0), "leg_near": (-14, 12), "leg_far": (20, 8), "near": arm((1.0, 0.25, 0.75)), "far": arm((1.0, 0.25, 0.75))}
    out["block_0"] = {"yaw": 46, "squash": 0.86, "chest": (-12, 0, 0), "head": (-8, 0, 0), "leg_near": (-22, 12), "leg_far": (24, 8), "near": arm((1.0, 0.1, 1.0)), "far": arm((1.0, 0.1, 1.0))}
    out |= cycle("broken", 4, lambda a: {
        "yaw": 30, "squash": 0.93, "chest": (8 + 6 * cos(a), 0, 13 * sin(a)), "head": (12, 0, 14 * sin(a + 0.9)),
        "near": arm(near, u=-0.7), "far": arm(far, u=-0.4), "leg_near": (6, 14), "leg_far": (0, 14)})
    out["hurt_0"] = {"yaw": 32, "squash": 0.95, "chest": (-22, 0, -6), "head": (-16, 0, -8), "near": arm(near, f=0.9, u=0.4), "far": arm(far, f=0.9, u=0.4), "leg_near": (8, 8), "leg_far": (24, 4)}
    out["hurt_1"] = {"yaw": 34, "squash": 0.92, "chest": (18, 0, 0), "head": (14, 0, 0), "near": arm(near, f=0.6, u=-0.4), "far": arm(far, f=0.6, u=-0.4), "leg_near": (-10, 8), "leg_far": (14, 8)}
    out["knockdown_0"] = {"yaw": 50, "root": (-38, 0, 0), "chest": (10, 0, 0), "near": arm(near, f=0.6, u=0.7), "far": arm(far, f=0.6, u=0.7), "leg_near": (34, 8), "leg_far": (16, 8), "lift": 0.12}
    out["knockdown_1"] = {"yaw": 58, "root": (-68, 0, 0), "chest": (10, 0, 0), "head": (6, 0, 0), "near": arm(near, o=0.6, u=0.9), "far": arm(far, o=0.6, u=0.9), "leg_near": (44, 10), "leg_far": (26, 10), "lift": 0.05}
    out["lie_0"] = {"yaw": 60, "root": (-90, 0, 0), "head": (5, 0, 0), "near": arm(near, o=0.6, u=0.2), "far": arm(far, o=0.6, u=0.2), "leg_near": (14, 14), "leg_far": (4, 14)}
    out["rise_0"] = {"yaw": 46, "root": (24, 0, 0), "squash": 0.82, "chest": (22, 0, 0), "head": (-14, 0, 0), "near": arm(near, f=0.8, u=-0.6), "far": arm(far, f=0.8, u=-0.6), "leg_near": (30, 10), "leg_far": (6, 10)}
    down = {"yaw": 12, "squash": 0.86, "chest": (6, 0, 0), "near": arm(near, u=-0.2), "far": arm(far, u=-0.2)}
    up_ = {"yaw": 12, "chest": (-6, 0, 0), "head": (-8, 0, 0), "near": arm(near, u=1.3), "far": arm(far, u=1.3), "leg_near": (12, 16), "leg_far": (-10, 16)}
    out["win_0"] = down
    out["win_1"] = mix(down, up_, 0.6)
    out["win_2"] = up_ | {"chest": (-6, 0, 8), "head": (-8, 0, 8)}
    return out


def tall():
    """奶蛙：長手長腳，有手肘和膝蓋。手臂是 [上臂方向, 前臂方向]。"""
    hang = [(0.0, 0.3, -1), (0.35, 0.05, -1)]
    fists = [(0.15, 0.45, -1), (1.0, -0.1, 0.55)]
    bend = lambda a, o=6: (a, o, a * 1.9, -a * 0.9)
    out = {}
    out |= cycle("idle", 4, lambda a: {
        "chest": (3 + 1.5 * sin(a), 0, 0), "head": (-2 - 1.5 * sin(a), 0, 0), "leg_near": bend(7 + 3 * (1 - cos(a))), "leg_far": bend(7 + 3 * (1 - cos(a))),
        "near": [fists[0], (1.0, -0.1, 0.55 + 0.12 * sin(a))], "far": [fists[0], (1.0, -0.1, 0.7 + 0.12 * sin(a))]})
    def step(a):
        return (30 * sin(a), 2, 8 + 34 * max(0.0, cos(a)), -10 * max(0.0, cos(a)))
    out |= cycle("walk", 8, lambda a: {
        "yaw": 56, "chest": (6, 10 * sin(a), 0), "head": (-4, -8 * sin(a), 0), "leg_near": step(a), "leg_far": step(a + pi),
        "near": [(-0.55 * sin(a), 0.3, -1), (0.5 - 0.5 * sin(a), 0.0, -0.7)], "far": [(0.55 * sin(a), 0.3, -1), (0.5 + 0.5 * sin(a), 0.0, -0.7)]})
    out["jump_0"] = {"chest": (24, 0, 0), "head": (-14, 0, 0), "leg_near": bend(44, 14), "leg_far": bend(44, 14), "near": [(-0.8, 0.4, -0.8), (-0.6, 0.2, -1)], "far": [(-0.8, 0.4, -0.8), (-0.6, 0.2, -1)]}
    out["jump_1"] = {"root": (8, 0, 0), "chest": (-6, 0, 0), "head": (-8, 0, 0), "leg_near": (-14, 4, 12, 40), "leg_far": (-24, 4, 20, 40), "near": [(0.35, 0.5, 1), (0.3, 0.1, 1)], "far": [(0.35, 0.5, 1), (0.3, 0.1, 1)]}
    out["jump_2"] = {"root": (6, 0, 0), "chest": (14, 0, 0), "head": (-6, 0, 0), "leg_near": (62, 16, 100, 10), "leg_far": (50, 16, 90, 10), "near": [(0.4, 1, -0.1), (0.8, 0.6, 0.3)], "far": [(0.4, 1, -0.1), (0.8, 0.6, 0.3)]}
    out["fall_0"] = {"chest": (6, 0, 0), "head": (6, 0, 0), "leg_near": (28, 12, 34, 14), "leg_far": (-4, 12, 26, 24), "near": [(0.1, 1, 0.45), (0.2, 0.7, 0.9)], "far": [(0.1, 1, 0.45), (0.2, 0.7, 0.9)]}
    for i in range(4):
        out[f"flip_{i}"] = {"yaw": 68, "center": 1.0, "root": (72 * (i + 1), 0, 0), "chest": (30, 0, 0), "head": (14, 0, 0), "leg_near": (82, 8, 110, 0), "leg_far": (82, 8, 110, 0), "near": [(0.8, 0.2, -0.7), (0.7, -0.2, -0.9)], "far": [(0.8, 0.2, -0.7), (0.7, -0.2, -0.9)]}
    out["crouch_0"] = {"chest": (22, 0, 0), "head": (-16, 0, 0), "leg_near": (58, 18, 108, -50), "leg_far": (58, 18, 108, -50), "near": [(0.5, 0.4, -0.9), (1, 0, -0.2)], "far": [(0.5, 0.4, -0.9), (1, 0, -0.2)]}
    out["turn_0"] = {"yaw": 0, "leg_near": bend(8), "leg_far": bend(8), "near": hang, "far": hang}
    out["turn_1"] = {"yaw": -38, "chest": (0, 10, 0), "leg_near": bend(8), "leg_far": bend(8), "near": hang, "far": hang}
    out["guard_0"] = {"yaw": 50, "chest": (10, 0, 0), "head": (4, 0, 0), "leg_near": (6, 8, 32, -28), "leg_far": (36, 6, 48, -12), "near": [(0.75, 0.35, -0.6), (0.6, -0.15, 1)], "far": [(0.85, 0.3, -0.45), (0.45, -0.15, 1)]}
    out["block_0"] = {"yaw": 50, "chest": (-10, 0, 0), "head": (-4, 0, 0), "leg_near": (-6, 8, 30, -24), "leg_far": (34, 6, 50, -16), "near": [(0.9, 0.2, -0.1), (0.1, -0.2, 1)], "far": [(0.95, 0.2, 0.05), (0.0, -0.2, 1)]}
    out |= cycle("broken", 4, lambda a: {
        "yaw": 30, "chest": (18 + 4 * cos(a), 0, 11 * sin(a)), "head": (18, 0, 12 * sin(a + 0.9)), "leg_near": bend(18, 10), "leg_far": bend(14, 10),
        "near": [(0.4, 0.15, -1), (0.4 + 0.2 * sin(a), 0, -1)], "far": [(0.4, 0.15, -1), (0.4 - 0.2 * sin(a), 0, -1)]})
    out["hurt_0"] = {"yaw": 36, "chest": (-24, 0, -5), "head": (-18, 0, -6), "leg_near": (4, 6, 22, -20), "leg_far": (30, 4, 26, 0), "near": [(0.9, 0.4, -0.3), (1, 0.1, 0.3)], "far": [(0.9, 0.4, 0.0), (1, 0.1, 0.4)]}
    out["hurt_1"] = {"yaw": 40, "chest": (30, 0, 0), "head": (14, 0, 0), "leg_near": (-6, 6, 26, -20), "leg_far": (24, 6, 40, -16), "near": [(0.6, 0.1, -0.9), (0.9, -0.5, -0.1)], "far": [(0.6, 0.1, -0.9), (0.9, -0.5, -0.1)]}
    out["knockdown_0"] = {"yaw": 54, "root": (-40, 0, 0), "chest": (12, 0, 0), "leg_near": (50, 6, 40, 0), "leg_far": (24, 6, 30, 0), "near": [(1, 0.4, 0.3), (1, 0.1, 0.7)], "far": [(1, 0.4, 0.6), (1, 0.1, 0.9)], "lift": 0.12}
    out["knockdown_1"] = {"yaw": 60, "root": (-68, 0, 0), "chest": (10, 0, 0), "head": (6, 0, 0), "leg_near": (56, 8, 50, 0), "leg_far": (30, 8, 34, 0), "near": [(0.5, 0.7, 0.8), (0.6, 0.3, 1)], "far": [(0.5, 0.7, 0.8), (0.6, 0.3, 1)], "lift": 0.05}
    out["lie_0"] = {"yaw": 62, "root": (-90, 0, 0), "head": (5, 0, 0), "leg_near": (22, 10, 36, 20), "leg_far": (4, 12, 8, 30), "near": [(0.2, 1, -0.1), (0.1, 1, 0.3)], "far": [(0.2, 1, -0.1), (0.1, 1, 0.3)]}
    out["rise_0"] = {"yaw": 50, "chest": (46, 0, 0), "head": (-26, 0, 0), "leg_near": (30, 10, 100, -60), "leg_far": (66, 10, 94, -28), "near": [(0.7, 0.2, -0.8), (0.3, 0, -1)], "far": [(0.7, 0.2, -0.8), (0.6, 0, -0.8)]}
    down = {"yaw": 14, "chest": (10, 0, 0), "leg_near": bend(32, 12), "leg_far": bend(32, 12), "near": [(0.1, 0.8, -0.7), (0.5, 0.2, 0.9)], "far": [(0.1, 0.8, -0.7), (0.5, 0.2, 0.9)]}
    up_ = {"yaw": 14, "chest": (-6, 0, 7), "head": (-8, 0, 7), "leg_near": (12, 14, 24, 20), "leg_far": (-8, 14, 20, 26), "near": [(0.15, 0.6, 1), (0.1, 0.05, 1)], "far": [(0.15, 0.6, 1), (0.1, 0.05, 1)]}
    out["win_0"] = down
    out["win_1"] = mix(down, up_, 0.6)
    out["win_2"] = up_
    return out


def egg():
    """奶蛋沒有手腳：用重心、傾斜、滾動和壓扁演出；臉以上不變形。"""
    out = {}
    out |= cycle("idle", 4, lambda a: {"squash": 1 - 0.025 * (1 - cos(a)), "root": (0, 0, 3 * sin(a))})
    out |= cycle("walk", 8, lambda a: {"yaw": 48, "root": (6 + 5 * cos(2 * a), 0, 15 * sin(a)), "lift": 0.05 * abs(sin(a))})
    out["jump_0"] = {"squash": 0.84, "root": (10, 0, 0)}
    out["jump_1"] = {"squash": 1.12, "root": (-14, 0, 0)}
    out["jump_2"] = {"squash": 0.96, "root": (12, 0, 0)}
    out["fall_0"] = {"squash": 1.08, "root": (18, 0, 0)}
    for i in range(4):
        out[f"flip_{i}"] = {"yaw": 92, "center": 1.0, "root": (72 * (i + 1), 0, 0), "squash": 0.94}
    out["crouch_0"] = {"squash": 0.8, "root": (8, 0, 0)}
    out["turn_0"] = {"yaw": 0, "squash": 0.97}
    out["turn_1"] = {"yaw": -38, "squash": 0.97, "root": (0, 0, -6)}
    out["guard_0"] = {"yaw": 62, "squash": 0.9, "root": (24, 0, 0)}
    out["block_0"] = {"yaw": 62, "squash": 0.83, "root": (10, 0, 0)}
    out |= cycle("broken", 4, lambda a: {"yaw": 26, "squash": 0.92, "root": (10 * cos(a) + 4, 0, 17 * sin(a))})
    out["hurt_0"] = {"yaw": 62, "squash": 0.94, "root": (-24, 0, -4)}
    out["hurt_1"] = {"yaw": 36, "squash": 0.88, "root": (14, 0, 6)}
    out["knockdown_0"] = {"yaw": 84, "root": (-48, 0, 0), "lift": 0.14}
    out["knockdown_1"] = {"yaw": 94, "root": (-76, 0, 0), "lift": 0.06}
    out["lie_0"] = {"yaw": 100, "root": (-98, 0, 0)}
    out["rise_0"] = {"yaw": 84, "root": (-34, 0, 0), "squash": 0.92}
    out["win_0"] = {"yaw": 10, "squash": 0.84}
    out["win_1"] = {"yaw": 10, "squash": 1.1, "root": (0, 0, -8)}
    out["win_2"] = {"yaw": 10, "squash": 1.02, "root": (0, 0, 14)}
    return out


def xiao_moves(out):
    idle, crouch = out["idle_0"], out["crouch_0"]
    back = (-0.9, 0.5, -0.2)
    # 手很短：打擊格要轉向鏡頭、整隻往前傾，用遠側的手打，手才不會貼在肚子上看不見
    low = crouch | {"squash": 0.76, "chest": (20, 0, 0), "near": back, "far": back}
    move(out, "punch", idle, [{"yaw": 34, "dx": -0.06, "root": (0, 0, -9), "chest": (0, -18, -6), "head": (0, 14, 4), "far": (-0.5, 1, 0.3), "near": (0.5, 0.9, 0.3), "leg_far": (14, 6)}],
         [{"yaw": 16, "dx": 0.36, "root": (0, 0, 14), "chest": (4, 6, 12), "head": (0, 22, -12), "far": (0.15, 1, 0.62), "near": (-0.6, 0.9, 0.1), "leg_near": (0, 34), "leg_far": (12, 6)}])
    move(out, "punch2", idle, [{"yaw": 30, "squash": 0.84, "root": (0, 0, 6), "chest": (10, 0, 8), "head": (0, 10, -6), "far": (0.2, 1, -0.7), "near": (-0.3, 1, 0.3)}],
         [{"yaw": 8, "dx": 0.28, "lift": 0.1, "squash": 1.04, "root": (0, 0, 4), "chest": (-6, 6, 6), "head": (-6, 22, -4), "far": (0.1, 0.7, 1.3), "near": (-0.2, 1, -0.5), "leg_near": (-10, 26), "leg_far": (24, 6)}])
    move(out, "punch3", idle, [{"yaw": 52, "squash": 0.88, "chest": (20, 0, 0), "head": (-8, 0, 0), "near": back, "far": back}],
         [{"yaw": 66, "dx": 0.26, "root": (-8, 0, 0), "chest": (-22, 0, 0), "head": (2, 0, 0), "near": (-0.8, 1, 0.5), "far": (-0.8, 1, 0.5), "leg_near": (-20, 6), "leg_far": (22, 6)}])
    move(out, "kick", idle, [{"yaw": 52, "squash": 0.84, "chest": (16, 0, 0), "near": back, "far": back}],
         [{"yaw": 70, "dx": 0.16, "lift": 0.22, "root": (-52, 0, 0), "chest": (14, 0, 0), "head": (12, 0, 0), "near": (-0.3, 1, 0.4), "far": (-0.3, 1, 0.4), "leg_near": (48, 0), "leg_far": (48, 0)}])
    move(out, "kick2", idle, [{"yaw": 110, "squash": 0.88, "chest": (14, 14, 0), "head": (0, -50, 0), "near": (0.6, 0.7, 0.2), "far": (0.6, 0.7, 0.2)}],
         [{"yaw": 172, "dx": 0.1, "lift": 0.12, "root": (0, 0, 46), "chest": (0, 0, -12), "head": (0, -58, -14), "near": (0.2, 1, 0.5), "far": (0, 1, 0.4), "leg_near": (0, 44), "leg_far": (0, 6)}],
         [{"yaw": 290 - 360, "squash": 0.94, "root": (0, 0, 6), "head": (0, 40, 0), "leg_near": (0, 14)}, out["turn_0"]])
    move(out, "j_punch", idle, [out["jump_2"]],
         [{"yaw": 24, "root": (16, 0, 26), "chest": (4, 6, 10), "head": (0, 20, -18), "far": (0.15, 1, 0.5), "near": (-0.4, 1, 0.5), "leg_near": (-14, 26), "leg_far": (30, 6)}], [out["fall_0"]])
    move(out, "j_kick", idle, [out["jump_2"]],
         [{"yaw": 66, "root": (-28, 0, 0), "chest": (10, 0, 0), "head": (14, 0, 0), "near": (-0.4, 1, 0.7), "far": (-0.4, 1, 0.7), "leg_near": (58, 2), "leg_far": (6, 6)}], [out["fall_0"]])
    lean = {"yaw": 48, "chest": (-20, 0, 0), "head": (-12, 0, 0), "near": back, "far": back, "leg_far": (16, 4)}
    move(out, "shot", idle, [mix(idle, lean, 0.6), lean],
         [{"yaw": 58, "dx": 0.1, "chest": (24, 0, 0), "head": (-2, 0, 0), "near": (-1, 0.7, 0.4), "far": (-1, 0.7, 0.4), "leg_near": (-18, 4), "leg_far": (16, 4)}])
    fly = {"yaw": 74, "dx": 0.2, "center": 0.78, "root": (78, 0, 0), "head": (-6, 0, 0), "near": (-0.3, 0.4, -1), "far": (-0.3, 0.4, -1), "leg_near": (-16, 6), "leg_far": (-28, 6)}
    move(out, "sk1", idle, [mix(idle, low, 0.6), low], [fly, fly | {"root": (86, 0, 0), "leg_near": (-28, 6), "leg_far": (-16, 6)}], [out["rise_0"], crouch])
    rise = {"yaw": 34, "lift": 0.55, "chest": (-8, 0, 0), "head": (-10, 0, 0), "near": (0.1, 0.35, 1), "far": (0.1, 0.35, 1), "leg_near": (-6, 4), "leg_far": (-14, 4)}
    move(out, "sk2", idle, [low], [rise, rise | {"lift": 0.85, "leg_near": (34, 12), "leg_far": (26, 12)}], [out["fall_0"] | {"lift": 0.4}, crouch])
    air = {"yaw": 40, "lift": 0.75, "chest": (10, 0, 0), "near": (0.1, 0.8, 1), "far": (0.1, 0.8, 1), "leg_near": (56, 14), "leg_far": (56, 14)}
    sit = {"yaw": 34, "squash": 0.84, "root": (-14, 0, 0), "chest": (10, 0, 0), "head": (6, 0, 0), "near": (0, 1, -0.4), "far": (0, 1, -0.4), "leg_near": (78, 22), "leg_far": (78, 22)}
    move(out, "ult", idle, [low, air], [sit, sit | {"squash": 0.92, "near": (0, 1, 0.5), "far": (0, 1, 0.5)}], [sit | {"squash": 0.96}, out["rise_0"]])


def shu_moves(out):
    idle, crouch = out["idle_0"], out["crouch_0"]
    up_, down = (0.4, 0.7, 1), (0.1, 1.0, -0.55)
    # 打擊格同小奶蛙：轉向鏡頭、往前傾，用遠側的手
    move(out, "punch", idle, [{"yaw": 34, "dx": -0.06, "root": (0, 0, -8), "chest": (0, -16, -5), "head": (0, 12, 4), "near": (-0.2, 0.8, 1), "far": (-0.2, 1, -0.6), "leg_far": (14, 6)}],
         [{"yaw": 12, "dx": 0.36, "root": (0, 0, 14), "chest": (4, 4, 12), "head": (0, 20, -14), "near": (0.1, 0.7, 0.9), "far": (0.1, 1, 0.55), "leg_near": (0, 32), "leg_far": (12, 6)}])
    move(out, "punch2", idle, [{"yaw": 46, "chest": (6, 14, -4), "near": up_, "far": (0.7, 0.7, -0.4)}],
         [{"yaw": 4, "dx": 0.14, "chest": (4, 4, 14), "head": (0, 26, -8), "near": (0.1, 0.7, 0.9), "far": (0.1, 1, -0.05), "leg_near": (0, 22), "leg_far": (6, 8)}])
    move(out, "punch3", idle, [{"yaw": 40, "chest": (-12, 0, 0), "near": (0, 0.6, 1), "far": down, "leg_far": (14, 4)}],
         [{"yaw": 24, "dx": 0.32, "root": (0, 0, 8), "chest": (10, 8, 8), "head": (-6, 12, -8), "near": (0.6, 0.6, 1), "far": (0.2, 1, 0.75), "leg_near": (0, 30), "leg_far": (20, 4)},
          {"yaw": 10, "dx": 0.42, "root": (0, 0, 20), "chest": (12, 0, 12), "head": (-6, 20, -18), "near": (0.6, 0.8, 0.5), "far": (0.2, 1, 0.1), "leg_near": (0, 36), "leg_far": (20, 4)}])
    leg = {"yaw": 70, "dx": 0.12, "root": (-40, 0, 0), "chest": (12, 0, 0), "head": (10, 0, 0), "near": (0, 0.7, 1), "far": down, "leg_near": (58, 0), "leg_far": (4, 4)}
    curl = lambda a: {"yaw": 68, "center": 1.0, "root": (a, 0, 0), "squash": 0.9, "chest": (20, 0, 0), "head": (12, 0, 0), "near": (0.9, 0.7, 0.5), "leg_near": (56, 6), "leg_far": (56, 6)}
    move(out, "kick", idle, [mix(idle, leg, 0.4)], [leg], [curl(-150), curl(-260)])
    move(out, "kick2", idle, [{"yaw": 128, "squash": 0.9, "chest": (18, 10, 0), "head": (0, -40, 0), "near": up_}],
         [{"yaw": 262 - 360, "dx": -0.1, "squash": 0.9, "chest": (34, 0, 0), "head": (-16, 30, 0), "near": up_, "leg_near": (20, 8), "leg_far": (-10, 8)},
          {"yaw": 300 - 360, "dx": -0.05, "squash": 0.9, "chest": (26, 0, 0), "head": (-12, 30, 0), "near": up_}], [out["turn_0"]])
    move(out, "j_punch", idle, [out["jump_2"]],
         [{"yaw": 20, "root": (14, 0, 26), "chest": (4, 4, 10), "head": (0, 18, -18), "near": (0.1, 0.7, 1), "far": (0.2, 1, 0.4), "leg_near": (-14, 24), "leg_far": (30, 6)}], [out["fall_0"]])
    move(out, "j_kick", idle, [out["jump_2"]],
         [{"yaw": 66, "root": (-26, 0, 0), "chest": (10, 0, 0), "head": (12, 0, 0), "near": (0, 0.7, 1), "leg_near": (58, 2), "leg_far": (6, 6)}], [out["fall_0"]])
    cock = {"yaw": 96, "chest": (0, 20, -8), "head": (0, -36, 0), "near": (0, 0.7, 1), "far": (0.5, 1, -0.5), "leg_near": (12, 4)}
    move(out, "shot", idle, [mix(idle, cock, 0.6), cock],
         [{"yaw": 2, "dx": 0.1, "chest": (4, 0, 18), "head": (0, 28, -12), "near": (0, 0.8, 0.8), "far": (0.1, 1, 0.0), "leg_near": (0, 24), "leg_far": (0, 6)}])
    low = crouch | {"yaw": 56, "squash": 0.78, "chest": (30, 0, 0), "head": (-18, 0, 0)}
    dash = {"yaw": 74, "dx": 0.2, "center": 0.66, "root": (76, 0, 0), "head": (-10, 0, 0), "near": (0.25, 0.5, 1), "far": (0.2, 1, -0.6), "leg_near": (-14, 6), "leg_far": (-30, 6)}
    move(out, "sk1", idle, [low], [dash, dash | {"root": (84, 0, 0), "leg_near": (-30, 6), "leg_far": (-14, 6)}], [out["rise_0"], crouch])
    drill = lambda y, h: {"yaw": y, "lift": h, "chest": (-4, 0, 0), "head": (-14, 0, 0), "near": (0.1, 0.4, 1), "leg_near": (-10, 2), "leg_far": (-10, 2)}
    move(out, "sk2", idle, [low], [drill(60, 0.35), drill(180, 0.6), drill(300, 0.8)], [out["fall_0"] | {"lift": 0.4}, crouch])
    paw = lambda k: {"yaw": 28 - 16 * k, "dx": 0.2 + 0.08 * k, "root": (0, 0, 6 + 14 * k), "chest": (12, 6, 10), "head": (-8, 16, -8 - 8 * k), "near": (0.7, 0.6, 1 - 0.7 * k), "far": (0.2, 1, 0.8 - 0.65 * k), "leg_near": (-10 + 20 * k, 26), "leg_far": (24 - 20 * k, 4)}
    move(out, "ult", idle, [low, dash | {"center": 0.8, "root": (50, 0, 0)}], [paw(0), paw(0.5), paw(1), paw(0.35)], [mix(paw(1), idle, 0.5)])


def wa_moves(out):
    idle, crouch = out["idle_0"], out["crouch_0"]
    cocked, fist = [(-0.7, 0.4, -0.5), (0.7, 0, 0.3)], [(0.2, 0.4, -1), (1, -0.1, 0.5)]
    straight = lambda *d: [d, d]
    lunge = {"leg_far": (52, 5, 56, -4), "leg_near": (-34, 6, 10, 24)}
    move(out, "punch", idle, [{"yaw": 48, "chest": (-2, -24, 0), "head": (0, 20, 0), "near": cocked, "far": [(0.8, 0.2, -0.4), (0.8, 0, 0.6)], "leg_far": (24, 5, 30, -6), "leg_near": (-6, 6, 14, -8)}],
         [{"yaw": 62, "dx": 0.1, "chest": (12, 30, 0), "head": (-8, -28, 0), "near": straight(1, 0.02, 0.1), "far": [(-0.8, 0.5, -0.5), (-0.2, 0.2, -1)], **lunge}])
    move(out, "punch2", idle, [{"yaw": 78, "chest": (6, 20, 0), "head": (0, -30, 0), "far": [(0.8, -0.3, -0.3), (0.3, -1, 0.1)], "near": fist, "leg_far": (24, 5, 30, -6), "leg_near": (-6, 6, 14, -8)}],
         [{"yaw": 8, "dx": 0.1, "chest": (0, 6, 14), "head": (0, 28, -8), "far": straight(0.05, 1, 0.12), "near": [(-0.3, 0.8, -0.5), (0.3, 0.1, 1)], "leg_near": (4, 24, 8, 0), "leg_far": (24, 20, 44, -14)}])
    move(out, "kick", idle, [{"yaw": 34, "chest": (6, 0, -8), "head": (0, 10, 6), "near": fist, "far": fist, "leg_far": (70, 14, 96, 0), "leg_near": (8, 4, 16, -8)}],
         [{"yaw": 12, "dx": 0.08, "chest": (0, 0, -26), "head": (0, 30, 14), "near": [(-0.1, 0.9, -0.5), (0.4, 0.4, 0.8)], "far": [(0.1, 0.5, -0.9), (0.3, 0.8, -0.5)], "leg_far": (6, 86, 0, 0), "leg_near": (4, 8, 10, -6)}])
    duck = {"yaw": 24, "chest": (24, 0, -14), "head": (-10, 20, 8), "near": [(0.2, 0.7, -0.9), (0.2, 0.2, -1)], "far": [(0.4, 0.5, -0.6), (1, 0, 0.2)], "leg_near": (72, 12, 128, -54)}
    move(out, "kick2", idle, [duck | {"leg_far": (66, 12, 118, -50)}], [duck | {"yaw": 14, "leg_far": (12, 66, 4, 0)}, duck | {"yaw": 44, "leg_far": (30, 62, 6, 0)}], [crouch])
    move(out, "j_punch", idle, [out["jump_2"]],
         [{"yaw": 62, "root": (28, 0, 0), "chest": (10, 28, 0), "head": (-22, -24, 0), "near": straight(1, 0.02, 0.0), "far": cocked, "leg_near": (10, 6, 70, 20), "leg_far": (40, 6, 100, 10)}], [out["fall_0"]])
    move(out, "j_kick", idle, [out["jump_2"]],
         [{"yaw": 14, "chest": (0, 0, -24), "head": (0, 30, 12), "near": [(-0.2, 1, 0.1), (0.2, 0.5, 0.8)], "far": [(0.1, 0.8, -0.4), (0.4, 0.7, 0.3)], "leg_far": (8, 74, 0, 10), "leg_near": (60, 10, 116, 10)}], [out["fall_0"]])
    lean = {"yaw": 50, "chest": (-20, 0, 0), "head": (-22, 0, 0), "near": [(-0.8, 0.5, -0.6), (-0.3, 0.2, -1)], "far": [(-0.8, 0.5, -0.6), (-0.3, 0.2, -1)], "leg_near": (4, 6, 26, -22), "leg_far": (28, 6, 34, -8)}
    move(out, "shot", idle, [mix(idle, lean, 0.6), lean],
         [{"yaw": 60, "dx": 0.06, "chest": (30, 0, 0), "head": (-12, 0, 0), "near": [(-1, 0.5, -0.1), (-1, 0.2, 0.1)], "far": [(-1, 0.5, -0.1), (-1, 0.2, 0.1)], "leg_near": (-20, 6, 14, 6), "leg_far": (32, 6, 44, -12)}])
    low = {"yaw": 56, "chest": (30, 0, 0), "head": (-24, 0, 0), "near": [(0.5, 0.5, -0.8), (0.5, 0, -0.9)], "far": [(0.5, 0.5, -0.8), (0.5, 0, -0.9)], "leg_near": (62, 20, 112, -50), "leg_far": (62, 20, 112, -50)}
    move(out, "sk1", idle, [low | {"chest": (14, 0, 0), "head": (-30, 0, 0)}], [low | {"dx": 0.06, "chest": (36, 0, 0), "head": (-28, 0, 0)}], [low, crouch])
    leap = {"yaw": 64, "lift": 0.6, "root": (34, 0, 0), "head": (-14, 0, 0), "near": straight(0.15, 0.3, 1), "far": straight(0.15, 0.3, 1), "leg_near": (-14, 6, 10, 44), "leg_far": (-26, 6, 18, 44)}
    move(out, "sk2", idle, [low], [leap, leap | {"lift": 0.8, "root": (62, 0, 0), "leg_near": (50, 10, 96, 20), "leg_far": (40, 10, 90, 20)}], [out["fall_0"] | {"lift": 0.35}, crouch])
    spread = [(0.0, 1, -0.2), (0.2, 1, 0.2)]
    spin = lambda y: {"yaw": y, "chest": (10, 0, 0), "head": (-6, 0, 0), "near": spread, "far": spread, "leg_near": (10, 10, 24, -12), "leg_far": (24, 10, 34, -8)}
    move(out, "ult", idle, [spin(120), spin(215)], [spin(300 - 360) | {"yaw": 30}, spin(66) | {"chest": (18, 0, 0), "dx": 0.06}], [mix(spin(66), idle, 0.5)])


def dan_moves(out):
    idle, crouch = out["idle_0"], out["crouch_0"]
    roll = lambda a, **k: {"yaw": 90, "root": (a, 0, 0)} | k
    move(out, "punch", idle, [{"yaw": 54, "root": (-22, 0, 0), "dx": -0.08}], [{"yaw": 56, "root": (34, 0, 0), "dx": 0.26, "squash": 1.04}])
    move(out, "punch2", idle, [{"yaw": 60, "root": (-34, 0, 0), "lift": 0.24, "squash": 1.08}], [{"yaw": 62, "root": (58, 0, 0), "dx": 0.3}])
    move(out, "kick", idle, [{"yaw": 60, "squash": 0.84, "root": (10, 0, 0)}], [{"yaw": 88, "root": (-42, 0, 0), "dx": 0.3}])
    move(out, "kick2", idle, [roll(-26)], [roll(110, dx=0.12, lift=0.1), roll(220, dx=0.28, lift=0.1)], [roll(320, dx=0.14)])
    move(out, "j_punch", idle, [out["jump_2"]], [{"yaw": 54, "root": (48, 0, 0), "squash": 1.04}], [out["fall_0"]])
    move(out, "j_kick", idle, [roll(-60)], [roll(-150, squash=0.96), roll(-200, squash=0.96)], [roll(-300)])
    lean = {"yaw": 48, "root": (-28, 0, 0), "squash": 0.94}
    move(out, "shot", idle, [mix(idle, lean, 0.6), lean], [{"yaw": 50, "root": (28, 0, 0), "lift": 0.1, "dx": 0.08, "squash": 1.05}])
    move(out, "sk1", idle, [crouch, roll(52, squash=0.9)], [roll(100), roll(190), roll(280), roll(370)], [roll(20), crouch])
    drop = {"yaw": 40, "squash": 1.1, "lift": 0.6, "root": (-8, 0, 0)}
    move(out, "sk2", idle, [crouch, drop], [{"yaw": 40, "squash": 0.8}, {"yaw": 40, "squash": 0.9}], [{"yaw": 40, "squash": 0.96}])
    move(out, "ult", idle, [{"yaw": 24, "squash": 0.85, "root": (6, 0, 5)}, {"yaw": 24, "squash": 0.81, "root": (6, 0, -5)}],
         [{"yaw": 16, "squash": 1.14, "lift": 0.2, "root": (-8, 0, 0)}, {"yaw": 16, "squash": 1.08, "lift": 0.1, "root": (-4, 0, 6)}])


def frames(code):
    if code in ("ba", "shi", "gema", "dou"):
        import poses_new
        return poses_new.frames(code)
    out = {"xiao": lambda: small((0.1, 1.0, 0.2), (0.1, 1.0, 0.2)), "wa": tall, "dan": egg,
           "shu": lambda: small((0.1, 0.8, 0.75), (0.1, 1.0, -0.55), lift=0.4)}[code]()
    {"xiao": xiao_moves, "wa": wa_moves, "dan": dan_moves, "shu": shu_moves}[code](out)
    return out
