"""勝負畫面的循環動作：win_00…15 勝利舞、lose_00…11 落敗大哭。單位與 rig.py 相同。"""
from math import cos, pi, sin

WIN, LOSE = 16, 12


def cycle(name, n, f):
    return {f"{name}_{i:02d}": f(2 * pi * i / n) for i in range(n)}


def xiao():
    # 左右搖擺跳，雙手高舉揮舞
    def win(a):
        hop = abs(sin(a))
        s = sin(a)
        return {"yaw": 6 + 16 * s, "lift": 0.34 * hop, "squash": 0.86 + 0.16 * hop, "root": (0, 0, 13 * s),
                "chest": (-5, 0, 6 * s), "head": (-7, 0, 9 * sin(a - 0.5)), "near": (0.1, 1, 1.5 + 0.9 * sin(2 * a)),
                "far": (0.1, 1, 1.5 - 0.9 * sin(2 * a)), "leg_near": (10, 10 + 22 * max(0, -s)), "leg_far": (10, 10 + 22 * max(0, s))}
    # 坐在地上仰頭大哭，雙腳亂踢、雙手拍打
    def lose(a):
        s = sin(2 * a)
        return {"yaw": 24, "root": (-24, 0, 0), "squash": 0.94, "chest": (3 * cos(2 * a), 0, 4 * sin(a)), "head": (8 + 5 * cos(2 * a), 0, 9 * sin(a)),
                "near": (0.5, 0.9, 0.2 + 0.9 * s), "far": (0.5, 0.9, 0.2 - 0.9 * s), "leg_near": (42 + 20 * s, 10), "leg_far": (42 - 20 * s, 10)}
    return win, lose


def wa():
    # 扭腰，左右手輪流指天
    def win(a):
        s = sin(a)
        d = 0.5 - 0.5 * cos(2 * a)
        knee = 12 + 22 * (1 - d)
        up, low = [(0.1, 0.55, 1), (0.1, 0.25, 1)], [(-0.1, 0.9, -0.75), (0.5, -0.5, -0.25)]
        t = 0.5 + 0.5 * max(-1, min(1, 1.5 * s))
        arm = lambda k: [tuple(q * (1 - k) + p * k + e for p, q, e in zip(u, v, (0.9 * k * (1 - k) * 2, 0.8 * k * (1 - k) * 2, 0))) for u, v in zip(up, low)]
        leg = lambda k: (knee + 26 * k, 14, knee * 1.9 + 34 * k, -knee * 0.9)
        return {"yaw": 14 * s, "chest": (2, 10 * s, -13 * s), "head": (-6, 0, 16 * s), "root": (0, 0, 7 * s), "lift": 0.10 * d,
                "leg_near": leg(max(0, s) * d), "leg_far": leg(max(0, -s) * d), "near": arm(1 - t), "far": arm(t)}
    # 垂頭喪氣站著啜泣：肩膀一抽一抽，兩手無力晃
    def lose(a):
        s = sin(2 * a)
        k = 15 + 6 * s
        return {"yaw": 24, "chest": (22 + 5 * s, 0, 7 * sin(a)), "head": (14 + 6 * cos(2 * a), 0, 10 * sin(a - 0.5)),
                "leg_near": (k, 9, k * 1.9, -k * 0.9), "leg_far": (k, 9, k * 1.9, -k * 0.9),
                "near": [(0.45, 0.22, -1), (0.5 + 0.35 * sin(a), 0.05, -1)], "far": [(0.45, 0.22, -1), (0.5 - 0.35 * sin(a), 0.05, -1)]}
    return win, lose


def shu():
    # 跳起來轉一圈，落地再彈一下
    def win(a):
        u = a / (2 * pi)
        spin = min(1, u / 0.62)
        e = spin * spin * (3 - 2 * spin)
        air = sin(pi * spin) if spin < 1 else 0.35 * sin(pi * (u - 0.62) / 0.38)
        return {"yaw": 10 - 360 * e, "lift": 0.42 * air, "squash": 0.84 + 0.2 * min(1, air * 1.6), "head": (-6, 0, 10 * sin(a)),
                "near": (0.1, 0.9, 1.2 + 0.5 * sin(2 * a)), "far": (0.1, 0.9, 1.4 - 0.5 * sin(2 * a)),
                "leg_near": (14 * air, 10 + 24 * air), "leg_far": (-10 * air, 10 + 24 * air)}
    # 趴在地上耍賴：手腳亂踢
    def lose(a):
        s = sin(2 * a)
        return {"yaw": 42, "root": (70, 0, 0), "chest": (-10 + 3 * s, 0, 0), "head": (-30 + 5 * cos(2 * a), 0, 9 * sin(a)),
                "near": (0.9, 0.9, 0.9 + 0.8 * s), "far": (0.9, 0.9, 0.9 - 0.8 * s), "leg_near": (-20 - 34 * s, 8), "leg_far": (-20 + 34 * s, 8)}
    return win, lose


def dan():
    # 壓扁、彈起來側翻一圈、落地抖兩下
    def win(a):
        u = a / (2 * pi)
        if u < 0.19:
            return {"yaw": 6, "squash": 1 - 0.2 * sin(pi * u / 0.38)}
        if u < 0.7:
            k = (u - 0.19) / 0.51
            return {"yaw": 6, "squash": 1.04, "lift": 0.62 * sin(pi * k), "root": (0, 0, 360 * k)}
        k = (u - 0.7) / 0.3
        return {"yaw": 6, "squash": 1 - 0.17 * cos(3 * pi * k) * (1 - k), "root": (0, 0, 9 * sin(2 * pi * k))}
    # 倒在地上滾來滾去
    def lose(a):
        return {"yaw": 14 + 8 * cos(a), "squash": 0.9 + 0.04 * cos(2 * a), "root": (-6, 0, 62 + 22 * sin(a)), "dx": 0.16 * sin(a)}
    return win, lose


def shi():
    # 霜淇淋舞：壓低、扭著拉高，左右各一次，尖尖晚半拍甩過去
    def win(a):
        s = sin(a)
        up = 0.5 - 0.5 * cos(2 * a)
        return {"yaw": 4 + 8 * s, "squash": 0.72 + 0.46 * up, "widen": 0.9, "lift": 0.24 * max(0.0, up - 0.45) / 0.55, "root": (0, 0, 7 * s),
                "chest": (-3, 16 * s, 17 * s), "head": (-6, -14 * s, 20 * sin(a - 0.9))}
    # 難過到化掉：塌成一攤，一抽一抽地哭
    def lose(a):
        s = sin(2 * a)
        return {"yaw": 20, "squash": 0.60 + 0.06 * s, "widen": 0.8, "chest": (7 + 4 * s, 0, 0), "head": (8 + 5 * cos(2 * a), 0, 15 * sin(a - 0.7))}
    return win, lose


def gema():
    # 原地轉一圈，停下來往後一仰、托著下巴點頭
    def win(a):
        u = a / (2 * pi)
        k = min(1.0, u / 0.56)
        e = k * k * (3 - 2 * k)
        air = sin(pi * k) if k < 1 else 0.0
        v = max(0.0, (u - 0.56) / 0.44)
        pose = sin(pi * v)
        nod = sin(2 * pi * v) * pose
        return {"yaw": 14 - 360 * e, "lift": 0.3 * air, "root": (0, 0, -7 * pose), "chest": (6 * air - 13 * pose + 5 * nod, 0, -5 * pose)}
    # 手本來就摀在嘴邊：整個人垮下去、肩膀抽動，像掩面大哭
    def lose(a):
        s = sin(2 * a)
        return {"yaw": 22, "root": (12, 0, 5 * sin(a)), "chest": (24 + 8 * s, 0, 7 * sin(a))}
    return win, lose


def dou():
    # 左右腳輪流踢的彈跳：落地壓扁，跳起時歪向一邊
    def win(a):
        s = sin(a)
        hop = abs(s)
        kick = 22 * hop
        return {"yaw": 14 * s, "lift": 0.46 * hop, "squash": 0.76 + 0.32 * min(1.0, hop * 1.5), "root": (-5 * hop, 0, 17 * s),
                "leg_near": (0, kick if s < 0 else 4), "leg_far": (0, kick if s > 0 else 4)}
    # 賭氣跺腳：整顆扁下去，左右腳輪流跺地
    def lose(a):
        s = sin(2 * a)
        return {"yaw": 24, "squash": 0.80 + 0.04 * cos(4 * a), "root": (13 + 3 * cos(2 * a), 0, 11 * s),
                "leg_near": (16 * max(0.0, s), 8), "leg_far": (16 * max(0.0, -s), 8)}
    return win, lose


def frames(code):
    win, lose = {"xiao": xiao, "wa": wa, "shu": shu, "dan": dan, "shi": shi, "gema": gema, "dou": dou}[code]()
    return cycle("win", WIN, win) | cycle("lose", LOSE, lose)
