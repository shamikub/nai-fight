"""模型 + poses.py -> 每格一張 768x768 透明 PNG（腳底 (384, 720)）。

python render.py <角色代號> <模型.blend> <輸出目錄> [--size 768] [--samples 24] [--only 名稱,名稱] [--part 0/2]
"""
import argparse, math, os, sys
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
a = ap.parse_args()
os.makedirs(a.out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=os.path.abspath(a.model), use_scripts=False)
bpy.context.view_layer.update()
scene = bpy.context.scene

meshes = [o for o in bpy.data.objects if o.type == "MESH"]
if RIGS[a.code].get("weld"):  # 頂點沿貼圖接縫斷開的模型，先焊起來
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
rig = Rig(a.code, coords[body], edges.reshape(-1, 2), {o.name: coords[o] for o in meshes if o is not body}, arms)

# 眼睛的頂點：分開的物件直接取；畫在貼圖上的找頭部最暗的點
eyes = {}
own = [o for o in meshes if "iris" in o.name or "eye" in o.name.lower()]
if not own:
    img = next(i for i in bpy.data.images if i.size[0])
    px = np.array(img.pixels[:], np.float32).reshape(img.size[1], img.size[0], -1)[:, :, :3].mean(2)
    lum = np.ones(len(coords[body]))
    uv = body.data.uv_layers.active.data
    for l in body.data.loops:
        u, t = uv[l.index].uv
        lum[l.vertex_index] = px[int(t * img.size[1]) % img.size[1], int(u * img.size[0]) % img.size[0]]
    c = coords[body]
    dark = (lum < 0.16) & (c[:, 2] > {"wa": 1.7, "gema": 1.65}.get(a.code, 1.2)) & (c[:, 1] < 0)
    for side in (-1, 1):
        eyes[side] = np.flatnonzero(dark & (c[:, 0] * side > 0.05))
    if a.code == "shi":  # 螺旋的陰影也很暗：只取正面圖上眼睛的位置
        for side, x, z in ((-1, -0.21, 1.555), (1, 0.115, 1.54)):
            eyes[side] = np.flatnonzero(dark & (np.hypot(c[:, 0] - x, c[:, 2] - z) < 0.07))
    print("eye verts", {k: (len(i), c[i].mean(0).round(2).tolist() if len(i) else None) for k, i in eyes.items()})
else:
    print("eye objects", [o.name for o in own], [o.name for o in meshes])


def eye_points(v, rest):
    if own:
        pts = [rest[o.name].mean(0) for o in own if o is not body]
    else:
        pts = [v[i].mean(0) for i in eyes.values() if len(i)]
    u = RIGS[a.code]["px"]
    return [[round(float(384 + p[0] * u), 1), round(float(720 - p[2] * u), 1)] for p in pts]


scene.render.engine = "CYCLES"
scene.cycles.samples = a.samples
scene.cycles.use_denoising = True
scene.render.threads_mode = "FIXED"
scene.render.threads = a.threads
scene.render.resolution_x = scene.render.resolution_y = a.size
scene.render.resolution_percentage = 100
scene.render.film_transparent = True
r = scene.render
r.use_border, r.use_crop_to_border = True, False
r.border_min_x, r.border_max_x, r.border_min_y, r.border_max_y = 0.12, 0.88, 0.0, 0.7
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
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

# 嘴巴上下翻轉的另一份骨架，只取嘴巴
turned = {o.name: coords[o].copy() for o in meshes if o is not body}
for k in turned:
    if "mouth" in k.lower() or "smile" in k.lower():
        z = turned[k][:, 2]
        turned[k][:, 2] = z.max() + z.min() - z
        if a.code == "dou":  # 嘴巴幾乎是直線，翻過來看不出難過，嘴角再往下彎
            x = turned[k][:, 0]
            turned[k][:, 2] -= 0.09 * ((x - (x.max() + x.min()) / 2) / (np.ptp(x) / 2)) ** 2

todo = [(n, p) for n, p in frames(a.code).items() if not a.only or n in a.only.split(",")]
part, parts = map(int, a.part.split("/"))
sad = coords[body].copy()
# 嘴巴畫在貼圖上：把嘴角附近的皮膚往下帶。(嘴的 x, z, 半寬, 影響高度, 下移量)
MOUTHS = {"wa": (0, 1.746, 0.13, 0.055, 0.05), "dan": (0, 1.41, 0.16, 0.08, 0.06),
          "shi": (-0.045, 1.388, 0.10, 0.06, 0.05), "gema": (-0.065, 1.557, 0.125, 0.05, 0.05)}
if a.code in MOUTHS:
    mx, mz, half, tall, drop = MOUTHS[a.code]
    off = abs(sad[:, 0] - mx)
    near = np.exp(-((sad[:, 2] - mz) / tall) ** 2 - (np.maximum(off - half, 0) / 0.05) ** 2) * (sad[:, 1] < 0)
    sad[:, 2] -= drop * near * (np.minimum(off / half, 1.2) ** 2 * 1.6 - 0.6)
SAD = Rig(a.code, coords[body], edges.reshape(-1, 2), turned, arms)
SAD.body = sad
for name, pose in todo[part::parts]:
    if os.path.exists(os.path.join(a.out, name + ".png")):
        continue
    v, rest = (SAD if name.startswith("lose") else rig).pose(pose)
    body.data.vertices.foreach_set("co", v.ravel())
    body.data.update()
    for o in meshes:
        if o is not body:
            o.data.vertices.foreach_set("co", rest[o.name].ravel())
            o.data.update()
    print("EYES", name, eye_points(v, rest))
    scene.render.filepath = os.path.join(os.path.abspath(a.out), name + ".png")
    bpy.ops.render.render(write_still=True)
