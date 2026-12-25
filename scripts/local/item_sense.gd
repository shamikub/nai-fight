# 電腦對手怎麼搶道具、帶著道具時怎麼打。只回傳輸入位元，-1 = 照平常打。bot.gd 每個 tick 問一次。
extends RefCounted

const Sim := preload("res://scripts/sim.gd")
const SAFE := 230        # 對手離這麼遠才敢站著撿
const AVOID := 380       # 對手無敵時想離多遠

# 對手無敵：簡單的看不懂，困難的拉開距離，退到牆邊就擋
static func avoid(sim: RefCounted, side: int, back: int) -> int:
	var me: Dictionary = sim.fighters[side]
	var foe: Dictionary = sim.fighters[me.foe]
	if foe.buff != "invincible" or absi(foe.x - me.x) > AVOID * Sim.SUB:
		return -1
	var cornered: bool = me.x <= Sim.MIN_X + 10 * Sim.SUB if back == Sim.LEFT else me.x >= Sim.MAX_X - 10 * Sim.SUB
	return Sim.DOWN if cornered else back

static func seek(sim: RefCounted, side: int) -> int:
	var it: Dictionary = sim.item
	if it.phase == 0:
		return -1
	var me: Dictionary = sim.fighters[side]
	var foe: Dictionary = sim.fighters[me.foe]
	var gap: int = absi(foe.x - me.x)
	var free := true  # 現在沒人打得到我
	var contested := false
	for i in sim.fighters.size():
		if i == side or not sim.alive(i):
			continue
		var f: Dictionary = sim.fighters[i]
		free = free and (absi(f.x - me.x) > SAFE * Sim.SUB or f.act in ["knockdown", "broken"] or f.down > 0)
		contested = contested or sim.in_item(f)
	var off: int = it.x - me.x
	if absi(off) <= Sim.ITEM_R * 3 / 4:
		if it.phase == 2 and contested:
			return -1  # 圈內還有別人：先打開
		return 0 if free else -1
	if foe.pick > 0 and gap > SAFE * Sim.SUB:  # 對手正在撿：過去打斷
		return Sim.RIGHT if foe.x > me.x else Sim.LEFT
	if not free and signi(off) == signi(foe.x - me.x):
		return -1  # 對手擋在中間
	if not free and it.phase == 1:
		return -1
	return Sim.RIGHT if off > 0 else Sim.LEFT
