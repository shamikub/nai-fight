# 奶家大戰

Android 1v1 線上格鬥（Godot 4.8）。使用 rollback netcode：手機立即模擬自己的按鍵（延遲 2 frame），
對手的按鍵先用預測的，收到後回滾重算（最多 8 frame）。伺服器立刻轉發按鍵並跑權威模擬，勝負以伺服器為準。

## 架伺服器（雲端 Linux）

**要架給玩家用，請照 [部署指南](docs/deployment.md)**：選版本、設定、憑證、更新、備份和常見問題都在那裡。
給玩家的伺服器要和他們手上的 APK 同一個 release，`main` 通常比較新。

開發時在自己的電腦跑目前的程式碼，需要 Docker，在專案目錄執行：

    docker compose up -d --build

雲端主機的防火牆要開 **UDP 7777**（手機對戰）、**TCP 7443**（網頁版）和 **TCP 7778**（網頁觀戰）。
第一次 build 網頁版會下載 Godot 匯出範本（約 1.3 GB，核對 SHA512 後只留用到的部分），磁碟請留 5 GB；
不想在主機上 build，就用 GitHub Actions 打包好的映像。
玩家 ID 和暱稱存在 volume `players`（`docker compose down -v` 會一併刪掉）。
不用 Docker 時，用環境變數 `NAIJIA_DATA` 指定存檔位置。

### 註冊密碼

不想讓陌生人加入，就設一組密碼。在 `docker-compose.yml` 旁邊的 `.env` 寫一行（這個檔案不進 git），再執行 `docker compose up -d`：

    NAIJIA_PASSWORD='換成你的密碼'

- 註冊帳號時要輸入，輸對才註冊。之後換密碼，**已經註冊的人不受影響**。
- 沒設就誰都能註冊，伺服器啟動時 log 會提醒。
- 同一來源連錯 5 次要等 30 秒，之後每錯一次加倍，最多 15 分鐘。
- 密碼不會明文傳送。但手機連線沒有加密，錄到註冊封包的人可以離線慢慢猜，所以請用**至少 12 個字的隨機密碼**。
- 網頁觀戰（7778）不受密碼限制。
- 網頁版前面若是自己的 HTTPS 代理，要像 `play/Caddyfile` 一樣把來源 IP 寫進 `/ws?ip=`，否則所有瀏覽器會算成同一個來源。

### 主機規格與人數上限

建議 **2 vCPU、2 GB 記憶體**，選離玩家近的機房。預設同時最多 **30 場對戰、80 人在線**；超過時新的人或新的對戰會收到「已滿」，
已經開打的場不受影響。遊戲伺服器只用一顆 CPU 核心，所以單核速度比核心數重要。

| 同時對戰 | 遊戲伺服器 CPU（一顆核心） | 轉發延遲 p50 / p95 |
|---|---|---|
| 0 場 | 約 2% | |
| 1 場 | 約 14% | 0.8 / 2.6 ms |
| 20 場 | 約 57% | 1.0 / 2.8 ms |
| 30 場 | 約 66% | 1.1 / 2.9 ms |
| 40 場 | 約 78% | 1.4 / 4.2 ms |
| 50 場 | 約 86%，會塞住 | 3 / 20～80 ms |

量測條件：Xeon E5-2630 v4 2.2 GHz，每場都是手機對瀏覽器、20 個觀眾，不含 HTTPS 代理。30 場時觀戰服務另外用約 15% 的一顆核心。
記憶體約 144 MB，不隨場數增加。`tests/bench_load.py` 可以在自己的主機上重量。

用環境變數調整（可寫進 `.env`）：`NAIJIA_MAX_MATCHES`（場數）、`NAIJIA_MAX_PLAYERS`（人數，預設是場數 × 2 + 20）。
`NAIJIA_STATS=10` 會每 10 秒在 log 印一行負載統計（人數、場數、每步模擬耗時、封包量、主迴圈最久一圈）。

## 網頁版（鍵盤玩，可和手機對打）

電腦瀏覽器開 `https://<主機>:7443`，註冊或登入後就能進大廳，和手機在同一份名單、互相邀請。伺服器欄預設就是這個網址。

| 鍵 | 動作 | 鍵 | 動作 |
|---|---|---|---|
| W | 跳 | J / K / L | 拳 / 腳 / 遠程 |
| A / D | 左 / 右 | U / I | 技1 / 技2 |
| S（按住） | 格擋 | O 或空白鍵 | 必殺 |
| | | H | 換人（雙人換角） |

Godot 網頁版一定要 HTTPS。憑證有三種，由 `play` 服務依序選用：

1. **自己的憑證**：在 `docker-compose.yml` 旁邊的 `certs/` 放 `fullchain.pem` 和 `privkey.pem`。換憑證後執行 `docker compose restart play`。
2. **有網域、自動申請**（Let's Encrypt，會自動續期）：網域指到這台主機、防火牆開 TCP 443，再執行
   `NAIJIA_DOMAIN=game.example.com NAIJIA_PLAY_PORT=443 docker compose up -d`（或把這兩個變數寫進 `.env`），之後開 `https://game.example.com`。
3. **都沒有**：用自簽憑證。瀏覽器第一次會跳「不安全」警告，按「進階」→「繼續前往」。憑證存在 volume `play`，重開不會換。

- 換瀏覽器、換網址、清除網站資料或用無痕視窗，都要重新登入；帳號、暱稱和戰績都在伺服器上。
- 分頁切到背景時瀏覽器會暫停遊戲：約 2 秒後對戰暫停，10 秒內切回來就接著打，超過才判輸（也算一次斷線）。
- 瀏覽器走 TCP，網路掉包時會比手機容易停頓。手機仍走 UDP，不受影響。
- 遊戲伺服器的 7780（WebSocket，沒有加密）只給 `play` 用，不要對外開。
- 不用 Docker：先用 `godot --headless --path . --export-release Web build/web/index.html` 匯出，遊戲伺服器加上 `--ws-port 7780`，
  再用任何 HTTPS 伺服器提供 `build/web`，並把 `/ws` 轉到 7780（可參考 `play/Caddyfile`）。

連線訊息整理在 [docs/protocol.md](docs/protocol.md)。

## 精彩重播

打完在結算畫面或再戰面板按「精彩重播」，自動挑最多 3 段（K.O.、最高連段、最高傷害連段、必殺命中、低血量逆轉），每段約 3～6 秒，
可以跳過、再看一次。沒有精彩片段就不顯示按鈕。手機和網頁版都有。

不錄影：`scripts/replay/recorder.gd` 邊打邊記雙方已確定的輸入和定期狀態，播放時用 `sim.gd` 重算。只放在記憶體，開下一場就清掉。
電腦對戰（`scripts/local/local_play.gd`）也會錄、看完回選角頁；練習模式不錄。改了 `sim.gd` 的狀態欄位不用改這裡。
看畫面：`tests/preview_replay.gd`；量記憶體和耗時：`tests/bench_replay.gd`。

## 網頁觀戰

瀏覽器開 `http://<主機>:7778`，看到進行中的對戰（暱稱、角色、回合、勝場），點一場即時觀看（單挑和雙人換角都可以），打完回清單。
不用安裝 App，也不用 HTTPS 或網域。

- 唯讀：遊戲伺服器只用 UDP 把快照單向送給 `web/spectate.py`，不從那邊收任何東西。
- 同時最多 50 個觀看連線、同一 IP 8 個（`SPECTATE_MAX`、`SPECTATE_PER_IP`）。
- **任何連得到 7778 的人都能看到所有對戰和暱稱**；只想給特定人看，用防火牆限制來源 IP。
- 不想開放就拿掉 `docker-compose.yml` 的 `web` 服務，並把 `NAIJIA_SPECTATE` 設成 `off`。
- 不用 Docker 時，在同一台主機另外執行 `python3 web/spectate.py`（只需要 Python 3，不用安裝套件）。
- 角色動作圖和 App 用同一份圖集（`assets/chars/<代號>.webp`＋`.json`）。換掉檔案後重新整理網頁就是新圖，不用改程式或重開 `spectate.py`；用 Docker 時要重建 `web` 映像。
- 聲音預設關閉，按「開啟聲音」才下載和播放，瀏覽器會記住選擇。Safari 太舊不支援 ogg 時只有音效、沒有音樂。
- 第一次看一場約下載 5.7～7.1 MB（其中字型 3 MB），開聲音再加 1.2～1.8 MB；之後沒換過的檔案不重抓。
- 畫法：`web/app.js`（場地、HUD）、`web/sprites.js`（選動作圖）、`web/effects.js`（招式特效）、`web/sound.js`（聲音）。
  改 `scripts/arena.gd`、`scripts/move_fx.gd`、`scripts/ui/hud.gd` 的外觀時要一起改；選圖和聲音由 `tests/test_web_view.js` 逐格比對，外觀不會自動檢查。
- 改過 `scripts/sfx.gd` 的合成音效後，重跑 `godot --headless --path . --script tools/audio/export_common.gd`。

## 手機

安裝 APK，第一次按「註冊新帳號」，填伺服器位址、伺服器密碼和自己的帳號密碼。伺服器可以填 IP、網域、`IP:port`，或網頁版的網址（`https://…`）。
之後開 App 會自動登入；換手機就用同一組帳密登入，暱稱和戰績都在。暱稱一開始和帳號相同，可以到「設定」改，登出也在那裡。開著 App 就保持上線，
在首頁也收得到邀請。按「戰鬥」進大廳：選模式、看誰在線、按「單挑」邀請（30 秒內要接受），或按「快速配對」。
配到之後兩個人先進選角頁：看得到對方正在選誰，都按「鎖定」就開打，20 秒到了自動鎖定；中途離開就取消，不算勝負。
「雙人換角」每人帶兩隻（大廳或選角頁選，先發＋接替），一場定勝負、兩隻都倒才輸，限時 150 秒；
按「換人」換上隊友（冷卻 5 秒，受擊、出招、空中不能換），倒下的下一隻自動進場，怒氣整隊共用。
暱稱後面的 `#xxxxxx` 是玩家 ID 開頭，用來分辨同名的人。「招式示範」會用實際規則演出每一招和每套連招。
打完停在結算畫面：兩人都按「再戰一場」就用同樣的模式再選一次角、開下一場（25 秒內，含勝負演出）。伺服器記勝負平，大廳看得到；
中途離線算敗場。戰績存在玩家資料旁邊的 `records.json`。
大廳右邊切到「擂台」可以開一個或加入：單挑三戰兩勝，贏的留下、輸的回隊尾，平手兩人都下場；排隊時看得到目前這場，
可以隨時離開。顯示擂主連勝數；一個擂台最多 12 人，勝負照樣記進戰績。
切到「房間」可以開房或加入，不用邀請碼：「三人大亂鬥」各自為戰，每回合活到最後的人贏，先贏兩回合獲勝、最多四回合；也可以開「單挑」房。
全員準備好房主按開始，打完回到同一間房。大亂鬥兩個真人就能開，空位由房主決定要不要補電腦（簡單／困難，角色可指定或隨機），
真人進來電腦就讓位。大亂鬥戰績和單挑分開記（`records_melee.json`），有電腦的場次不計。
大亂鬥自動面向最近的對手；兩個人接力打同一人時，換手的傷害打 6 折，同一串挨 8 下就強制倒地並暫時無敵。
三戰兩勝。按鍵：拳、腳、遠程（飛行道具，有冷卻）、技1、技2、必殺（耗 1 格怒氣，最多 3 格、跨回合保留）；
跳起後可按拳、腳。按住下 = 格擋，擋太多會破防。
「設定 → 按鍵與震動」可以拖曳按鍵換位置，調大小、濃淡和震動強弱，存在手機裡（`user://settings.cfg`）。
對戰中按畫面下方的「嗆」選一句台詞，雙方畫面在你的角色頭上跳出氣泡（3 秒一次；電腦上按數字鍵 1~4）。
電腦測試按鍵：A/D 移動、W 跳、S 格擋、J 拳、K 腳、L 遠程、U/I 技1/2、O 或空白鍵必殺、H 換人。
八隻角色的招式數值在 `data/moves/*.json`，每隻 6 套連招在 `scripts/sim.gd` 的 `COMBOS`；
`python3 tools/moves/make_doc.py` 會印出完整招式表（按鍵、數值、特性、連招）。介面共用元件在 `scripts/ui/kit.gd`，新頁面請套用。
「設定」可以分開調音樂和音效的音量；切到背景時聲音停住，回來接著播。
「設定」可以開「流暢度顯示」：畫面下方顯示最近一秒的每秒格數和最慢一格的時間。
手機、網頁與伺服器的版本要一致（目前協定版本 19）。

## 對戰道具

大廳的「對戰道具」開關（預設開，會記住）：邀請用邀請人的設定，快速配對只配選擇相同的人，再戰沿用，擂台用開的人的設定（列表上有標）；電腦對戰的選角頁也能切換，
練習模式按「＋範圍」「＋攻擊」「＋無敵」叫出來。每回合最多三個、三種各一次，第一個在開打 15 秒後落地，前 3 秒有光柱預告；
踏進圈裡馬上拿到，同時在圈裡就給最靠近圈心的人（一樣近時先不給，等有人再靠近）。一人同時只帶一個。

| 道具 | 效果 | 時間 |
|---|---|---|
| 範圍 | 打擊框往前加長 50%，最多 90 像素 | 10 秒 |
| 攻擊 | 傷害 +15%（每一下至少多 1，合計最多多 30），被擋時不加成 | 8 秒 |
| 無敵 | 不扣血、不硬直，仍會被推開和抓住；自己放必殺就結束 | 1.3 秒 |

規則和數值在 `scripts/sim.gd` 開頭的 `ITEM_`、`REACH_`、`POWER_` 常數（`web/items.js` 有一份，測試會比對），
改了用 `tests/bench_items.sh` 看勝率。圖放進 `assets/items/` 會自動換上。

## 練習模式與電腦對手

首頁的「練習模式」「電腦對戰」在手機或瀏覽器本機跑 `scripts/sim.gd`，不用伺服器（程式在 `scripts/local/`）。
電腦對手只送和玩家一樣的輸入位元；啟動時加 `-- --seed N` 可以讓它每場走一樣的招。
各角色自己的打法在 `scripts/local/styles/<代號>.gd`（欄位說明在 `bot.gd`），沒有檔案就用共用打法。
`tests/bench_combos.gd` 會列出每隻的出招次數、打成的連招、勝率和卡住次數。

## 素材

角色逐動作圖、特效（`assets/fx`）、道具（`assets/items`）、六張場景和 App 圖示是照 SHAM-56 的素材規格生成的圖。
角色圖用 `tools/sprites/import_spec.py` 併成圖集，其餘用 `tools/art/import_art.py` 放進 `assets/`，
勝負畫面用 `python3 tools/result/from_spec.py <素材>/chars` 從同一批圖做出來。
角色長相沿用奶家 3D 模型（取自 naiwahub.com，未標示授權），公開散布 APK 有侵權風險。
場景音樂只有三首，六張場景輪流用。

聲音：`assets/audio` 的角色音效（八隻各 9 個）和 5 首背景音樂都是 `tools/audio/make_audio.py`
自己合成的，沒有用任何第三方素材，也沒有人聲；每個檔案的來源、授權、大小見 `assets/audio/README.md`。
格擋、跳躍、K.O.、按鈕等共通音效在啟動時由 `scripts/sfx.gd` 合成。
改音色：改腳本後執行 `python3 tools/audio/make_audio.py`（需要 numpy、scipy、ffmpeg）。

字型 `assets/fonts` 是 Noto Sans TC 的常用字子集（SIL OFL，授權文字在同一資料夾）。
按鍵圖示 `assets/icons` 取自 game-icons.net（CC BY 3.0，作者見同資料夾）。

## 測試

    GODOT=/path/to/godot tests/run.sh
    GODOT=/path/to/godot tests/test_identity.sh
    GODOT=/path/to/godot node tests/web_e2e.js https://localhost:7443/ 127.0.0.1:7777   # 真的瀏覽器對原生客戶端，要先 docker compose up，需要 playwright-core

`run.sh` 包含模擬規則、回滾一致性、大廳邀請、帳號登入、網頁觀戰、模擬延遲與掉包的測試，以及實際走 UDP 打單挑和雙人換角
（爛網路與網頁觀戰需要 `python3`，網頁觀戰的逐格比對需要 `node`）。

改了角色圖、招式或按鍵後，逐一截圖看過（需要 `xvfb-run`）：

    xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy --script tests/preview_buttons.gd -- 輸出目錄 [角色,...] [寬x高]

它用觸控事件按過每個鍵和連招，畫格一換就截圖；有動作圖沒出現過、或按鍵出錯招就會失敗。八隻約 1,150 張。

網頁觀戰和手機並排比對（八隻六招，要先開 `web/spectate.py`，需要 playwright-core）：

    xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy --script tests/preview_web.gd -- 輸出目錄
    node tests/preview_web.js 輸出目錄 http://127.0.0.1:7778

效能量測（不在 `run.sh` 裡）：

    xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy --script tests/bench_images.gd   # 打 10 場的貼圖記憶體與讀圖時間
    godot --headless --path . --script tests/bench_bot.gd -- 40                  # 困難對簡單的勝率、電腦每 tick 耗時
    godot --headless --path . --script tests/bench_style.gd -- dou 64 hard easy  # 單一角色的勝率、每場各招次數、打完的連招
    godot --path . --script tests/preview_local.gd -- 輸出目錄                  # 單機對戰走一輪並截圖（要有畫面）
    GODOT=/path/to/godot tests/bench_items.sh 40                                 # 道具開、關的角色勝率，撿到的人贏多少
    xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy --script tests/preview_items.gd -- 輸出目錄   # 道具畫面和打擊框比對
    godot --headless --path . --script tests/bench_sim.gd                      # 單步、回滾 8 frame 耗時
    GODOT=/path/to/godot tests/bench_load.py 20 10                               # 20 場的 CPU、記憶體、封包量、轉發延遲
    GODOT=/path/to/godot tests/bench_melee.sh                                    # 三人大亂鬥：電腦互打，看有沒有人被輪流打到不能動、座位公不公平
    GODOT=/path/to/godot tests/bench_spectate.py                                 # 觀戰對對戰延遲的影響

## 打包 APK

需要 Android SDK、JDK 17 以上和 Godot export templates：

    export GODOT_ANDROID_KEYSTORE_DEBUG_PATH=/path/to/naijia-battle.keystore   # 簽章金鑰，不設就用編輯器自己的
    export GODOT_ANDROID_KEYSTORE_DEBUG_USER=naijia
    export GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=...
    godot --headless --path . --export-debug Android build/naijia-battle.apk

登入頁的伺服器欄預設是空的。要讓玩家不用自己填，打包前把位址寫進 `data/default_server.txt`（一行，不進 git）：

    echo '你的網域:7777' > data/default_server.txt

用模擬器測時加 `-gpu swangle`；舊的 SwiftShader 驅動會把標題字畫成空心，手機不會。
沒有硬體繪圖的模擬器只有約 4 fps，只能確認功能，不能用來判斷手感和流暢度。

## 目前限制

- 沒設註冊密碼時，知道伺服器位址的人都能註冊；暱稱可以重複，帳號不行。
- 忘記密碼不能自己重設，App 裡也還不能改密碼。管理者可以停掉伺服器，從 `accounts.json` 刪掉那個帳號再啟動，
  讓他**在登入過的那台裝置**重新註冊（換了裝置就接不回原本的戰績）。
- 要登入才能玩，包括練習和電腦對戰；登入後才斷線的話，單機模式照樣能玩。
- 手機的遊戲連線沒有加密：驗證只保證私鑰持有人在連線當下在場，不防能竄改網路封包的人，
  也不防惡意伺服器把挑戰轉給別台伺服器。
- 伺服器上所有人都在同一個大廳（預設最多 80 人），沒有好友、封鎖或邀請次數限制。
- 兩支手機之間（經伺服器）單程超過約 160ms 時，畫面會停下來等對手。
- 對戰中斷線（或約 2 秒沒收到某一方的按鍵）會暫停，用同一把金鑰在 10 秒內連回來就接著打；每人每場最多 3 次、合計 20 秒，超過判輸。
