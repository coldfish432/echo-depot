extends Control
## 设置画面。


func setup(_p: Dictionary) -> void:
	theme = UI.theme()
	add_child(Backdrop.new())
	var v := UI.vbox(28)
	var m := UI.margin(v, 64, 40, 64, 40)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	v.add_child(UI.header(tr("设置"), func(): Nav.goto("title", {}, false)))
	var c := CenterContainer.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(c)
	var inner := UI.vbox(20)
	inner.custom_minimum_size.x = 720
	inner.add_child(SettingsPanel.new())
	inner.add_child(HSeparator.new())
	var reset := UI.button("清除存档进度", false)
	var do_reset := func(): Progress.reset_all()
	reset.pressed.connect(func():
		Modal.confirm(self, tr("清除存档进度"), tr("所有关卡的通关记录和星级都会被清除，自制关卡保留。此操作不能撤销。"), tr("清除"), do_reset, true))
	inner.add_child(reset)
	c.add_child(UI.panel(inner, UI.PANEL, 16, 32))
	Settings.settings_changed.connect(_on_lang)


func _on_lang() -> void:
	pass


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		Nav.goto("title", {}, false)
		accept_event()
