#!/usr/bin/env bash
# 用法：GODOT=/path/to/godot tests/test_identity.sh
set -euo pipefail
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
"$G" --headless --path . --import >/dev/null 2>&1
"$G" --headless --path . --script tests/test_identity.gd

# 實際的伺服器和兩個客戶端打一場，重啟伺服器後再打一場
tmp=$(mktemp -d)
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
echo "identity test OK"
