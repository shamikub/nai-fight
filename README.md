# 奶家大戰

Android 1v1 線上格鬥（Godot 4.8）。使用 rollback netcode：手機立即模擬自己的按鍵（延遲 2 frame），
對手的按鍵先用預測的，收到後回滾重算（最多 8 frame）。伺服器立刻轉發按鍵並跑權威模擬，勝負以伺服器為準。

## 架伺服器（雲端 Linux）

需要 Docker。在專案目錄執行：

    docker compose up -d --build

雲端主機的防火牆要開 **UDP 7777**。
玩家 ID 和暱稱存在 volume `players`（`docker compose down -v` 會一併刪掉）。
不用 Docker 時，用環境變數 `NAIJIA_DATA` 指定存檔位置。

## 手機

安裝 APK，第一次先到「設定」取暱稱、選頭貼、填伺服器位址（IP、網域或 `IP:port`）。之後開 App 會自動上線，
在首頁也收得到邀請。按「戰鬥」進大廳：選模式、看誰在線、按「單挑」邀請（30 秒內接受就開打），或按「快速配對」。
「雙人換角」每人帶兩隻（大廳或邀請彈窗選，先發＋接替），一場定勝負、兩隻都倒才輸，限時 150 秒；
按「換人」換上隊友（冷卻 5 秒，受擊、出招、空中不能換），倒下的下一隻自動進場，怒氣整隊共用。
暱稱後面的 `#xxxxxx` 是玩家 ID 開頭，用來分辨同名的人。「招式示範」會用實際規則演出每一招和每套連招。
三戰兩勝。按鍵：拳、腳、遠程（飛行道具，有冷卻）、技1、技2、必殺（耗 1 格怒氣，最多 3 格、跨回合保留）；
跳起後可按拳、腳。按住下 = 格擋，擋太多會破防。
「設定 → 按鍵與震動」可以拖曳按鍵換位置，調大小、濃淡和震動強弱，存在手機裡（`user://settings.cfg`）。
電腦測試按鍵：A/D 移動、W 跳、S 格擋、J 拳、K 腳、L 遠程、U/I 技1/2、O 或空白鍵必殺、H 換人。
招式數值在 `data/moves/*.json`。介面共用元件在 `scripts/ui/kit.gd`，新頁面請套用。
手機與伺服器的版本要一致（目前協定版本 8）。

## 素材

`assets/chars` 是奶家 3D 模型直接算圖（小奶蛙模型取自 naiwahub.com），`assets/stages` 是本機 FLUX 生成的場景。
naiwahub.com 未標示授權，公開散布 APK 有侵權風險。特效與音效由程式即時產生。

字型 `assets/fonts` 是 Noto Sans TC 的常用字子集（SIL OFL，授權文字在同一資料夾）。
按鍵圖示 `assets/icons` 取自 game-icons.net（CC BY 3.0，作者見同資料夾）。

## 測試

    GODOT=/path/to/godot tests/run.sh
    GODOT=/path/to/godot tests/test_identity.sh

`run.sh` 包含模擬延遲、抖動、掉包的測試，以及實際走 UDP 打兩場（爛網路那場需要 `python3`）。

## 打包 APK

需要 Android SDK、JDK 17 以上和 Godot export templates：

    godot --headless --path . --export-debug Android build/naijia-battle.apk

## 目前限制

- 不用帳號：知道伺服器位址的人都能取暱稱加入；暱稱可以重複。
- 身分綁在手機上，移除 App 或清除資料就會變成新玩家，也無法換手機帶走。
- 遊戲連線沒有加密：驗證只保證私鑰持有人在連線當下在場，不防能竄改網路封包的人，
  也不防惡意伺服器把挑戰轉給別台伺服器。
- 伺服器上所有人都在同一個大廳（最多 64 人），沒有好友、封鎖或邀請次數限制。
- 兩支手機之間（經伺服器）單程超過約 160ms 時，畫面會停下來等對手。
- 對戰中 10 秒沒收到某一方的按鍵，判該方離線。
- 角色動作是整張圖的位移、縮放、旋轉加特效，沒有逐格的手腳動畫。
