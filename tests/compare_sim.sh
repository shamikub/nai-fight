#!/usr/bin/env bash
# 改 sim.gd 之後，確認單挑和雙人換角的結果和某個舊版逐 tick 相同（只比對戰規則，招式資料用現在的）。
#   GODOT=/path/to/godot tests/compare_sim.sh <舊版 commit> [幾場，預設 400]
set -euo pipefail
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
old=$(mktemp -d)
trap 'rm -r "$old"' EXIT
git show "$1:scripts/sim.gd" >"$old/sim.gd"
GAMES=${2:-400}
JOBS=${JOBS:-$(( $(nproc) > 3 ? $(nproc) - 2 : 1 ))}
seq 0 $((JOBS - 1)) | xargs -P "$JOBS" -I{} "$G" --headless --path . --script tests/compare_sim.gd -- "$old/sim.gd" "$GAMES" {} "$JOBS"
