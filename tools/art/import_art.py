"""把角色以外的素材（特效、大招插圖、道具、場景、App 圖示與啟動畫面）放進 assets/。

    python3 tools/art/import_art.py <素材的 assets 目錄>

特效圖裁掉透明邊（遊戲把圖的外框直接對到判定框），其他照原檔。新檔案一併寫匯入設定。
"""
import glob
import os
import shutil
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MAX_SIDE = {"ko_flash": 512}


def settings(rel, vram):
    """手機壓縮貼圖（記憶體是未壓縮的 1/4～1/6）或原樣。已經有的只改壓縮方式，保留 uid。"""
    path = os.path.join(ROOT, rel + ".import")
    params = {"compress/mode": "2" if vram else "0", "compress/high_quality": "true" if vram else "false"}
    if os.path.exists(path):
        lines = open(path).read().split("\n")
        lines = [f"{k}={params[k]}" if (k := line.split("=")[0]) in params else line for line in lines]
        open(path, "w").write("\n".join(lines))
        return
    with open(path, "w") as f:
        f.write(f'[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[deps]\n\nsource_file="res://{rel}"\n\n[params]\n\n'
                + "".join(f"{k}={v}\n" for k, v in params.items()) + "mipmaps/generate=false\ndetect_3d/compress_to=0\n")


def trim(src, dst, name):
    im = Image.open(src).convert("RGBA")
    im = im.crop(im.getchannel("A").point(lambda v: 255 * (v > 6)).getbbox())
    k = min(1.0, MAX_SIDE.get(name, 512) / max(im.size))
    if k < 1.0:
        im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
    # 邊長補到 4 的倍數，否則壓縮貼圖匯入時整張會被縮放
    out = Image.new("RGBA", ((im.width + 3) // 4 * 4, (im.height + 3) // 4 * 4))
    out.paste(im, ((out.width - im.width) // 2, (out.height - im.height) // 2))
    out.save(dst, optimize=True)


def main():
    src = sys.argv[1]
    for group in ("fx", "items", "stages", "app"):
        os.makedirs(os.path.join(ROOT, "assets", group), exist_ok=True)
        for f in sorted(glob.glob(os.path.join(src, group, "*.*"))):
            rel = f"assets/{group}/{os.path.basename(f)}"
            name = os.path.basename(f).rsplit(".", 1)[0]
            if group == "fx" and not name.startswith("ult_"):
                trim(f, os.path.join(ROOT, rel), name)
            elif group == "fx":  # 大招插圖是不透明的照片型圖，JPG 小很多
                rel = f"assets/fx/{name}.jpg"
                Image.open(f).convert("RGB").save(os.path.join(ROOT, rel), quality=90)
            else:
                shutil.copyfile(f, os.path.join(ROOT, rel))
            if group != "app":  # 圖示要給匯出工具讀原圖，啟動畫面開場前就要用
                settings(rel, True)
            elif not os.path.exists(os.path.join(ROOT, rel + ".import")):
                settings(rel, False)


if __name__ == "__main__":
    main()
