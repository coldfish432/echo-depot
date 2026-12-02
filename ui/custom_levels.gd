extends Control
## 自制关卡：游玩 / 编辑 / 复制 / 分享码 / 删除；新建与导入分享码。

const ELEMENTS := [["pit", "坑"], ["gate", "闸门"], ["multi", "多箱"], ["echo2", "双回声"]]
const SIZE_NAMES := ["小", "中", "大"]

var _list: VBoxContainer
var _empty: Label
var _job := SolverJob.new()
var _gen_status: Label
var _gen_t0 := 0
var _gen_elements: Array = []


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
	var gen := UI.button("自动生成", false, 180)
	gen.pressed.connect(_open_generate)
	head.add_child(gen)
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
	_job.finished.connect(_on_generated)
	_refresh()
	nw.grab_focus.call_deferred()


func _process(_delta: float) -> void:
	_job.poll()
	if _job.running() and is_instance_valid(_gen_status):
		_gen_status.text = tr("生成中… %d 秒") % ((Time.get_ticks_msec() - _gen_t0) / 1000)


func _exit_tree() -> void:
	_job.cancel()


# ---------------------------------------------------------------- 自动生成

func _open_generate() -> void:
	var m := Modal._make(self, tr("自动生成"), 640)
	m._body.add_child(UI.label("元素", 22, UI.DIM))
	var els := UI.hbox(10)
	var chips := {}
	for e in ELEMENTS:
		var c := UI.chip(tr(e[1]))
		chips[e[0]] = c
		els.add_child(c)
	m._body.add_child(els)
	m._body.add_child(UI.label("地图大小", 22, UI.DIM))
	var sizes := UI.hbox(10)
	var group := ButtonGroup.new()
	var size_btns: Array = []
	for i in SIZE_NAMES.size():
		var c := UI.chip(tr(SIZE_NAMES[i]))
		c.button_group = group
		c.button_pressed = i == 1
		size_btns.append(c)
		sizes.add_child(c)
	m._body.add_child(sizes)
	_gen_status = UI.label("", 20, UI.DIM)
	m._body.add_child(_gen_status)
	var go := func():
		if _job.running():
			return
		var picked: Array = []
		for e in ELEMENTS:
			if chips[e[0]].button_pressed:
				picked.append(e[0])
		var size := 1
		for i in size_btns.size():
			if size_btns[i].button_pressed:
				size = i
		_start_generate(picked, size)
	m._buttons([["取消", m.close], ["生成", go, true]])
	m.closed.connect(func(): _job.cancel())


func _start_generate(elements: Array, size: int) -> void:
	_gen_elements = elements
	# 先从离线出好的关卡库里抽（瞬间完成），玩家已经有的图跳过；库里没有再现场生成
	var have := {}
	for l in Levels.list_custom():
		have[LevelLibrary.canonical_key(l)] = true
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var picked := LevelLibrary.pick(elements, size, rng, have)
	if picked != null:
		_on_generated("generate", {"level": picked})
		return
	# 现场生成：多线程，大部分时间在库里相近的关卡附近变异（补上缺的元素、改几处）
	var pool := GenPool.new()
	var seed := randi()
	var seeds := LevelLibrary.seeds_for(elements, size)
	_gen_t0 = Time.get_ticks_msec()
	_job.start_callable("generate", func(): return pool.run(elements, size, seed, 0, seeds), pool)


func _on_generated(_tag: String, res) -> void:
	for c in get_children():
		if c is Modal:
			c.queue_free()
	if not (res is Dictionary) or not res.has("level"):
		return
	var l: LevelData = res["level"]
	var names: Array = []
	for e in ELEMENTS:
		if e[0] in _gen_elements:
			names.append(tr(e[1]))
	l.title = tr("自动生成") + (" · " + " ".join(names) if not names.is_empty() else "")
	l.author = ""
	l.id = ""
	Levels.save_custom(l)
	Sfx.play("goal")
	Modal.confirm(self, tr("已生成"), tr("最少 %d 拍") % l.par, tr("游玩"),
		func(): Nav.goto("game", {"level": l, "mode": "custom"}))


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
	meta += "   " + (tr("经典推箱子") if l.echoes == 0 else tr("回声 ×%d") % l.echoes)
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
