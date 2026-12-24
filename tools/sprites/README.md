# 逐動作圖

每隻角色用**同一個 3D 模型**擺姿勢算圖，不逐張生圖，所以長相不會跑掉。

    uv venv -p 3.13 venv && uv pip install -p venv/bin/python bpy==5.3.1 pillow numpy scipy
    venv/bin/python tools/sprites/render.py xiao little.blend out/xiao        # 每格一張 768x768
    venv/bin/python tools/sprites/atlas.py xiao out/xiao assets/chars --sheet xiao.jpg

- 模型（奶蛙 `frog`、小奶蛙 `little`、奶蛋 `egg`、奶鼠 `mouse`）從 naiwahub.com 的 3D 模型頁下載。**沒有標示授權，不要放進 repo。**
- 開檔時不執行模型內的腳本。多開幾份平行算：`--part 0/3`、`--part 1/3`、`--part 2/3`；只算幾格：`--only idle_0,punch_a_0`。
- 改過姿勢後，先看總覽圖再交付。

## 規則

- 頭和臉（眼、嘴、耳）是剛體：只能整顆轉動。不加表情、不眨眼。
- 四肢和身體不放大；動作靠肢體、重心和整隻的角度。
- 腳底中心固定在 (384, 720)，同一隻角色每格比例相同。

## 檔案

| 檔案 | 內容 |
|---|---|
| `rig.py` | 每隻角色的關節位置（`RIGS`）與變形。新角色先加在這裡 |
| `poses.py` | 每個動作的姿勢。格名規則寫在檔頭 |
| `render.py` | 算圖、燈光。奶蛙的手臂和身側相連，算圖前先切開補面 |
| `atlas.py` | 裁邊、排成 `<代號>.webp`＋`<代號>.json`，並出總覽圖 |

新角色的 `<代號>.webp.import` 從現有的複製 `[params]`（`compress/mode=2`、`compress/high_quality=true`），否則會以未壓縮格式佔用 4 倍記憶體。

遊戲端讀圖集的是 `scripts/sprite_atlas.gd`，挑格子的是 `scripts/arena.gd` 的 `_frame()`。
招式沒有自己的圖時，會退回站立圖加傾斜。檢查：`tests/test_sprites.gd`。
