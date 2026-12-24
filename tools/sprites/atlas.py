"""把一隻角色的所有格裁邊、排進一張圖集，另存每格的位置；並出一張總覽圖。

python atlas.py <角色代號> <格子目錄> <assets/chars 目錄> [--sheet 總覽.jpg]
圖集 <代號>.webp，座標 <代號>.json：{"格名": [x, y, 寬, 高, 左上角相對腳底的 x, y, 嘴巴相對腳底的 x, y]}
"""
import argparse
import glob
import json
import os

from PIL import Image, ImageDraw, ImageFont

FOOT = (384, 720)
GAP = 4

ap = argparse.ArgumentParser()
ap.add_argument("code"); ap.add_argument("frames"); ap.add_argument("out")
ap.add_argument("--sheet")
a = ap.parse_args()

crops, same, seen = {}, {}, {}
mouth = {}
for f in glob.glob(os.path.join(a.frames, "mouth_*.json")):
    with open(f) as h:
        mouth |= json.load(h)
for f in sorted(glob.glob(os.path.join(a.frames, "*.png"))):
    im = Image.open(f).convert("RGBA")
    assert im.size in ((768, 768), (1152, 768)), f  # 放不下的長招式用寬畫布，腳底在正中間
    box = im.getchannel("A").point(lambda v: 255 * (v > 3)).getbbox()
    assert box[0] > 0 and box[1] > 0 and box[2] < im.width and box[3] < 768, f"{f} 超出畫布"
    name = os.path.basename(f)[:-4]
    shift = im.width // 2 - FOOT[0]
    crops[name] = (im.crop(box), (box[0] - shift, box[1], box[2] - shift, box[3]))
    same[name] = seen.setdefault(im.tobytes(), name)  # 一樣的圖只放一次


def pack(width, key):
    """一張一張放在目前最低的空位。回傳 (位置, 總高)。"""
    tops = [0] * (width // 4)
    at = {}
    for name in sorted(set(same.values()), key=lambda n: (*key(*crops[n][0].size), n)):
        w, h = crops[name][0].size
        n = -(-(w + GAP) // 4)
        y, x = min((max(tops[i:i + n]), i) for i in range(len(tops) - n + 1))
        at[name] = (x * 4, y)
        tops[x:x + n] = [y + -(-(h + GAP) // 4) * 4] * n
    return at, max(tops)


# 面積最小、寬不超過 3072、高不超過 4096
tries = [(w, *pack(w, key)) for w in range(1024, 3073, 128)
         for key in (lambda w, h: (-h, -w), lambda w, h: (-w * h,), lambda w, h: (-max(w, h), -min(w, h)))]
width, at, height = min((t for t in tries if t[2] <= 4096), key=lambda t: t[0] * t[2])
atlas = Image.new("RGBA", (width, (height + 3) // 4 * 4))
table = {}
for name, (im, box) in crops.items():
    if same[name] == name:
        atlas.paste(im, at[name])
    table[name] = [*at[same[name]], *im.size, box[0] - FOOT[0], box[1] - FOOT[1], *mouth[name]]
os.makedirs(a.out, exist_ok=True)
atlas.save(os.path.join(a.out, a.code + ".webp"), quality=95, alpha_quality=100, method=6, exact=False)
with open(os.path.join(a.out, a.code + ".json"), "w") as f:
    f.write("{\n" + ",\n".join(f'"{k}": {json.dumps(v)}' for k, v in sorted(table.items())) + "\n}\n")
print(a.code, len(table), "格", atlas.size, "圖集", os.path.getsize(os.path.join(a.out, a.code + ".webp")) // 1024, "KB")

if a.sheet:
    LABELS = {"idle": "站立", "walk": "走路", "jump": "跳躍", "fall": "落下", "flip": "空翻", "turn": "轉身", "crouch": "蹲下", "land": "落地",
              "guard": "格擋", "block": "擋下", "broken": "破防", "hurt": "受擊", "knockdown": "倒地", "lie": "躺平", "rise": "起身", "win": "勝利"}
    MOVES = {"punch": "拳", "punch2": "拳2", "punch3": "拳3", "kick": "腳", "kick2": "腳2", "j_punch": "空中拳", "j_kick": "空中腳",
             "shot": "遠程", "sk1": "技1", "sk2": "技2", "ult": "必殺"}
    LABELS |= {f"{m}_{p}": MOVES[m] + t for m in MOVES for p, t in (("s", "起手"), ("a", "打擊"), ("r", "收招"))}
    here = os.path.dirname(os.path.abspath(__file__))
    font = ImageFont.truetype(os.path.join(here, "../../assets/fonts/NotoSansTC-game.ttf"), 20)
    order = list(LABELS)
    act = lambda n: n.rsplit("_", 1)[0]
    names = sorted(crops, key=lambda n: (order.index(act(n)) if act(n) in order else 99, n))
    cols, cell = 9, 300
    page = Image.new("RGB", (cols * cell, -(-len(names) // cols) * cell), (62, 72, 98))
    draw = ImageDraw.Draw(page)
    for i, n in enumerate(names):
        x, y = i % cols * cell, i // cols * cell
        draw.line((x, y + cell - 34, x + cell, y + cell - 34), fill=(90, 102, 134))
        im, box = crops[n]
        k = 0.68
        im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
        left = min(cell // 2 + round((box[0] - FOOT[0]) * k), cell - im.width - 2)  # 往前衝太遠的往左移，不超出格子
        page.paste(im, (x + left, y + max(0, cell - 34 + round((box[1] - FOOT[1]) * k))), im)  # 跳太高的往下移，不蓋到上一列
        draw.text((x + 8, y + cell - 31), f"{LABELS.get(act(n), act(n))} {n.rsplit('_', 1)[1]}", fill="white", font=font)
    page.save(a.sheet, quality=90)
