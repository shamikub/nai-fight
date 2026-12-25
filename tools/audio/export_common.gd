# 把 scripts/sfx.gd 啟動時合成的共通音效存成 web/sfx/common_*.wav，網頁觀戰用同樣的聲音。
# 改過 sfx.gd 的合成參數後重跑（tests/test_audio.gd 會檢查兩邊一樣）：
#   godot --headless --path . --script tools/audio/export_common.gd
extends SceneTree

const Sfx := preload("res://scripts/sfx.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var sfx := Sfx.new()
	root.add_child(sfx)
	for key in ["block", "jump", "charge", "ko", "go", "item", "pickup"]:
		var err: int = sfx._sounds[key].save_to_wav("res://web/sfx/common_%s.wav" % key)
		print(key, " ", error_string(err))
	quit()
