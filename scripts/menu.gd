# 主選單：選角色（含特色、招式與連招說明）、暱稱、伺服器位址。
extends Control

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const INFO := {"xiao": "突進型", "wa": "長距離型", "dan": "重擊型", "shu": "速攻型"}
const TRAITS := {
	"xiao": ["個子最小、手短，靠技1頭槌衝一口氣貼上去。", "貼身後用拳三連；對手跳過來用技2彈上天。"],
	"wa": ["手腳最長，適合站遠一點戳人。身形瘦高。", "技1舌頭打中會把對手拉到面前，馬上接拳。"],
	"dan": ["單下傷害最高、削格擋最快，但出手和走路都慢。", "專打愛格擋的人：技2震地一下就削掉大半耐久。"],
	"shu": ["走路最快、出手最快，單下傷害低、手短。", "貼身靠長連招累積傷害，起司鏢冷卻最短。"],
}
# 技1、技2、必殺的用法（名稱在招式資料裡）
const SKILLS := {
	"xiao": {"shot": "泡泡牽制", "sk1": "衝過去撞倒", "sk2": "對空", "ult": "大範圍震波"},
	"wa": {"shot": "遠距離牽制", "sk1": "遠距離抓人", "sk2": "對空", "ult": "幾乎打全場"},
	"dan": {"shot": "又大又慢", "sk1": "慢但很痛", "sk2": "前後都打、削耐久", "ult": "傷害最高"},
	"shu": {"shot": "飛得快、冷卻短", "sk1": "快速貼近", "sk2": "對空", "ult": "出手最快的必殺"},
}
const SKILL_IDS := ["shot", "sk1", "sk2", "ult"]
const SKILL_KEYS := ["遠程", "技1", "技2", "必殺"]
const INPUT_NAMES := {"P": "拳", "K": "腳", "S": "遠程", "SK1": "技1", "SK2": "技2", "ULT": "必殺", "j.P": "跳拳", "j.K": "跳腳"}
const TEXT := Color(0.85, 0.95, 1.0)
const DIM := Color(0.55, 0.72, 0.85)

signal picked(code: String)

var chosen := "xiao"
var side_box: VBoxContainer  # 右邊的輸入欄位由 main.gd 放進來
var _cards := {}
var _detail: Control

func _ready() -> void:
	size = Vector2(1280, 720)
	var title := Label.new()
	title.text = "奶 家 大 戰"
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0))
	title.add_theme_constant_override("outline_size", 12)
	title.add_theme_color_override("font_outline_color", Color(0.02, 0.1, 0.22))
	title.position = Vector2(0, 6)
	title.size = Vector2(1280, 70)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var card := Button.new()
		card.position = Vector2(24 + k * 205, 82)
		card.size = Vector2(195, 172)
		card.clip_contents = true
		card.pressed.connect(select.bind(code))
		card.draw.connect(_draw_card.bind(card, code))
		add_child(card)
		_cards[code] = card
	_detail = Control.new()
	_detail.position = Vector2(24, 264)
	_detail.size = Vector2(810, 444)
	_detail.draw.connect(_draw_detail)
	add_child(_detail)
	side_box = VBoxContainer.new()
	side_box.position = Vector2(854, 82)
	side_box.custom_minimum_size = Vector2(402, 0)
	side_box.size = Vector2(402, 0)
	side_box.add_theme_constant_override("separation", 14)
	add_child(side_box)
	select(chosen)

func select(code: String) -> void:
	chosen = code
	for c in _cards:
		_cards[c].queue_redraw()
	_detail.queue_redraw()
	picked.emit(code)

func _draw_card(card: Button, code: String) -> void:
	var colour: Color = Arena.COLORS[code]
	var on := code == chosen
	card.draw_rect(Rect2(Vector2.ZERO, card.size), Color(0.02, 0.07, 0.14, 0.86))
	if on:
		card.draw_rect(Rect2(Vector2.ZERO, card.size), Color(colour, 0.22))
	var tex: Texture2D = load("res://assets/chars/%s_front.png" % code)
	card.draw_texture_rect(tex, Rect2(-23, -62, 240, 240), false)
	card.draw_rect(Rect2(0, 146, 195, 26), Color(0.01, 0.04, 0.09, 0.82))  # 型別字底，避免和角色疊在一起
	card.draw_rect(Rect2(Vector2.ZERO, card.size), colour if on else Color(colour, 0.35), false, 5 if on else 2)
	var font := ThemeDB.fallback_font
	card.draw_string(font, Vector2(10, 30), Arena.CHAR_NAMES[code], HORIZONTAL_ALIGNMENT_LEFT, -1, 28, colour)
	card.draw_string(font, Vector2(0, 164), INFO[code], HORIZONTAL_ALIGNMENT_CENTER, 195, 18, TEXT)

# 四個技能的 [按鍵, 名稱, 說明]
static func skill_rows(code: String) -> Array:
	var rows := []
	for k in SKILL_IDS.size():
		var mv: Dictionary = Sim.character(code).moves[SKILL_IDS[k]]
		var tags := ["傷害%d" % mv.damage]
		if mv.knockdown:
			tags.append("倒地")
		if mv.push < 0:
			tags.append("拉近")
		if mv.cost > 0:
			tags.append("耗1格怒氣")
		if mv.cooldown > 0:
			tags.append("冷卻%.1f秒" % (float(mv.cooldown) / Sim.TICKS))
		rows.append([SKILL_KEYS[k], mv.name, "%s｜%s" % [SKILLS[code][SKILL_IDS[k]], "・".join(PackedStringArray(tags))]])
	return rows

static func combo_lines(code: String) -> Array:
	var moves: Dictionary = Sim.character(code).moves
	return Sim.COMBOS[code].map(func(route: String):
		return " → ".join(PackedStringArray(Array(route.split(" ")).map(func(id):
			var mv: Dictionary = moves[id]
			return INPUT_NAMES[("j." if mv.stance == "air" else "") + mv.command]))))

func _text(at: Vector2, text: String, font_size: int, colour := TEXT) -> void:
	_detail.draw_string(ThemeDB.fallback_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, colour)

func _draw_detail() -> void:
	var colour: Color = Arena.COLORS[chosen]
	_detail.draw_rect(Rect2(Vector2.ZERO, _detail.size), Color(0.02, 0.07, 0.14, 0.92))
	_detail.draw_rect(Rect2(Vector2.ZERO, _detail.size), Color(colour, 0.6), false, 2)
	_text(Vector2(18, 34), "%s・%s" % [Arena.CHAR_NAMES[chosen], INFO[chosen]], 26, colour)
	for k in TRAITS[chosen].size():
		_text(Vector2(18, 64 + k * 26), TRAITS[chosen][k], 19)
	_detail.draw_line(Vector2(18, 104), Vector2(792, 104), Color(colour, 0.35), 1)
	_text(Vector2(18, 130), "招式（按右下角的鍵）", 20, colour)
	var y := 160.0
	for row in skill_rows(chosen):
		_text(Vector2(18, y), row[0], 21, Color(1.0, 0.45, 0.65) if row[0] == "必殺" else Color(1.0, 0.8, 0.3))
		_text(Vector2(74, y), row[1], 20)
		_text(Vector2(74, y + 23), row[2], 17, DIM)
		y += 54
	_text(Vector2(430, 130), "連招（打中後接著按）", 20, colour)
	var lines := combo_lines(chosen)
	for k in lines.size():
		_text(Vector2(430, 162 + k * 34), "%d. %s" % [k + 1, lines[k]], 19)
	_detail.draw_line(Vector2(18, 374), Vector2(792, 374), Color(colour, 0.35), 1)
	_text(Vector2(18, 400), "按住↓＝格擋（擋得住所有招式，擋太多會破防）。跳起後可按拳、腳。", 16, DIM)
	_text(Vector2(18, 426), "出招、挨打都累積怒氣，最多 3 格、下一回合保留；必殺耗 1 格。三戰兩勝。", 16, DIM)
