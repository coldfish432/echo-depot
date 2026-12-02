extends Control
## 标题画面。

var _logo: Control


func setup(_p: Dictionary) -> void:
	theme = UI.theme()
	_build()
	Settings.settings_changed.connect(_rebuild)


func _rebuild() -> void:
	for c in get_children():
		c.queue_free()
	_build.call_deferred()


func _build() -> void:
	add_child(Backdrop.new())
	var h := UI.hbox(0)
	var m := UI.margin(h, 140, 90, 140, 70)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)

	var left := UI.vbox(18)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(left)
	left.add_child(UI.spacer(false, true))
	_logo = TitleLogo.new()
	_logo.custom_minimum_size = Vector2(760, 230)
	left.add_child(_logo)
	var sub := UI.label("和过去的自己一起推箱子", 28, UI.DIM)
	left.add_child(sub)
	left.add_child(UI.spacer(false, true))
	var done := Levels.total_done()
	var stars := 0
	for i in Levels.chapters.size():
		stars += Levels.chapter_stars(i)
	var foot := UI.label(tr("已通关 %d / %d") % [done, Levels.total_levels()] + "      ★ %d / %d" % [stars, Levels.total_levels() * 3], 20, UI.FAINT)
	left.add_child(foot)

	var right := UI.vbox(14)
	right.custom_minimum_size.x = 420
	h.add_child(right)
	right.add_child(UI.spacer(false, true))
	var cont := Levels.continue_level()
	var first: Button
	if cont != null:
		var ci := Levels.chapter_index_of(cont.id)
		var idx: int = (Levels.chapters[ci]["levels"] as Array).find(cont) + 1
		var label := tr("继续") + "   %d-%d" % [ci + 1, idx] if done > 0 else tr("开始游戏")
		var b := UI.button(label, true)
		b.custom_minimum_size.y = 64
		b.pressed.connect(func(): Nav.goto("game", {"level": cont, "mode": "chapter"}))
		right.add_child(b)
		first = b
	var items := [
		["章节", func(): Nav.goto("chapters")],
		["自制关卡", func(): Nav.goto("custom")],
		["关卡编辑器", func(): Nav.goto("editor", {"new": true})],
		["设置", func(): Nav.goto("settings")],
	]
	if OS.get_name() != "Web":
		items.append(["退出", func(): get_tree().quit()])
	for it in items:
		var b := UI.button(it[0])
		b.custom_minimum_size.y = 58
		b.pressed.connect(it[1])
		right.add_child(b)
		if first == null:
			first = b
	right.add_child(UI.spacer(false, true))
	var ver := UI.label("v" + str(ProjectSettings.get_setting("application/config/version", "1.0")), 16, UI.FAINT)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(ver)
	if first != null:
		first.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		accept_event()
