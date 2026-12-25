#!/usr/bin/env python3
"""把放大後的場景圖切成對戰用的分層。

用法：python3 tools/stages/build.py <放大圖資料夾> [前景圖資料夾]
放大圖 up_<場景>.png 由 896x512 原圖用 Real-ESRGAN x4plus 放大（見 README.md）。
前景圖 fg_<場景>.png 是純綠底的前景物件，沒有就不輸出前景層。
座標一律用 896x512 原圖的像素。
"""
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

OUT = Path(__file__).resolve().parents[2] / "assets/stages"
SIZE = (2560, 1464)
K = (SIZE[0] / 896, SIZE[1] / 512)
BAND = 40  # 中景往外移時最多露出多寬（原圖像素）
MENU_SIZE = (1664, 952)  # 選單和結算的底圖（有壓暗，不用那麼大）
# 中景和前景只有左右兩邊有東西，只存這兩條（左右併排），省 APK 和記憶體
MID_STRIP = (972, 1100)
FG_STRIP = (256, SIZE[1])
# 機庫借反應爐那組管線，調成鋼色（有法蘭和閥件，才不會像兩片黑布幕）
FG_BORROW = {"hangar": ("reactor", (165, 195, 220))}

# 中景物件的輪廓：左右兩側
MID = {
    "hangar": [[(0, 0), (170, 0), (300, 50), (336, 62), (336, 180), (326, 318), (322, 346), (0, 382)],
               [(896, 0), (722, 0), (600, 55), (556, 68), (556, 185), (570, 320), (598, 346), (896, 382)]],
    "reactor": [[(0, 0), (60, 0), (215, 70), (295, 125), (285, 165), (228, 185), (248, 255), (240, 295), (230, 315), (262, 346), (0, 374)],
                [(896, 0), (840, 0), (690, 62), (600, 110), (610, 150), (662, 190), (638, 255), (640, 300), (652, 315), (622, 346), (896, 374)]],
    "rooftop": [[(0, 0), (250, 0), (240, 55), (214, 100), (226, 220), (246, 285), (266, 338), (0, 354)],
                [(896, 0), (682, 24), (632, 90), (632, 146), (662, 165), (668, 250), (642, 338), (896, 354)]],
}

# 有假字或人像的看板、螢幕：抹成抽象光影
SCREENS = {
    "hangar": [[(39, 28), (73, 40), (52, 178), (37, 172)], [(72, 96), (116, 114), (103, 165), (71, 150)],
               [(256, 52), (271, 62), (265, 172), (253, 160)], [(606, 92), (665, 62), (669, 143), (610, 156)]],
    "reactor": [[(0, 196), (12, 200), (10, 292), (0, 294)]],
    "rooftop": [[(0, 60), (91, 112), (75, 189), (0, 163)], [(0, 201), (88, 222), (81, 284), (0, 276)],
                [(633, 94), (684, 36), (689, 106), (637, 147)], [(820, 132), (896, 96), (896, 181), (832, 201)],
                [(242, 211), (275, 222), (269, 276), (240, 268)], [(562, 172), (589, 156), (590, 197), (564, 212)],
                [(630, 241), (671, 230), (670, 284), (632, 287)], [(873, 243), (896, 238), (896, 297), (877, 301)],
                [(339, 245), (356, 250), (355, 287), (339, 285)], [(362, 275), (382, 275), (382, 327), (362, 327)],
                [(524, 251), (537, 250), (538, 289), (525, 289)], [(789, 154), (822, 139), (824, 163), (791, 177)]],
}


def mask_of(polys, feather):
    m = Image.new("L", SIZE, 0)
    d = ImageDraw.Draw(m)
    for poly in polys:
        d.polygon([(x * K[0], y * K[1]) for x, y in poly], fill=255)
    return m.filter(ImageFilter.GaussianBlur(feather)) if feather else m


def abstract_screens(img, polys):
    """原本的假字和人像換成光環與音波條，顏色取自原本的螢幕。"""
    base = img.filter(ImageFilter.GaussianBlur(12)).point(lambda v: int(v * 0.62))
    art = Image.new("RGB", SIZE, (0, 0, 0))
    d = ImageDraw.Draw(art)
    for n, poly in enumerate(polys):
        pts = [(x * K[0], y * K[1]) for x, y in poly]
        x0, x1 = min(p[0] for p in pts), max(p[0] for p in pts)
        y0, y1 = min(p[1] for p in pts), max(p[1] for p in pts)
        w, h = x1 - x0, y1 - y0
        mean = img.crop((int(x0), int(y0), int(x1), int(y1))).resize((1, 1), Image.BOX).getpixel((0, 0))
        col = tuple(min(int(v * 255 / max(max(mean), 1) * 0.75 + 50), 255) for v in mean)
        dim = tuple(v // 2 for v in col)
        cx, cy, r = x0 + w * (0.36 if n % 2 else 0.62), y0 + h * 0.42, min(w, h) * 0.3
        for k, (scale, width) in enumerate([(1.0, 5), (0.72, 3), (0.42, 7)]):
            box = [cx - r * scale, cy - r * scale, cx + r * scale, cy + r * scale]
            d.arc(box, n * 70 + k * 110, n * 70 + k * 110 + 270, fill=col, width=width)
        d.ellipse([cx - 6, cy - 6, cx + 6, cy + 6], fill=(255, 255, 255))
        bars = max(int(w / 14), 4)
        for k in range(bars):
            bh = h * (0.05 + 0.2 * ((k * 37 + n * 11) % 17) / 17)
            bx = x0 + w * k / bars
            d.rectangle([bx + 2, y1 - h * 0.1 - bh, bx + w / bars - 3, y1 - h * 0.1], fill=dim)
        for k in range(3):
            y = y0 + h * (0.1 + 0.07 * k)
            d.line([(x0 + w * 0.08, y), (x0 + w * (0.3 + 0.12 * ((k + n) % 3)), y)], fill=dim, width=3)
        d.line(pts + [pts[0]], fill=col, width=4)
    glow = art.filter(ImageFilter.GaussianBlur(7))
    screen = ImageChops.screen(ImageChops.screen(base, glow), art)
    return Image.composite(screen, img, mask_of(polys, 1.5))


def clean_plate(img, polys):
    """中景邊緣往內 BAND 寬的地方，用邊界外側的畫面鏡射補上，中景移開時才不會看到重影。"""
    out = img.copy()
    hole = mask_of(polys, 0)
    px = hole.load()
    band = int(BAND * K[0])
    half = SIZE[0] // 2
    for y in range(SIZE[1]):
        for left in (True, False):
            xs = range(half - 1, -1, -1) if left else range(half, SIZE[0])
            edge = next((x for x in xs if px[x, y] > 127), None)
            if edge is None:
                continue
            # 多留幾格，蓋掉羽化的殘邊
            edge += 6 if left else -6
            a, b = (max(edge - band, 0), edge) if left else (edge, min(edge + band, SIZE[0]))
            src = (b, y, min(b + (b - a), SIZE[0]), y + 1) if left else (max(a - (b - a), 0), y, a, y + 1)
            if b > a and src[2] - src[0] == b - a:
                out.paste(img.crop(src).transpose(Image.FLIP_LEFT_RIGHT), (a, y))
    return out


def key_green(path):
    im = Image.open(path).convert("RGB")
    r, g, b = im.split()
    other = ImageChops.lighter(r, b)
    spill = ImageChops.subtract(g, other)  # 越綠越透明
    alpha = spill.point(lambda v: 255 if v < 12 else (0 if v > 60 else int((60 - v) * 255 / 48)))
    g = ImageChops.darker(g, other)  # 去掉邊緣的綠邊
    out = Image.merge("RGBA", (r, g, b, alpha.filter(ImageFilter.MinFilter(3))))
    return out


def foreground(path):
    """前景物件貼在左右兩邊（右邊用鏡射），稍微模糊做出景深。"""
    item = key_green(path)
    item = item.crop(item.getbbox())
    h = SIZE[1]
    w = round(item.width * h / item.height)
    item = item.resize((w, h), Image.LANCZOS).filter(ImageFilter.GaussianBlur(2.5))
    canvas = Image.new("RGBA", SIZE, (0, 0, 0, 0))
    reach = 250  # 從邊緣伸進來多少；太多會像兩片布幕
    x = min(reach - w, 0)
    canvas.alpha_composite(item.crop((-x, 0, w, h)), (0, 0))
    other = item.transpose(Image.FLIP_LEFT_RIGHT)
    canvas.alpha_composite(other.crop((0, 0, w + x, h)), (SIZE[0] - (w + x), 0))
    return canvas


def sides(img, strip):
    w, h = strip
    out = Image.new("RGBA", (w * 2, h))
    out.paste(img.crop((0, 0, w, h)), (0, 0))
    out.paste(img.crop((SIZE[0] - w, 0, SIZE[0], h)), (w, 0))
    return out


def main():
    up = Path(sys.argv[1])
    fg_dir = Path(sys.argv[2]) if len(sys.argv) > 2 else None
    for name in MID:
        img = Image.open(up / f"up_{name}.png").convert("RGB").resize(SIZE, Image.LANCZOS)
        img = abstract_screens(img, SCREENS[name])
        img.resize(MENU_SIZE, Image.LANCZOS).save(OUT / f"bg_{name}.jpg", quality=90)
        clean_plate(img, MID[name]).save(OUT / f"bg_{name}_far.jpg", quality=90)
        mid = img.convert("RGBA")
        mid.putalpha(mask_of(MID[name], 3.0))
        sides(mid, MID_STRIP).save(OUT / f"bg_{name}_mid.webp", quality=90, method=6)
        source, tint = FG_BORROW.get(name, (name, None))
        if fg_dir and (fg_dir / f"fg_{source}.png").exists():
            front = sides(foreground(fg_dir / f"fg_{source}.png"), FG_STRIP)
            if tint:
                steel = ImageOps.colorize(ImageOps.autocontrast(front.convert("L")), (4, 6, 10), tint).convert("RGBA")
                steel.putalpha(front.getchannel("A"))
                front = steel
            front.save(OUT / f"bg_{name}_fg.webp", quality=90, method=6)
        print(name, "ok", flush=True)


main()
