class_name Backdrop
extends Control
## 全屏背景：深色渐变 + 很淡的网格 + 缓慢漂移的光斑。

var _t := 0.0
var accent := UI.ECHO1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	show_behind_parent = true


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, UI.BG, true)
	var step := 64.0
	var gc := Color(1, 1, 1, 0.022)
	var x := fmod(_t * 4.0, step)
	while x < size.x:
		draw_line(Vector2(x, 0), Vector2(x, size.y), gc, 1.0)
		x += step
	var y := 0.0
	while y < size.y:
		draw_line(Vector2(0, y), Vector2(size.x, y), gc, 1.0)
		y += step
	var c1 := Vector2(size.x * (0.25 + 0.05 * sin(_t * 0.13)), size.y * (0.3 + 0.04 * cos(_t * 0.11)))
	var c2 := Vector2(size.x * (0.78 + 0.04 * cos(_t * 0.09)), size.y * (0.72 + 0.05 * sin(_t * 0.12)))
	for i in 10:
		var k := 1.0 - i / 10.0
		draw_circle(c1, size.y * 0.55 * k, Color(UI.PLAYER, 0.006))
		draw_circle(c2, size.y * 0.6 * k, Color(accent, 0.006))
