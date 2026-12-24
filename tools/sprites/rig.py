"""擺姿勢：對原模型的頂點做「依權重旋轉」。

座標沿用模型：面向 -Y、頭頂 +Z、腳底 z=0、身高 2。near 是 -X 側（遊戲裡靠近鏡頭），far 是 +X 側。
頭部（含眼、嘴、耳）權重固定為 1，只會整顆轉動，不會變形；四肢與身體不縮放。
"""
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra

# 每隻角色的關節位置（far 側；near 側左右對稱，除非另外寫 near_*）
RIGS = {
    "xiao": dict(mouth=(0, -0.52, 1.38), px=136, neck=(1.02, 1.33), hip=0.30, waist=(0.22, 0.95),
                 shoulder=(0.60, 0.0, 1.03), hand=(0.97, -0.05, 1.10), arm=(0.36, 0.62),
                 leg=(0.12, 0.36), hip_x=0.30),
    "wa": dict(mouth=(0, -0.26, 1.72), px=177, neck=(1.46, 1.68), hip=0.62, waist=(0.52, 1.25),
               shoulder=(0.42, -0.02, 1.34), elbow=(0.54, -0.05, 1.02), hand=(0.52, -0.14, 0.66),
               slit=1.44, arm_z=(1.28, 1.47), forearm_z=(0.94, 1.10),
               leg=(0.44, 0.66), knee=(0.22, 0.36), ankle=(0.12, 0.20), hip_x=0.20,
               knee_at=(0.24, 0.0, 0.29), ankle_at=(0.27, 0.06, 0.09)),
    "shu": dict(mouth=(-0.11, -0.41, 1.32), px=162, neck=(0.92, 1.25), hip=0.24, waist=(0.18, 0.9),
                shoulder=(0.36, 0.0, 0.86), hand=(0.68, -0.07, 0.67), arm_out=(0.0, 0.13), arm_from=0.5,
                near_shoulder=(-0.56, 0.0, 0.94), near_hand=(-0.86, -0.08, 1.17),
                leg=(0.08, 0.30), hip_x=0.28),
    "dan": dict(mouth=(0, -0.76, 1.44), px=151, neck=(0.30, 1.14), widen=0.45, hip=0.0, waist=(0.0, 0.8)),
    # 第三階段的四隻。weld：模型的頂點沿貼圖接縫斷開，先焊起來才能算權重
    "ba": dict(weld=True, mouth=(0, -0.40, 1.66), px=180, neck=(1.42, 1.66), hip=0.58, waist=(0.52, 1.15),
               shoulder=(0.42, 0.13, 1.33), hand=(0.62, -0.08, 0.71), arm=(0.52, 0.86),
               near_shoulder=(-0.33, -0.12, 1.33), near_hand=(-0.41, -0.52, 1.41), near_arm=(0.50, 0.72),
               leg=(0.34, 0.60), leg_x=(0.02, 0.24), knee=(0.22, 0.36), ankle=(0.07, 0.15), hip_x=0.38,
               knee_at=(0.37, 0.14, 0.31), near_knee_at=(-0.46, -0.15, 0.31),
               ankle_at=(0.40, 0.16, 0.11), near_ankle_at=(-0.50, -0.10, 0.11)),
    "shi": dict(weld=True, mouth=(0, -0.55, 1.37), px=150, neck=(0.70, 1.26), hip=0.0, widen=0.7, waist=(0.0, 1.0)),
    # 奶格瑪的模型只有上半身，托下巴的手和臉相連：整座一起動，只有底座會彎
    "gema": dict(weld=True, mouth=(0.05, -0.55, 1.58), px=158, neck=(0.02, 0.36), hip=0.0, waist=(0.0, 0.36)),
    "dou": dict(mouth=(-0.13, -0.92, 0.99), px=126, neck=(0.34, 0.92), widen=0.6, hip=0.36, waist=(0.26, 0.9),
                leg=(0.12, 0.56), leg_x=(0.0, 0.30), hip_x=0.37),
}


def smooth(lo, hi, v):
    t = np.clip((v - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def rotate(v, pivot, axis_angle, w):
    """每個頂點繞 pivot 轉 w * axis_angle（弧度向量）。"""
    ang = float(np.linalg.norm(axis_angle))
    if ang < 1e-6:
        return v
    k = np.asarray(axis_angle) / ang
    th = (np.asarray(w) * ang)[..., None]
    p = v - pivot
    return pivot + p * np.cos(th) + np.cross(k, p) * np.sin(th) + k * (p @ k)[..., None] * (1 - np.cos(th))


def matrix(axis_angle):
    return rotate(np.eye(3), np.zeros(3), axis_angle, np.ones(3)).T


def euler(deg):
    """(前傾, 左右轉, 側倒) 度 -> 旋轉向量。前傾往面向的方向；轉和側倒為正時朝 +X（畫面右）。"""
    pitch, turn, roll = np.radians(deg)
    m = matrix((0, 0, turn)) @ matrix((pitch, 0, 0)) @ matrix((0, roll, 0))
    return log(m)


def log(m):
    ang = np.arccos(np.clip((np.trace(m) - 1) / 2, -1, 1))
    if ang < 1e-6:
        return np.zeros(3)
    v = np.array([m[2, 1] - m[1, 2], m[0, 2] - m[2, 0], m[1, 0] - m[0, 1]])
    return v / (2 * np.sin(ang)) * ang


def between(a, b):
    """把方向 a 轉到方向 b 的旋轉向量。"""
    a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
    c = np.cross(a, b)
    s = np.linalg.norm(c)
    if s < 1e-6:
        return np.zeros(3) if a @ b > 0 else np.array([np.pi, 0, 0])
    return c / s * np.arctan2(s, a @ b)


def direction(d, side):
    """(前, 外, 上) -> 模型座標。"""
    f, o, u = d
    return np.array([o * side, -f, u], float)


def outside(v, z0, z1):
    """每個頂點離身體多遠：身體每個高度的橫切面都是橢圓，用沒有手臂的前後兩面擬合。"""
    out = np.zeros(len(v))
    pick = (v[:, 2] > z0) & (v[:, 2] < z1)
    for i, z in enumerate(np.arange(z0, z1, 0.02)):
        ring = v[abs(v[:, 2] - z - 0.01) < 0.03]
        mx, my = (ring[:, 0].min() + ring[:, 0].max()) / 2, (ring[:, 1].min() + ring[:, 1].max()) / 2
        fb = ring[abs(ring[:, 1] - my) > 0.62 * (np.ptp(ring[:, 1]) / 2)]
        A = np.column_stack([fb[:, 0] ** 2, fb[:, 0], fb[:, 1] ** 2, fb[:, 1]])
        a, b, c, d = np.linalg.lstsq(A, np.ones(len(fb)), rcond=None)[0]
        cx, cy = -b / (2 * a), -d / (2 * c)
        k = 1 + a * cx * cx + c * cy * cy
        ax, ay = np.sqrt(k / a), np.sqrt(k / c)
        m = pick & (v[:, 2] >= z) & (v[:, 2] < z + 0.02)
        q = v[m]
        rho = np.hypot((q[:, 0] - cx) / ax, (q[:, 1] - cy) / ay)
        out[m] = (rho - 1) * ax
        side = abs(q[:, 1] - cy) < 0.75 * ay  # 只算左右兩側
        out[np.flatnonzero(m)[~side]] = 0
    return out


class Rig:
    def __init__(self, code, body, edges, parts, arms=None):
        """body：主網格頂點；parts：{名稱: 頂點}，眼嘴耳跟著頭，尾巴跟著身體。
        arms：奶蛙用，每個頂點屬於哪隻手臂（-1 near、1 far、0 身體）。"""
        self.r = r = RIGS[code]
        self.code = code
        self.body = body
        self.parts = parts
        z = body[:, 2]
        self.w = w = {"head": smooth(*r["neck"], z), "chest": smooth(*r["waist"], z)}
        w["chest"] = np.maximum(w["chest"], w["head"])
        if "hand" in r:
            length = np.linalg.norm(body[edges[:, 0]] - body[edges[:, 1]], axis=1)
            g = coo_matrix((length, (edges[:, 0], edges[:, 1])), shape=(len(body),) * 2).tocsr()
            for name, side in (("near", -1), ("far", 1)):
                def at(key):
                    if name == "near" and "near_" + key in r:
                        return np.array(r["near_" + key], float)
                    return np.array(r[key], float) * (side, 1, 1)
                self.w["shoulder_" + name] = at("shoulder")
                hand = at("hand")
                if arms is not None:
                    w["arm_" + name] = (arms == side) * (1 - smooth(*r["arm_z"], z))
                    w["forearm_" + name] = (arms == side) * (1 - smooth(*r["forearm_z"], z))
                elif "arm_out" in r:
                    if name == "near":
                        off = outside(body, r["arm_from"], r["neck"][1] + 0.1)
                    w["arm_" + name] = smooth(*r["arm_out"], off) * (body[:, 0] * side > 0)
                else:
                    tip = np.argmin(np.linalg.norm(body - hand, axis=1))
                    s = dijkstra(g, directed=False, indices=tip)
                    w["arm_" + name] = 1 - smooth(*(r["near_arm"] if name == "near" and "near_arm" in r else r["arm"]), s)
                # 手臂沿肩膀的位置跟著胸口動，不管手垂得多低
                w["chest"] = np.maximum(w["chest"], w["arm_" + name])
                w["head"] = w["head"] * (1 - w["arm_" + name])
        if "leg" in r:
            for name, side in (("near", -1), ("far", 1)):
                sx = smooth(*r.get("leg_x", (-0.05, 0.05)), body[:, 0] * side) * (1 - w.get("arm_" + name, 0))
                w["leg_" + name] = (1 - smooth(*r["leg"], z)) * sx
                if "knee" in r:
                    w["shin_" + name] = (1 - smooth(*r["knee"], z)) * sx
                    w["foot_" + name] = (1 - smooth(*r["ankle"], z)) * sx
            for name in ("near", "far"):
                w["chest"] = w["chest"] * (1 - w["leg_" + name])

    def at(self, key, side):
        """關節位置：預設左右對稱，near 側可以另外寫 near_<名稱>。"""
        if side < 0 and "near_" + key in self.r:
            return np.array(self.r["near_" + key], float)
        return np.array(self.r[key], float) * (side, 1, 1)

    def pose(self, p):
        r, w = self.r, self.w
        v = self.body.copy()
        parts = {k: q.copy() for k, q in self.parts.items()}
        for name, side in (("near", -1), ("far", 1)):
            aim = p.get(name)
            if aim is not None and "hand" in r:
                sh, hand = w["shoulder_" + name], self.at("hand", side)
                aim = np.atleast_2d(np.array(aim, float))
                if "elbow" in r:
                    elbow = np.array(r["elbow"]) * (side, 1, 1)
                    up = between(elbow - sh, direction(aim[0], side))
                    fore = direction(aim[-1], side)
                    v = rotate(v, elbow, between(hand - elbow, matrix(up).T @ fore), w["forearm_" + name])
                    v = rotate(v, sh, up, w["arm_" + name])
                else:
                    v = rotate(v, sh, between(hand - sh, direction(aim[0], side)), w["arm_" + name])
            leg = p.get("leg_" + name)
            if leg is not None and "leg" in r:
                hip = np.array([r["hip_x"] * side, 0, r["hip"]])
                leg = list(leg) + [0] * (6 - len(leg))  # 抬腿, 外開, 屈膝, 腳掌, 轉, 腳掌側傾（抵銷外開，腳底才會平貼地面）
                if "knee" in r:
                    v = rotate(v, self.at("ankle_at", side), np.radians((leg[3], leg[5] * side, 0)), w["foot_" + name])
                    v = rotate(v, self.at("knee_at", side), np.radians((leg[2], 0, 0)), w["shin_" + name])
                v = rotate(v, hip, np.radians((-leg[0], -leg[1] * side, leg[4] * side)), w["leg_" + name])
        # 壓扁只動脖子以下；頭只跟著下移
        s = p.get("squash", 1.0)
        if s != 1.0:
            z0, z1 = r["neck"]
            def press(q, head):
                q = q.copy()
                wide = 1 + (1 / np.sqrt(s) - 1) * (1 - head) * p.get("widen", r.get("widen", 1.0))
                q[:, 0] *= wide
                q[:, 1] *= wide
                mid = (z0 + z1) / 2
                low = q[:, 2] * s
                q[:, 2] = low * (1 - head) + (q[:, 2] - mid * (1 - s)) * head
                return q
            v = press(v, w["head"])
            for k in parts:
                n = len(parts[k])
                parts[k] = press(parts[k], np.zeros(n) if "tail" in k else np.ones(n))
        neck = np.array([0, 0, sum(r["neck"]) / 2 * s])
        hipc = np.array([0, 0, r["hip"] * s])
        for joint, pivot in (("head", neck), ("chest", hipc)):
            a = euler(p.get(joint, (0, 0, 0)))
            v = rotate(v, pivot, a, w[joint])
            for k in parts:
                if "tail" not in k:
                    parts[k] = rotate(parts[k], pivot, a, np.ones(len(parts[k])))
        # 整隻：root 在胸口中心翻轉，yaw 最後轉
        c = np.array([0, 0, 0.8])
        for a in (euler(p.get("root", (0, 0, 0))), np.radians((0, 0, p.get("yaw", 38)))):
            v = rotate(v, c, a, np.ones(len(v)))
            for k in parts:
                parts[k] = rotate(parts[k], c, a, np.ones(len(parts[k])))
        low = min([v[:, 2].min()] + [q[:, 2].min() for k, q in parts.items() if k != "mouth"])
        if "center" in p:  # 空中翻身：身體中心固定在這個高度，不貼地
            low = (v[:, 2].min() + v[:, 2].max()) / 2 - p["center"]
            v[:, 0] -= (mid := (v[:, 0].min() + v[:, 0].max()) / 2)
            for q in parts.values():
                q[:, 0] -= mid
        shift = np.array([p.get("dx", 0.0), 0, p.get("lift", 0.0) - p.get("sink", 0.0) - low])  # sink：沉到地面下，算圖時切掉
        return v + shift, {k: q + shift for k, q in parts.items()}


def mix(a, b, t):
    """兩個姿勢之間的中間格。"""
    base = {"yaw": 38, "squash": 1.0, "dx": 0.0, "lift": 0.0, "sink": 0.0}
    out = {}
    for k in set(a) | set(b):
        if k in ("near", "far"):
            if k in a and k in b:
                x, y = np.atleast_2d(a[k]).astype(float), np.atleast_2d(b[k]).astype(float)
                if len(x) != len(y):
                    x, y = (np.vstack([q, q[-1:]]) if len(q) == 1 else q for q in (x, y))
                x, y = (q / np.linalg.norm(q, axis=1, keepdims=True) for q in (x, y))
                out[k] = x * (1 - t) + y * t
            else:
                out[k] = a.get(k, b.get(k))
            continue
        x, y = a.get(k, base.get(k)), b.get(k, base.get(k))
        n = max(np.size(x) if x is not None else 0, np.size(y) if y is not None else 0)
        def fill(q):
            if q is None:
                return np.zeros(n)
            q = np.atleast_1d(np.array(q, float))
            return np.concatenate([q, np.zeros(n - len(q))])
        m = fill(x) * (1 - t) + fill(y) * t
        out[k] = float(m[0]) if n == 1 else m
    return out
