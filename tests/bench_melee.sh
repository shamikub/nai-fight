#!/usr/bin/env bash
# 三人大亂鬥平衡：電腦（困難）互打。量法見 bench_melee.gd。
#   GODOT=/path/to/godot tests/bench_melee.sh [幾場，預設 240] [同時幾個行程，預設核心數減 2]
set -euo pipefail
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
JOBS=${2:-$(( $(nproc) > 3 ? $(nproc) - 2 : 1 ))}
out=$(mktemp -d)
trap 'rm -r "$out"' EXIT
seq 0 $((JOBS - 1)) | OUT=$out xargs -P "$JOBS" -I{} sh -c '"$0" --headless --path . --script tests/bench_melee.gd -- "$1" {} "$2" >"$OUT/{}" 2>&1' "$G" "${1:-240}" "$JOBS"
python3 - "$out" <<'PY'
import glob, json, sys
rows = []
for path in glob.glob(sys.argv[1] + "/*"):
    text = open(path).read()
    data = [l for l in text.splitlines() if l.startswith("DATA ")]
    if len(data) != 1 or "SCRIPT ERROR" in text:
        sys.exit(text[:3000])
    rows.append(json.loads(data[0][5:]))
add = lambda key: [sum(v) for v in zip(*(r[key] for r in rows))]
seats, spots, rounds = add("seats"), add("spots"), add("rounds")
focus = sorted(f for r in rows for f in r["focus"])
locks = {}
for r in rows:
    for k, v in r["locks"].items():
        locks[int(k)] = locks.get(int(k), 0) + v
total = sum(locks.values())
print(f"{sum(seats)} 場，平均每場 {sum(r['ticks'] for r in rows) / sum(seats) / 60:.0f} 秒，打不完 {sum(r['stuck'] for r in rows)}")
print("各座位贏幾場", seats[:3], "平手", seats[3])
print("各開場位置（左中右）贏幾回合", spots[:3], "沒人贏", spots[3], f"；{rounds[1]}/{rounds[0]} 回合打到時間到")
worst = max(rows, key=lambda r: r["longest"])
print(f"最長不能操作 {worst['longest'] / 60:.2f} 秒 {worst['worst']}；超過 2 秒 {sum(v for k, v in locks.items() if k >= 12)}／{total} 次，超過 3 秒 {sum(v for k, v in locks.items() if k >= 18)} 次")
print(f"電腦盯同一人的時間：平均 {sum(focus) / len(focus):.0%}，中位 {focus[len(focus) // 2]:.0%}，最高 {focus[-1]:.0%}，超過六成 {sum(f > 0.6 for f in focus)}／{len(focus)} 場")
chars = {}
for r in rows:
    for c, v in r["chars"].items():
        a = chars.setdefault(c, [0, 0]); a[0] += v[0]; a[1] += v[1]
print("角色勝率", "　".join(f"{c} {a / n:.0%}({n})" for c, (a, n) in sorted(chars.items())))
PY
