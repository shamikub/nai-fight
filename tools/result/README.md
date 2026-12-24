# 勝負動畫算圖

`poses.py` 寫每隻角色的「勝利舞」16 格和「落敗大哭」12 格，`render.py` 用 Blender 模組（`pip install bpy scipy`）算圖，
`pack.py` 拼成 `assets/result/*.webp` 並產生 `scripts/ui/result_data.gd`。模型檔不放在這裡。

    python render.py xiao 小奶蛙.blend final/xiao --size 1536 --samples 12 > final.xiao.0.log
    python pack.py final ../../assets/result ../../scripts/ui/result_data.gd

- 記錄檔要留著，`pack.py` 從裡面讀眼睛座標（眼淚從那裡噴出）。
- 落敗時嘴角朝下：嘴巴是獨立物件的直接翻轉，畫在貼圖上的（奶蛙、奶蛋）改動嘴角附近的頂點。
- 新角色在 `rig.py` 加關節、`poses.py` 加兩個動作。還沒做的角色，遊戲會自動改用正面圖跳動或垂頭。
