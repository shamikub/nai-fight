# 啟動時先把對戰中才會第一次用到的東西做完：大字和傷害數字的點陣化、頭像裁切、橫幅的 shader。
# 不先做的話，第一次跳出 ROUND、K.O.、必殺招式名時畫面會頓一下。畫在畫面外，兩個 frame 後自己移除。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const Sim := preload("res://scripts/sim.gd")
const Fx := preload("res://scripts/fx.gd")
const MetalText := preload("res://scripts/ui/metal_text.gd")
const BANNERS := ["ROUND 12345", "READY", "FIGHT!", "K.O.", "TIME UP", "破防！"]
const RESULTS := ["平手", "你贏了", "你輸了"]  # 結算畫面的大標題（字級不同）
const DIGITS := "0123456789"

var _frames := 0

func _ready() -> void:
	position = Vector2(0, -4000)
	mouse_filter = MOUSE_FILTER_IGNORE
	for code in Sim.CHARS:
		Kit.head(code)
	# 同一個字只會點陣化一次，全部橫幅接成一串就好
	for row in [[BANNERS, 128], [RESULTS, 150]]:
		var label := MetalText.new("".join(row[0]), row[1], "gold", 8.0)
		label.size = Vector2(1100, 210)
		add_child(label)

func _draw() -> void:
	for code in Sim.CHARS:  # 必殺招式名
		Kit.text(self, Sim.character(code).moves.ult.name, Vector2.ZERO, 64, Color.WHITE, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true, 16)
	for n in range(44, 52):  # 倒數最後十秒會放大縮小
		Kit.text(self, DIGITS, Vector2.ZERO, n, Color.WHITE, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true, 8)
	for n in range(Fx.text_size(31), Fx.text_size(30 + Sim.MAX_HP / 4) + 1, Fx.TEXT_STEP):  # 傷害數字
		Kit.text(self, DIGITS, Vector2.ZERO, n, Color.WHITE, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true)
	Kit.text(self, DIGITS, Vector2.ZERO, 84, Color.WHITE, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true, 14)  # 連段
	Kit.text(self, "連擊", Vector2.ZERO, 40, Color.WHITE, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true, 10)
	Kit.text(self, "傷害" + DIGITS, Vector2.ZERO, 23, Color.WHITE, -1, HORIZONTAL_ALIGNMENT_LEFT, 700, false, 7)

func _process(_delta: float) -> void:
	_frames += 1
	if _frames > 2:
		queue_free()
