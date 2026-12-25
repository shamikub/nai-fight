# 場景圖

三個場景的原圖是本機 FLUX.2 klein 生的 896x512（不在 repo）。對戰用圖這樣做：

1. 放大：`sd-cli -M upscale --upscale-model RealESRGAN_x4plus.pth -i bg_<場景>.png -o up_<場景>.png`
   （模型在 xinntao/Real-ESRGAN 的 v0.1.0 release）。
2. 前景物件：`fg_reactor.png`、`fg_rooftop.png`，用 FLUX 生 512x896 純綠底的單一物件；機庫借反應爐那張調色。
3. `python3 tools/stages/build.py <放大圖資料夾> <前景圖資料夾>`：抹掉看板假字和人像、切出中景、
   補遠景、裁前景，寫到 `assets/stages/`。
4. 重新匯入後確認每個 `.import` 是 `compress/mode=2`、`compress/high_quality=true`（`tests/test_juice.gd` 會檢查）。

圖層怎麼疊、鏡頭移動時的速度在 `scripts/stage.gd`；網頁版只畫合成圖 `bg_<場景>.jpg`，沒有分層。
