#!/usr/bin/env bash
# 用法：GODOT=/path/to/godot tests/run.sh
# 埠被占用時改用 PORT=xxxx（會用到 PORT 到 PORT+4）。
set -euo pipefail  # 不理會「! 指令」的失敗，所以下面的 ! grep 後面都接 || exit 1
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
PORT=${PORT:-7788}
unset NAIJIA_PASSWORD  # 主機上設過的不要影響測試
export NAIJIA_SPECTATE=localhost:$((PORT + 2))  # 用主機名稱，和 docker compose 走同一段查詢
"$G" --headless --path . --import >/dev/null 2>&1
"$G" --headless --path . --script tests/test_sim.gd
"$G" --headless --path . --script tests/test_items.gd
"$G" --headless --path . --script tests/test_melee.gd
"$G" --headless --path . --script tests/test_rejoin.gd
"$G" --headless --path . --script tests/test_pick.gd
"$G" --headless --path . --script tests/test_replay.gd
"$G" --headless --path . --script tests/test_password.gd
ui_home=$(mktemp -d)  # 這個測試會改設定，不要動到自己的
XDG_DATA_HOME=$ui_home "$G" --headless --path . --script tests/test_password_ui.gd
rm -r "$ui_home"
"$G" --headless --path . --script tests/test_pad.gd
"$G" --headless --path . --script tests/test_net.gd
"$G" --headless --path . --script tests/test_sprites.gd
"$G" --headless --path . --script tests/test_local.gd
"$G" --headless --path . --script tests/test_style.gd
"$G" --headless --path . --script tests/test_result.gd
"$G" --headless --path . --script tests/test_images.gd
"$G" --headless --path . --script tests/test_audio.gd
lobby_log=$(mktemp)
"$G" --headless --path . --script tests/test_lobby.gd 2>&1 | tee "$lobby_log"
! grep -E 'SCRIPT ERROR' "$lobby_log" || exit 1
for mixed in "" --mixed; do
	"$G" --headless --path . --script tests/test_ring.gd -- $mixed 2>&1 | tee "$lobby_log"
	! grep -E 'SCRIPT ERROR' "$lobby_log" || exit 1
done
# 對戰房間和三人對戰：各用各的埠和資料夾，一起跑
room_logs=$(mktemp -d)
room_jobs=()
for job in test_room "test_room --mixed" "test_melee_net three" "test_melee_net cpu" "test_melee_net drop"; do
	set -- $job
	mkdir "$room_logs/$1${2:-}"
	XDG_DATA_HOME="$room_logs/$1${2:-}" "$G" --headless --path . --script "tests/$1.gd" -- ${2:-} >"$room_logs/$1${2:-}.log" 2>&1 &
	room_jobs+=($!)
done
room_bad=0
for job in "${room_jobs[@]}"; do wait "$job" || room_bad=1; done
cat "$room_logs"/*.log
! grep -E 'SCRIPT ERROR' "$room_logs"/*.log || exit 1
[ $room_bad = 0 ]
rm -r "$room_logs"
# 同樣的情境，手機（UDP）和瀏覽器（WebSocket）混在同一個大廳
"$G" --headless --path . --script tests/test_lobby.gd -- --mixed 2>&1 | tee "$lobby_log"
! grep -E 'SCRIPT ERROR' "$lobby_log" || exit 1

if command -v python3 >/dev/null; then
	python3 tests/test_spectate.py
fi
# 網頁觀戰選的動作圖和聲音要和 arena.gd 逐格相同
if command -v node >/dev/null; then
	view_log=$(mktemp)
	"$G" --headless --path . --script tests/dump_view.gd -- "$view_log"
	node tests/test_web_view.js "$view_log"
	rm -f "$view_log"
else
	echo "沒有 node，略過網頁觀戰逐格比對"
fi

# 一台伺服器 + 兩個客戶端實際走網路打一場
log=$(mktemp -d)
"$G" --headless --path . -- --server --port "$PORT" --ws-port $((PORT + 4)) --ws-bind 127.0.0.1 >"$log/server" 2>&1 &
server=$!
proxy=
web=
trap 'kill $server $proxy $web 2>/dev/null || true' EXIT
sleep 2
kill -0 $server 2>/dev/null || { cat "$log/server"; exit 1; }

# 用法：fight 名稱 客戶端要連的埠 [另一方要連的位址]；NO_ITEMS=1 時雙方都選沒有道具
fight() {
	local flags=() want=seen
	[ -z "${NO_ITEMS:-}" ] || { flags=(--no-items); want=none; }
	timeout 120 "$G" --headless --path . -- --test-client "127.0.0.1:$2" ${flags[@]+"${flags[@]}"} >"$log/a" 2>&1 &
	local a=$!
	timeout 120 "$G" --headless --path . -- --test-client "${3:-127.0.0.1:$2}" ${flags[@]+"${flags[@]}"} >"$log/b" 2>&1
	wait $a
	echo "== $1"
	grep -h -E '^test:' "$log/a" "$log/b"
	grep -q 'test: ended winner=0' "$log/a"
	grep -q 'test: ended winner=0' "$log/b"
	for c in a b; do [ "$(grep -c '^test: pick side=' "$log/$c")" = 1 ]; done  # 開打前都經過選角頁
	# 有道具的整場看得到道具，沒有的整場都不能出現
	for c in a b; do grep -q "^test: items $want\$" "$log/$c"; done
	# 雙方開局狂按嗆聲：每支手機對每一方都只該收到一次
	for c in a b; do for s in 0 1; do [ "$(grep -c "^test: emote from=$s id=$s\$" "$log/$c")" = 1 ]; done; done
	! grep -E 'SCRIPT ERROR|^ERROR' "$log/server" "$log/a" "$log/b" || exit 1
}

if command -v python3 >/dev/null; then
	# 同一場順便開網頁觀戰看到完
	SPECTATE_PORT=$((PORT + 3)) SPECTATE_BIND=127.0.0.1 SPECTATE_FEED=127.0.0.1:$((PORT + 2)) python3 web/spectate.py >"$log/web" 2>&1 &
	web=$!
	sleep 0.5
	timeout 120 python3 tests/test_spectate.py watch $((PORT + 3)) >"$log/watch" 2>&1 &
	watcher=$!
fi
fight "直接連線" "$PORT"
if command -v python3 >/dev/null; then
	wait $watcher || { cat "$log/watch" "$log/web"; exit 1; }
	echo "== 網頁觀戰"; cat "$log/watch"
	kill $web
	python3 tests/lossy_udp.py $((PORT + 1)) "$PORT" 40 20 0.05 &
	proxy=$!
	sleep 0.5
	fight "單程 40ms、抖動 20ms、掉包 5%" $((PORT + 1))
	# 真的 App 流程斷線重連：其中一方的網路在開打後中斷 5 秒，兩邊都要接回同一場打完
	kill $proxy
	python3 tests/lossy_udp.py $((PORT + 1)) "$PORT" 20 5 0 10 5 &
	proxy=$!
	sleep 0.5
	fight "對戰中斷網 5 秒再接回" "$PORT" "127.0.0.1:$((PORT + 1))"
	grep -h -E '^match [0-9]+ (pause|back)' "$log/server"
	for f in a b; do
		grep -q 'test: resumed' "$log/$f"
	done
	[ "$(grep -h -o 'test: ended winner=0 hp=.*' "$log/a")" = "$(grep -h -o 'test: ended winner=0 hp=.*' "$log/b")" ]
else
	echo "沒有 python3，略過爛網路實測"
fi

NO_ITEMS=1 fight "手機 UDP 對 WebSocket，不要道具" "$PORT" "ws://127.0.0.1:$((PORT + 4))"

# 透過大廳邀請打一場（走手機端的畫面流程），打完雙方回到大廳
timeout 120 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 受邀 --accept --home >"$log/a" 2>&1 &
a=$!
timeout 120 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 邀請 --invite 受邀 --test-replay >"$log/b" 2>&1
wait $a
echo "== 大廳邀請（受邀方停在首頁）"
grep -h -E '^test:' "$log/a" "$log/b"
grep -q 'test: invite on home' "$log/a"
grep -q 'test: replay clips=[1-3] ' "$log/b"
grep -q 'test: replay done' "$log/b"
for f in a b; do
	grep -q 'test: names=邀請,受邀' "$log/$f"
	grep -q 'test: back in lobby' "$log/$f"
done
! grep -E 'SCRIPT ERROR|^ERROR' "$log/server" "$log/a" "$log/b" || exit 1

# 雙人換角走完整流程：邀請、換人、倒一隻自動進場、兩隻都倒才結束
timeout 200 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 受邀 --accept --home >"$log/a" 2>&1 &
a=$!
if command -v python3 >/dev/null; then
	SPECTATE_PORT=$((PORT + 3)) SPECTATE_BIND=127.0.0.1 SPECTATE_FEED=127.0.0.1:$((PORT + 2)) python3 web/spectate.py >"$log/web" 2>&1 &
	web=$!
	sleep 0.5
	timeout 200 python3 tests/test_spectate.py watch $((PORT + 3)) duo >"$log/watch" 2>&1 &
	watcher=$!
fi
timeout 200 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 邀請 --invite 受邀 --mode duo --test-replay >"$log/b" 2>&1
wait $a
echo "== 雙人換角"
if command -v python3 >/dev/null; then
	wait $watcher || { cat "$log/watch" "$log/web"; exit 1; }
	cat "$log/watch"
	kill $web
fi
grep -h -E '^test:' "$log/a" "$log/b"
for f in a b; do
	grep -q 'test: ended winner=0' "$log/$f"
	grep -q 'test: duo swaps=[1-9].* ko=1' "$log/$f"
	grep -q 'test: back in lobby' "$log/$f"
done
grep -q 'test: replay done' "$log/b"
! grep -E 'SCRIPT ERROR|^ERROR' "$log/server" "$log/a" "$log/b" || exit 1

# 打完雙方按再戰，不用重新邀請就開第二場
timeout 200 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 受邀 --accept --home --rematch 1 >"$log/a" 2>&1 &
a=$!
timeout 200 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 邀請 --invite 受邀 --rematch 1 >"$log/b" 2>&1
wait $a
echo "== 再戰一場"
grep -h -E '^test:' "$log/a" "$log/b"
for f in a b; do
	[ "$(grep -c 'test: ended winner=0' "$log/$f")" = 2 ]
	grep -q 'test: rematch records=' "$log/$f"
	grep -q 'test: back in lobby' "$log/$f"
done
! grep -E 'SCRIPT ERROR|^ERROR' "$log/server" "$log/a" "$log/b" || exit 1

# 擂台走完整畫面流程：三支手機排隊，打兩場，沒上場的那支在手機上重算觀看
timeout 200 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 擂主 --ring open >"$log/a" 2>&1 &
a=$!
sleep 1
timeout 200 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 挑戰 --ring join >"$log/b" 2>&1 &
b=$!
sleep 1
timeout 200 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 排隊 --ring join >"$log/c" 2>&1
wait $a
wait $b
echo "== 擂台"
grep -h -E '^test: (watch|ended|left|names)' "$log/a" "$log/b" "$log/c"
grep -q 'test: ring pos=0 size=3 streak=2' "$log/a"
for f in a b c; do grep -q 'test: left ring' "$log/$f"; done
for f in b c; do  # 觀看端重算出來的結果和上場的人一樣
	seen=$(grep -o 'test: watch ended winner=0 hp=.*' "$log/$f" | sed 's/.*hp=//')
	grep -q -F "test: ended winner=0 hp=$seen" "$log/a"
done
! grep -E 'SCRIPT ERROR|^ERROR' "$log/server" "$log/a" "$log/b" "$log/c" || exit 1

# 三人大亂鬥走完整畫面流程：開房、加入、準備、開打、看名次、回到同一間房再打。
# 用法：room 代號 真人數 場數 客戶端要連的埠 [開房的人多帶的參數...]；紀錄在 $log/代號a、代號b…
room() {
	local id=$1 people=$2 rounds=$3 to=$4; shift 4
	local pids=() f p how more
	for f in $(echo a b c | cut -d' ' -f1-"$people"); do
		how=join more=(--host "${id}a")
		[ $f = a ] && { how=open; more=("$@"); }
		timeout 300 "$G" --headless --path . -- --test-client "127.0.0.1:$to" --name "$id$f" --room $how --people "$people" --rounds "$rounds" ${more[@]+"${more[@]}"} >"$log/$id$f" 2>&1 &
		pids+=($!)
		sleep 1
	done
	for p in "${pids[@]}"; do wait "$p" || return 1; done
}
room_check() {  # 用法：room_check 說明 代號 場數
	local f
	echo "== $1"
	grep -h -E '^test: (ended|ranks|back|out|side|items)' "$log/$2"[abc]
	for f in "$log/$2"[abc]; do
		[ "$(grep -c '^test: ranks ' "$f")" = "$3" ]
		[ "$(grep -c '^test: back in room' "$f")" = "$3" ]
		# 每支手機每一場的勝方和血量都相同
		[ "$(grep -c '^test: ended winner=' "$f")" = "$3" ]
		[ "$(grep '^test: ended winner=' "$f")" = "$(grep '^test: ended winner=' "$log/$2a")" ]
		! grep -E 'SCRIPT ERROR|^ERROR' "$f" || exit 1
	done
	! grep -E 'SCRIPT ERROR|^ERROR' "$log/server" || exit 1
}
to=$PORT
if command -v python3 >/dev/null; then
	kill $proxy 2>/dev/null || true
	python3 tests/lossy_udp.py $((PORT + 1)) "$PORT" 40 20 0.05 &
	proxy=$!
	to=$((PORT + 1))
	SPECTATE_PORT=$((PORT + 3)) SPECTATE_BIND=127.0.0.1 SPECTATE_FEED=127.0.0.1:$((PORT + 2)) python3 web/spectate.py >"$log/web" 2>&1 &
	web=$!
	sleep 0.5
	timeout 300 python3 tests/test_spectate.py watch $((PORT + 3)) melee >"$log/watch" 2>&1 &
	watcher=$!
fi
room 三 3 1 "$to" &  # 兩間房同時打
three=$!
room 電 2 2 "$to" --cpu hard
wait $three
room_check "三人大亂鬥，單程 40ms、抖動 20ms、掉包 5%" 三 1
room_check "兩人加一台電腦，同樣的爛網路，回到房間再來一場" 電 2
if command -v python3 >/dev/null; then
	wait $watcher || { cat "$log/watch" "$log/web"; exit 1; }
	echo "== 網頁觀戰三人"; cat "$log/watch"
	kill $web
fi

# 練習中收到真的邀請（拒絕、接受），斷線不影響單機對戰
timeout 100 "$G" --headless --path . --script tests/test_local_online.gd -- "127.0.0.1:$PORT" >"$log/a" 2>&1 &
a=$!
for i in 1 2; do  # 邀請兩次：第一次被拒絕、第二次打完
	timeout 60 "$G" --headless --path . -- --test-client "127.0.0.1:$PORT" --name 邀請 --invite 練習生 >"$log/b" 2>&1 &
	b=$!
	[ $i = 1 ] && { until grep -q '拒絕後繼續' "$log/a" || ! kill -0 $a 2>/dev/null; do sleep 0.2; done; kill $b 2>/dev/null || true; wait $b || true; }
done
wait $a || { cat "$log/a"; exit 1; }
kill $b 2>/dev/null || true
wait $b || true
echo "== 單機對戰中收到邀請"
grep -E '^(PASS|FAIL|failures)' "$log/a"
! grep -E 'SCRIPT ERROR' "$log/a" "$log/b" || exit 1

grep -E '^(match|resync|server)' "$log/server"
! grep -q '^resync' "$log/server" || exit 1
echo "network test OK"
