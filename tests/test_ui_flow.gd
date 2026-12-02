extends TestCase
## 界面流程（无界面模式下真实创建各画面）：
## 标题 → 章节 → 选关 → 游戏通关 → 结算 → 下一关；暂停；编辑器绘制/撤销/保存/试玩/返回；自制关卡；分享码导入。
## 使用单独的存档和关卡目录，不碰玩家的真实数据。

var tree: SceneTree
var nav: Node
var main: Control


func _frames(n := 4) -> void:
	for i in n:
		await tree.process_frame


func _until(cond: Callable, max_frames := 600) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await tree.process_frame
	return false


func _goto(name: String, params := {}) -> bool:
	nav.goto(name, params)
	return await _until(func(): return nav.current_name == name and not nav._busy)


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	return e


func _setup() -> void:
	tree = Engine.get_main_loop()
	nav = tree.root.get_node("Nav")
	var progress := tree.root.get_node("Progress")
	progress.path = "user://test_ui_save.json"
	progress.reset_all()
	var levels := tree.root.get_node("Levels")
	levels.custom_dir = "user://test_ui_levels"
	DirAccess.make_dir_recursive_absolute(levels.custom_dir)
	for f in DirAccess.get_files_at(levels.custom_dir):
		DirAccess.remove_absolute(levels.custom_dir.path_join(f))
	load("res://editor/editor_screen.gd").DRAFT_PATH = "user://test_ui_draft.json"
	tree.root.get_node("Settings").anim_speed = 2
	main = load("res://main.tscn").instantiate()
	tree.root.add_child(main)
	await _until(func(): return nav.current_name == "title" and not nav._busy)


func _teardown() -> void:
	main.queue_free()
	await _frames(2)
	var progress := tree.root.get_node("Progress")
	progress.reset_all()
	DirAccess.remove_absolute(progress.path)
	tree.root.get_node("Settings").load_settings()


func _play_solution(screen: Node, l: LevelData) -> void:
	var tapes: Array = []
	for tp in l.solution.get("tapes", []):
		tapes.append(LevelData.actions_from_string(tp))
	for k in tapes.size():
		for a in tapes[k]:
			screen._step(a)
		if not PlaySession.recording_ends_in_pit(screen.session.board, tapes, k + 1):
			screen._do_rewind()
	for a in LevelData.actions_from_string(l.solution["player"]):
		screen._step(a)


func test_full_flow() -> void:
	await _setup()
	var levels := tree.root.get_node("Levels")
	var progress := tree.root.get_node("Progress")
	check(await _goto("chapters"), "chapters screen")
	check(await _goto("levels", {"chapter": 0}), "level select")
	eq(levels.is_level_unlocked("c1_01"), true)
	eq(levels.is_level_unlocked("c1_02"), true, "two levels open at once")
	eq(levels.is_level_unlocked("c1_03"), false)
	eq(levels.is_chapter_unlocked(1), false)
	eq(levels.is_chapter_unlocked(5), true, "challenge chapter is open from the start")
	for l in levels.chapters[5]["levels"]:
		eq(levels.is_level_unlocked(l.id), true, "every challenge level is open " + l.id)
	# 选关页的缩略图只是展示，不能拦截鼠标（否则悬停会画出编辑器的选格框）
	var thumbs: Array = nav.current.find_children("*", "BoardView", true, false)
	check(thumbs.size() > 0, "level tiles have thumbnails")
	for t in thumbs:
		eq(t.mouse_filter, Control.MOUSE_FILTER_IGNORE, "thumbnail ignores the mouse")

	var l1: LevelData = levels.get_level("c1_01")
	check(await _goto("game", {"level": l1, "mode": "chapter"}), "game screen")
	var g = nav.current
	_play_solution(g, l1)
	check(g.session.won, "solution wins in the real game screen")
	check(await _until(func(): return g._win_panel.visible), "win panel shown")
	check(progress.is_done("c1_01"), "progress recorded")
	eq(progress.stars("c1_01"), 3, "optimal = 3 stars")
	eq(progress.best_beats("c1_01"), l1.par)
	eq(levels.is_level_unlocked("c1_03"), true, "next window unlocked")

	check(await _goto("game", {"level": levels.next_level("c1_01"), "mode": "chapter"}), "next level")
	g = nav.current
	eq(g.level.id, "c1_02")
	g._step(Rules.R)
	g._toggle_pause()
	check(g._overlay.visible, "pause overlay")
	var ev := InputEventAction.new()
	ev.action = "move_right"
	ev.pressed = true
	g._input(ev)
	eq(g._queue.size(), 0, "input ignored while paused")
	g._toggle_pause()
	g._input(ev)
	eq(g._queue.size(), 1, "input accepted after resume")
	g._queue.clear()

	# 真实按键走完整输入管线：Tab 要倒带而不是切换按钮焦点；点过按钮后空格仍是"等待"
	g.session.restart()
	tree.root.push_input(_key(KEY_RIGHT))
	await _frames(3)
	eq(g.session.inputs.size(), 1, "arrow key reaches the game")
	g._btn_undo.grab_focus()
	tree.root.push_input(_key(KEY_TAB))
	await _frames(3)
	eq(g.session.phase, PlaySession.Phase.PLAY, "Tab rewinds even with a button focused")
	g._btn_restart.grab_focus()
	tree.root.push_input(_key(KEY_SPACE))
	await _frames(3)
	eq(g.session.beats(), 1, "Space waits instead of pressing the focused button")
	g._undo()
	eq(g.session.inputs.size(), 0, "undo")

	# 塌陷区 2-2：最优解要让回声跳坑；走真实游戏画面，跳坑动画、离场的回声都不能出错
	var jl: LevelData = levels.get_level("c2_02")
	check(await _goto("game", {"level": jl, "mode": "test"}), "pit level")
	g = nav.current
	_play_solution(g, jl)
	await _frames(20)
	check(g.session.won, "echo-jump solution wins in the game screen")
	var gone := false
	for i in range(1, Rules.actor_count(g.session.state)):
		if Rules.actor_pos(g.session.state, i) < 0:
			gone = true
	check(gone, "the echo that jumped is off the board")
	g._leave()
	await _until(func(): return not nav._busy)

	# 编辑器
	check(await _goto("editor", {"new": true}), "editor")
	var ed = nav.current
	ed._set_tool(ed.Tool.BOX)
	ed._on_press(Vector2i(5, 2), MOUSE_BUTTON_LEFT)
	ed._on_release(Vector2i(5, 2), MOUSE_BUTTON_LEFT)
	eq(ed.level.boxes.size(), 2, "painted a box")
	check(not Validator.has_errors(Validator.check(ed.level)), "more crates than goals is allowed")
	ed._do_undo()
	eq(ed.level.boxes.size(), 1, "undo paint")
	ed._do_redo()
	ed._do_undo()
	ed.level.title = "流程测试"
	ed._save()
	eq(levels.list_custom().size(), 1, "saved to custom levels")
	ed._solve()
	check(await _until(func(): return not ed._job.running(), 1200), "solve finishes")
	ed._job.poll()
	check(ed.level.verified, "default level verified")
	ed._test_play()
	check(await _until(func(): return nav.current_name == "game" and not nav._busy), "test play")
	g = nav.current
	eq(g.mode, "test")
	g._leave()
	check(await _until(func(): return nav.current_name == "editor" and not nav._busy), "back to editor")
	eq(nav.current.level.title, "流程测试", "editor state kept after test play")

	# 自制关卡 + 分享码
	var code: String = nav.current.level.to_share_code()
	nav.current.dirty = false
	check(await _goto("custom"), "custom screen")
	var imported := LevelData.from_share_code(code)
	imported.id = ""
	levels.save_custom(imported)
	eq(levels.list_custom().size(), 2, "imported")
	for l in levels.list_custom():
		levels.delete_custom(l.id)
	eq(levels.list_custom().size(), 0, "deleted")
	# 自动生成：从关卡库抽一张存进自制关卡
	var scr = nav.current
	scr._open_generate()
	await _frames(2)
	var e: Dictionary = LevelLibrary.entries()[0]
	scr._start_generate(e["elements"], int(e["size"]))
	await _frames(2)
	eq(levels.list_custom().size(), 1, "generated level saved")
	var gl: LevelData = levels.list_custom()[0]
	check(gl.verified and gl.par > 0, "generated level is verified")
	check(gl.title.begins_with(TranslationServer.translate("自动生成")), "generated title")
	for c in scr.get_children():
		if c is Modal:
			c.close()
	levels.delete_custom(gl.id)

	check(await _goto("settings"), "settings screen")
	check(await _goto("title"), "back to title")
	await _teardown()
