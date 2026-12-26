# 連線訊息（協定版本 19）

手機和瀏覽器連同一台遊戲伺服器、進同一個大廳。**兩種傳輸走同一套訊息、同一套身分驗證**，差別只在最底層。
程式：`scripts/net.gd`（訊息）、`scripts/auth/gate.gd`（驗證）、`scripts/server_peer.gd`（伺服器同時收兩種傳輸）。
改訊息的名稱、參數或意義時，要把 `net.gd` 的 `PROTOCOL` 加一，並更新這份文件；手機、網頁、伺服器要一起換版。

Godot 用「方法名稱排序後的位置」當 RPC 編號。**`net.gd` 新增訊息的名稱要排在 `refuse` 後面**，
舊版的 `enter_lobby`（4）和 `refuse`（11）編號才不會變，舊 App 連上來看得到「請更新」。`tests/test_rejoin.gd` 會檢查。
（舊版連新伺服器時 log 會多一行 `The rpc node checksum failed`，這是預期的。）

## 傳輸

| | 手機（原生） | 瀏覽器 |
|---|---|---|
| 傳輸 | ENet / UDP，預設埠 7777 | WebSocket，`wss://<網頁的主機>/ws` |
| 路徑 | 直接連遊戲伺服器 | `play` 服務解開 HTTPS，再以 `ws://` 轉給遊戲伺服器的 7780（不對外開） |
| `unreliable` 訊息 | 掉了就算了 | TCP 一定會送達、照順序；對方收太慢（積超過 4 KB）時伺服器直接丟掉 |
| 斷線偵測 | ENet 逾時，3～8 秒 | 伺服器每 3 秒 ping；瀏覽器端選單中 8 秒沒收到 `pong` 就算斷線 |
| 加密 | 無 | 有（到 `play` 為止） |
| 連線上限（防灌爆） | 256 | 256 |

在線人數和同時對戰場數另有上限，兩種傳輸合計（預設 80 人、30 場，見 README）。超過時：

- 人數滿了：`enter_lobby` 收到 `refuse`。同一把金鑰重連不受影響（舊連線會先移出）。
- 場次滿了：雙方收到 `notify_text`，邀請和排隊取消，不會開打。正在選角的也算一場。已經開打的場不受影響。

瀏覽器只能用 TCP：網路掉包時後面的訊息要等重送，畫面會比手機容易停頓。手機不受影響，它仍然走 UDP。

封包格式是 Godot 4.8 `SceneMultiplayer` 的 RPC（節點路徑 `Main/Net`、`Main/Net/Gate`，參數用 Godot 的 Variant 二進位編碼），
不是 JSON。要寫別的客戶端，請用同版本的 Godot 引擎，直接沿用 `net.gd` 和 `gate.gd`。

每條連線有一個 peer id（正整數，伺服器是 1）。它只代表這條連線，重連就換；認人要用玩家 ID。
兩種傳輸的 id 撞號時，伺服器拒絕後來的那條連線。

## 1. 驗證（通過之前，其他訊息一律不處理）

用 `SceneMultiplayer` 的 auth 封包，10 秒內要完成：

1. 伺服器 → 客戶端：`"K"` + 伺服器的 RSA-2048 公鑰（PEM），再來 `"C"` + 32 bytes 隨機挑戰
2. 客戶端 → 伺服器：UTF-8 JSON（最多 4096 bytes），每一欄都是字串
   - `key`：這台裝置的 RSA-2048 公鑰（PEM）。裝置 ID = 公鑰 PEM 的 SHA-256
   - `op`：`key` 用登入過的裝置、`login` 帳號密碼登入、`register` 註冊
   - `user`：帳號，1～12 字，規則和暱稱相同（`scripts/auth/nickname.gd`），不分大小寫；`op` 是 `key` 時空白
   - `name`：要換的暱稱；空字串 = 沿用伺服器上的
   - `secret`：加密的帳號密碼（base64），見下；`op` 是 `key` 時空白
   - `proof`：伺服器密碼的證明（base64），註冊時用
   - `sig`：base64 的 RSA 簽章，簽的是 `SHA256("naijia-auth-v2" + 挑戰 + JSON([op, user, name, secret, proof]))`
3. 伺服器：通過就放行；失敗回 `"NO"` + 原因，或 `"LG"` + `{"why", "wait"}`（沒有登入成功），由客戶端斷線

`why`：`need` 這台裝置沒有登入過、`wrong` 帳號或密碼不對、`server` 伺服器密碼不對、`taken` 帳號有人用了、`full` 帳號數已滿（10000）、
`wait` 輸錯太多次；`wait` 欄是還要等幾秒。回覆裡沒有 `op` 就是協定 18 以前的 App，回 `"NO"` +「請更新」。

### 帳號密碼

- 客戶端先算 `PBKDF2-HMAC-SHA256(密碼, 鹽, 次數見 identity.gd 的 STRETCH)`，鹽是 `"naijia-account-v1" + 伺服器公鑰的 SHA-256（十六進位）+ 小寫帳號`。
  冒充的伺服器公鑰不同，拿到的結果不能用在真的伺服器。
- `secret = RSA(伺服器公鑰, 挑戰 + 裝置 ID + 上面的結果)`，PKCS#1 v1.5。錄下來不能重放，也不能換一台裝置用。
- 伺服器只存 `SHA256(隨機鹽 + 上面的結果)`。
- 登入或註冊成功後，裝置 ID 綁到帳號（每個帳號最多 10 台，超過忘記最舊的），之後連線用 `op: key`，不再送密碼。
- 同一來源對同一個帳號連錯 5 次要等 30 秒，之後每錯一次加倍，最多 15 分鐘；同一來源總共錯 30 次也要等。等待中不看密碼對不對。
- 註冊時，如果這台裝置在有帳號以前就玩過，玩家 ID 沿用裝置 ID，暱稱和戰績就接得上；否則是另一個玩家。

### 伺服器密碼

伺服器設了 `NAIJIA_PASSWORD` 時，註冊要附上正確的 `proof`。登入不看，換密碼也不影響註冊過的人。

- `proof = HMAC-SHA256(key = 密碼, "naijia-password-v1" + 挑戰 + 裝置 ID)`，字串都是 UTF-8，裝置 ID 是 64 個小寫十六進位字元。密碼先去掉頭尾空白。
- 同一來源連錯 5 次的等待規則和上面相同，分開計算；輸對才歸零。IPv6 以 /64 為一個來源。瀏覽器的來源 IP 由 `play/Caddyfile` 寫在 `/ws?ip=`。

裝置的私鑰只留在裝置上：手機在 App 私有空間，瀏覽器在該網址的 IndexedDB。登出會換一把。

放行後伺服器送 `Gate._admit(帳號, 暱稱)`。客戶端收到它之後才能送 `unreliable` 訊息。

## 2. 客戶端 → 伺服器

送出者一律由連線判定，訊息裡不帶、也不能指定「我是誰」。不合規則的訊息直接忽略，或以 `notify_text` 回覆原因。

| 訊息 | 送法 | 說明 |
|---|---|---|
| `enter_lobby(version: int, choice: String)` | reliable | 進大廳。版本不同會收到 `refuse`。同一把金鑰再次連線會取代舊連線 |
| `set_character(code)` | reliable | 先發角色。對戰中不理 |
| `set_partner(code)` | reliable | 雙人換角的接替，不能和先發相同 |
| `set_avatar(code)` | reliable | 頭貼（角色代號） |
| `invite_player(peer_id: int, mode: String, items: bool)` | reliable | 邀請；`mode` 是 `solo` 或 `duo`，`items` 是要不要道具（用邀請人的設定）。30 秒逾時，每人同時只能牽涉一個邀請 |
| `answer_invite(serial: int, yes: bool)` | reliable | 回覆指定編號的邀請；接受就進選角，見第 6 節 |
| `cancel_invite(serial: int)` | reliable | 取消自己送出的邀請 |
| `find_match(on: bool, mode: String, items: bool)` | reliable | 快速配對排隊／取消，只配模式和道具選擇都相同的人 |
| `select_char(serial: int, lead: String, second: String)` | reliable | 選角中換角色：先發、接替（單挑也要帶，兩隻不能相同）。自己鎖定後忽略 |
| `select_lock(serial: int)` | reliable | 鎖定，不能反悔；雙方都鎖定就開打 |
| `select_leave(serial: int)` | reliable | 離開選角，這場取消 |
| `rematch(serial: int, yes: bool)` | reliable | 打完後要不要再戰；編號不是目前這次的就忽略 |
| `ring_open(items: bool)` | reliable | 開擂台（自己是第一位），`items` 是這個擂台要不要道具，之後不變。邀請、配對排隊、再戰會一併取消 |
| `ring_join(ring: int)` | reliable | 加入擂台，排到隊尾；滿了（12 人）或不存在回 `notify_text` |
| `ring_leave()` | reliable | 離開擂台。正在上場的人忽略 |
| `room_open(mode: String, items: bool)` | reliable | 開對戰房間當房主；`mode` 是 `solo` 或 `melee`（三人大亂鬥）。房間訊息見第 8 節 |
| `room_join(room: int)` | reliable | 加入房間；滿了、已開打或不存在回 `notify_text`。補了電腦的位子算空位，電腦讓位 |
| `room_leave()` | reliable | 離開房間。對戰中忽略 |
| `room_ready(on: bool)` | reliable | 準備／取消準備（房主不用） |
| `room_items(on: bool)` | reliable | 房主改道具開關，所有人的準備取消 |
| `room_cpu(level: String, code: String)` | reliable | 房主補電腦：`level` 是 `easy`、`hard`，空字串 = 不要；`code` 空字串 = 隨機角色 |
| `room_start()` | reliable | 房主開始；還不能開時回 `notify_text` |
| `send_emote(emote: int)` | reliable | 對戰中嗆聲，送台詞編號。每人 2.5 秒最多一次，太快或編號不存在就忽略 |
| `send_input(epoch, first, bits, acks, advantages)` | unreliable | 對戰輸入，每 tick 一次（暫停中也要送，代表人還在），見下 |
| `report_checksum(frame: int, sum: int)` | reliable | 某個 frame 算完的 checksum |
| `ping(sent: int)` | unreliable | 每 0.5 秒一次；`sent` 是自己的時間，伺服器原樣送回 |

## 3. 伺服器 → 客戶端

| 訊息 | 送法 | 說明 |
|---|---|---|
| `lobby_state(players, me)` | reliable | 大廳有變動就送，最多每 50 ms 一次；對戰中只在剛開打時送一次，打完再送最新的。內容見下 |
| `notify_text(text)` | reliable | 要顯示給玩家看的一句話 |
| `refuse(text)` | reliable | 不讓上線（版本不符、伺服器已滿、同一身分在別處上線）；客戶端不要自動重連 |
| `Gate._receive_names(names)` | reliable | 開打前送每個人的暱稱，依 side 順序；電腦是「角色名（電腦）」 |
| `started(side: int, chars: Array, stage: int, items: int, cpu: Array)` | reliable | 開打。邀請者是 side 0。`items` 是道具順序的種子，0 = 這場沒有道具。單挑 `["xiao","wa"]`；雙人換角 `[["xiao","wa"],["dan","shu"]]`；大亂鬥是三個代號。`cpu` 是電腦坐的位子 |
| `relay(epoch, seat: int, first, bits, has, advantage)` | unreliable | `seat` 那個人的輸入，伺服器收到就轉（電腦的由伺服器產生） |
| `corrected(frame: int, state: Dictionary)` | reliable | checksum 不一致時，下發該 frame 的完整狀態 |
| `ended(winner: int, reason: String, state: Dictionary)` | reliable | 結束。`winner` 是贏的 side 或 -1（平手）；-3（`OUT`）= 你被淘汰了，其他人還在打；`reason` 空字串代表正常打完 |
| `select_state(info: Dictionary)` | reliable | 選角狀態，見第 6 節 |
| `rematch_state(info: Dictionary)` | reliable | 再戰狀態，見第 6 節 |
| `ring_watch(info: Dictionary)` | reliable | 給排隊的人：目前這場的完整狀態，`{"id", "chars", "stage", "names", "frame", "state"}` |
| `ring_watch_feed(id, first: int, a: PackedByteArray, b: PackedByteArray, hold: Array)` | reliable | 之後伺服器確定的雙方按鍵（從 `first` 起），每 3 tick 一次；`hold` 同觀戰快照 |
| `ring_watch_end(id, winner: int, reason: String, state: Dictionary)` | reliable | 這場打完 |
| `show_emote(side: int, emote: int)` | reliable | 某個人嗆聲，場上每個人都會收到（含自己） |
| `pong(sent: int)` | unreliable | 回應 `ping` |
| `suspend_match(away: int, left_ms: int, chances: Array)` | reliable | 暫停。`away` 每個 side 一個 bit，1 = 不在；`chances` 是每個 side 還能斷線幾次 |
| `resume_match(info: Dictionary)` | reliable | 接回。`info`：`side, chars, stage, names, epoch, frame, state, countdown_ms, cpu` |

`players`：`[[peer id, 暱稱, 玩家 ID 前 6 碼, 忙線, 頭貼, [勝, 敗, 平], 在擂台裡, 在房間裡], …]`，包含自己。忙線＝對戰中、選角中或在等再戰。

`me`：`{"id", "char", "partner", "avatar", "waiting", "invite", "rings", "ring", "rooms", "room"}`（擂台見第 7 節、房間見第 8 節）。`invite` 沒有時是 `{}`，有時是
`{"serial", "incoming"（別人邀我）, "name", "tag", "mode", "items"（有沒有道具）, "avatar", "left_ms"}`。

## 4. 對戰輸入

固定 60 tick。每 tick 一個 byte：LEFT=1、RIGHT=2、UP=4、DOWN=8、PUNCH=16、KICK=32、SHOT=64、SPECIAL=128。
技1 = SPECIAL+PUNCH、技2 = SPECIAL+KICK、必殺 = SPECIAL+SHOT、換人 = 只有 SPECIAL。

`send_input` 和 `relay` 的欄位：

- `epoch`：這一場第幾次接回（開打是 0）。和目前不同的封包一律丟掉
- `first`：`bits` 第一個 byte 是第幾個 frame
- `bits`：連續幾個 frame 的輸入。會重複帶對方還沒確認的 frame，所以掉包不用重傳
- `acks` / `has`：`send_input` 帶「已收到每個 side 幾個 frame」（自己那格不看）；`relay` 是「伺服器已收到你幾個 frame」
- `advantages` / `advantage`：自己領先每個對手幾個 frame，用來讓跑太快的一方等一下；大亂鬥照領先最多的那個等

自己的輸入延遲 2 frame 生效，對手的輸入先預測、收到後回滾重算，最多 8 frame。伺服器收過的 frame 不能再改。
伺服器同時跑一份權威模擬，勝負以它為準。

## 5. 斷線重連

- **暫停**：連線斷了，或 2 秒沒收到某一方的輸入（開打、接回後的第一個輸入寬限 8 秒），伺服器停止轉發與模擬，雙方收到 `suspend_match`。
- **座位**：綁玩家 ID（金鑰）。同一把金鑰重新驗證、`enter_lobby` 後就拿回原本的位置；暱稱相同、金鑰不同拿不到。暫停中的場仍佔場數上限。
- **接回**：雙方都在了，伺服器丟掉還沒模擬到的輸入，`epoch` 加一，雙方收到 `resume_match`：載入同一份 `state`，從 `frame` 重新開始
  （`frame`、`frame+1` 的輸入是 0），倒數 `countdown_ms`（3 秒）後一起動。只回來一方時 `countdown_ms` 是 0，接著送 `suspend_match` 繼續等。
  App 重開過的人只靠 `info` 就能重建整場。
- **上限**：一次最多等 10 秒；每人每場 3 次、合計 20 秒。超過就判輸（`ended` 的 `reason` 說明原因）；雙方同時超時是平手。
  判決時不在線上的人，60 秒內連回來會收到 `notify_text`。
- **客戶端**：對戰中 3 秒沒收到 `pong` 或 `relay` 就放棄這條連線重連（換網路時舊連線不會自己好）；15 秒連不回來回首頁。
- **大亂鬥**：判決只淘汰超時的人（`sim.eliminate`），他收到 `ended(-3, …)`；剩下的人收到 `resume_match` 接著打。只剩一人就由他獲勝，真人都走了就直接結束。
- 道具的狀態（含種子）在 `state` 裡，接回時不用另外送。
- 觀戰快照暫停中多一欄 `hold: [away, 剩餘毫秒]`，恢復倒數是 `[0, 剩餘毫秒]`。

## 6. 選角、再戰與戰績

- 快速配對、接受邀請、雙方都按再戰之後先選角，不會直接開打。擂台和房間沒有這一步，直接送 `started`。
- 伺服器給雙方送 `select_state`，任何一方換角色或鎖定就再送一次：
  `{"serial", "side"（自己是哪一邊）, "mode", "items", "left_ms", "locked": [bool, bool], "chars": [[先發, 接替], [先發, 接替]], "names", "records"}`，
  陣列都依 side 排。對手正在選誰即時看得到。
- 一開始是各自在大廳選的角色，選角時換的也會記回大廳。有 20 秒，時間到就用當下的角色開打。
- 雙方都鎖定或時間到就送 `started`。有人離開、斷線，或場次被占滿，還在的人收到 `{"closed": 原因}`，不算勝負。

- 正常打完、雙方都還在線上時，伺服器緊接著 `ended` 送 `rematch_state`：
  `{"serial", "mine"（自己按了）, "theirs"（對手按了）, "left_ms", "records": [自己, 對手]}`。25 秒內（含勝負演出）有效。
- 雙方都回 `rematch(serial, true)` 就用同樣的座位、模式、道具設定再選一次角、開下一場。任一方拒絕、離線、去邀別人或排隊、逾時、或場次已滿，
  還在等的人收到 `{"closed": 原因}`。
- 戰績以玩家 ID 記 `[勝, 敗, 平]`，存在玩家資料旁邊的 `records.json`。斷線判決也算勝敗。

## 7. 擂台

- `me.rings`：`[{"id", "size", "full", "first"（排第一的暱稱）, "streak", "fighting", "items"（有沒有道具）}, …]`。
- `me.ring`：不在擂台是 `{}`，否則 `{"id", "queue": [{"name", "tag", "avatar", "me", "champ"}], "streak", "fighting", "items", "next_ms"}`。
  `queue` 前兩位是這一場（或下一場）的人。
- 單挑三戰兩勝。贏的留在最前面，輸的回隊尾；平手兩人都回隊尾，換下兩位。
- 湊到兩人 3 秒後開打；打完隔 12 秒開下一場（`Rings.FIRST_MS`、`GAP_MS`）。開打走一般的 `started`，擂主（排第一的人）是 side 0；沒有再戰。
- 排隊中離線立刻移出；上場的人照第 5 節的斷線重連，超時判輸並移出。
- 觀看：手機拿 `ring_watch` 的狀態建 `Sim`，再用 `ring_watch_feed` 的按鍵重算。暫停接回後伺服器會重送一次 `ring_watch`。
- 擂台只在記憶體裡，伺服器重開就沒了。

## 8. 對戰房間與三人大亂鬥

- `me.rooms`：`[{"id", "host"（房主暱稱）, "size"（真人數）, "seats", "cpu"（有沒有補電腦）, "mode", "items", "full", "fighting"}, …]`。
- `me.room`：不在房間是 `{}`，否則是上面那些欄位，其中 `cpu` 換成 `{}` 或 `{"level", "char"}`（`char` 空字串 = 隨機），再加
  `"members": [{"name", "tag", "me", "host", "char", "avatar", "ready", "records"}]` 和 `"problem"`（還不能開始的原因，空字串 = 可以開）。
- 房主離開由下一位接手，沒人就關房。開打走一般的 `started`，大亂鬥的 side 每場隨機排；打完回到同一間房、準備全部取消，沒有 `rematch_state`。
- 離線的人立刻移出；上場的人照第 5 節的斷線重連，超時才移出。人在房間裡不能開擂台、邀請或排隊。
- 大亂鬥：`Sim.new([a, b, c], 種子)`，每人把輸入送給伺服器，伺服器各轉一份給另外兩人。電腦（`scripts/local/bot.gd`）在伺服器上跑，
  每算一個 frame 決定一次按鍵，同樣晚 2 frame 生效，用 `relay` 送給大家；手機端分不出和真人的差別。
- 戰績：單挑房記 `records.json`，大亂鬥另外記 `records_melee.json`（第一名勝、其他人敗，四回合沒人兩勝是平）。有電腦的場次都不記。
- 房間只在記憶體裡，伺服器重開就沒了。
