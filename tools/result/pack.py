# pack.py 來源目錄 輸出目錄 資料檔.gd：每隻每種動作拼成一張圖，並寫出每格位置與眼睛座標。
# 來源目錄裡沒有的角色，圖和資料都保留原樣。
import sys, re, glob, os
import numpy as np
from PIL import Image
src, out, gd = sys.argv[1:]
os.makedirs(out, exist_ok=True)
CODES = ("xiao", "wa", "dan", "shu", "ba", "shi", "gema", "dou")
rows = dict(re.findall(r'^(\t"(?:\w+)")(: .*)$', open(gd).read(), re.M)) if os.path.exists(gd) else {}
for code in CODES:
    if not os.path.isdir(f"{src}/{code}"):
        continue
    eyes = {}
    for f in glob.glob(f"{src}.{code}.*.log"):
        for n, e in re.findall(r"EYES (\w+) (\[.*\])", open(f).read()):
            eyes[n] = eval(e, {})
    for kind, cols in (("win", 4), ("lose", 4)):
        fs = sorted(glob.glob(f"{src}/{code}/{kind}_*.png"))
        ims = [Image.open(f).convert("RGBA") for f in fs]
        k = ims[0].width / 768
        boxes = [i.getchannel("A").point(lambda v: 255 if v > 6 else 0).getbbox() for i in ims]
        b = np.array(boxes)
        x0, y0, x1, y1 = b[:, 0].min() - 6, b[:, 1].min() - 6, b[:, 2].max() + 6, b[:, 3].max() + 6
        w, h = int(x1 - x0), int(y1 - y0)
        lim = min(1.0, 4096 / (w * cols), 660 / w if kind == "win" else 620 / w)
        cw, ch = int(w * lim), int(h * lim)
        rowsn = -(-len(ims) // cols)
        # 邊長補到 4 的倍數，否則壓縮貼圖匯入時整張會被縮放而變糊
        sheet = Image.new("RGBA", ((cw * cols + 3) // 4 * 4, (ch * rowsn + 3) // 4 * 4))
        for i, im in enumerate(ims):
            c = im.crop((x0, y0, x1, y1)).resize((cw, ch), Image.LANCZOS)
            sheet.paste(c, (i % cols * cw, i // cols * ch))
        sheet.save(f"{out}/{code}_{kind}.webp", quality=95, method=6, exact=False)
        s = k * lim  # 768 座標 -> 拼圖像素
        foot = ((384 * k - x0) * lim, (720 * k - y0) * lim)
        tall = {"win": (720 * k - b[0][1]) * lim}.get(kind, 0)
        e = [[(round((x * k - x0) * lim), round((y * k - y0) * lim)) for x, y in eyes[os.path.basename(f)[:-4]]] for f in fs] if kind == "lose" else []
        es = ", ".join("[" + ", ".join(f"Vector2({x}, {y})" for x, y in q) + "]" for q in e)
        rows[f'\t"{code}_{kind}"'] = (f': {{"n": {len(ims)}, "cols": {cols}, "cell": Vector2({cw}, {ch}), "foot": Vector2({foot[0]:.0f}, {foot[1]:.0f}), "unit": {s:.4f}, "eyes": [{es}]}},')
        print(code, kind, sheet.size, os.path.getsize(f"{out}/{code}_{kind}.webp") // 1024, "KB", s, "touch", b.min(0), b.max(0))
open(gd, "w").write("# 勝負動畫每張拼圖的格子大小、腳底位置、比例和眼睛座標（像素）。算圖時一起產生，不要手改。\nconst SHEETS := {\n" + "\n".join(k + rows[k] for k in (f'\t"{c}_{w}"' for c in CODES for w in ("win", "lose")) if k in rows) + "\n}\n")
