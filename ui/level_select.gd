extends Control
## 选关：本章关卡格子，带缩略图、星级、最佳拍数。

var chapter := 0


func setup(p: Dictionary) -> void:
	chapter = clampi(int(p.get("chapter", 0)), 0, maxi(Levels.chapters.size() - 1, 0))
	theme = UI.theme()
	add_child(Backdrop.new())
	var v := UI.vbox(24)
	var m := UI.margin(v, 64, 40, 64, 40)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	var ch: Dictionary = Levels.chapters[chapter]
	var head := UI.header("%02d  %s" % [chapter + 1, Levels.chapter_title(ch)], func(): Nav.goto("chapters", {}, false))
	head.add_child(UI.label("★ %d / %d" % [Levels.chapter_stars(chapter), (ch["levels"] as Array).size() * 3], 24, UI.STAR, 700))
	v.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 20)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	var focus: Control = null
	var levels: Array = ch["levels"]
	for i in levels.size():
		var tile := _tile(levels[i], i)
		grid.add_child(tile)
		if focus == null and not tile.disabled and not Progress.is_done(levels[i].id):
			focus = tile
	if focus == null and grid.get_child_count() > 0:
		focus = grid.get_child(0)
	if focus:
		focus.grab_focus.call_deferred()


func _tile(l: LevelData, i: int) -> Button:
	var unlocked := Levels.is_level_unlocked(l.id)
	var done := Progress.is_done(l.id)
	var b := Button.new()
	b.custom_minimum_size = Vector2(400, 300)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.disabled = not unlocked
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var accent := UI.GOOD if done else UI.PLAYER
	b.add_theme_stylebox_override("normal", UI.box(UI.PANEL, 14, UI.LINE, 1, 16))
	b.add_theme_stylebox_override("hover", UI.box(UI.PANEL2, 14, accent, 2, 16))
	b.add_theme_stylebox_override("focus", UI.box(Color(0, 0, 0, 0), 14, accent, 2, 16))
	b.add_theme_stylebox_override("pressed", UI.box(UI.BG2, 14, accent, 2, 16))
	b.add_theme_stylebox_override("disabled", UI.box(Color("14181e"), 14, Color("1e242c"), 1, 16))
	b.pressed.connect(func(): Nav.goto("game", {"level": l, "mode": "chapter"}))
	b.mouse_entered.connect(func(): Sfx.play("ui", 1.4))
	var v := UI.vbox(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 18
	v.offset_top = 14
	v.offset_right = -18
	v.offset_bottom = -14
	b.add_child(v)
	var top := UI.hbox(10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var num := UI.label("%d-%d" % [chapter + 1, i + 1], 24, accent if unlocked else UI.FAINT, 800)
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(num)
	var name := UI.label(l.display_title(), 22, UI.TEXT if unlocked else UI.FAINT, 700)
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name.clip_text = true
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name)
	var thumb := BoardView.new()
	thumb.show_level(l)
	thumb.thumbnail = true
	thumb.max_cell = 28
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	thumb.modulate = Color(1, 1, 1, 1.0 if unlocked else 0.25)
	v.add_child(thumb)
	var bottom := UI.hbox(10)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(bottom)
	var st := UI.label(UI.stars_text(Progress.stars(l.id)) if unlocked else "—", 24, UI.STAR if done else UI.FAINT)
	st.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(st)
	bottom.add_child(UI.spacer())
	var info := ""
	if done:
		info = tr("最佳 %d") % Progress.best_beats(l.id) + "  /  " + str(l.par)
	elif l.tutorial:
		info = tr("教学")
	elif l.echoes > 0:
		info = tr("回声 ×%d") % l.echoes + "   " + tr("录像 %d") % l.tape
	var il := UI.label(info, 18, UI.DIM)
	il.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(il)
	return b


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		Nav.goto("chapters", {}, false)
		accept_event()
