"""把依 spec.md 生好的圖換進遊戲，缺的圖沿用現有圖集。

python import_spec.py <zip 或資料夾> <角色代號…> [--out assets/chars] [--sheet 總覽圖目錄] [--force]
zip 內要有 <代號>/<檔名>.png，例如 assets/chars/wa/punch_active.png。先檢查再寫入；有錯就整隻不換。
"""
import argparse
import io
import json
import os
import subprocess
import sys
import tempfile
import zipfile

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
FOOT = (384, 720)
CANVAS = {(768, 768): 384, (1152, 768): 576}  # 畫布 -> 腳底 x
HEIGHT = {"xiao": 270, "wa": 352, "dan": 300, "shu": 322, "ba": 375, "shi": 255, "gema": 345, "dou": 240}
MOVES = ["punch", "punch2", "punch3", "kick", "kick2", "shot", "sk1", "sk2", "ult"]

# 遊戲的動作 <- 規格的檔名（依播放順序）。只交一部分時，有的圖平均分給這個動作的每一格，不和舊圖交錯
SOURCE = {
    "idle": ["idle_1", "idle_2"], "walk": ["walk_1", "walk_2", "walk_3", "walk_4"],
    "jump": ["jump_rise"], "fall": ["jump_fall"], "flip": ["jump_flip"], "turn": ["turn"], "crouch": ["crouch"], "land": ["crouch"],
    "guard": ["guard"], "block": ["block"], "broken": ["broken"], "hurt": ["hurt_2", "hurt_1"],
    "knockdown": ["airhit"], "lie": ["down"], "rise": ["getup"], "win": ["win_1", "win_2"],
}
for m in MOVES:
    SOURCE |= {m + "_s": [m + "_startup"], m + "_a": [m + "_active"], m + "_r": [m + "_recovery"]}
SOURCE["ult_s"].append("ult_hold")
SOURCE["ult_a"].append("ult_hit")
for part in "sar":
    SOURCE |= {"j_punch_" + part: ["air_punch"], "j_kick_" + part: ["air_kick"]}
KNOWN = {n for v in SOURCE.values() for n in v} | {"enter", "portrait"}
KNOWN -= {"punch2_recovery", "punch3_recovery", "kick2_recovery"}  # 規格沒有這三張，收招借用第一下的
STANDING = {"idle_1", "idle_2", "guard", "crouch", "portrait"}


def read(src, code):
    """{檔名: PNG 內容}，只收 <代號>/ 底下的 png。"""
    out = {}
    if os.path.isdir(src):
        for root, _, files in os.walk(src):
            if os.path.basename(os.path.abspath(root)) == code:
                for f in files:
                    if f.lower().endswith(".png") and not f.startswith("."):
                        with open(os.path.join(root, f), "rb") as h:
                            out[f[:-4]] = h.read()
        return out
    with zipfile.ZipFile(src) as z:
        for info in z.infolist():
            path = info.filename.replace("\\", "/").split("/")
            if len(path) > 1 and path[-2] == code and "__MACOSX" not in path and path[-1].lower().endswith(".png"):
                if info.file_size > 30_000_000:
                    sys.exit(f"{info.filename} 太大")
                out[path[-1][:-4]] = z.read(info)
    return out


def check(code, name, im):
    """回傳 (錯誤, 提醒)。"""
    if name not in KNOWN:
        return "檔名不在規格裡", None
    if im.size not in CANVAS or name == "portrait" and im.size != (768, 768):
        return f"尺寸是 {im.width}x{im.height}，要 768x768", None
    if "A" not in im.getbands() and "transparency" not in im.info:
        return "沒有透明背景", None
    box = im.convert("RGBA").getchannel("A").point(lambda v: 255 * (v > 3)).getbbox()
    if box is None:
        return "整張是空的", None
    if box[0] < 1 or box[1] < 1 or box[2] >= im.width or box[3] >= im.height:
        return "碰到畫布邊緣（背景沒去乾淨，或圖被切到）", None
    notes = []
    if name in STANDING and abs(box[3] - FOOT[1]) > 4:
        notes.append(f"腳底在 y={box[3]}，應為 720")
    if name.startswith("idle") and abs(box[3] - box[1] - HEIGHT[code]) > HEIGHT[code] * 0.05:
        notes.append(f"身高 {box[3] - box[1]}，應為 {HEIGHT[code]}")
    return None, "、".join(notes) or None


def spin(im, k, n):
    """規格的空翻只有頭下腳上一張：以身體中心轉成 n 格（往前翻，順時針）。"""
    box = im.getchannel("A").point(lambda v: 255 * (v > 3)).getbbox()
    mid = ((box[0] + box[2]) / 2, (box[1] + box[3]) / 2)
    return im.rotate(180 - 360 * (k + 0.5) / n, Image.BICUBIC, center=mid)


def old_cells(chars, code):
    """把現有圖集拆回一格一張，連同嘴巴座標。"""
    with open(os.path.join(chars, code + ".json")) as f:
        table = json.load(f)
    atlas = Image.open(os.path.join(chars, code + ".webp")).convert("RGBA")
    cells = {}
    for name, (x, y, w, h, dx, dy, *_) in table.items():
        wide = 1152 if dx < 1 - FOOT[0] or dx + w > 767 - FOOT[0] else 768
        cells[name] = Image.new("RGBA", (wide, 768))
        cells[name].paste(atlas.crop((x, y, x + w, y + h)), (CANVAS[wide, 768] + dx, FOOT[1] + dy))
    return cells, {name: v[6:8] for name, v in table.items()}


def convert(cells, mouth, new):
    """用新圖蓋掉對應的格子，回傳換掉的格名。同一張圖用在好幾格時，嘴巴位置也要一樣，舌頭才不會脫開。"""
    count = {}
    for name in cells:
        act = name.rsplit("_", 1)[0]
        count[act] = count.get(act, 0) + 1
    done = []
    for act, names in SOURCE.items():
        have = [n for n in names if n in new]
        if not have and act in ("punch2_r", "punch3_r", "kick2_r") and act[:-2] + "_active" in new:
            have = [n for n in [act[:-3] + "_recovery"] if n in new]
        for k in range(count.get(act, 0) if have else 0):
            pick = k * len(have) // count[act]
            im = new[have[pick]]
            if act != "flip":
                mouth[f"{act}_{k}"] = mouth[f"{act}_{-(-pick * count[act] // len(have))}"]
            cells[f"{act}_{k}"] = spin(im, k, count[act]) if act == "flip" else im
            done.append(f"{act}_{k}")
    return done


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src"); ap.add_argument("codes", nargs="+", choices=HEIGHT)
    ap.add_argument("--out", default=os.path.join(HERE, "../../assets/chars"))
    ap.add_argument("--sheet"); ap.add_argument("--force", action="store_true", help="有提醒也照換")
    a = ap.parse_args()
    failed = False
    for code in a.codes:
        new, errors, notes = {}, [], []
        for name, data in sorted(read(a.src, code).items()):
            try:
                im = Image.open(io.BytesIO(data)); im.load()
            except Exception as e:
                errors.append(f"{name}.png 打不開：{e}"); continue
            bad, note = check(code, name, im)
            if bad:
                errors.append(f"{name}.png {bad}")
            if note:
                notes.append(f"{name}.png {note}")
            new[name] = im.convert("RGBA")
        for line in errors:
            print(f"{code} 錯誤 {line}")
        for line in notes:
            print(f"{code} 提醒 {line}")
        if not new:
            print(f"{code} 沒有找到圖")
        if not new or errors or notes and not a.force:
            print(f"{code} 沒有更換"); failed = True; continue
        if not os.path.exists(os.path.join(a.out, code + ".json")):
            print(f"{code} 還沒有基本圖集：先用 render.py 算一套，缺圖才有得退"); failed = True; continue
        cells, mouth = old_cells(a.out, code)
        done = convert(cells, mouth, new)
        with tempfile.TemporaryDirectory() as tmp:
            for name, im in cells.items():
                im.save(os.path.join(tmp, name + ".png"), compress_level=1)
            with open(os.path.join(tmp, "mouth_old.json"), "w") as f:
                json.dump(mouth, f)
            sheet = ["--sheet", os.path.join(a.sheet, code + ".jpg")] if a.sheet else []
            subprocess.run([sys.executable, os.path.join(HERE, "atlas.py"), code, tmp, a.out, *sheet], check=True)
        if "portrait" in new:
            new["portrait"].save(os.path.join(a.out, code + "_front.png"), optimize=True)
        print(f"{code} 收到 {len(new)} 張，換掉 {len(done)} 格，沿用 {len(cells) - len(done)} 格")
        if code == "wa" and any(n.startswith(("sk1", "ult")) for n in done):
            print("wa 舌頭從舊圖的嘴巴位置伸出，換了 sk1／ult 要進遊戲看有沒有對準")
    sys.exit(failed)


if __name__ == "__main__":
    main()
