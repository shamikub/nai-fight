"""規格圖匯入：檔名對應、缺圖沿用、不合格不換。要有 Pillow：python tests/test_import_spec.py"""
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools/sprites"))
import import_spec as spec

TOOL = os.path.join(ROOT, "tools/sprites/import_spec.py")
bad = 0


def check(ok, text):
    global bad
    bad += not ok
    print("PASS" if ok else "FAIL", text)


def png(color, size=(768, 768), top=720 - 352, foot=720, x=None):
    im = Image.new("RGBA", size)
    mid = size[0] // 2
    ImageDraw.Draw(im).rectangle(x or (mid - 100, top, mid + 100, foot - 1), fill=color)
    b = io.BytesIO(); im.save(b, "PNG")
    return b.getvalue()


def run(files, tmp):
    chars = os.path.join(tmp, "chars")
    if not os.path.exists(chars):
        os.makedirs(chars)
        for ext in ("webp", "json"):
            shutil.copy(os.path.join(ROOT, "assets/chars/wa." + ext), chars)
    src = os.path.join(tmp, "in.zip")
    with zipfile.ZipFile(src, "w") as z:
        for name, data in files.items():
            z.writestr(f"assets/chars/wa/{name}.png", data)
    before = open(os.path.join(chars, "wa.webp"), "rb").read()
    r = subprocess.run([sys.executable, TOOL, src, "wa", "--out", chars], capture_output=True, text=True)
    same = before == open(os.path.join(chars, "wa.webp"), "rb").read()
    return r, same, spec.old_cells(chars, "wa")[0]


def color(im):
    box = im.getchannel("A").point(lambda v: 255 * (v > 3)).getbbox()
    return im.getpixel(((box[0] + box[2]) // 2, (box[1] + box[3]) // 2))[:3]


def near(a, b):
    return max(abs(x - y) for x, y in zip(a, b)) < 24


with tempfile.TemporaryDirectory() as tmp:
    old = spec.old_cells(os.path.join(ROOT, "assets/chars"), "wa")[0]
    RED, BLUE = (220, 30, 30), (30, 30, 220)
    r, same, new = run({"walk_1": png(RED), "walk_2": png(BLUE), "punch_active": png(RED), "punch_recovery": png(BLUE),
                        "punch2_active": png(RED), "jump_flip": png(RED), "portrait": png(BLUE), "ult_hit": png(RED),
                        "sk1_active": png(BLUE, (1152, 768), x=(500, 400, 1100, 719))}, tmp)
    check(r.returncode == 0 and not same, "合格的圖會換進去 " + r.stderr[-300:])
    check(new.keys() == old.keys(), "格名和格數不變")
    check([near(color(new[f"walk_{k}"]), RED) for k in range(8)] == [True] * 4 + [False] * 4, "走路兩張平均分給八格")
    check(near(color(new["punch_a_0"]), RED) and near(color(new["punch2_r_0"]), BLUE), "起手、打擊、收招對到正確的格")
    check(new["sk1_a_0"].size == (1152, 768) and new["sk1_a_0"].getchannel("A").getbbox() == (500, 400, 1101, 720), "寬畫布位置正確")
    check(os.path.exists(os.path.join(tmp, "chars/wa_front.png")), "portrait 換選單立繪")
    mouth = spec.old_cells(os.path.join(tmp, "chars"), "wa")[1]
    check(mouth["ult_a_0"] == mouth["ult_a_1"], "同一張圖的每一格嘴巴位置相同")
    kept = [n for n in old if n.startswith(("idle", "kick", "ult_s", "win", "punch_s"))]
    check(all(new[n].getchannel("A").getbbox() == old[n].getchannel("A").getbbox() for n in kept), "沒交的動作沿用舊圖，位置不變")

    GREEN = (30, 200, 30)
    r, same, new = run({"ult_active_b": png(GREEN), "ult_hit": png(BLUE), "hurt_2": png(RED), "hurt_1": png(GREEN), "hurt_1b": png(BLUE),
                        "ult_startup": png(RED), "ult_startup_b": png(GREEN), "ult_hold": png(BLUE)}, tmp)
    check(r.returncode == 0 and [near(color(new[f"ult_s_{k}"]), c) for k, c in enumerate((RED, GREEN, BLUE))] == [True] * 3 and "ult_s_3" not in new,
          "招式的一段有三張：一張一格 " + r.stderr[-300:])
    check([near(color(new[f"hurt_{k}"]), c) for k, c in enumerate((RED, GREEN, BLUE))] == [True] * 3, "受擊補了第三張")
    check(set(spec.old_cells(os.path.join(tmp, "chars"), "wa")[1]) == set(new), "多出來的格也有嘴巴位置")

    for text, files in {
        "尺寸不對": {"idle_1": png(RED, (1024, 1024))},
        "檔名不對": {"punch_a": png(RED)},
        "背景不透明": {"idle_1": png(RED, x=(0, 0, 767, 767))},
        "腳底不對": {"idle_1": png(RED, foot=690, top=690 - 352)},
        "身高不對": {"idle_1": png(RED, top=300)},
        "不是圖": {"idle_1": b"nope"},
    }.items():
        r, same, _ = run(files, tmp)
        check(r.returncode == 1 and same and "Traceback" not in r.stderr, text + "：不換")

if len(sys.argv) > 1:  # 給 spec.md 就核對每個檔名都認得
    text = open(sys.argv[1], encoding="utf-8").read().split("## 4. ")[0]
    names = set(re.findall(r"^\| `(\w+)\.png`", text, re.M))
    check(names == spec.KNOWN - {"lose_1", "lose_2"}, f"規格 {len(names)} 種檔名和工具一致 {names ^ spec.KNOWN}")  # lose_* 在 spec-additions.md
sys.exit(bad > 0)
