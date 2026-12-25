# assets/fx 的特效圖。圖已裁掉透明邊（tools/art/import_art.py），給的矩形就是看得到的範圍。一般混合。
extends RefCounted

const Kit := preload("res://scripts/ui/kit.gd")
const COMMON := ["hit_light", "hit_heavy", "block_spark", "guard_break", "dust", "ko_flash"]
const OWN := {"xiao": ["xiao_fx1", "xiao_fx2"], "wa": ["wa_fx1", "wa_fx2"], "dan": ["dan_fx1", "dan_fx2"],
	"shu": ["shu_fx1", "shu_fx2"], "ba": ["ba_fx1", "ba_fx2"], "shi": ["shi_fx1", "shi_fx2", "shi_fx3"],
	"gema": ["gema_fx1", "gema_fx2"], "dou": ["dou_fx1", "dou_fx2", "dou_fx3"]}

static func tex(name: String) -> Texture2D:
	return Kit.image("res://assets/fx/%s.png" % name)

static func cutin(code: String) -> Texture2D:
	return Kit.image("res://assets/fx/ult_%s.jpg" % code)

# 開打前先讀好，第一次出招才不會頓
static func warm(codes: Array) -> void:
	for name in COMMON:
		tex(name)
	for code in codes:
		for name in OWN.get(code, []):
			tex(name)
		cutin(code)

# 畫在 box 裡。flip：左右翻（圖都朝右）；turn：繞中心轉
static func put(c: CanvasItem, name: String, box: Rect2, a := 1.0, flip := false, turn := 0.0) -> void:
	if a <= 0.0 or box.size.x < 1.0 or box.size.y < 1.0:
		return
	c.draw_set_transform(box.get_center(), turn, Vector2(-1.0 if flip else 1.0, 1.0))
	c.draw_texture_rect(tex(name), Rect2(-box.size / 2.0, box.size), false, Color(1, 1, 1, a))
	c.draw_set_transform(Vector2.ZERO)

# 原比例、指定寬度、中心在 at
static func around(c: CanvasItem, name: String, at: Vector2, width: float, a := 1.0, flip := false, turn := 0.0) -> void:
	var size := tex(name).get_size() * (width / tex(name).get_width())
	put(c, name, Rect2(at - size / 2.0, size), a, flip, turn)

# 有拖尾的飛行道具：高度照判定框放大 k 倍，前緣貼著判定框前緣
static func flying(c: CanvasItem, name: String, box: Rect2, d: float, k := 1.5) -> void:
	var t := tex(name).get_size()
	var size := t * (box.size.y * k / t.y)
	var front := box.get_center().x + d * (box.size.x / 2.0 + 8.0)
	put(c, name, Rect2(Vector2(front - (size.x if d > 0 else 0.0), box.get_center().y - size.y / 2.0), size), 1.0, d < 0)
