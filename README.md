# 奶家大戰

Android 1v1 線上格鬥（Godot 4.8）。使用 rollback netcode：手機立即模擬自己的按鍵（延遲 2 frame），
對手的按鍵先用預測的，收到後回滾重算（最多 8 frame）。伺服器立刻轉發按鍵並跑權威模擬，勝負以伺服器為準。

## 架伺服器（雲端 Linux）

需要 Docker。在專案目錄執行：

    docker compose up -d --build

雲端主機的防火牆要開 **UDP 7777**。

## 手機

安裝 APK，輸入伺服器 IP（或 `IP:port`），按「線上對戰」。第二個人連上就開打。
電腦測試按鍵：A/D 移動、W 跳、S 蹲、U 輕拳、I 重拳、J 輕腳、K 重腳。
按住後方向為防禦（下＋後為蹲防）。招式數值在 `data/moves/*.json`（依招式表匯入）。

## 測試

    GODOT=/path/to/godot tests/run.sh

包含模擬延遲、抖動、掉包的測試，以及實際走 UDP 打兩場（爛網路那場需要 `python3`）。

## 打包 APK

需要 Android SDK、JDK 17 以上和 Godot export templates：

    godot --headless --path . --export-debug Android build/naijia-battle.apk

## 目前限制

- 沒有登入：知道伺服器位址的人都能加入。Google 登入尚未做。
- 依連線順序兩兩配對，不能指定對手。
- 兩支手機之間（經伺服器）單程超過約 160ms 時，畫面會停下來等對手。
- 對戰中 10 秒沒收到某一方的按鍵，判該方離線。
- 角色是暫代圖形，寫實逐格奶蛙尚未做。
