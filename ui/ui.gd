class_name UI
extends RefCounted
## 配色、字体、主题和常用控件工厂。所有界面都从这里取样式，保证统一。

const BG := Color("0f1217")
const BG2 := Color("141820")
const PANEL := Color("181d25")
const PANEL2 := Color("202630")
const LINE := Color("2c3440")
const TEXT := Color("e8ebf0")
const DIM := Color("8b94a3")
const FAINT := Color("566070")
const PLAYER := Color("ffb547")
const ECHO1 := Color("4fd6e8")
const ECHO2 := Color("b58cff")
const GOOD := Color("7ddb8a")
const DANGER := Color("ff6b6b")
const STAR := Color("ffd36b")
const GATE_COLORS: Array[Color] = [Color("ff5e7e"), Color("4c9bff"), Color("c7e05a")]

static var _theme: Theme
static var _fonts: Dictionary = {}


static func font(weight := 400) -> Font:
	if _fonts.has(weight):
		return _fonts[weight]
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "Source Han Sans SC", "WenQuanYi Micro Hei", "sans-serif"])
	f.font_weight = weight
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	f.hinting = TextServer.HINTING_LIGHT
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	_fonts[weight] = f
	return f


static func box(bg: Color, radius := 10, border := Color(0, 0, 0, 0), bw := 0, pad := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	s.anti_aliasing = true
	return s


static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font(400)
	t.default_font_size = 22

	t.set_color("font_color", "Label", TEXT)

	t.set_stylebox("normal", "Button", box(PANEL2, 10, LINE, 1, 20))
	t.set_stylebox("hover", "Button", box(Color("283040"), 10, Color("3c4656"), 1, 20))
	t.set_stylebox("pressed", "Button", box(Color("1a2029"), 10, PLAYER.darkened(0.3), 1, 20))
	t.set_stylebox("disabled", "Button", box(Color("161a21"), 10, Color("20262f"), 1, 20))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 10, PLAYER, 2, 20))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", PLAYER)
	t.set_color("font_disabled_color", "Button", FAINT)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("icon_normal_color", "Button", TEXT)

	t.set_stylebox("panel", "PanelContainer", box(PANEL, 14, LINE, 1, 22))
	t.set_stylebox("panel", "Panel", box(PANEL, 14, LINE, 1, 22))

	var le := box(BG2, 8, LINE, 1, 12)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", box(BG2, 8, PLAYER.darkened(0.2), 1, 12))
	t.set_stylebox("read_only", "LineEdit", box(BG, 8, LINE, 1, 12))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", PLAYER)
	t.set_color("selection_color", "LineEdit", Color(PLAYER, 0.3))
	t.set_stylebox("normal", "TextEdit", le)
	t.set_stylebox("focus", "TextEdit", box(BG2, 8, PLAYER.darkened(0.2), 1, 12))
	t.set_color("font_color", "TextEdit", TEXT)

	for cls in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", cls, box(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, 8))
		t.set_stylebox("hover", cls, box(Color(1, 1, 1, 0.04), 8, Color(0, 0, 0, 0), 0, 8))
		t.set_stylebox("pressed", cls, box(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, 8))
		t.set_stylebox("hover_pressed", cls, box(Color(1, 1, 1, 0.04), 8, Color(0, 0, 0, 0), 0, 8))
		t.set_stylebox("focus", cls, box(Color(0, 0, 0, 0), 8, PLAYER, 1, 8))
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, TEXT)
		t.set_color("font_hover_pressed_color", cls, Color.WHITE)

	var on := _switch_icon(true)
	var off := _switch_icon(false)
	for k in ["checked", "checked_mirrored", "checked_disabled", "checked_disabled_mirrored"]:
		t.set_icon(k, "CheckButton", on)
	for k in ["unchecked", "unchecked_mirrored", "unchecked_disabled", "unchecked_disabled_mirrored"]:
		t.set_icon(k, "CheckButton", off)
	t.set_icon("checked", "CheckBox", _check_icon(true))
	t.set_icon("checked_disabled", "CheckBox", _check_icon(true))
	t.set_icon("unchecked", "CheckBox", _check_icon(false))
	t.set_icon("unchecked_disabled", "CheckBox", _check_icon(false))
	t.set_constant("h_separation", "CheckBox", 10)

	var slider := box(LINE, 4, Color(0, 0, 0, 0), 0, 0)
	slider.content_margin_top = 3
	slider.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", slider)
	var fill := box(PLAYER.darkened(0.1), 4, Color(0, 0, 0, 0), 0, 0)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _circle_icon(18, TEXT))
	t.set_icon("grabber_highlight", "HSlider", _circle_icon(18, Color.WHITE))

	t.set_stylebox("normal", "OptionButton", box(PANEL2, 10, LINE, 1, 16))
	t.set_stylebox("hover", "OptionButton", box(Color("283040"), 10, Color("3c4656"), 1, 16))
	t.set_stylebox("pressed", "OptionButton", box(Color("1a2029"), 10, LINE, 1, 16))
	t.set_stylebox("focus", "OptionButton", box(Color(0, 0, 0, 0), 10, PLAYER, 2, 16))
	t.set_color("font_color", "OptionButton", TEXT)
	t.set_stylebox("panel", "PopupMenu", box(PANEL2, 10, LINE, 1, 8))
	t.set_stylebox("hover", "PopupMenu", box(Color("2c3545"), 6, Color(0, 0, 0, 0), 0, 8))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_font_size("font_size", "PopupMenu", 20)

	t.set_stylebox("panel", "TooltipPanel", box(Color("222833"), 8, LINE, 1, 10))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 18)

	t.set_stylebox("panel", "AcceptDialog", box(PANEL, 14, LINE, 1, 22))
	t.set_stylebox("embedded_border", "Window", box(PANEL, 14, LINE, 1, 22))
	t.set_color("title_color", "Window", TEXT)

	var sb := box(Color(1, 1, 1, 0.08), 4, Color(0, 0, 0, 0), 0, 0)
	var grab := box(Color(1, 1, 1, 0.22), 4, Color(0, 0, 0, 0), 0, 0)
	var grab_h := box(Color(1, 1, 1, 0.35), 4, Color(0, 0, 0, 0), 0, 0)
	for cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", cls, sb)
		t.set_stylebox("grabber", cls, grab)
		t.set_stylebox("grabber_highlight", cls, grab_h)
		t.set_stylebox("grabber_pressed", cls, grab_h)
	t.set_stylebox("separator", "HSeparator", box(LINE, 0, Color(0, 0, 0, 0), 0, 0))
	t.set_constant("separation", "HSeparator", 12)
	_theme = t
	return t


static func _sdf_fill(img: Image, sdf: Callable, c: Color) -> void:
	for y in img.get_height():
		for x in img.get_width():
			var d: float = sdf.call(Vector2(x + 0.5, y + 0.5))
			var a := clampf(0.5 - d, 0.0, 1.0)
			if a <= 0.0:
				continue
			var under := img.get_pixel(x, y)
			img.set_pixel(x, y, under.blend(Color(c, c.a * a)))


static func _switch_icon(on: bool) -> Texture2D:
	var w := 56
	var h := 30
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var r := h / 2.0
	var track := func(p: Vector2) -> float:
		var q := Vector2(clampf(p.x, r, w - r), r)
		return p.distance_to(q) - (r - 1.0)
	_sdf_fill(img, track, PLAYER.darkened(0.1) if on else Color("2c3440"))
	var kx := w - r if on else r
	var knob := func(p: Vector2) -> float: return p.distance_to(Vector2(kx, r)) - (r - 4.0)
	_sdf_fill(img, knob, Color("1a1206") if on else DIM)
	return ImageTexture.create_from_image(img)


static func _check_icon(on: bool) -> Texture2D:
	var s := 26
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rr := 6.0
	var rect := func(p: Vector2) -> float:
		var q := (p - Vector2(s, s) * 0.5).abs() - Vector2(s * 0.5 - 1.0 - rr, s * 0.5 - 1.0 - rr)
		return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - rr
	if on:
		_sdf_fill(img, rect, PLAYER.darkened(0.1))
		var a := Vector2(7, 13.5)
		var b := Vector2(11.5, 18)
		var c := Vector2(19, 8.5)
		var tick := func(p: Vector2) -> float:
			return minf(_seg(p, a, b), _seg(p, b, c)) - 1.6
		_sdf_fill(img, tick, Color("1a1206"))
	else:
		var ring := func(p: Vector2) -> float: return absf(rect.call(p)) - 1.0
		_sdf_fill(img, ring, DIM)
	return ImageTexture.create_from_image(img)


static func _seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (pa - ba * h).length()


static func _circle_icon(size: int, c: Color) -> Texture2D:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var r := size / 2.0
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(c, a))
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- 控件工厂

static func label(text: String, size := 22, color := TEXT, weight := 400) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if weight != 400:
		l.add_theme_font_override("font", font(weight))
	return l


static func button(text: String, primary := false, min_w := 0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if min_w > 0:
		b.custom_minimum_size.x = min_w
	b.custom_minimum_size.y = 52
	if primary:
		b.add_theme_stylebox_override("normal", box(PLAYER.darkened(0.15), 10, PLAYER, 1, 20))
		b.add_theme_stylebox_override("hover", box(PLAYER, 10, PLAYER.lightened(0.2), 1, 20))
		b.add_theme_stylebox_override("pressed", box(PLAYER.darkened(0.3), 10, PLAYER, 1, 20))
		b.add_theme_color_override("font_color", Color("1a1206"))
		b.add_theme_color_override("font_hover_color", Color("1a1206"))
		b.add_theme_color_override("font_pressed_color", Color("1a1206"))
		b.add_theme_color_override("font_focus_color", Color("1a1206"))
		b.add_theme_font_override("font", font(700))
	b.mouse_entered.connect(func(): Sfx.play("ui", 1.4))
	b.pressed.connect(func(): Sfx.play("ui"))
	return b


## 可切换的小标签按钮（多选项）
static func chip(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(96, 44)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", box(PANEL2, 22, LINE, 1, 18))
	b.add_theme_stylebox_override("hover", box(Color("283040"), 22, Color("3c4656"), 1, 18))
	var on := box(Color(PLAYER, 0.18), 22, PLAYER, 2, 18)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.add_theme_color_override("font_pressed_color", PLAYER)
	b.add_theme_color_override("font_hover_pressed_color", PLAYER)
	b.toggled.connect(func(_v): Sfx.play("ui"))
	return b


static func icon_button(text: String, tooltip: String, min_w := 52) -> Button:
	var b := button(text, false, min_w)
	b.tooltip_text = tooltip
	return b


static func hbox(sep := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func spacer(expand_h := true, expand_v := false) -> Control:
	var c := Control.new()
	if expand_h:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if expand_v:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func margin(child: Control, l := 48, t := 36, r := 48, b := 36) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", l)
	m.add_theme_constant_override("margin_top", t)
	m.add_theme_constant_override("margin_right", r)
	m.add_theme_constant_override("margin_bottom", b)
	m.add_child(child)
	return m


static func panel(child: Control, bg := PANEL, radius := 14, pad := 22) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(bg, radius, LINE, 1, pad))
	p.add_child(child)
	return p


## 顶部标题栏：返回按钮 + 标题 + 右侧扩展区
static func header(title: String, on_back: Callable) -> HBoxContainer:
	var h := hbox(18)
	var back := button("‹  " + TranslationServer.translate("返回"), false, 140)
	back.pressed.connect(on_back)
	h.add_child(back)
	var t := label(title, 34, TEXT, 700)
	h.add_child(t)
	h.add_child(spacer())
	return h


static func stars_text(n: int, max_n := 3) -> String:
	var s := ""
	for i in max_n:
		s += "★" if i < n else "☆"
	return s


static func gate_symbol(color: int) -> String:
	return ["▲", "●", "◆"][color]


## 退出前释放静态缓存，避免退出时报资源泄漏
static func release() -> void:
	_theme = null
	_fonts = {}
