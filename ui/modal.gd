class_name Modal
extends ColorRect
## 统一样式的模态框：确认、输入文本、显示可复制文本。

signal closed

var _body: VBoxContainer


static func _make(parent: Node, title: String, width := 560) -> Modal:
	var m := Modal.new()
	m.color = Color(0.02, 0.03, 0.04, 0.75)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_STOP
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.add_child(c)
	m._body = UI.vbox(16)
	m._body.custom_minimum_size.x = width
	var t := UI.label(title, 30, UI.TEXT, 700)
	m._body.add_child(t)
	c.add_child(UI.panel(m._body, UI.PANEL, 16, 28))
	parent.add_child(m)
	return m


func _buttons(items: Array) -> void:
	var h := UI.hbox(12)
	h.add_child(UI.spacer())
	var first: Button
	for it in items:
		var b := UI.button(it[0], it.size() > 2 and it[2], 140)
		b.pressed.connect(it[1])
		h.add_child(b)
		first = b
	_body.add_child(h)
	if first:
		first.grab_focus.call_deferred()


func close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
		close()
	get_viewport().set_input_as_handled()


static func confirm(parent: Node, title: String, text: String, ok_text: String, on_ok: Callable, danger := false) -> Modal:
	var m := _make(parent, title)
	var l := UI.label(text, 22, UI.DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	m._body.add_child(l)
	var ok := func():
		m.close()
		on_ok.call()
	m._buttons([["取消", m.close], [ok_text, ok, true]])
	if danger:
		var b: Button = m._body.get_child(m._body.get_child_count() - 1).get_child(2)
		b.add_theme_stylebox_override("normal", UI.box(UI.DANGER.darkened(0.25), 10, UI.DANGER, 1, 20))
		b.add_theme_stylebox_override("hover", UI.box(UI.DANGER, 10, UI.DANGER, 1, 20))
	return m


static func prompt(parent: Node, title: String, placeholder: String, ok_text: String, on_ok: Callable, initial := "") -> Modal:
	var m := _make(parent, title, 720)
	var te := TextEdit.new()
	te.placeholder_text = placeholder
	te.text = initial
	te.custom_minimum_size = Vector2(0, 160)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	m._body.add_child(te)
	var err := UI.label("", 20, UI.DANGER)
	m._body.add_child(err)
	var ok := func():
		var msg: String = on_ok.call(te.text)
		if msg == "":
			m.close()
		else:
			err.text = msg
	m._buttons([["取消", m.close], [ok_text, ok, true]])
	te.grab_focus.call_deferred()
	return m


static func show_text(parent: Node, title: String, text: String) -> Modal:
	var m := _make(parent, title, 720)
	var te := TextEdit.new()
	te.text = text
	te.editable = false
	te.custom_minimum_size = Vector2(0, 140)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	m._body.add_child(te)
	var copied := UI.label("", 20, UI.GOOD)
	m._body.add_child(copied)
	var copy := func():
		DisplayServer.clipboard_set(text)
		copied.text = TranslationServer.translate("已复制到剪贴板")
	m._buttons([["关闭", m.close], ["复制", copy, true]])
	return m
