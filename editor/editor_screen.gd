extends Control
## 关卡编辑器：绘制、校验、求解、最小化、生成候选、试玩、保存、分享码。
## params: {"new": true} | {"level": LevelData} | {"resume": true, "test_result": {...}}

static var DRAFT_PATH := "user://editor_draft.json"
const AUTOSAVE_SEC := 30.0
const MAX_UNDO := 200

enum Tool { FLOOR, WALL, GOAL, BOX, PLAYER, PIT, PLATE_A, PLATE_B, PLATE_C, GATE_A, GATE_B, GATE_C }

const TOOL_INFO := [
	["地板", "1"], ["墙", "2"], ["目标点", "3"], ["箱子", "4"], ["起点", "5"], ["坑", "6"],
	["压力板 ▲", "7"], ["压力板 ●", "8"], ["压力板 ◆", "9"], ["闸门 ▲", "Shift+7"], ["闸门 ●", "Shift+8"], ["闸门 ◆", "Shift+9"],
]

## 跨画面保留（试玩后回来继续编辑）
static var _kept: Dictionary = {}

var level: LevelData
var tool: int = Tool.WALL
var dirty := false
var analysis: Dictionary = {}

var board: BoardView
var _name_edit: LineEdit
var _author_edit: LineEdit
var _echo_opt: OptionButton
var _w_spin: SpinBox
var _h_spin: SpinBox
var _issues_box: VBoxContainer
var _solve_status: Label
var _solve_detail: Label
var _btn_solve: Button
var _btn_cancel: Button
var _btn_play_sol: Button
var _btn_min: Button
var _btn_gen: Button
var _gen_boxes: SpinBox
var _gen_pit: Button
var _gen_gate: Button
var _btn_undo: Button
var _btn_redo: Button
var _tool_buttons: Array[Button] = []
var _toast: Label
var _toast_t := 0.0

var _undo: Array = []
var _redo: Array = []
var _stroke_open := false
var _rect_start := Vector2i(-1, -1)
var _rect_button := 0
var _job := SolverJob.new()
var _gen_t0 := 0
var _autosave_t := 0.0
var _suppress_ui := false


func setup(p: Dictionary) -> void:
	theme = UI.theme()
	_job.finished.connect(_on_job_done)
	if p.get("resume", false) and not _kept.is_empty():
		level = LevelData.from_dict(_kept["level"])
		level.id = _kept["id"]
		_undo = _kept["undo"]
		_redo = _kept["redo"]
		tool = _kept["tool"]
		dirty = _kept["dirty"]
		analysis = _kept["analysis"]
	elif p.has("level"):
		level = (p["level"] as LevelData).duplicate_level()
		level.id = (p["level"] as LevelData).id
	else:
		level = _default_level()
	_build()
	_sync_props()
	_refresh()
	if p.has("test_result"):
		var tr_res: Dictionary = p["test_result"]
		if tr_res.get("won", false):
			toast(tr("试玩通关  %d 拍") % tr_res["beats"])
	if p.get("new", false) and FileAccess.file_exists(DRAFT_PATH):
		_offer_draft.call_deferred()


func _exit_tree() -> void:
	_job.cancel()


static func _default_level() -> LevelData:
	var l := LevelData.create_empty(9, 7)
	l.player = Vector2i(2, 3)
	l.boxes = [Vector2i(4, 3)]
	l.set_tile(Vector2i(6, 3), LevelData.Tile.GOAL)
	l.echoes = 1
	l.author = ""
	return l


func _keep() -> void:
	_kept = {
		"level": level.to_dict(), "id": level.id, "undo": _undo, "redo": _redo,
		"tool": tool, "dirty": dirty, "analysis": analysis,
	}


# ---------------------------------------------------------------- 布局

func _build() -> void:
	add_child(Backdrop.new())
	var root := UI.vbox(16)
	var m := UI.margin(root, 28, 20, 28, 20)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)

	var top := UI.hbox(12)
	root.add_child(top)
	var back := UI.button("‹  " + tr("返回"), false, 130)
	back.pressed.connect(_leave)
	top.add_child(back)
	top.add_child(UI.label("关卡编辑器", 30, UI.TEXT, 700))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = tr("关卡名称")
	_name_edit.custom_minimum_size = Vector2(340, 48)
	_name_edit.max_length = 32
	_name_edit.text_changed.connect(func(t):
		level.title = t
		dirty = true)
	top.add_child(_name_edit)
	top.add_child(UI.spacer())
	var nw := UI.icon_button(tr("新建"), tr("新建空白关卡"), 100)
	nw.pressed.connect(_new_level)
	top.add_child(nw)
	_btn_undo = UI.icon_button(tr("撤销"), "Ctrl+Z", 100)
	_btn_undo.pressed.connect(_do_undo)
	top.add_child(_btn_undo)
	_btn_redo = UI.icon_button(tr("重做"), "Ctrl+Y", 100)
	_btn_redo.pressed.connect(_do_redo)
	top.add_child(_btn_redo)
	var share := UI.icon_button(tr("分享码"), tr("复制分享码"), 110)
	share.pressed.connect(func(): Modal.show_text(self, tr("分享码"), level.to_share_code()))
	top.add_child(share)
	var save := UI.icon_button(tr("保存"), "Ctrl+S", 100)
	save.pressed.connect(_save)
	top.add_child(save)
	var test := UI.button(tr("试玩") + "  F5", true, 140)
	test.pressed.connect(_test_play)
	top.add_child(test)

	var body := UI.hbox(16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	# 调色板
	var pal := UI.vbox(8)
	pal.custom_minimum_size.x = 230
	var group := ButtonGroup.new()
	for i in TOOL_INFO.size():
		var b := ToolButton.new()
		b.tool = i
		b.text = TOOL_INFO[i][0]
		b.tooltip_text = TOOL_INFO[i][1]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == tool
		b.pressed.connect(func(): _set_tool(i))
		pal.add_child(b)
		_tool_buttons.append(b)
	pal.add_child(UI.spacer(false, true))
	var keys := UI.label(tr("右键擦除  Shift 拖动画矩形  Alt 吸取"), 16, UI.FAINT)
	keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pal.add_child(keys)
	body.add_child(UI.panel(pal, UI.PANEL, 14, 14))

	# 画布
	board = BoardView.new()
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.show_grid = true
	board.max_cell = 96
	board.cell_clicked.connect(_on_press)
	board.cell_dragged.connect(_on_drag)
	board.mouse_released.connect(_on_release)
	body.add_child(board)

	# 属性 / 检查 / 求解
	var side := UI.vbox(14)
	side.custom_minimum_size.x = 440
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.x = 470
	scroll.add_child(side)
	body.add_child(UI.panel(scroll, UI.PANEL, 14, 18))

	side.add_child(UI.label("属性", 24, UI.TEXT, 700))
	_author_edit = LineEdit.new()
	_author_edit.placeholder_text = tr("作者")
	_author_edit.max_length = 24
	_author_edit.text_changed.connect(func(t):
		level.author = t
		dirty = true)
	side.add_child(_prop_row("作者", _author_edit))
	_echo_opt = OptionButton.new()
	_echo_opt.add_item(tr("0（经典推箱子）"))
	_echo_opt.add_item("1")
	_echo_opt.add_item("2")
	_echo_opt.item_selected.connect(func(i):
		if _suppress_ui:
			return
		_push_undo()
		level.echoes = i
		_changed())
	side.add_child(_prop_row("回声数", _echo_opt))
	_w_spin = _spin(LevelData.MIN_SIZE, LevelData.MAX_SIZE)
	_h_spin = _spin(LevelData.MIN_SIZE, LevelData.MAX_SIZE)
	var sz := UI.hbox(8)
	sz.add_child(_w_spin)
	sz.add_child(UI.label("×", 22, UI.DIM))
	sz.add_child(_h_spin)
	var apply := UI.button("应用", false, 80)
	apply.custom_minimum_size.y = 40
	apply.pressed.connect(func(): _resize(int(_w_spin.value), int(_h_spin.value)))
	sz.add_child(apply)
	side.add_child(_prop_row("尺寸", sz))
	side.add_child(HSeparator.new())

	side.add_child(UI.label("检查", 24, UI.TEXT, 700))
	_issues_box = UI.vbox(6)
	side.add_child(_issues_box)
	side.add_child(HSeparator.new())

	side.add_child(UI.label("求解", 24, UI.TEXT, 700))
	var srow := UI.hbox(8)
	_btn_solve = UI.button("求解", true, 120)
	_btn_solve.pressed.connect(_solve)
	srow.add_child(_btn_solve)
	_btn_cancel = UI.button("取消", false, 100)
	_btn_cancel.pressed.connect(func():
		_job.cancel()
		_solve_status.text = tr("已取消")
		_update_buttons())
	srow.add_child(_btn_cancel)
	_btn_play_sol = UI.button("播放解法", false, 140)
	_btn_play_sol.pressed.connect(_play_solution)
	srow.add_child(_btn_play_sol)
	side.add_child(srow)
	_solve_status = UI.label("", 22, UI.TEXT, 700)
	_solve_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_solve_status)
	_solve_detail = UI.label("", 18, UI.DIM)
	_solve_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_solve_detail)
	_btn_min = UI.button("最小化地图", false)
	_btn_min.tooltip_text = tr("去掉不影响解法的地板")
	_btn_min.pressed.connect(_minimize)
	side.add_child(_btn_min)
	side.add_child(HSeparator.new())

	side.add_child(UI.label("生成候选", 24, UI.TEXT, 700))
	_gen_boxes = _spin(1, 3)
	_gen_boxes.value = 1
	side.add_child(_prop_row("箱子数", _gen_boxes))
	var mech := UI.hbox(10)
	_gen_pit = UI.chip(tr("坑"))
	mech.add_child(_gen_pit)
	_gen_gate = UI.chip(tr("闸门"))
	mech.add_child(_gen_gate)
	side.add_child(_prop_row("机关", mech))
	_btn_gen = UI.button("按当前尺寸生成", false)
	_btn_gen.tooltip_text = tr("使用当前的尺寸和回声数")
	_btn_gen.pressed.connect(_generate)
	side.add_child(_btn_gen)

	_toast = UI.label("", 22, UI.STAR, 700)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	root.add_child(_toast)


func _prop_row(title: String, c: Control) -> HBoxContainer:
	var h := UI.hbox(10)
	var l := UI.label(title, 20, UI.DIM)
	l.custom_minimum_size.x = 130
	h.add_child(l)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(c)
	return h


func _spin(lo: int, hi: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.rounded = true
	s.custom_minimum_size = Vector2(90, 40)
	return s


func _sync_props() -> void:
	_suppress_ui = true
	_name_edit.text = level.title
	_author_edit.text = level.author
	_echo_opt.selected = level.echoes
	_w_spin.value = level.width
	_h_spin.value = level.height
	_suppress_ui = false


# ---------------------------------------------------------------- 状态刷新

func _refresh() -> void:
	board.show_level(level)
	var issues := Validator.check(level)
	board.marks = {}
	for c in _issues_box.get_children():
		c.queue_free()
	for e in issues:
		var col: Color = UI.DANGER if e["level"] == "error" else UI.STAR
		for p in e["cells"]:
			board.marks[p] = col
		var l := UI.label(("✕  " if e["level"] == "error" else "!  ") + Validator.message(e), 19, col)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_issues_box.add_child(l)
	if issues.is_empty():
		_issues_box.add_child(UI.label("✓  " + tr("结构没有问题"), 19, UI.GOOD))
	_show_analysis()
	_update_buttons()
	board.queue_redraw()


func _show_analysis() -> void:
	if _job.running():
		return
	if analysis.is_empty():
		_solve_status.text = tr("已验证  最少 %d 拍") % level.par if level.verified and level.par > 0 else tr("未求解")
		_solve_status.add_theme_color_override("font_color", UI.GOOD if level.verified else UI.DIM)
		_solve_detail.text = ""
		return
	var st: String = analysis.get("status", "")
	match st:
		"solved":
			_solve_status.text = tr("可解  最少 %d 拍") % analysis["beats"]
			_solve_status.add_theme_color_override("font_color", UI.GOOD)
		"unsolvable":
			_solve_status.text = tr("无解")
			_solve_status.add_theme_color_override("font_color", UI.DANGER)
		"limit":
			_solve_status.text = tr("超出搜索上限，无法验证")
			_solve_status.add_theme_color_override("font_color", UI.STAR)
		"invalid":
			_solve_status.text = tr("先修正结构问题")
			_solve_status.add_theme_color_override("font_color", UI.DANGER)
		_:
			_solve_status.text = tr("已取消")
			_solve_status.add_theme_color_override("font_color", UI.DIM)
	var lines: Array[String] = []
	lines.append(tr("搜索 %d 个状态") % int(analysis.get("states", 0)) + "   %.1f s" % (float(analysis.get("ms", 0)) / 1000.0))
	if st == "solved" and level.echoes > 0:
		match analysis.get("fewer", ""):
			"unsolvable":
				lines.append(tr("少一个回声：无解（回声是必需的）"))
			"solved":
				if Generator.fewer_ok(analysis, level.echoes):
					lines.append(tr("少一个回声：最少 %d 拍（拿不到三星）") % int(analysis["fewer_beats"]))
				else:
					lines.append(tr("少一个回声也能解"))
			_:
				lines.append(tr("少一个回声：未能确定"))
	if st == "solved" and analysis.has("coop"):
		lines.append(tr("合作 %d 次") % analysis["coop"] + "   " + tr("回声有效动作 %d%%") % roundi(float(analysis["echo_ratio"]) * 100.0))
	_solve_detail.text = "\n".join(lines)


func _update_buttons() -> void:
	var busy := _job.running()
	_btn_solve.disabled = busy
	_btn_cancel.disabled = not busy
	_btn_min.disabled = busy or not level.verified
	_btn_gen.disabled = busy
	_btn_play_sol.disabled = busy or level.solution.is_empty() or not level.verified
	_btn_undo.disabled = _undo.is_empty()
	_btn_redo.disabled = _redo.is_empty()


func toast(t: String) -> void:
	_toast.text = t
	_toast.modulate.a = 1.0
	_toast_t = 2.4


func _process(delta: float) -> void:
	_job.poll()
	if _job.running() and _job.tag() == "solve":
		_solve_status.text = tr("求解中… %d") % _job.explored()
		_solve_status.add_theme_color_override("font_color", UI.DIM)
	elif _job.running() and _job.tag() == "generate":
		_solve_status.text = tr("生成中… %d 秒") % ((Time.get_ticks_msec() - _gen_t0) / 1000)
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t < 0.6:
			_toast.modulate.a = maxf(_toast_t / 0.6, 0.0)
	_autosave_t += delta
	if _autosave_t >= AUTOSAVE_SEC:
		_autosave_t = 0.0
		if dirty:
			_write_draft()


# ---------------------------------------------------------------- 编辑

func _set_tool(t: int) -> void:
	tool = t
	for i in _tool_buttons.size():
		_tool_buttons[i].set_pressed_no_signal(i == t)


func _push_undo() -> void:
	_undo.append(level.to_dict())
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	_redo.clear()


func _changed() -> void:
	dirty = true
	level.verified = false
	level.par = -1
	level.solution = {}
	analysis = {}
	_job.cancel()
	_sync_props()
	_refresh()


func _do_undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(level.to_dict())
	_restore(_undo.pop_back())
	Sfx.play("undo")


func _do_redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(level.to_dict())
	_restore(_redo.pop_back())
	Sfx.play("undo", 1.2)


func _restore(d: Dictionary) -> void:
	var id := level.id
	level = LevelData.from_dict(d)
	level.id = id
	analysis = {}
	dirty = true
	_job.cancel()
	_sync_props()
	_refresh()


func _on_press(c: Vector2i, button: int) -> void:
	if Input.is_key_pressed(KEY_ALT) and button == MOUSE_BUTTON_LEFT:
		_pick(c)
		return
	if Input.is_key_pressed(KEY_SHIFT):
		_rect_start = c
		_rect_button = button
		board.sel_rect = Rect2i(c, Vector2i.ONE)
		board.sel_color = UI.DANGER if button == MOUSE_BUTTON_RIGHT else UI.PLAYER
		return
	_push_undo()
	_stroke_open = true
	_apply_cell(c, button)


func _on_drag(c: Vector2i, button: int) -> void:
	if _rect_start.x >= 0:
		var a := Vector2i(mini(_rect_start.x, c.x), mini(_rect_start.y, c.y))
		var b := Vector2i(maxi(_rect_start.x, c.x), maxi(_rect_start.y, c.y))
		board.sel_rect = Rect2i(a, b - a + Vector2i.ONE)
		board.queue_redraw()
		return
	if _stroke_open and tool != Tool.PLAYER:
		_apply_cell(c, button)


func _on_release(_c: Vector2i, _button: int) -> void:
	if _rect_start.x >= 0:
		var r := board.sel_rect
		_rect_start = Vector2i(-1, -1)
		board.sel_rect = Rect2i()
		_push_undo()
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				_edit(Vector2i(x, y), _rect_button)
		_changed()
		Sfx.play("push", 1.3)
		return
	if _stroke_open:
		_stroke_open = false
		_changed()


func _apply_cell(c: Vector2i, button: int) -> void:
	if _edit(c, button):
		Sfx.play("step", 1.3)
		dirty = true
		level.verified = false
		board.queue_redraw()


## 修改一格，返回是否有变化
func _edit(c: Vector2i, button: int) -> bool:
	if not level.in_bounds(c):
		return false
	var before := [level.get_tile(c), level.player, level.boxes.duplicate()]
	var T := LevelData.Tile
	if button == MOUSE_BUTTON_RIGHT:
		if level.has_box(c):
			level.boxes.erase(c)
		elif level.player == c:
			level.player = Vector2i(-1, -1)
		else:
			level.set_tile(c, T.WALL)
	else:
		match tool:
			Tool.FLOOR:
				level.set_tile(c, T.FLOOR)
			Tool.WALL:
				level.set_tile(c, T.WALL)
				level.boxes.erase(c)
				if level.player == c:
					level.player = Vector2i(-1, -1)
			Tool.GOAL:
				level.set_tile(c, T.GOAL)
			Tool.BOX:
				if level.player != c and not level.has_box(c):
					var t := level.get_tile(c)
					if t == T.WALL or t == T.PIT or (t >= T.GATE_A and t <= T.GATE_C):
						level.set_tile(c, T.FLOOR)
					level.boxes.append(c)
			Tool.PLAYER:
				var t := level.get_tile(c)
				if t == T.WALL or t == T.PIT or (t >= T.GATE_A and t <= T.GATE_C):
					level.set_tile(c, T.FLOOR)
				level.boxes.erase(c)
				level.player = c
			Tool.PIT:
				level.set_tile(c, T.PIT)
				level.boxes.erase(c)
			_:
				var t2: int = [T.PLATE_A, T.PLATE_B, T.PLATE_C, T.GATE_A, T.GATE_B, T.GATE_C][tool - Tool.PLATE_A]
				level.set_tile(c, t2)
				if t2 >= T.GATE_A:
					level.boxes.erase(c)
	board.show_level(level)
	return before != [level.get_tile(c), level.player, level.boxes]


func _pick(c: Vector2i) -> void:
	var T := LevelData.Tile
	var t := level.get_tile(c)
	var pick := Tool.FLOOR
	if level.player == c:
		pick = Tool.PLAYER
	elif level.has_box(c):
		pick = Tool.BOX
	else:
		if t == T.WALL:
			pick = Tool.WALL
		elif t == T.GOAL:
			pick = Tool.GOAL
		elif t == T.PIT:
			pick = Tool.PIT
		elif t >= T.PLATE_A and t <= T.PLATE_C:
			pick = Tool.PLATE_A + t - T.PLATE_A
		elif t >= T.GATE_A and t <= T.GATE_C:
			pick = Tool.GATE_A + t - T.GATE_A
	_set_tool(pick)


func _resize(w: int, h: int) -> void:
	if w == level.width and h == level.height:
		return
	_push_undo()
	var nl := LevelData.create_empty(w, h)
	for y in h:
		for x in w:
			var p := Vector2i(x, y)
			nl.set_tile(p, level.get_tile(p) if level.in_bounds(p) else LevelData.Tile.WALL)
	nl.player = level.player if nl.in_bounds(level.player) else Vector2i(-1, -1)
	for b in level.boxes:
		if nl.in_bounds(b):
			nl.boxes.append(b)
	nl.title = level.title
	nl.author = level.author
	nl.echoes = level.echoes
	nl.id = level.id
	level = nl
	_changed()


func _new_level() -> void:
	var go := func():
		_push_undo()
		var id := ""
		level = _default_level()
		level.id = id
		_changed()
		dirty = false
	if dirty:
		Modal.confirm(self, tr("新建关卡"), tr("当前关卡有未保存的修改，确定新建？"), tr("新建"), go)
	else:
		go.call()


# ---------------------------------------------------------------- 求解 / 最小化 / 生成

func _solve() -> void:
	if Validator.has_errors(Validator.check(level)):
		analysis = {"status": "invalid"}
		_show_analysis()
		return
	var snapshot := level.duplicate_level()
	var gen := Generator.new()
	var task := func():
		var t0 := Time.get_ticks_msec()
		var a := gen.analyze(snapshot)
		a["ms"] = Time.get_ticks_msec() - t0
		return a
	_job.start_callable("solve", task, gen)
	_update_buttons()


func _minimize() -> void:
	var snapshot := level.duplicate_level()
	var gen := Generator.new()
	_solve_status.text = tr("最小化中…")
	var task := func(): return gen.minimize(snapshot, {}, 20000)
	_job.start_callable("minimize", task, gen)
	_update_buttons()


func _generate() -> void:
	# 和自制关卡页的自动生成同一套方法（多线程：先有路线再有地图 / 变异 / 随机），只是尺寸、箱子数、回声数用编辑器当前的
	if level.width < 5 or level.height < 5:
		toast(tr("地图太小，至少 5×5 才能生成"))
		return
	var boxes := int(_gen_boxes.value)
	var elements: Array = []
	if _gen_pit.button_pressed:
		elements.append("pit")
	if _gen_gate.button_pressed:
		elements.append("gate")
	if boxes >= 2:
		elements.append("multi")
	if level.echoes >= 2:
		elements.append("echo2")
	var pool := GenPool.new()
	pool.overrides = {
		"w": level.width - 2, "h": level.height - 2,
		"boxes": boxes, "echoes": level.echoes, "min_beats": 6,
		"min_coop": 1 if level.echoes > 0 else 0, "min_ratio": 0.4 if level.echoes > 0 else 0.0,
	}
	# 严格按当前尺寸：结果正好这么大、每行每列都用上（不补墙凑尺寸）
	pool.exact_size = Vector2i(level.width, level.height)
	var seed := randi()
	_gen_t0 = Time.get_ticks_msec()
	_solve_status.text = tr("生成中… %d 秒") % 0
	_solve_status.add_theme_color_override("font_color", UI.DIM)
	_job.start_callable("generate", func(): return pool.run(elements, -1, seed), pool)
	_update_buttons()


func _on_job_done(tag: String, res) -> void:
	match tag:
		"solve":
			analysis = res
			if res.get("status", "") == "solved":
				level.par = res["beats"]
				level.solution = res["solution"]
				level.verified = true
				dirty = true
				Sfx.play("goal")
			else:
				level.verified = false
		"minimize":
			var l: LevelData = res
			if l != null:
				_push_undo()
				var keep := [level.title, level.author, level.id]
				level = l
				level.title = keep[0]
				level.author = keep[1]
				level.id = keep[2]
				analysis = {}
				dirty = true
				_sync_props()
				toast(tr("已最小化"))
		"generate":
			if res is Dictionary and res.has("level"):
				_push_undo()
				var keep2 := [level.title, level.author, level.id]
				level = res["level"]
				level.title = keep2[0]
				level.author = keep2[1]
				level.id = keep2[2]
				analysis = res["analysis"]
				analysis["status"] = "solved"
				level.par = res["analysis"]["beats"]
				level.verified = true
				dirty = true
				_sync_props()
				toast(tr("已生成"))
			else:
				toast(tr("没有找到合适的关卡，换个设置再试"))
				analysis = {}
	_refresh()


# ---------------------------------------------------------------- 保存 / 试玩 / 离开

func _save() -> void:
	if level.title.strip_edges() == "":
		level.title = tr("未命名关卡")
		_name_edit.text = level.title
	Levels.save_custom(level)
	dirty = false
	if FileAccess.file_exists(DRAFT_PATH):
		DirAccess.remove_absolute(DRAFT_PATH)
	toast(tr("已保存") + ("" if level.verified else "  " + tr("（未验证）")))
	Sfx.play("goal")


func _test_play() -> void:
	var issues := Validator.check(level)
	if Validator.has_errors(issues):
		for e in issues:
			if e["level"] == "error":
				toast(Validator.message(e))
				break
		Sfx.play("bump")
		return
	_keep()
	Nav.goto("game", {"level": level.duplicate_level(), "mode": "test"}, false)


func _play_solution() -> void:
	_keep()
	Nav.goto("game", {"level": level.duplicate_level(), "mode": "test", "replay": true, "solution": level.solution}, false)


func _write_draft() -> void:
	var f := FileAccess.open(DRAFT_PATH, FileAccess.WRITE)
	if f == null:
		return
	var d := level.to_dict()
	d["id"] = level.id
	f.store_string(JSON.stringify(d))


func _offer_draft() -> void:
	var f := FileAccess.open(DRAFT_PATH, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary):
		return
	Modal.confirm(self, tr("恢复草稿"), tr("上次有未保存的编辑，要恢复吗？"), tr("恢复"), func():
		level = LevelData.from_dict(d)
		level.id = str(d.get("id", ""))
		dirty = true
		_sync_props()
		_refresh())


func _leave() -> void:
	var go := func():
		_kept = {}
		_job.cancel()
		if FileAccess.file_exists(DRAFT_PATH):
			DirAccess.remove_absolute(DRAFT_PATH)
		Nav.goto("custom" if Levels.is_custom(level) else "title", {}, false)
	if dirty:
		Modal.confirm(self, tr("离开编辑器"), tr("有未保存的修改，离开后会丢失。"), tr("不保存离开"), go, true)
	else:
		go.call()


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	if k.keycode == KEY_ESCAPE:
		_leave()
	elif k.ctrl_pressed and k.keycode == KEY_Z:
		_do_undo()
	elif k.ctrl_pressed and k.keycode == KEY_Y:
		_do_redo()
	elif k.ctrl_pressed and k.keycode == KEY_S:
		_save()
	elif k.keycode == KEY_F5:
		_test_play()
	elif k.keycode >= KEY_1 and k.keycode <= KEY_9:
		var i := k.keycode - KEY_1
		if k.shift_pressed and i >= 6:
			i += 3
		if i < TOOL_INFO.size():
			_set_tool(i)
	else:
		return
	accept_event()
