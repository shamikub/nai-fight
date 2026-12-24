"""模型 + poses.py -> 每格一張 768x768 透明 PNG（腳底 (384, 720)）。

python render.py <角色代號> <模型.blend> <輸出目錄> [--size 768] [--samples 24] [--only 名稱,名稱] [--part 0/2]
"""
import argparse, json, math, os, shutil, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
import bmesh
import numpy as np
from mathutils import Vector
from poses import frames
from rig import RIGS, Rig, outside

ap = argparse.ArgumentParser()
ap.add_argument("code"); ap.add_argument("model"); ap.add_argument("out")
ap.add_argument("--size", type=int, default=768)
ap.add_argument("--samples", type=int, default=24)
ap.add_argument("--threads", type=int, default=2)
ap.add_argument("--only", default="")
ap.add_argument("--part", default="0/1")
ap.add_argument("--portrait", action="store_true", help="只算選角用的 <代號>_front、<代號>_side")
a = ap.parse_args()
os.makedirs(a.out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=os.path.abspath(a.model), use_scripts=False)
bpy.context.view_layer.update()
scene = bpy.context.scene

meshes = [o for o in bpy.data.objects if o.type == "MESH"]
if RIGS[a.code].get("weld"):
    for o in meshes:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bm.to_mesh(o.data)
        bm.free()
coords = {}
for o in meshes:  # 頂點改成世界座標，之後直接寫回姿勢
    n = len(o.data.vertices)
    c = np.empty(n * 3)
    o.data.vertices.foreach_get("co", c)
    m = np.array(o.matrix_world)
    coords[o] = c.reshape(-1, 3) @ m[:3, :3].T + m[:3, 3]
for o in meshes:
    o.parent = None
    o.matrix_world = np.eye(4).tolist()
    if o.data.has_custom_normals:  # 原本的法線是站姿的，變形後要重算
        bpy.context.view_layer.objects.active = o
        with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o]):
            bpy.ops.mesh.customdata_custom_splitnormals_clear()
    o.data.shade_smooth()
body = max(meshes, key=lambda o: len(o.data.vertices))


def free_arms(ob, v, slit):
    """奶蛙的手臂和身側的皮膚連在一起：沿交界切開、兩邊各自補面。站姿外形不變。回傳頂點與手臂標記。"""
    arm = np.where(outside(v, 0.62, 1.6) > 0.012, np.sign(v[:, 0]), 0)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    tag = bm.verts.layers.int.new("arm")
    for q, co, t in zip(bm.verts, v, arm):
        q.co = co
        q[tag] = int(t)
    uv = bm.loops.layers.uv.active
    inside = {f: next((s for s in (-1, 1) if all(q[tag] == s for q in f.verts)), 0) for f in bm.faces}
    # 只留每側最大的一塊，零碎的小塊併回周圍
    seen, blobs = set(), {-1: [], 0: [], 1: []}
    for f in bm.faces:
        if f in seen:
            continue
        seen.add(f)
        blob, todo_f = [], [f]
        while todo_f:
            g = todo_f.pop()
            blob.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h not in seen and inside[h] == inside[f]:
                        seen.add(h)
                        todo_f.append(h)
        blobs[inside[f]].append(blob)
    for kind, group in blobs.items():
        for blob in sorted(group, key=len)[:-1]:
            side = int(np.sign(np.mean([q.co.x for g in blob for q in g.verts])))
            for g in blob:
                inside[g] = side if kind == 0 else 0
    holes = {tuple(e.verts) for e in bm.edges if e.is_boundary}  # 模型本來就有的開口不動
    cut = [e for e in bm.edges if len(e.link_faces) == 2
           and inside[e.link_faces[0]] != inside[e.link_faces[1]] and max(q.co.z for q in e.verts) < slit]
    bmesh.ops.split_edges(bm, edges=cut)
    for q in bm.verts:
        kinds = {inside[f] for f in q.link_faces}
        q[tag] = max(kinds, key=abs) if len(kinds) == 1 or q.co.z >= slit - 0.03 else 0
    # 切口的每一條邊界鏈：首尾相接補成一個面
    left = {e for e in bm.edges if e.is_boundary and tuple(e.verts) not in holes}
    made, tiny, inside_of = [], 0, {}
    while left:
        e = left.pop()
        kind = inside[e.link_faces[0]]
        chain = list(e.verts)
        for end in (-1, 0):
            while True:
                nxt = next((x for x in chain[end].link_edges if x in left and inside.get(x.link_faces[0]) == kind), None)
                if nxt is None:
                    break
                left.remove(nxt)
                o = nxt.other_vert(chain[end])
                if o in chain:
                    break
                chain.append(o) if end == -1 else chain.insert(0, o)
        if len(chain) > 8:
            for _ in range(12):  # 沿切口磨平鋸齒
                at = [q.co.copy() for q in chain]
                for i in range(1, len(chain) - 1):
                    chain[i].co = (at[i - 1] + at[i] * 2 + at[i + 1]) / 4
            f = bm.faces.new(chain)
            f.smooth = True
            made.append(f)
            inside_of[f] = kind
        else:
            tiny += 1
    # 補面用旁邊皮膚的顏色（貼圖座標跨區，直接沿用會出現條紋）
    img = next(i for i in bpy.data.images if i.size[0])
    px = np.array(img.pixels[:], np.float32).reshape(img.size[1], img.size[0], -1)[:, :, :3]
    px = np.where(px <= 0.04045, px / 12.92, ((px + 0.055) / 1.055) ** 2.4)  # 轉線性
    color = bm.loops.layers.float_color.new("cap")
    skin = {}
    for q in bm.verts:
        l = next((x for x in q.link_loops if x.face not in made), None)
        if l:
            u, t = l[uv].uv
            skin[q] = px[int(t * img.size[1]) % img.size[1], int(u * img.size[0]) % img.size[0]]
    for f in made:
        f.material_index = 1
        tones = []
        for l in f.loops:
            ring, near = {l.vert}, {l.vert}
            for _ in range(5):
                ring = {e.other_vert(q) for q in ring for e in q.link_edges if e.other_vert(q) in skin and inside[next(x.face for x in e.other_vert(q).link_loops if x.face not in made)] == inside_of[f]} - near
                near |= ring
            tones.append(np.median([skin[q] for q in ring or near], axis=0))
        n = len(tones)
        for i, l in enumerate(f.loops):
            l[color] = (*np.mean([tones[(i + k) % n] for k in range(-8, 9)], axis=0), 1.0)
    print("cut", len(cut), "holes", len(holes), "tiny", tiny, "caps", [len(f.verts) for f in made])
    bmesh.ops.triangulate(bm, faces=made)
    # 切開後掉下來的碎面
    seen, scraps = set(), []
    for q in bm.verts:
        if q in seen:
            continue
        seen.add(q)
        piece = [q]
        for x in piece:
            for e in x.link_edges:
                y = e.other_vert(x)
                if y not in seen:
                    seen.add(y)
                    piece.append(y)
        if len(piece) < 60:
            scraps += piece
    bmesh.ops.delete(bm, geom=scraps, context="VERTS")
    print("cut scraps", len(scraps))
    bm.verts.index_update()
    out = np.array([q.co for q in bm.verts])
    label = np.array([q[tag] for q in bm.verts])
    bm.to_mesh(ob.data)
    bm.free()
    mat = bpy.data.materials.new("cap")
    mat.use_nodes = True
    t = mat.node_tree
    t.nodes.clear()
    attr, emit, end = (t.nodes.new(k) for k in ("ShaderNodeVertexColor", "ShaderNodeEmission", "ShaderNodeOutputMaterial"))
    attr.layer_name = "cap"
    t.links.new(attr.outputs[0], emit.inputs[0])
    t.links.new(emit.outputs[0], end.inputs[0])
    ob.data.materials.append(mat)
    return out, label


arms = None
if "slit" in RIGS[a.code]:
    coords[body], arms = free_arms(body, coords[body], RIGS[a.code]["slit"])
edges = np.empty(len(body.data.edges) * 2, int)
body.data.edges.foreach_get("vertices", edges)
parts = {o.name: coords[o] for o in meshes if o is not body}
parts["mouth"] = np.array([RIGS[a.code]["mouth"]], float)
rig = Rig(a.code, coords[body], edges.reshape(-1, 2), parts, arms)



def wipe_glove(ob, v, on_arm):
    """奶霸：照片貼圖把手套也印到後面的身體上，手一移開就露出來。
    找出那一帶不是紫色的皮膚，連同周圍一圈，用外圍皮膚的顏色沿表面平滑補滿，再畫回貼圖。"""
    from scipy.sparse import coo_matrix, diags
    from scipy.sparse.linalg import spsolve
    img = next(i for i in bpy.data.images if i.size[0])
    w, h = img.size
    px = np.array(img.pixels[:], np.float32).reshape(h, w, -1)
    me = ob.data
    n = len(me.vertices)
    loop_v, uv = np.empty(len(me.loops), int), np.empty(len(me.loops) * 2)
    me.loops.foreach_get("vertex_index", loop_v)
    me.uv_layers.active.data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2) * (w, h) - 0.5
    x, y = (np.clip(np.rint(uv[:, k]).astype(int), 0, (w, h)[k] - 1) for k in (0, 1))
    tint = px[y, x, :3]
    r, g, b = tint.T
    odd = np.zeros(n, bool)
    odd[loop_v[~((b > g + 0.16) & (b > r + 0.02))]] = True
    colour = np.stack([np.bincount(loop_v, tint[:, k], n) for k in range(3)], 1) / np.maximum(np.bincount(loop_v, minlength=n), 1)[:, None]
    belly = (v[:, 0] > -0.34) & (v[:, 2] < 1.42)
    eye, mouth = (np.linalg.norm(v - at, axis=1) for at in ((-0.15, -0.35, 1.79), (0, -0.40, 1.66)))
    zone = (v[:, 0] < -0.02) & (v[:, 2] > 0.85) & (v[:, 2] < 1.85) & ~belly & (eye > 0.15) & (mouth > 0.15) & (on_arm < 0.97)
    e = np.empty(len(me.edges) * 2, int)
    me.edges.foreach_get("vertices", e)
    e = e.reshape(-1, 2)
    near = coo_matrix((np.ones(len(e) * 2), (np.r_[e[:, 0], e[:, 1]], np.r_[e[:, 1], e[:, 0]])), shape=(n, n)).tocsr()
    bad = odd & zone
    for _ in range(8):
        bad = (near @ bad > 0) & zone
    hole = np.flatnonzero(bad)
    good = ~bad & ~odd  # 手套、肚皮的顏色不能滲進來：邊界只取紫色的皮膚
    inner = near[hole][:, hole]
    edge = near[hole][:, np.flatnonzero(good)]
    lap = diags(np.asarray(inner.sum(1) + edge.sum(1)).ravel() + 1e-6) - inner
    colour[hole] = np.stack([spsolve(lap.tocsc(), edge @ colour[good][:, k]) for k in range(3)], 1)
    done = 0
    for f in me.polygons:
        vs = list(f.vertices)
        if not bad[vs].all():
            continue
        li = list(f.loop_indices)
        for k in range(1, len(vs) - 1):
            tri = [0, k, k + 1]
            p, c = uv[[li[t] for t in tri]], colour[[vs[t] for t in tri]]
            lo, hi = np.floor(p.min(0)).astype(int) - 1, np.ceil(p.max(0)).astype(int) + 2
            gx, gy = np.meshgrid(np.arange(max(lo[0], 0), min(hi[0], w)), np.arange(max(lo[1], 0), min(hi[1], h)))
            m = np.array([p[1] - p[0], p[2] - p[0]]).T
            size = np.linalg.det(m)
            if abs(size) < 1e-9:
                continue
            s, t = np.linalg.inv(m) @ np.array([gx.ravel() - p[0, 0], gy.ravel() - p[0, 1]])
            pad = 1.0 * max(np.ptp(p[:, 0]), np.ptp(p[:, 1])) / abs(size)  # 多畫約一個像素，免得接縫露出舊顏色
            ok = (s > -pad) & (t > -pad) & (s + t < 1 + pad)
            s, t = np.clip(s[ok], 0, 1), np.clip(t[ok], 0, 1)
            px[gy.ravel()[ok], gx.ravel()[ok], :3] = c[0] + s[:, None] * (c[1] - c[0]) + t[:, None] * (c[2] - c[0])
        done += 1
    img.pixels.foreach_set(px.ravel())
    img.update()
    print("wiped", len(hole), "verts", done, "faces of", int(zone.sum()))


if a.code == "ba":
    wipe_glove(body, rig.body, rig.w["arm_near"])

scene.render.engine = "CYCLES"
scene.cycles.samples = a.samples
scene.cycles.use_denoising = True
scene.render.threads_mode = "FIXED"
scene.render.threads = a.threads
scene.render.resolution_x = scene.render.resolution_y = a.size
scene.render.resolution_percentage = 100
scene.render.film_transparent = True
scene.render.use_border = True
scene.render.use_crop_to_border = False
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
for key in dir(scene.render):  # 不把本機路徑等資訊寫進 PNG
    if key.startswith("use_stamp_"):
        setattr(scene.render, key, False)
scene.view_settings.view_transform = "Standard"
scene.view_settings.look = "None"
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"].inputs
bg[0].default_value = (1, 1, 1, 1)
bg[1].default_value = 0.55
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
scene.camera = cam
cam.data.type = "ORTHO"
unit = 768 / RIGS[a.code]["px"]
cam.data.ortho_scale = unit
cam.location = (0, -12, unit * (720 / 768 - 0.5))
cam.rotation_euler = (math.pi / 2, 0, 0)
# 暖色主光、右側青色與左側粉色邊光：和 *_front.png 同一套
for name, col, power, at in (("key", (1, .97, .9), 2.0, (-3, -6, 6)), ("cyan", (.3, .9, 1), 2.2, (6, 3.5, 3)), ("pink", (1, .35, .5), 1.6, (-6, 3.5, 1))):
    light = bpy.data.lights.new(name, "SUN")
    light.color, light.energy, light.angle = col, power, 0.3
    ob = bpy.data.objects.new(name, light)
    ob.rotation_euler = (-Vector(at)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(ob)

poses = {a.code + "_front": {"yaw": 0}, a.code + "_side": {"yaw": 38}} if a.portrait else frames(a.code)
todo = [(n, p) for n, p in poses.items() if not a.only or n in a.only.split(",")]
part, total = map(int, a.part.split("/"))
groups = list(dict.fromkeys(repr(sorted(p.items())) for _, p in todo))
# 相同姿勢分到同一份，只算一次
mouths, done = {}, {}
for name, pose in [(n, p) for n, p in todo if groups.index(repr(sorted(p.items()))) % total == part]:
    file = os.path.join(os.path.abspath(a.out), name + ".png")
    v, rest = rig.pose(pose)
    body.data.vertices.foreach_set("co", v.ravel())
    body.data.update()
    for o in meshes:
        if o is not body:
            o.data.vertices.foreach_set("co", rest[o.name].ravel())
            o.data.update()
    x, _, z = rest.pop("mouth")[0]
    mouths[name] = [round(x * RIGS[a.code]["px"]), round(-z * RIGS[a.code]["px"])]
    key = repr(sorted(pose.items()))
    if key in done:  # 同一個姿勢用在好幾個動作，不重算
        shutil.copy(done[key], file)
        continue
    done[key] = file
    # 只算角色所在的範圍，其餘留透明
    pts = np.vstack([v, *rest.values()])
    x, z = pts[:, 0] / unit + 0.5, (pts[:, 2] - cam.location.z) / unit + 0.5
    scene.render.border_min_x, scene.render.border_max_x = max(x.min() - 0.02, 0), min(x.max() + 0.02, 1)
    scene.render.border_min_y, scene.render.border_max_y = max(z.min() - 0.02, 0), min(z.max() + 0.02, 1)
    if "sink" in pose:
        scene.render.border_min_y = 1 - 720 / 768
    scene.render.filepath = file
    bpy.ops.render.render(write_still=True)
with open(os.path.join(a.out, f"mouth_{part}.json"), "w") as f:
    json.dump(mouths, f)
