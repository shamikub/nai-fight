# 角色圖：都用手機壓縮格式、和原圖比對沒有走樣、頭像裁切表和原圖一致、背景讀圖有取回並釋放。
# 新角色的圖加進 assets/chars 和 assets/result 後會自動檢查。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")
const Result := preload("res://scripts/ui/result.gd")
const Data := preload("res://scripts/ui/result_data.gd")

# 壓縮後和原圖的差距上限（看得到的像素，預乘透明度後 0～255）
const MIN_PSNR := 38.0
const MAX_BAD := 0.006  # 任一色差超過 24 的像素比例。2026-12 的生圖有彩色輪光，差異集中在輪廓邊，目視看不出

var bad := 0

func check(ok: bool, text: String) -> void:
	if not ok:
		bad += 1
		printerr("FAIL ", text)

# 直接讀原始檔（不經匯入）
func _source(path: String) -> Image:
	var img := Image.new()
	var bytes := FileAccess.get_file_as_bytes(path)
	if path.ends_with(".png"):
		img.load_png_from_buffer(bytes)
	else:
		img.load_webp_from_buffer(bytes)
	return img

func _paths() -> Array:
	var list := []
	for code in Sim.CHARS:
		# 沒有圖集的角色，對戰中畫的是側面圖
		var atlas := "res://assets/chars/%s.json" % code
		list.append("res://assets/chars/%s%s" % [code, ".webp" if FileAccess.file_exists(atlas) else "_side.png"])
		list.append("res://assets/chars/%s_front.png" % code)
	for key in Data.SHEETS:
		list.append("res://assets/result/%s.webp" % key)
	for kind in Sim.ITEMS:  # 道具生效時身上的光環
		list.append("res://assets/items/aura_%s.png" % kind)
	return list

# 回傳 [PSNR, 色差超過 24 的像素比例]。兩邊都先乘上透明度，全透明處的顏色不算。
func _compare(a: Image, b: Image) -> Array:
	var x := a.get_data()
	var y := b.get_data()
	var sum := 0.0
	var seen := 0
	var over := 0
	for i in range(0, x.size(), 4):
		var xa := x[i + 3]
		var ya := y[i + 3]
		if xa == 0 and ya == 0:
			continue
		var worst := absi(xa - ya)
		sum += (xa - ya) * (xa - ya)
		for c in 3:
			var d := (x[i + c] * xa - y[i + c] * ya) / 255
			sum += d * d
			worst = maxi(worst, absi(d))
		seen += 1
		if worst > 24:
			over += 1
	var mse := sum / maxf(seen * 4.0, 1.0)
	return [99.0 if mse == 0.0 else 10.0 * log(65025.0 / mse) / log(10.0), over / maxf(seen, 1.0)]

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	for path: String in _paths():
		var tex: Texture2D = load(path)
		# 比的是手機實際用的 ASTC 版本（桌機另外匯入 BPTC）
		var meta := ConfigFile.new()
		meta.load(path + ".import")
		var astc: String = meta.get_value("remap", "path.astc", "")
		check(astc != "", path + " 沒有 ASTC 版本（.import 要設 compress/mode=2、compress/high_quality=true）")
		if astc == "":
			continue
		var packed: Image = (load(astc) as Texture2D).get_image().duplicate()
		var bytes := packed.get_data_size()
		check(packed.is_compressed(), path + " 沒有壓縮（.import 要設 compress/mode=2、compress/high_quality=true）")
		var source := _source(path)
		check(Vector2(source.get_size()) == tex.get_size(), path + " 壓縮後尺寸變了")
		packed.decompress()
		packed.convert(Image.FORMAT_RGBA8)
		source.convert(Image.FORMAT_RGBA8)
		source.fix_alpha_edges()
		var r := _compare(source, packed)
		if OS.get_environment("IMAGE_DUMP") != "":  # 存出解壓後的圖，拿來目視比對
			packed.save_png(OS.get_environment("IMAGE_DUMP").path_join(path.get_file().get_basename() + ".png"))
		print("%s PSNR %.1f dB，明顯色差像素 %.4f%%，%.2f -> %.2f MB" % [path.get_file(), r[0], r[1] * 100.0, source.get_data_size() / 1048576.0, bytes / 1048576.0])
		check(r[0] >= MIN_PSNR and r[1] <= MAX_BAD, path + " 壓縮後和原圖差太多")
	for code in Sim.CHARS:
		var want := Kit.head_of(_source("res://assets/chars/%s_front.png" % code))
		check(Kit.HEADS.has(code) and Kit.HEADS[code].position.distance_to(want.position) < 0.1 and Kit.HEADS[code].size.distance_to(want.size) < 0.1,
			'kit.gd 的 HEADS 要改成 "%s": %s' % [code, want])
	# 背景讀圖：讀完能用，放掉後沒有人抓著
	var held: WeakRef = weakref(SpriteAtlas.of(Sim.CHARS[0]).texture)
	SpriteAtlas.of(Sim.CHARS[1])  # 沒用到就放掉，也要能放
	SpriteAtlas.keep([])
	check(held.get_ref() == null, "角色圖集沒有釋放")
	var n := Result.new()
	root.add_child(n)
	for round_ in 2:
		Result.warm(Sim.CHARS[0], "win")
		Result.warm(Sim.CHARS[0], "win")
		n.play("win", {"code": Sim.CHARS[0], "name": "甲"}, {"code": Sim.CHARS[1], "name": "乙"}, "2 : 0", 0, 1.0)
		var sheet: WeakRef = weakref(n._sheets["%s_win" % Sim.CHARS[0]])
		n.close()
		check(sheet.get_ref() == null, "勝負拼圖沒有釋放")
	Result.warm(Sim.CHARS[1], "lose")  # 讀了沒演就離開
	n.close()
	check(not ResourceLoader.has_cached("res://assets/result/%s_lose.webp" % Sim.CHARS[1]), "沒演到的拼圖沒有釋放")
	n.queue_free()
	await process_frame
	Kit.clear_cache()
	print("test_images ", "FAILED" if bad else "OK")
	quit(1 if bad else 0)
