extends Control
## 自制关卡：游玩 / 编辑 / 复制 / 分享码 / 删除；新建与导入分享码。

var _list: VBoxContainer
var _empty: Label


func setup(_p: Dictionary) -> void:
	theme = UI.theme()
	add_child(Backdrop.new())
	var v := UI.vbox(22)
	var m := UI.margin(v, 64, 40, 64, 40)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	var head := UI.header(tr("自制关卡"), func(): Nav.goto("title", {}, false))
	var imp := UI.button("导入分享码", false, 180)
	imp.pressed.connect(_import)
	head.add_child(imp)
	var nw := UI.button("新建关卡", true, 180)
	nw.pressed.connect(func(): Nav.goto("editor", {"new": true}))
	head.add_child(nw)
	v.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_list = UI.vbox(14)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_empty = UI.label("还没有自制关卡", 26, UI.FAINT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_empty)
	Levels.custom_changed.connect(_refresh)
	_refresh()
	nw.grab_focus.call_deferred()


func _refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	var levels := Levels.list_custom()
	_empty.visible = levels.is_empty()
	for l in levels:
		_list.add_child(_row(l))


func _row(l: LevelData) -> Control:
	var h := UI.hbox(18)
	var thumb := BoardView.new()
	thumb.show_level(l)
	thumb.thumbnail = true
	thumb.max_cell = 18
	thumb.custom_minimum_size = Vector2(200, 130)
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(thumb)
	var info := UI.vbox(4)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	var name := l.title if l.title != "" else tr("未命名关卡")
	info.add_child(UI.label(name, 26, UI.TEXT, 700))
	var meta := "%d×%d" % [l.width, l.height]
	meta += "   " + (tr("经典推箱子") if l.echoes == 0 else tr("回声 ×%d") % l.echoes + "  " + tr("录像 %d") % l.tape)
	if l.author != "":
		meta += "   " + l.author
	info.add_child(UI.label(meta, 18, UI.DIM))
	var badge := ""
	var bc := UI.DIM
	if l.verified and l.par > 0:
		badge = tr("已验证  最少 %d 拍") % l.par
		bc = UI.GOOD
	else:
		badge = tr("未验证")
		bc = UI.FAINT
	if Progress.is_done(l.id):
		badge += "    " + UI.stars_text(Progress.stars(l.id))
	info.add_child(UI.label(badge, 18, bc))
	h.add_child(info)
	var play := UI.button("游玩", true, 110)
	play.pressed.connect(func(): Nav.goto("game", {"level": l, "mode": "custom"}))
	h.add_child(play)
	var edit := UI.button("编辑", false, 100)
	edit.pressed.connect(func(): Nav.goto("editor", {"level": l}))
	h.add_child(edit)
	var dup := UI.button("复制", false, 100)
	dup.pressed.connect(func():
		var c := l.duplicate_level()
		c.id = ""
		c.title = (l.title if l.title != "" else tr("未命名关卡")) + " " + tr("副本")
		Levels.save_custom(c))
	h.add_child(dup)
	var share := UI.button("分享码", false, 110)
	share.pressed.connect(func(): Modal.show_text(self, tr("分享码"), l.to_share_code()))
	h.add_child(share)
	var del := UI.button("删除", false, 100)
	var do_delete := func(): Levels.delete_custom(l.id)
	del.pressed.connect(func():
		Modal.confirm(self, tr("删除关卡"), tr("删除「%s」？此操作不能撤销。") % name, tr("删除"), do_delete, true))
	h.add_child(del)
	return UI.panel(h, UI.PANEL, 14, 16)


func _import() -> void:
	Modal.prompt(self, tr("导入分享码"), "ECHO1:…", tr("导入"), func(text: String) -> String:
		var l := LevelData.from_share_code(text)
		if l == null:
			return tr("分享码无效")
		l.id = ""
		Levels.save_custom(l)
		return "")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		Nav.goto("title", {}, false)
		accept_event()
