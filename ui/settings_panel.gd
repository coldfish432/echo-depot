class_name SettingsPanel
extends VBoxContainer
## 设置项列表，游戏内暂停菜单和设置画面共用。


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	_build()


func _row(title: String, control: Control) -> void:
	var h := UI.hbox(16)
	var l := UI.label(title, 22, UI.TEXT)
	l.custom_minimum_size.x = 220
	h.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(control)
	add_child(h)


func _slider(value: float, key: String) -> HSlider:
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(260, 32)
	s.value_changed.connect(func(v): Settings.set_value(key, v))
	s.drag_ended.connect(func(_c): Sfx.play("ui"))
	return s


func _toggle(value: bool, key: String) -> CheckButton:
	var c := CheckButton.new()
	c.button_pressed = value
	c.toggled.connect(func(v):
		Sfx.play("ui")
		Settings.set_value(key, v))
	return c


func _options(items: Array, selected: int, on_pick: Callable) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	o.selected = selected
	o.item_selected.connect(func(i):
		Sfx.play("ui")
		on_pick.call(i))
	return o


func _build() -> void:
	for c in get_children():
		c.queue_free()
	_row("音乐", _slider(Settings.music_volume, "music_volume"))
	_row("音效", _slider(Settings.sfx_volume, "sfx_volume"))
	_row("全屏", _toggle(Settings.fullscreen, "fullscreen"))
	_row("动画速度", _options([tr("正常"), tr("快"), tr("关闭")], Settings.anim_speed, func(i): Settings.set_value("anim_speed", i)))
	_row("倒带特效", _toggle(Settings.rewind_fx, "rewind_fx"))
	_row("死局提示", _toggle(Settings.dead_hint, "dead_hint"))
	_row("按住连续移动", _toggle(Settings.key_repeat, "key_repeat"))
	var langs := ["zh", "en"]
	_row("语言 Language", _options(["中文", "English"], maxi(langs.find(Settings.locale), 0), func(i):
		Settings.set_value("locale", langs[i])
		_build.call_deferred()))
