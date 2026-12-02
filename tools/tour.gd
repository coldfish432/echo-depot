extends SceneTree
## 截图巡检：真窗口运行，依次打开各画面并截图，用于检查画面与报错。
##   Godot --path . --script res://tools/tour.gd -- <输出目录>

var out_dir := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out_dir = args[0] if args.size() > 0 else OS.get_user_data_dir().path_join("tour")
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _wait(frames := 20) -> void:
	for i in frames:
		await process_frame


func _shot(name: String) -> void:
	await _wait(8)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("shot ", name)


func _press(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(2)
	var r := InputEventAction.new()
	r.action = action
	r.pressed = false
	Input.parse_input_event(r)
	await _wait(14)


func _run() -> void:
	# 用单独的存档，不碰真实进度
	root.get_node("Progress").path = "user://tour_save.json"
	root.get_node("Progress").reset_all()
	var nav = root.get_node("Nav")
	var levels = root.get_node("Levels")
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _wait(40)
	await _shot("01_title")
	nav.goto("chapters")
	await _wait(30)
	await _shot("02_chapters")
	nav.goto("levels", {"chapter": 0})
	await _wait(30)
	await _shot("03_levels")
	var lv = levels.chapters[0]["levels"][0]
	nav.goto("game", {"level": lv, "mode": "chapter"})
	await _wait(30)
	await _shot("04_game_record")
	for a in ["move_right", "move_right", "move_down"]:
		await _press(a)
	await _shot("05_game_recorded")
	await _press("rewind")
	await _wait(30)
	await _shot("06_game_play")
	await _press("move_down")
	await _press("preview")
	await _shot("07_preview")
	await _press("pause")
	await _shot("08_pause")
	await _press("pause")
	var lv2 = levels.chapters[0]["levels"][levels.chapters[0]["levels"].size() - 1]
	nav.goto("game", {"level": lv2, "mode": "chapter", "replay": true})
	await _wait(400)
	await _shot("09_replay_end")
	# 第一关按解法打通，看结算画面
	var l1 = levels.chapters[0]["levels"][0]
	nav.goto("game", {"level": l1, "mode": "chapter"})
	await _wait(30)
	var names := {"W": "wait", "U": "move_up", "D": "move_down", "L": "move_left", "R": "move_right"}
	for ch in l1.solution["tapes"][0]:
		await _press(names[ch])
	await _press("rewind")
	await _wait(30)
	for ch in l1.solution["player"]:
		await _press(names[ch])
	await _wait(90)
	await _shot("09b_win")
	nav.goto("custom")
	await _wait(30)
	await _shot("10_custom")
	nav.goto("editor", {"level": levels.chapters[3]["levels"][2]})
	await _wait(30)
	nav.current._solve()
	await _wait(120)
	await _shot("11_editor")
	nav.goto("settings")
	await _wait(30)
	await _shot("12_settings")
	# 塌陷区 2-2：回声跳坑垫路
	var pl = levels.get_level("c2_02")
	nav.goto("game", {"level": pl, "mode": "chapter"})
	await _wait(30)
	var keys := {"W": "wait", "U": "move_up", "D": "move_down", "L": "move_left", "R": "move_right"}
	for ch in pl.solution["tapes"][0]:
		await _press(keys[ch])
	await _shot("15_pit_recorded")
	if not PlaySession.recording_ends_in_pit(Board.new(pl), [LevelData.actions_from_string(pl.solution["tapes"][0])], 1):
		await _press("rewind")
	await _wait(30)
	var bi := 0
	for ch in pl.solution["player"]:
		await _press(keys[ch])
		bi += 1
		await _shot("16_pit_beat_%d" % bi)
	root.get_node("Settings").set_value("locale", "en")
	nav.goto("title")
	await _wait(30)
	await _shot("13_title_en")
	nav.goto("game", {"level": levels.chapters[5]["levels"][7], "mode": "chapter"})
	await _wait(30)
	await _shot("14_game_en_c6")
	root.get_node("Settings").set_value("locale", "zh")
	quit()
