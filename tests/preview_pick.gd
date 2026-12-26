# 選角頁的畫面驗收：單挑、雙人換角、鎖定、最後幾秒，以及邀請彈窗。需要畫面：
#   xvfb-run -a -s "-screen 0 2400x1080x24" godot --path . --rendering-driver opengl3 --audio-driver Dummy --script tests/preview_pick.gd -- 輸出目錄 [寬x高]
extends SceneTree

var dir := ""
var main: Node

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0]
	DirAccess.make_dir_recursive_absolute(dir)
	var size := (args[1] if args.size() > 1 else "1280x720").split("x")
	root.size = Vector2i(int(size[0]), int(size[1]))
	main = load("res://main.tscn").instantiate()
	main.signed_in = true  # 不測登入
	root.add_child(main)
	main._server = ""  # 不連線
	await create_timer(0.3).timeout
	main._fit()
	var info := {"serial": 1, "side": 0, "mode": "solo", "items": true, "left_ms": 20000, "locked": [false, false],
		"chars": [["wa", "xiao"], ["gema", "dou"]], "names": ["小明", "阿奶愛吃布丁好多好多"], "records": [[12, 3, 0], [128, 97, 4]]}
	await _shot("solo", info)
	info.locked = [true, false]
	info.chars = [["ba", "xiao"], ["dan", "dou"]]
	info.left_ms = 4000
	await _shot("solo_locked", info)
	info.merge({"serial": 2, "side": 1, "mode": "duo", "items": false, "left_ms": 14000, "locked": [true, false], "chars": [["shi", "shu"], ["xiao", "ba"]]}, true)
	await _shot("duo", info)
	main._open("lobby")
	main.popup.show_invite({"serial": 1, "incoming": true, "name": "朋友", "tag": "abc123", "mode": "duo", "items": true, "avatar": "ba", "left_ms": 30000})
	await _save("invite")
	quit()

func _shot(name: String, info: Dictionary) -> void:
	main._on_select(info.duplicate(true))
	await _save(name)

func _save(name: String) -> void:
	await create_timer(0.7).timeout
	root.get_texture().get_image().save_png(dir.path_join("pick_%s.png" % name))
