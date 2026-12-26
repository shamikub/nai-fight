#!/usr/bin/env bash
# 用法：GODOT=/path/to/godot tests/test_identity.sh
set -euo pipefail
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
"$G" --headless --path . --import >/dev/null 2>&1
"$G" --headless --path . --script tests/test_identity.gd

# 實際的伺服器和兩個客戶端打一場，重啟伺服器後再打一場
tmp=$(mktemp -d)
unset NAIJIA_PASSWORD
export NAIJIA_DATA=$tmp/players.json
PORT=$((40000 + RANDOM % 10000))  # 隨機，避免同一台機器上互撞
mkdir "$tmp/a" "$tmp/b"
trap 'kill $(jobs -p) 2>/dev/null || true' EXIT

client() {  # <資料夾> <暱稱> <log>
  NAIJIA_IDENTITY=$tmp/$1 timeout 90 "$G" --headless --path . -- --test-client 127.0.0.1:$PORT --name "$2" >"$tmp/$3" 2>&1
}

for round in 1 2; do
  "$G" --headless --path . -- --server --port $PORT >"$tmp/server$round" 2>&1 &
  server=$!
  sleep 2
  client a 奶龍 a$round &
  a=$!
  sleep 1  # a 先到，固定是 side 0
  client b 奶鼠 b$round
  wait $a
  kill $server
  wait $server 2>/dev/null || true
  for f in a$round b$round; do
    grep -q 'test: names=奶龍,奶鼠' "$tmp/$f"
    grep -q 'test: ended winner=0' "$tmp/$f"
  done
  if grep -E 'SCRIPT ERROR|^ERROR' "$tmp/server$round" "$tmp/a$round" "$tmp/b$round"; then exit 1; fi
  grep -oE '= [0-9a-f]{12} .+$' "$tmp/server$round" | sort >"$tmp/ids$round"
  cp "$NAIJIA_DATA" "$tmp/data$round"
  echo "PASS 第 $round 場：配對、雙方收到暱稱、打完"
done
[ "$(wc -l <"$tmp/ids1")" = 2 ]
cmp "$tmp/ids1" "$tmp/ids2"
cmp "$tmp/data1" "$tmp/data2"
echo "PASS 重啟伺服器後身分不變"

# 設了密碼再重啟：舊玩家不用密碼照打；新玩家輸錯進不來，輸對才註冊；再換密碼也不影響已註冊的人
mkdir "$tmp/c"
start_server() {  # <密碼> <log>
  NAIJIA_PASSWORD=$1 "$G" --headless --path . -- --server --port $PORT >"$tmp/$2" 2>&1 &
  server=$!
  sleep 2
}
join_c() {  # <log> [密碼]
  NAIJIA_IDENTITY=$tmp/c timeout 90 "$G" --headless --path . -- --test-client 127.0.0.1:$PORT --name 新人 ${2:+--password "$2"} >"$tmp/$1" 2>&1
}
start_server first-secret server3
if join_c c3 wrong; then echo "FAIL 輸錯密碼卻進來了"; exit 1; fi
grep -q '沒有登入成功（server）' "$tmp/c3"
cmp "$NAIJIA_DATA" "$tmp/data1"
echo "PASS 輸錯密碼：進不來，沒有註冊"
client a 奶龍 a3 &
a=$!
sleep 1
join_c c4 first-secret
wait $a
grep -q 'test: names=奶龍,新人' "$tmp/a3"
grep -q 'test: ended winner=0' "$tmp/c4"
[ "$(grep -o '"[0-9a-f]\{64\}"' "$NAIJIA_DATA" | wc -l)" = 3 ]
echo "PASS 設密碼後：舊玩家免輸入，新玩家輸對後打完一場"
kill $server; wait $server 2>/dev/null || true
start_server second-secret server4
join_c c5 &
c=$!
sleep 1
client a 奶龍 a5
wait $c
grep -q 'test: names=新人,奶龍' "$tmp/a5"
echo "PASS 換密碼、重啟後，註冊過的人都不用再輸入"
if grep -E 'SCRIPT ERROR|^ERROR|(first|second)-secret' "$tmp"/server[34] "$tmp"/a[35] "$tmp"/c[45]; then exit 1; fi
echo "identity test OK"
