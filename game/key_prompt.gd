class_name KeyPrompt
extends Control
## 教学关的按键提示：一行说明 + 键帽（例如  W / ↑ ）。

var caption := ""
var keys: Array = []
var accent := UI.STAR
var _t := 0.0


func show_prompt(text: String, k: Array, col: Color = UI.STAR) -> void:
	caption = text
	keys = k
	accent = col
	visible = text != "" or not k.is_empty()
	queue_redraw()


func _ready() -> void:
	custom_minimum_size = Vector2(0, 104)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	if visible:
		queue_redraw()


func _draw() -> void:
	var f := UI.font(700)
	var fs := 24
	if caption != "":
		var cw := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(f, Vector2((size.x - cw) * 0.5, 30), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UI.TEXT)
	if keys.is_empty():
		return
	var kfs := 24
	var h := 48.0
	var gap := 14.0
	var widths: Array = []
	var total := 0.0
	for k in keys:
		var w := maxf(h, f.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT, -1, kfs).x + 28.0)
		widths.append(w)
		total += w
	total += gap * 3.0 * (keys.size() - 1)
	var x := (size.x - total) * 0.5
	var y := 46.0
	var pulse := 0.55 + 0.45 * sin(_t * 5.0)
	for i in keys.size():
		var w: float = widths[i]
		var r := Rect2(Vector2(x, y), Vector2(w, h))
		var sh := UI.box(Color(0, 0, 0, 0.35), 10, Color(0, 0, 0, 0), 0, 0)
		draw_style_box(sh, Rect2(r.position + Vector2(0, 5), r.size))
		var sb := UI.box(UI.PANEL2, 10, accent.lerp(UI.LINE, 1.0 - pulse), 2, 0)
		draw_style_box(sb, r)
		var label: String = keys[i]
		var tw := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, kfs).x
		draw_string(f, Vector2(x + (w - tw) * 0.5, y + h * 0.5 + kfs * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, kfs, accent)
		x += w
		if i < keys.size() - 1:
			draw_string(f, Vector2(x + gap * 1.1, y + h * 0.5 + kfs * 0.36), "/", HORIZONTAL_ALIGNMENT_LEFT, -1, kfs, UI.FAINT)
			x += gap * 3.0
