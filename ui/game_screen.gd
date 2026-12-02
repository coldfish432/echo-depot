extends Control
## 游戏画面：输入 → PlaySession → BoardView 动画；录像带、提示、死局检查、暂停、结算、解法回放。
## params: {"level": LevelData, "mode": "chapter" | "custom" | "test"}

const REPEAT_DELAY := 0.18
const REPEAT_RATE := 0.09
const DEAD_DEBOUNCE := 0.25

const REWIND_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength = 0.0;
void fragment() {
	vec2 uv = SCREEN_UV;
	float s = strength;
	uv.x += sin(uv.y * 70.0 + TIME * 35.0) * 0.004 * s;
	vec3 c;
	c.r = texture(screen_tex, uv + vec2(0.007 * s, 0.0)).r;
	c.g = texture(screen_tex, uv).g;
	c.b = texture(screen_tex, uv - vec2(0.007 * s, 0.0)).b;
	float g = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(c, vec3(g) * vec3(0.75, 1.0, 1.08), 0.65 * s);
	float scan = 0.88 + 0.12 * sin(SCREEN_UV.y * 1100.0 - TIME * 60.0);
	c *= mix(1.0, scan, s);
	COLOR = vec4(c, 1.0);
}
"""

var level: LevelData
var mode := "chapter"
var session: PlaySession

var board_view: BoardView
var tape_bar: TapeBar
var _title: Label
var _phase_chip: Label
var _beats: Label
var _par: Label
var _toast: Label
var _status: Label
var _btn_undo: Button
var _btn_redo: Button
var _btn_restart: Button
var _btn_hint: Button
var _btn_rewind: Button
var _overlay: Control
var _pause_panel: Control
var _win_panel: Control
var _win_box: VBoxContainer
var _settings_panel: Control
var _fx: ColorRect
var _resume_btn: Button
var _fx_mat: ShaderMaterial

var _queue: Array[int] = []
var _held := -1
var _held_time := 0.0
var _repeat_acc := 0.0
var _pending_rewind := false
var _pending_win := false
var _job := SolverJob.new()
var _dead_timer := -1.0
var _replay_ops: Array = []
var _replay_acc := 0.0
var _replaying := false
var _toast_t := 0.0
var _given_solution: Dictionary = {}
var _guide: TutorialGuide
var _prompt: KeyPrompt
var _pulse_btn: Button
var _pulse_style: StyleBoxFlat
var _t := 0.0


func setup(params: Dictionary) -> void:
	level = params.get("level")
	mode = params.get("mode", "chapter")
	_given_solution = params.get("solution", {})
	session = PlaySession.new(level)
	_build()
	board_view.bind_session(session)
	tape_bar.bind(session)
	_job.finished.connect(_on_job_finished)
	if level.tutorial and not level.solution.is_empty():
		_guide = TutorialGuide.new(level)
	if mode != "test":
		Progress.mark_played(level.id)
	_refresh_hud()
	_maybe_tips()
	_update_guide()
	if params.get("replay", false):
		start_replay.call_deferred()
	elif ELEMENT_CARDS.has(level.id):
		_show_element_card.call_deferred()


## 教学关开始前，用文字讲清本章的新元素
func _show_element_card() -> void:
	var card: Array = ELEMENT_CARDS[level.id]
	var m := Modal._make(self, tr(card[0]), 680)
	for line in card[1]:
		var l := UI.label(tr(line), 22, UI.DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		m._body.add_child(l)
	m._buttons([["开始", m.close, true]])


func _exit_tree() -> void:
	_job.cancel()


# ---------------------------------------------------------------- 布局

func _build() -> void:
	theme = UI.theme()
	add_child(Backdrop.new())
	var root := UI.vbox(14)
	var m := UI.margin(root, 36, 24, 36, 24)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)

	var top := UI.hbox(14)
	root.add_child(top)
	var menu := UI.icon_button("‹", tr("暂停（Esc）"), 56)
	menu.pressed.connect(_toggle_pause)
	top.add_child(menu)
	var tv := UI.vbox(0)
	_title = UI.label("", 30, UI.TEXT, 700)
	tv.add_child(_title)
	_phase_chip = UI.label("", 20, UI.DIM, 700)
	tv.add_child(_phase_chip)
	top.add_child(tv)
	top.add_child(UI.spacer())
	var counters := UI.vbox(0)
	_beats = UI.label("", 30, UI.TEXT, 700)
	_beats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	counters.add_child(_beats)
	_par = UI.label("", 18, UI.DIM)
	_par.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	counters.add_child(_par)
	top.add_child(counters)
	top.add_child(UI.spacer(false))
	_btn_rewind = UI.icon_button(tr("倒带") + "  Tab", tr("结束录制，回到起点"), 132)
	_btn_rewind.pressed.connect(_do_rewind)
	top.add_child(_btn_rewind)
	_btn_undo = UI.icon_button(tr("撤销") + "  Z", tr("撤销一步"), 120)
	_btn_undo.pressed.connect(_undo)
	top.add_child(_btn_undo)
	_btn_redo = UI.icon_button(tr("重做") + "  Y", tr("重做一步"), 120)
	_btn_redo.pressed.connect(_redo)
	top.add_child(_btn_redo)
	_btn_restart = UI.icon_button(tr("重开") + "  R", tr("清空录像，从头开始"), 120)
	_btn_restart.pressed.connect(_restart)
	top.add_child(_btn_restart)
	_btn_hint = UI.icon_button(tr("提示") + "  H", tr("显示下一步（本次最多 2 星）"), 120)
	_btn_hint.pressed.connect(_request_hint)
	top.add_child(_btn_hint)
	for b in [menu, _btn_rewind, _btn_undo, _btn_redo, _btn_restart, _btn_hint]:
		b.focus_mode = Control.FOCUS_NONE

	board_view = BoardView.new()
	board_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_view.cell_clicked.connect(_on_cell_clicked)
	root.add_child(board_view)

	var bottom := UI.vbox(8)
	root.add_child(bottom)
	_prompt = KeyPrompt.new()
	_prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt.visible = false
	bottom.add_child(_prompt)
	tape_bar = TapeBar.new()
	tape_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(tape_bar)
	var srow := UI.hbox(12)
	bottom.add_child(srow)
	_toast = UI.label("", 22, UI.STAR, 700)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toast.modulate.a = 0.0
	srow.add_child(_toast)
	_status = UI.label("", 18, UI.DIM)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	srow.add_child(_status)

	_fx = ColorRect.new()
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = REWIND_SHADER
	_fx_mat = ShaderMaterial.new()
	_fx_mat.shader = sh
	_fx.material = _fx_mat
	_fx.visible = false
	add_child(_fx)

	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.02, 0.03, 0.04, 0.72)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)
	_pause_panel = _build_pause()
	_overlay.add_child(_pause_panel)
	_win_panel = _build_win_shell()
	_overlay.add_child(_win_panel)
	_settings_panel = _build_settings_overlay()
	_overlay.add_child(_settings_panel)


func _centered(panel: Control) -> CenterContainer:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(panel)
	return c


func _build_pause() -> Control:
	var v := UI.vbox(14)
	v.custom_minimum_size.x = 420
	var t := UI.label("暂停", 40, UI.TEXT, 700)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	v.add_child(HSeparator.new())
	var resume := UI.button("继续", true)
	_resume_btn = resume
	resume.pressed.connect(_toggle_pause)
	v.add_child(resume)
	var restart := UI.button("重开")
	restart.pressed.connect(func():
		_toggle_pause()
		_restart())
	v.add_child(restart)
	var settings := UI.button("设置")
	settings.pressed.connect(func():
		_pause_panel.visible = false
		_settings_panel.visible = true)
	v.add_child(settings)
	if mode == "test":
		var back := UI.button("返回编辑器")
		back.pressed.connect(_leave)
		v.add_child(back)
	else:
		var sel := UI.button("选关" if mode == "chapter" else "自制关卡")
		sel.pressed.connect(_leave)
		v.add_child(sel)
		var title := UI.button("返回标题")
		title.pressed.connect(func(): Nav.goto("title", {}, false))
		v.add_child(title)
	var c := _centered(UI.panel(v, UI.PANEL, 18, 32))
	c.visible = false
	return c


func _build_settings_overlay() -> Control:
	var v := UI.vbox(16)
	v.custom_minimum_size.x = 640
	var t := UI.label("设置", 36, UI.TEXT, 700)
	v.add_child(t)
	v.add_child(SettingsPanel.new())
	var done := UI.button("完成", true)
	done.pressed.connect(func():
		_settings_panel.visible = false
		_pause_panel.visible = true)
	v.add_child(done)
	var c := _centered(UI.panel(v, UI.PANEL, 18, 32))
	c.visible = false
	return c


func _build_win_shell() -> Control:
	_win_box = UI.vbox(16)
	_win_box.custom_minimum_size.x = 520
	var c := _centered(UI.panel(_win_box, UI.PANEL, 18, 36))
	c.visible = false
	return c


# ---------------------------------------------------------------- HUD

func _level_number() -> String:
	if mode != "chapter":
		return tr("自制") if mode == "custom" else tr("试玩")
	var ci := Levels.chapter_index_of(level.id)
	var ls: Array = Levels.chapters[ci]["levels"]
	return "%d-%d" % [ci + 1, ls.find(level) + 1]


func _refresh_hud() -> void:
	var name := level.display_title()
	_title.text = _level_number() + "   " + (name if name != "" else tr("未命名关卡"))
	if session.level.echoes == 0:
		_phase_chip.text = tr("经典推箱子")
		_phase_chip.add_theme_color_override("font_color", UI.DIM)
	elif session.phase == PlaySession.Phase.RECORD:
		var col: Color = UI.ECHO1 if session.recording == 1 else UI.ECHO2
		if level.echoes > 1:
			_phase_chip.text = "● " + tr("录制 回声 %d / %d") % [session.recording, level.echoes]
		else:
			_phase_chip.text = "● " + tr("录制回声")
		_phase_chip.add_theme_color_override("font_color", col)
	else:
		_phase_chip.text = "▶ " + tr("回放")
		_phase_chip.add_theme_color_override("font_color", UI.PLAYER)
	_beats.text = tr("拍数 %d") % session.beats()
	_par.text = tr("最少 %d 拍") % level.par if level.par > 0 else ""
	var best := Progress.best_beats(level.id) if mode != "test" else -1
	if best > 0:
		_par.text += ("   " if _par.text != "" else "") + tr("最佳 %d") % best
	_btn_rewind.visible = level.echoes > 0
	_btn_rewind.disabled = not session.can_rewind() or _replaying
	_btn_undo.disabled = not session.can_undo() or _replaying
	_btn_redo.disabled = not session.can_redo() or _replaying
	_btn_restart.disabled = _replaying
	_btn_hint.disabled = session.won or _replaying
	tape_bar.queue_redraw()


func toast(text: String, dur := 2.4) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	_toast_t = dur


func _maybe_tips() -> void:
	if mode != "chapter" or _guide != null:
		return
	var ci := Levels.chapter_index_of(level.id)
	if ci != 0:
		return
	if session.phase == PlaySession.Phase.RECORD and not Progress.tip_seen("move"):
		toast(tr("方向键移动  空格等待"), 4.0)
		Progress.mark_tip("move")
	elif session.phase == PlaySession.Phase.RECORD and session.inputs.size() >= 2 and not Progress.tip_seen("rewind"):
		toast(tr("Tab 提前倒带"), 3.5)
		Progress.mark_tip("rewind")
	elif session.phase == PlaySession.Phase.PLAY and level.echoes > 0 and not Progress.tip_seen("play"):
		toast(tr("回声会照录像重演"), 3.5)
		Progress.mark_tip("play")
	elif session.phase == PlaySession.Phase.PLAY and session.beats() >= 1 and not Progress.tip_seen("preview"):
		toast(tr("按住 Shift 预演"), 3.5)
		Progress.mark_tip("preview")


# ---------------------------------------------------------------- 教学引导

const KEY_NAMES := {Rules.U: ["W", "↑"], Rules.D: ["S", "↓"], Rules.L: ["A", "←"], Rules.R: ["D", "→"]}

## 各章教学关开始前的元素说明卡：[标题, [每一行]]
const ELEMENT_CARDS := {
	"c2_00": ["坑", [
		"坑会挡住去路：正式回放时，你走不进坑。",
		"把箱子推进坑，或者让回声照着录像走进去，坑就被填平，之后人和箱子都能从上面过。",
		"录制时你自己走进坑，会跳下去：这段录像到此为止，自动倒带。",
	]],
	"c3_00": ["闸门与压力板", [
		"闸门平时关着，人和箱子都过不去。",
		"同色的压力板全部被人或箱子压住时，闸门打开；压力板上的人离开，闸门就关上（门里站着人时不会关）。",
		"录制时撞上关着的闸门也会被录下来：回放时门开着，回声就会走过去。",
	]],
	"c4_00": ["多只箱子", [
		"关里有几个终点，就要把几只箱子都推上去才算通关。",
		"你和回声可以分头行动：同一拍里各推一只箱子。",
	]],
	"c5_00": ["两个回声", [
		"这一章要录两段录像，回放时两个过去的你一起重演。",
		"每一拍先动你，再动后录的回声，最后动最早录的回声。",
		"有的闸门要两块压力板同时有人踩：两个回声各踩一块，或者你也去踩一块。",
	]],
}

## 各章教学关在关键步骤上的提示（键 = 引导操作序列里的第几步，见 TutorialGuide.ops）；其余步骤用通用提示
const TEACH := {
	"c2_00": {
		0: "录制中：朝坑走过去",
		1: "走进坑里：录制时跳坑，这段录像就到此为止",
		2: "倒带了！等一拍，过去的你会跳进坑里把它填平",
		3: "坑填平了，可以从上面走过去",
		6: "把箱子推进终点",
	},
	"c3_00": {
		0: "录制中：朝闸门走过去",
		1: "闸门关着，撞上去也照样录下来",
		4: "倒带了！这次你去踩压力板",
		5: "踩住压力板，闸门就会打开",
		6: "等一拍：过去的你穿过闸门，把箱子推进终点",
	},
	"c4_00": {
		0: "录制中：先去推右边的箱子",
		4: "倒带了！过去的你推右边，你去推左边",
		6: "两只箱子都进了终点才算通关",
	},
	"c5_00": {
		0: "录制第一段：朝闸门走过去",
		4: "第二段录像：去踩左边的压力板",
		7: "两个回声都在重演，先等一拍",
		8: "踩住下面的压力板：两块板都有人踩，闸门才会开",
		9: "等一拍：第一个回声穿过闸门推箱子",
	},
}


func _update_guide() -> void:
	if _guide == null:
		return
	board_view.guide = []
	_set_pulse(null)
	if session.won or _replaying:
		_prompt.show_prompt("", [])
		return
	var p := _guide.progress(session)
	if p["off"]:
		_prompt.show_prompt(tr("走偏了：按 Z 撤销，或按 R 重开"), ["Z"], UI.DANGER)
		_set_pulse(_btn_undo)
		return
	var op := _guide.next_op(session)
	if op.is_empty():
		_prompt.show_prompt("", [])
		return
	if op["op"] == TutorialGuide.Op.REWIND:
		_prompt.show_prompt(tr("录好了，按 Tab 倒带"), ["Tab"])
		_set_pulse(_btn_rewind)
		return
	var a: int = op["action"]
	var keys: Array = [tr("空格")] if a == Rules.W else KEY_NAMES[a]
	var text := tr("跟着残影走")
	var is_last: bool = p["index"] == _guide.ops.size() - 1
	if session.phase == PlaySession.Phase.RECORD and session.inputs.is_empty():
		text = tr("录制中：你走的每一步都会录进下方的录像带")
	elif session.phase == PlaySession.Phase.PLAY and session.inputs.is_empty():
		text = tr("倒带了！青色的是过去的你，它会照录像重演")
	elif a == Rules.W:
		text = tr("按空格原地等一拍，让过去的你先走")
	elif is_last:
		text = tr("最后一步：和过去的自己一起把箱子推进终点")
	var teach: Dictionary = TEACH.get(level.id, {})
	if teach.has(p["index"]):
		text = tr(teach[p["index"]])
	_prompt.show_prompt(text, keys)
	board_view.guide = _guide.ghosts(session)


func _set_pulse(b: Button) -> void:
	if _pulse_btn != null and is_instance_valid(_pulse_btn):
		_pulse_btn.remove_theme_stylebox_override("normal")
		_pulse_btn.remove_theme_stylebox_override("disabled")
	_pulse_btn = b
	if b != null:
		_pulse_style = UI.box(Color(UI.STAR, 0.12), 10, UI.STAR, 2, 20)
		b.add_theme_stylebox_override("normal", _pulse_style)


# ---------------------------------------------------------------- 输入

## 游戏操作在界面处理之前截获：否则 Tab 会被当成"切换焦点"、空格会触发刚点过的按钮。
## 暂停 / 结算面板打开时只处理 Esc，其余交给界面（面板里可以用键盘、手柄切换按钮）。
func _input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed("pause"):
		if _replaying:
			_stop_replay()
		elif _settings_panel.visible:
			_settings_panel.visible = false
			_pause_panel.visible = true
		elif _win_panel.visible:
			_leave()
		else:
			_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if _overlay.visible or _replaying:
		return
	for d in 4:
		var act: String = ["move_up", "move_down", "move_left", "move_right"][d]
		if event.is_action_pressed(act):
			_enqueue(d + 1)
			_held = d + 1
			_held_time = 0.0
			_repeat_acc = 0.0
			get_viewport().set_input_as_handled()
			return
		if event.is_action_released(act) and _held == d + 1:
			_held = -1
	if event.is_action_pressed("wait"):
		_enqueue(Rules.W)
	elif event.is_action_pressed("rewind"):
		_do_rewind()
	elif event.is_action_pressed("undo"):
		_undo()
	elif event.is_action_pressed("redo"):
		_redo()
	elif event.is_action_pressed("restart"):
		_restart()
	elif event.is_action_pressed("hint"):
		_request_hint()
	elif event.is_action_pressed("preview"):
		board_view.preview_paths = session.preview_paths()
	elif event.is_action_released("preview"):
		board_view.preview_paths = []
	else:
		return
	get_viewport().set_input_as_handled()


func _on_cell_clicked(c: Vector2i, button: int) -> void:
	if button != MOUSE_BUTTON_LEFT or _overlay.visible or _replaying:
		return
	var p := board_view.board.cell_pos[Rules.actor_pos(session.state, 0)]
	var d := c - p
	if d == Vector2i.ZERO:
		_enqueue(Rules.W)
		return
	for i in 4:
		if Board.DIRS[i] == d:
			_enqueue(i + 1)
			return


func _enqueue(a: int) -> void:
	if session.won:
		return
	if _queue.size() < 2:
		_queue.append(a)


func _process(delta: float) -> void:
	_job.poll()
	_t += delta
	if _pulse_style != null and _pulse_btn != null:
		_pulse_style.border_color = Color(UI.STAR, 0.35 + 0.65 * (0.5 + 0.5 * sin(_t * 6.0)))
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t < 0.6:
			_toast.modulate.a = maxf(_toast_t / 0.6, 0.0)
	if _dead_timer >= 0.0:
		_dead_timer -= delta
		if _dead_timer < 0.0:
			_start_dead_check()
	if _job.running():
		_status.text = tr("计算中… %d") % _job.explored() if _job.tag() == "hint" else ""
	elif _status.text != "":
		_status.text = ""
	if _replaying:
		_replay_tick(delta)
		return
	if _held > 0 and Settings.key_repeat:
		var held_name: String = ["move_up", "move_down", "move_left", "move_right"][_held - 1]
		if not Input.is_action_pressed(held_name):
			_held = -1
		else:
			_held_time += delta
			if _held_time > REPEAT_DELAY:
				_repeat_acc += delta
				if _repeat_acc >= REPEAT_RATE and _queue.is_empty():
					_repeat_acc = 0.0
					_enqueue(_held)
	if board_view.is_animating():
		return
	if _pending_rewind:
		_pending_rewind = false
		_rewind_visual()
		return
	if _pending_win:
		_pending_win = false
		_show_win()
		return
	if not _queue.is_empty():
		_step(_queue.pop_front())


func _step(a: int) -> void:
	board_view.hint = {}
	var events := session.apply(a)
	if events.is_empty():
		return
	board_view.play_events(events)
	for e in events:
		if e["kind"] == "rewind":
			_pending_rewind = true
		elif e["kind"] == "won":
			_pending_win = true
			_queue.clear()
	if Input.is_action_pressed("preview"):
		board_view.preview_paths = session.preview_paths()
	_after_change()
	_maybe_pit_tip(events)


## 录制时跳进坑：录像到此为止、自动倒带，回放时回声会在这一步跳下去填坑。第一次遇到时提示。
func _maybe_pit_tip(events: Array) -> void:
	if Progress.tip_seen("echo_pit"):
		return
	for e in events:
		if e["kind"] == "rewind" and e.get("jump", false):
			toast(tr("跳进坑了：录像到此为止，回放时回声会在这一步跳下去填坑"), 4.5)
			Progress.mark_tip("echo_pit")
			return


func _after_change() -> void:
	_refresh_hud()
	_maybe_tips()
	_update_guide()
	tape_bar.dead = false
	_beats.add_theme_color_override("font_color", UI.TEXT)
	if _job.tag() == "dead":
		_job.cancel()
	_dead_timer = DEAD_DEBOUNCE if Settings.dead_hint and not session.won else -1.0


func _do_rewind() -> void:
	if _overlay.visible or _replaying or not session.can_rewind():
		return
	_queue.clear()
	session.rewind()
	_rewind_visual()
	_after_change()


func _rewind_visual() -> void:
	Sfx.play("rewind")
	board_view.hint = {}
	board_view.snap(true)
	_refresh_hud()
	_maybe_tips()
	_update_guide()
	if Settings.rewind_fx and Settings.anim_scale() > 0.0:
		_fx.visible = true
		var tw := create_tween()
		_fx_mat.set_shader_parameter("strength", 1.0)
		tw.tween_method(func(v): _fx_mat.set_shader_parameter("strength", v), 1.0, 0.0, 0.45)
		tw.tween_callback(func(): _fx.visible = false)


func _undo() -> void:
	if _overlay.visible or _replaying:
		return
	_queue.clear()
	_pending_rewind = false
	if session.undo():
		Sfx.play("undo")
		board_view.hint = {}
		board_view.snap()
		_after_change()


func _redo() -> void:
	if _overlay.visible or _replaying:
		return
	_queue.clear()
	if session.redo():
		Sfx.play("undo", 1.2)
		board_view.snap()
		_after_change()
		if session.won:
			_pending_win = true


func _restart() -> void:
	if _overlay.visible or _replaying:
		return
	_queue.clear()
	_pending_rewind = false
	session.restart()
	Sfx.play("rewind", 1.3)
	board_view.hint = {}
	board_view.snap(true)
	_after_change()


# ---------------------------------------------------------------- 提示 / 死局

func _request_hint() -> void:
	if session.won or _overlay.visible or _replaying:
		return
	if _job.tag() == "hint":
		return
	# 固定关卡（和验证过的自制关卡）直接用缓存的最优解，不现算
	if mode != "test" and level.verified and level.solution.has("player"):
		_show_hint(session.cached_hint(level.solution))
		return
	var q := session.solver_query()
	if q.is_empty():
		return
	q["max_states"] = 1500000
	_job.start("hint", session.board, q)


func _start_dead_check() -> void:
	if _job.running() or session.won:
		return
	var q := session.solver_query()
	if q.is_empty():
		return
	q["max_states"] = 250000
	_job.start("dead", session.board, q)


func _on_job_finished(tag: String, res: Dictionary) -> void:
	if tag == "hint":
		_show_hint(session.hint_from_result(res))
	elif tag == "dead":
		var dead: bool = res.get("status", "") == "unsolvable"
		tape_bar.dead = dead and level.echoes > 0
		_beats.add_theme_color_override("font_color", UI.DANGER if dead else UI.TEXT)


func _show_hint(h: Dictionary) -> void:
	if h.is_empty():
		toast(tr("这关太大，算不出提示"))
		return
	session.used_hint = true
	Sfx.play("hint")
	if h.has("undo"):
		toast(tr("走岔了：撤销 %d 步回到最优解") % h["undo"], 3.0)
	elif h.has("restart"):
		toast(tr("这段录像走不通，撤销或重开"), 3.0)
		tape_bar.dead = true
		_beats.add_theme_color_override("font_color", UI.DANGER)
	else:
		board_view.hint = h
		if h.has("rewind"):
			toast(tr("现在倒带"))


# ---------------------------------------------------------------- 暂停 / 结算

func _toggle_pause() -> void:
	if _win_panel.visible:
		return
	var show := not _overlay.visible
	_overlay.visible = show
	_pause_panel.visible = show
	_settings_panel.visible = false
	_queue.clear()
	if show:
		Sfx.play("ui_back")
		_resume_btn.grab_focus()


func _leave() -> void:
	_job.cancel()
	match mode:
		"test":
			Nav.goto("editor", {"resume": true, "test_result": {"won": session.won, "beats": session.beats()}}, false)
		"custom":
			Nav.goto("custom", {}, false)
		_:
			Nav.goto("levels", {"chapter": maxi(Levels.chapter_index_of(level.id), 0)}, false)


func _show_win() -> void:
	_job.cancel()
	Sfx.play("win")
	var beats := session.beats()
	var info := {"stars": Progress.stars_for(beats, level.par, session.used_hint), "new_best": false, "first": true}
	if mode != "test":
		info = Progress.record_win(level.id, beats, level.par, session.used_hint, session.solution(), level.map_key())
	for c in _win_box.get_children():
		c.queue_free()
	var t := UI.label("通关", 46, UI.TEXT, 700)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_box.add_child(t)
	var st := UI.label(UI.stars_text(info["stars"]), 64, UI.STAR, 700)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_box.add_child(st)
	var line := tr("%d 拍") % beats
	if level.par > 0:
		line += "   /   " + tr("最少 %d 拍") % level.par
	var bl := UI.label(line, 26, UI.TEXT)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_win_box.add_child(bl)
	if info["new_best"]:
		var nb := UI.label("新纪录", 24, UI.GOOD, 700)
		nb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_win_box.add_child(nb)
	if session.used_hint:
		var hl := UI.label("用过提示", 20, UI.DIM)
		hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_win_box.add_child(hl)
	_win_box.add_child(HSeparator.new())
	var first_btn: Button = null
	if mode == "chapter":
		var nxt := Levels.next_level(level.id)
		if nxt != null:
			var b := UI.button("下一关", true)
			b.pressed.connect(func(): Nav.goto("game", {"level": nxt, "mode": "chapter"}, false))
			_win_box.add_child(b)
			first_btn = b
	var again := UI.button("重玩", first_btn == null)
	again.pressed.connect(func(): Nav.goto("game", {"level": level, "mode": mode}, false))
	_win_box.add_child(again)
	if first_btn == null:
		first_btn = again
	var rp := UI.button("回放解法")
	rp.pressed.connect(func():
		_overlay.visible = false
		_win_panel.visible = false
		start_replay())
	_win_box.add_child(rp)
	var back := UI.button({"test": "返回编辑器", "custom": "自制关卡"}.get(mode, "选关"))
	back.pressed.connect(_leave)
	_win_box.add_child(back)
	_overlay.visible = true
	_pause_panel.visible = false
	_settings_panel.visible = false
	_win_panel.visible = true
	first_btn.grab_focus()


# ---------------------------------------------------------------- 解法回放

func _solution_to_play() -> Dictionary:
	if not _given_solution.is_empty():
		return _given_solution
	var e := Progress.entry(level.id)
	# 存的最佳解法必须还能在这张图上通关（关卡改过时旧解法作废）
	if mode != "test" and e.has("solution") and Progress._solution_wins(level, e["solution"]):
		return e["solution"]
	if mode == "test" and session.won:
		return session.solution()
	return level.solution


func start_replay() -> void:
	var sol := _solution_to_play()
	if sol.is_empty() or not sol.has("player"):
		toast(tr("没有可回放的解法"))
		return
	_replay_ops = []
	var tapes: Array = []
	for tp in sol.get("tapes", []):
		tapes.append(LevelData.actions_from_string(str(tp)))
	var rb := Board.new(level)
	for k in tapes.size():
		for a in tapes[k]:
			_replay_ops.append(a)
		# 以跳坑结束的录像会自动倒带
		if not PlaySession.recording_ends_in_pit(rb, tapes, k + 1):
			_replay_ops.append("rewind")
	for a in LevelData.actions_from_string(str(sol["player"])):
		_replay_ops.append(a)
	session = PlaySession.new(level)
	session.used_hint = true
	board_view.bind_session(session)
	tape_bar.bind(session)
	_replaying = true
	_replay_acc = 0.0
	_refresh_hud()
	_update_guide()
	toast(tr("解法回放中  Esc 退出"), 3.0)


func _replay_tick(delta: float) -> void:
	if board_view.is_animating():
		return
	if _pending_rewind:
		_pending_rewind = false
		_rewind_visual()
		return
	_replay_acc += delta
	if _replay_acc < 0.16:
		return
	_replay_acc = 0.0
	if _replay_ops.is_empty() or session.won:
		_stop_replay()
		return
	var op = _replay_ops.pop_front()
	if op is String:
		session.rewind()
		_rewind_visual()
	else:
		var events := session.apply(op)
		board_view.play_events(events)
		for e in events:
			if e["kind"] == "rewind":
				_pending_rewind = true
	_refresh_hud()


func _stop_replay() -> void:
	_replaying = false
	_replay_ops = []
	await get_tree().create_timer(0.6).timeout
	if not is_inside_tree():
		return
	session = PlaySession.new(level)
	board_view.bind_session(session)
	tape_bar.bind(session)
	tape_bar.dead = false
	_refresh_hud()
	_update_guide()
