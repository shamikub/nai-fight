#!/usr/bin/env bash
# 用法：GODOT=/path/to/godot tests/run.sh
set -euo pipefail
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
"$G" --headless --path . --script tests/test_sim.gd

# 一台伺服器 + 兩個客戶端實際走網路打一場
log=$(mktemp -d)
"$G" --headless --path . -- --server --port 7788 >"$log/server" 2>&1 &
server=$!
trap 'kill $server 2>/dev/null || true' EXIT
sleep 2
timeout 90 "$G" --headless --path . -- --test-client 127.0.0.1:7788 >"$log/a" 2>&1 &
a=$!
timeout 90 "$G" --headless --path . -- --test-client 127.0.0.1:7788 >"$log/b" 2>&1
wait $a
grep -h -E '^(test:|match|server)' "$log/server" "$log/a" "$log/b"
grep -q 'test: ended winner=0' "$log/a"
grep -q 'test: ended winner=0' "$log/b"
! grep -E 'SCRIPT ERROR|^ERROR' "$log/server" "$log/a" "$log/b"
echo "network test OK"
