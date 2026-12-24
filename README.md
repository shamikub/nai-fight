# 奶家大戰

Android 1v1 線上格鬥（Godot 4.8）。伺服器負責配對和判定，手機只送按鍵、畫出結果。

## 架伺服器（雲端 Linux）

需要 Docker。在專案目錄執行：

    docker compose up -d --build

雲端主機的防火牆要開 **UDP 7777**。

## 手機

安裝 APK，輸入伺服器 IP（或 `IP:port`），按「線上對戰」。第二個人連上就開打。
電腦測試按鍵：A/D 移動、W 跳、S 蹲、U 輕拳、I 重拳、J 輕腳、K 重腳。
按住後方向為防禦（下＋後為蹲防）。招式數值在 `data/moves/*.json`（目前是暫代值）。

## 測試

    GODOT=/path/to/godot tests/run.sh

## 打包 APK

需要 Android SDK、JDK 17 以上和 Godot export templates：

    godot --headless --path . --export-debug Android build/naijia-battle.apk

## 目前限制

- 沒有登入：知道伺服器位址的人都能加入。Google 登入尚未做。
- 依連線順序兩兩配對，不能指定對手。
- 沒有客戶端預測，延遲高時按鍵反應會變慢。
- 角色是暫代圖形，寫實逐格奶蛙尚未做。
