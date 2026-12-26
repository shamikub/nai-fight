# 部署指南

把伺服器架在一台雲端 Linux 主機上，讓手機和瀏覽器連進來玩。照順序做到「確認架好了」就能開打。

> **先看版本。** 伺服器、手機、網頁的協定版本要相同才連得起來。`main` 通常比已發布的 APK 新，
> 所以給玩家用的伺服器請部署**和 APK 同一個 release** 的版本，不要直接部署 `main`。
> 例如 v1.1.0 的 APK 要配 `v1.1.0` 的伺服器。

## 1. 準備主機

| 項目 | 需求 |
|---|---|
| CPU | **x86_64**，建議 2 核（映像裡的 Godot 是 x86_64，ARM 主機不能用） |
| 記憶體 | 2 GB |
| 磁碟 | 用現成映像留 3 GB；在主機上 build 留 5 GB 以上 |
| 軟體 | Docker 和 Compose v2（`docker compose version` 要有輸出） |

人數上限和負載量測見 README 的「主機規格與人數上限」。

在雲端的防火牆（安全群組）開這些埠：

| 埠 | 用途 | 要不要開 |
|---|---|---|
| UDP 7777 | 手機對戰 | 必開 |
| TCP 7443 | 網頁版（HTTPS） | 要用網頁玩才開 |
| TCP 443 | 網頁版，自動申請憑證時改用這個 | 用網域時開 |
| TCP 7778 | 網頁觀戰 | 要開放觀戰才開，**連得到的人都能看到所有對戰和暱稱** |

UDP 7779 和 TCP 7780 只在容器之間使用，不要對外開。
Docker 開的埠通常**不受主機上的 `ufw` 限制**，要擋來源請用雲端防火牆。

## 2. 取得伺服器

兩種方式選一種。

### A. 用打包好的映像（主機不用 build）

1. 到 [Releases](https://github.com/shamikub/nai-fight/releases) 找要部署的版本，說明裡有同一版伺服器映像的連結（GitHub Actions artifact `naijia-server-<commit>`）。
   下載要登入 GitHub，保存 90 天。過期就用做法 B。
2. 把 zip 傳到主機，解壓到固定的資料夾，例如 `~/naijia`。裡面有 `images.tar.gz` 和 `docker-compose.yml`。
3. 在那個資料夾載入映像：

       docker load -i images.tar.gz

### B. 從原始碼 build

    git clone https://github.com/shamikub/nai-fight ~/naijia
    cd ~/naijia
    git checkout v1.1.0      # 換成要部署的版本

第一次 build 會下載 Godot 匯出範本（約 1.3 GB）。

## 3. 設定

在 `docker-compose.yml` 旁邊建立 `.env`（不進 git）：

    COMPOSE_PROJECT_NAME=naijia-battle
    NAIJIA_PASSWORD='換成至少12個字的隨機密碼'

`COMPOSE_PROJECT_NAME` 一定要寫：打包好的映像用這個名字，玩家資料的 volume 也跟著它命名。
**已經有在跑的伺服器**，先用 `docker compose ls` 看原本的專案名並沿用；名字不同會變成另一份空的玩家資料。

| 變數 | 作用 | 預設 |
|---|---|---|
| `NAIJIA_PASSWORD` | 註冊帳號要輸入的伺服器密碼，細節見 README「註冊密碼」。v1.2.0 起才有 | 沒設，誰都能註冊 |
| `NAIJIA_DOMAIN` | 網頁版的網域，自動申請 HTTPS 憑證 | 沒設，用自簽憑證 |
| `NAIJIA_PLAY_PORT` | 網頁版對外的埠 | 7443 |
| `NAIJIA_MAX_MATCHES` | 同時最多幾場 | 30 |
| `NAIJIA_MAX_PLAYERS` | 同時最多幾人在線 | 場數 × 2 + 20 |
| `NAIJIA_STATS` | 每幾秒在 log 印一行負載 | 不印 |

### 網頁版的 HTTPS 憑證

只給手機玩可以跳過。不設定就用自簽憑證，瀏覽器第一次會跳警告，按「進階」→「繼續前往」。

- **有網域**：把網域指到這台主機、開 TCP 443，在 `.env` 加兩行，憑證會自動申請和續期：

      NAIJIA_DOMAIN=game.example.com
      NAIJIA_PLAY_PORT=443

- **有自己的憑證**：在**第一次啟動前**建立 `certs/`，放進 `fullchain.pem` 和 `privkey.pem`。
  如果先啟動了，Docker 會用 root 建一個空的 `certs/`，之後要用 `sudo` 才放得進去。
  放好或換過憑證後執行 `docker compose restart play`。

## 4. 啟動

    docker compose up -d --no-build     # 做法 A
    docker compose up -d --build        # 做法 B

主機重開機後會自動啟動（Docker 服務本身要設成開機啟動：`sudo systemctl enable docker`）。

## 5. 確認架好了

1. `docker compose ps`：`server`、`web`、`play` 三個都是 running。
2. `docker compose logs server`：有 `server listening on udp 7777`。
3. 瀏覽器開 `http://<主機>:7778`，看到觀戰頁；開 `https://<主機>:7443`，看到遊戲。
4. 手機裝同一個 release 的 APK，在「設定」填主機的 IP 或網域，回首頁看到上線。
   這一步才會測到 UDP 7777，前三步都過不代表手機連得到。

## 更新

新版可能改協定，**伺服器和 APK 要一起換**，更新前先通知玩家。進行中的對戰會中斷。

1. 先備份（見下一節）。
2. 做法 A：下載新版的 zip，用裡面兩個檔案蓋掉舊的（保留 `.env` 和 `certs/`），再執行

       docker load -i images.tar.gz
       docker compose up -d --no-build

   做法 B：

       git fetch --tags
       git checkout v1.2.0      # 換成新版本
       docker compose up -d --build

3. 再做一次「確認架好了」。
4. `docker image prune` 清掉舊映像。會刪掉主機上所有沒有名字的舊映像，但不會動到玩家資料。

**退回舊版**：用舊版的檔案重做第 2 步。玩家也要裝回相同協定的 APK。

## 備份與還原

帳號（`accounts.json`）、伺服器金鑰（`server.key`）、暱稱（`players.json`）和戰績（`records*.json`）都在 volume `players`。
**`server.key` 遺失的話，所有人的密碼都會失效**，要和 `accounts.json` 一起備份、一起還原。備份檔請當作機密保管。備份不用停機：

    docker compose exec -T server tar czf - -C /data . > players-$(date +%F).tar.gz

還原。伺服器執行中會用記憶體裡的資料蓋掉檔案，所以要先停：

    mkdir restore && tar xzf players-2026-01-01.tar.gz -C restore
    docker compose stop server
    docker compose cp restore/. server:/data/
    docker compose start server
    docker compose exec -u root server chown -R game:game /data

> `docker compose down` 會保留資料；**`docker compose down -v` 會把玩家資料和戰績一起刪掉。**

玩家用帳號密碼登入，換手機或瀏覽器都接得回來。v1.5.0 以前的玩家沒有帳號，要在**原本的裝置**註冊一次，暱稱和戰績才會接上。

## 常見問題

| 狀況 | 先看哪裡 |
|---|---|
| 手機連不上，網頁正常 | 雲端防火牆的 **UDP** 7777（常誤開成 TCP） |
| 手機或網頁顯示「版本不符」 | APK 和伺服器不是同一個 release；網頁版重新整理一次 |
| 某些人的網頁版一直連不上，log 出現 `WebSocket response headers are too big` | 對方瀏覽器在同網域的 cookie 太大。自己寫反向代理時，轉送 `/ws` 要拿掉 `Cookie` 標頭（`play/Caddyfile` 已經會拿掉） |
| log 出現 `rpc node checksum failed` | 有舊版 App 連進來，請對方更新 |
| 更新後玩家資料不見 | 專案名變了。用 `docker volume ls` 找原本的 `<專案名>_players`，把 `COMPOSE_PROJECT_NAME` 改回去 |
| log 說「無法讀寫玩家資料」 | 還原後少了 `chown` 那一步，或 JSON 檔壞了；從備份還原 |
| 網頁版跳不安全警告 | 正在用自簽憑證，見「網頁版的 HTTPS 憑證」 |
| 自動申請憑證失敗 | 網域有沒有指到這台、TCP 443 有沒有開；看 `docker compose logs play` |
| 顯示「已滿」 | 調 `NAIJIA_MAX_MATCHES`、`NAIJIA_MAX_PLAYERS`，先看 README 的負載表 |
| `--no-build` 說找不到映像 | `.env` 少了 `COMPOSE_PROJECT_NAME=naijia-battle`，或還沒 `docker load` |

## 發布新版（維護者）

1. 在 `export_presets.cfg` 把 `version/code` 加 1、改 `version/name`，併進 `main`。
2. 等 `main` 上的 `docker` workflow 通過，它會產生這個 commit 的伺服器映像。
3. 用**同一個 commit** 打包 APK（指令見 README「打包 APK」）。簽章金鑰要和上一版相同，否則玩家不能直接覆蓋安裝，移除重裝後身分也會重來。
   v1.5.0 起的憑證 SHA-256 開頭是 `4d1aac7a`（`apksigner verify --print-certs` 可查）；v1.4.0 以前的金鑰已遺失。
   金鑰要放在不會被自動清理的地方，並在另一台機器留一份備份。
4. 在這個 commit 建 release，附上 APK、SHA-256、協定版本（`scripts/net.gd` 的 `PROTOCOL`）和伺服器映像的連結。

簽章檔、密碼和伺服器的真實位址不要放進 repo 或 release 說明，這個 repo 是公開的。
