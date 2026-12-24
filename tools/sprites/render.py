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
a = ap.parse_args()
os.makedirs(a.out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=os.path.abspath(a.model), use_scripts=False)
bpy.context.view_layer.update()
scene = bpy.context.scene

meshes = [o for o in bpy.data.objects if o.type == "MESH"]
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

todo = [(n, p) for n, p in frames(a.code).items() if not a.only or n in a.only.split(",")]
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
    scene.render.filepath = file
    bpy.ops.render.render(write_still=True)
with open(os.path.join(a.out, f"mouth_{part}.json"), "w") as f:
    json.dump(mouths, f)
