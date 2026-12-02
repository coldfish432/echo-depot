extends Control
## 章节选择。


func setup(_p: Dictionary) -> void:
	theme = UI.theme()
	add_child(Backdrop.new())
	var v := UI.vbox(28)
	var m := UI.margin(v, 64, 40, 64, 48)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	v.add_child(UI.header(tr("章节"), func(): Nav.goto("title", {}, false)))
	var row := UI.hbox(22)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(row)
	var first: Control = null
	for i in Levels.chapters.size():
		var card := _card(i)
		row.add_child(card)
		if first == null and Levels.is_chapter_unlocked(i):
			first = card
	var last := Levels.chapter_index_of(Progress.last_level)
	if last >= 0 and Levels.is_chapter_unlocked(last):
		first = row.get_child(last)
	if first:
		first.grab_focus.call_deferred()


func _card(i: int) -> Button:
	var ch: Dictionary = Levels.chapters[i]
	var unlocked := Levels.is_chapter_unlocked(i)
	var levels: Array = ch["levels"]
	var b := Button.new()
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_ALL
	b.disabled = not unlocked
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var accent: Color = [UI.ECHO1, Color("d98a5b"), UI.GATE_COLORS[1], UI.PLAYER, UI.ECHO2, UI.STAR][i % 6]
	b.add_theme_stylebox_override("normal", UI.box(UI.PANEL, 16, UI.LINE, 1, 24))
	b.add_theme_stylebox_override("hover", UI.box(UI.PANEL2, 16, accent, 2, 24))
	b.add_theme_stylebox_override("focus", UI.box(Color(0, 0, 0, 0), 16, accent, 2, 24))
	b.add_theme_stylebox_override("pressed", UI.box(UI.BG2, 16, accent, 2, 24))
	b.add_theme_stylebox_override("disabled", UI.box(Color("14181e"), 16, Color("1e242c"), 1, 24))
	b.pressed.connect(func(): Nav.goto("levels", {"chapter": i}))
	b.mouse_entered.connect(func(): Sfx.play("ui", 1.4))

	var v := UI.vbox(10)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 28
	v.offset_top = 28
	v.offset_right = -28
	v.offset_bottom = -28
	b.add_child(v)
	var num := UI.label("%02d" % (i + 1), 72, accent if unlocked else UI.FAINT, 800)
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(num)
	var t := UI.label(Levels.chapter_title(ch), 32, UI.TEXT if unlocked else UI.FAINT, 700)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(t)
	var echoes := 0
	for l in levels:
		echoes = maxi(echoes, l.echoes)
	var chip := UI.label(tr("回声 ×%d") % echoes, 20, UI.ECHO2 if echoes > 1 else UI.ECHO1)
	if ch.get("challenge", false):
		chip.text = tr("挑战")
		chip.add_theme_color_override("font_color", UI.STAR)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(chip)
	var thumb := BoardView.new()
	thumb.show_level(levels[mini(levels.size() - 1, 2)])
	thumb.thumbnail = true
	thumb.max_cell = 30
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	thumb.modulate = Color(1, 1, 1, 0.9 if unlocked else 0.18)
	v.add_child(thumb)
	if unlocked:
		var done := Levels.chapter_done_count(i)
		var prog := UI.label("%d / %d" % [done, levels.size()], 26, UI.TEXT, 700)
		prog.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(prog)
		var bar := ProgressBar.new()
		bar.max_value = levels.size()
		bar.value = done
		bar.show_percentage = false
		bar.custom_minimum_size.y = 8
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_theme_stylebox_override("background", UI.box(UI.LINE, 4, Color(0, 0, 0, 0), 0, 0))
		bar.add_theme_stylebox_override("fill", UI.box(accent, 4, Color(0, 0, 0, 0), 0, 0))
		v.add_child(bar)
		var st := UI.label("★ %d / %d" % [Levels.chapter_stars(i), levels.size() * 3], 22, UI.STAR)
		st.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(st)
	else:
		var need := mini(Levels.CHAPTER_UNLOCK, (Levels.chapters[i - 1]["levels"] as Array).size())
		var lock := UI.label("🔒 " + tr("上一章通关 %d 关") % need, 20, UI.FAINT)
		lock.text = tr("上一章通关 %d 关") % need
		lock.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(lock)
	return b


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		Nav.goto("title", {}, false)
		accept_event()
