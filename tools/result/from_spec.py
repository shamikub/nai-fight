"""用依 spec 生好的 win_1／win_2、lose_1／lose_2 做勝負拼圖和 scripts/ui/result_data.gd。

    python3 tools/result/from_spec.py <素材的 chars 目錄>

眼睛座標（眼淚從那裡噴）是照圖量的，換圖要跟著改 EYES。
"""
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FOOT = (384, 720)
PAD = 6
SCALE = 1.5  # 放大後手機壓縮貼圖的色差才過得了 tests/test_images.gd
# 768 畫布上 lose_1、lose_2 的兩隻眼睛
EYES = {
    "xiao": [((335, 565), (418, 565)), ((308, 690), (380, 655))],
    "wa": [((368, 510), (408, 510)), ((367, 483), (403, 483))],
    "dan": [((320, 535), (393, 502)), ((448, 530), (485, 605))],
    "shu": [((373, 558), (420, 558)), ((410, 588), (450, 618))],
    "ba": [((380, 518), (425, 506)), ((370, 640), (398, 605))],
    "shi": [((402, 495), (448, 515)), ((360, 572), (410, 563))],
    "gema": [((368, 522), (400, 522)), ((375, 522), (398, 522))],
    "dou": [((318, 598), (438, 602)), ((288, 645), (368, 565))],
}
# 勝利兩張來回跳；落敗先坐著哭、再趴下，停在最後一張
PLAY = {"win": (2.5, True), "lose": (0.55, False)}


def vec(p):
    return f"Vector2({p[0]}, {p[1]})"


def main():
    src = sys.argv[1]
    rows = []
    for code, eyes in EYES.items():
        for kind, (fps, loop) in PLAY.items():
            ims = [Image.open(f"{src}/{code}/{kind}_{k}.png").convert("RGBA") for k in (1, 2)]
            boxes = [i.getchannel("A").point(lambda v: 255 * (v > 6)).getbbox() for i in ims]
            x0, y0 = (min(b[k] for b in boxes) - PAD for k in (0, 1))
            x1, y1 = (max(b[k] for b in boxes) + PAD for k in (2, 3))
            w, h = x1 - x0, y1 - y0
            # 邊長補到 4 的倍數，否則壓縮貼圖匯入時整張會被縮放而變糊
            cw, ch = round(w * SCALE), round(h * SCALE)
            sheet = Image.new("RGBA", ((cw * 2 + 3) // 4 * 4, (ch + 3) // 4 * 4))
            for k, im in enumerate(ims):
                sheet.paste(im.crop((x0, y0, x1, y1)).resize((cw, ch), Image.LANCZOS), (k * cw, 0))
            sheet.save(f"{ROOT}/assets/result/{code}_{kind}.webp", quality=95, method=6, exact=False)
            e = ""
            if kind == "lose":
                e = ", ".join("[" + ", ".join(vec((round((x - x0) * SCALE), round((y - y0) * SCALE))) for x, y in pair) + "]" for pair in eyes)
            rows.append(f'\t"{code}_{kind}": {{"n": 2, "cols": 2, "fps": {fps}, "loop": {str(loop).lower()}, '
                        f'"cell": {vec((cw, ch))}, "foot": {vec((round((FOOT[0] - x0) * SCALE), round((FOOT[1] - y0) * SCALE)))}, "unit": {SCALE}, "eyes": [{e}]}},')
    with open(f"{ROOT}/scripts/ui/result_data.gd", "w") as f:
        f.write("# 勝負動畫每張拼圖的格子大小、腳底位置、比例、播放速度和眼睛座標（像素）。由 tools/result/from_spec.py 產生，不要手改。\n"
                "const SHEETS := {\n" + "\n".join(rows) + "\n}\n")


if __name__ == "__main__":
    main()
