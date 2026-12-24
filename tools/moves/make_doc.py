#!/usr/bin/env python3
"""由 data/moves/*.json 和 scripts/sim.gd 的 COMBOS 印出八角色招式表（Markdown），改數值後重跑就不會過時。
用法：python3 tools/moves/make_doc.py > 招式表.md
"""
import json, re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
NAMES = {"xiao": "小奶蛙", "wa": "奶蛙", "dan": "奶蛋", "shu": "奶鼠", "ba": "奶霸", "shi": "奶屎", "gema": "奶格瑪", "dou": "奶豆"}
KEYS = {"P": "拳", "K": "腳", "S": "遠程", "SK1": "技1", "SK2": "技2", "ULT": "必殺", "j.P": "跳拳", "j.K": "跳腳"}
BASE = {"id", "name", "command", "startup", "active", "recovery", "damage", "hitstun", "blockstun", "push", "hitbox", "cancel_into"}
# 欄位 -> 說明；{} 填入數值。意思和 sim.gd 的 _parse_move 上方註解一致
TEXT = {
    "chain": "只能接招", "knockdown": "倒地", "dash": "衝刺 {}", "cooldown": "冷卻 {}", "cost": "耗怒氣 {}",
    "guard": "削耐久 {}", "chip": "削血 {}", "speed": "飛行道具 {} px/tick", "life": "存在 {} tick",
    "hits": "打 {} 下", "every": "每下間隔 {}", "last_push": "最後一下擊退 {}", "hold": "按住最多再打 {} 下",
    "slow": "減速 {} tick", "steal": "偷怒氣 {}", "launch": "浮空 {}", "freeze": "定住 {} tick", "shield": "出招後護盾 {} tick",
    "low": "只打地上", "otg": "可打倒地", "grab": "投技（擋不住）", "counter": "架式反擊", "armor": "霸體", "duck": "放低身體",
    "invuln": "無敵 [{}, {})", "ranged": "遠距直接命中", "erase": "消飛行道具", "sweep": "打擊框每 tick 前掃 {}",
    "wall_bounce": "撞牆反彈", "vine": "挑空", "at_foe": "出現在對手腳下", "drop": "落到對手位置",
    "hop": "躍起 vy {} vx {}", "hopping": "彈跳前進 vy {} vx {}、碰牆反彈", "airjump": "可再跳一次",
    "back": "後退 {}", "back_from": "第 {} tick 起後退", "pass": "穿過對手", "behind": "移到背後",
    "charge": "每 tick 怒氣 +{}", "free_cancel": "沒打中也能取消", "arc": "拋物線 vy {} 重力 {}",
    "burst": "落地範圍 [{}, {}, {}, {}]", "trap": "陷阱 {} tick", "boomerang": "飛回再打一次", "fan": "三顆扇形（每 tick 分開 {}）",
}


def effects(mv):
    unknown = set(mv) - BASE - set(TEXT)
    assert not unknown, f"{mv['id']} 有沒寫說明的欄位：{unknown}"
    return "、".join(t.format(*(mv[k] if isinstance(mv[k], list) else [mv[k]])) for k, t in TEXT.items() if mv.get(k)) or "—"


def main():
    block = re.search(r"const COMBOS := \{(.*?)\n\}", (ROOT / "scripts/sim.gd").read_text(), re.S).group(1)
    combos = json.loads("{" + block.strip().rstrip(",") + "}")
    assert set(combos) == set(NAMES) == {p.stem for p in (ROOT / "data/moves").glob("*.json")}
    for code, name in NAMES.items():
        data = json.loads((ROOT / f"data/moves/{code}.json").read_text())
        key = {m["id"]: KEYS[m["command"]] for m in data["moves"]}
        print(f"## `{code}` {name}\n走路速度 {data['walk']} px/tick。\n")
        print("| 招 | 按鍵 | 出招/判定/收招 | 傷害 | 受擊/格擋硬直 | 擊退 | 打擊框 | 特性 | 可接 |\n|---|---|---|---|---|---|---|---|---|")
        for m in data["moves"]:
            print(f"| `{m['id']}` {m['name']} | {key[m['id']]} | {m['startup']}/{m['active']}/{m['recovery']} | {m['damage']} | "
                  f"{m['hitstun']}/{m['blockstun']} | {m['push']} | {m['hitbox']} | {effects(m)} | {' '.join(m['cancel_into']) or '—'} |")
        print("\n**連招**\n")
        for n, c in enumerate(combos[code], 1):
            print(f"{n}. {' → '.join(key[i] for i in c.split())}（`{c}`）")
        print()


if __name__ == "__main__":
    main()
