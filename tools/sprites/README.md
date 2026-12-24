# 逐動作圖

每隻角色用**同一個 3D 模型**擺姿勢算圖，不逐張生圖，所以長相不會跑掉。

    uv venv -p 3.13 venv && uv pip install -p venv/bin/python bpy==5.3.1 pillow numpy scipy
    venv/bin/python tools/sprites/render.py xiao little.blend out/xiao        # 每格一張 768x768
    venv/bin/python tools/sprites/atlas.py xiao out/xiao assets/chars --sheet xiao.jpg

- 模型（奶蛙 `frog`、小奶蛙 `little`、奶蛋 `egg`、奶鼠 `mouse`、奶霸 `boss`、奶屎 `poo`、奶格瑪 `sigma`、奶豆 `bean`）從 naiwahub.com 的 3D 模型頁下載。**沒有標示授權，不要放進 repo。**
- 開檔時不執行模型內的腳本。多開幾份平行算：`--part 0/3`、`--part 1/3`、`--part 2/3`；只算幾格：`--only idle_0,punch_a_0`。
- 選角用的 `<代號>_front.png`、`<代號>_side.png`：`render.py` 加 `--portrait`。
- 改過姿勢後，先看總覽圖，再把每一招在遊戲裡截圖逐張看（沒有螢幕時前面加 `xvfb-run -a`）：

      godot --path . --script tests/preview_moves.gd -- 輸出目錄 ba,shi

## 規則

- 頭和臉（眼、嘴、耳）是剛體：只能整顆轉動。不加表情、不眨眼。
- 四肢和身體不放大；動作靠肢體、重心和整隻的角度。
- 走路依前進距離換格（`scripts/arena.gd` 的 `STRIDE`）。改了步伐，`STRIDE` 要跟著改，否則會滑腳。
- 打擊格的手腳要伸到判定框附近；框比手腳長時，用跨步或小跳把身體往前送。
- 每個動作的格數可以比 `tests/test_sprites.gd` 的 `COMMON` 多，遊戲會照進度平均分配。多了 `land_*`（落地緩衝）的角色會自動使用。
- 腳底中心固定在 (384, 720)，同一隻角色每格比例相同。

## 換成別人生的圖

依 `spec.md`（SHAM-56 附件）的檔名交回的 zip，可以整批或只換幾張：

    venv/bin/python tools/sprites/import_spec.py 收到的.zip wa xiao --sheet .

- 會先檢查尺寸、透明背景、腳底和身高，不合格就不換。只有腳底或身高的提醒時，可以加 `--force`。
- 沒交的動作沿用現有的圖。同一個動作只交一部分時，整個動作都用新圖，不和舊圖交錯。
- `portrait.png` 會換掉選單用的 `<代號>_front.png`。`enter.png` 目前沒用到。
- 換完要跑 `tests/test_sprites.gd`，並進遊戲看。

## 檔案

| 檔案 | 內容 |
|---|---|
| `rig.py` | 每隻角色的關節位置（`RIGS`）與變形。新角色先加在這裡 |
| `poses.py` | 每個動作的姿勢。格名規則寫在檔頭 |
| `poses_wa.py` | 奶蛙的姿勢，**精修版的範本**：腳先踩定再反推膝蓋、招式只寫關鍵姿勢再補中間格 |
| `poses_new.py` | 奶霸、奶屎、奶格瑪、奶豆的姿勢。這四隻的模型有的沒手沒腳，用整個身體做動作 |
| `render.py` | 算圖、燈光。奶蛙的手臂和身側相連，算圖前先切開補面；奶霸貼圖上的手套殘影先補掉 |
| `import_spec.py` | 把依規格生的圖換進圖集 |
| `atlas.py` | 裁邊、排成 `<代號>.webp`＋`<代號>.json`，並出總覽圖 |

新角色的 `<代號>.webp.import` 從現有的複製 `[params]`（`compress/mode=2`、`compress/high_quality=true`），否則會以未壓縮格式佔用 4 倍記憶體。

`<代號>_front.png` 和 `assets/result` 的拼圖也要用同樣的匯入設定。正面圖換過後，`scripts/ui/kit.gd` 的 `HEADS`（頭像裁切範圍）要跟著改。
`tests/test_images.gd` 會檢查壓縮設定、和原圖的差距、`HEADS`，並印出正確的值；`IMAGE_DUMP=<資料夾>` 可以把解壓後的圖存出來目視比對。

遊戲端讀圖集的是 `scripts/sprite_atlas.gd`，挑格子的是 `scripts/arena.gd` 的 `_frame()`。
招式沒有自己的圖時，會退回站立圖加傾斜。檢查：`tests/test_sprites.gd`。
招式特效：奶霸、奶屎、奶格瑪、奶豆在 `scripts/move_fx.gd`，其他角色在 `scripts/arena.gd` 的 `_draw_over()`。範圍都取自招式資料的判定框，改數值不用改圖。
