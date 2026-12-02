class_name ToolButton
extends Button
## 调色板按钮：左边画出元素的小图样。

var tool := 0


func _ready() -> void:
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	custom_minimum_size = Vector2(0, 50)
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_constant_override("h_separation", 0)
	var pad := UI.box(UI.PANEL2, 10, UI.LINE, 1, 14)
	pad.content_margin_left = 62
	add_theme_stylebox_override("normal", pad)
	var hv := pad.duplicate()
	hv.bg_color = Color("283040")
	add_theme_stylebox_override("hover", hv)
	var pr := pad.duplicate()
	pr.bg_color = Color("2a2418")
	pr.border_color = UI.PLAYER
	pr.set_border_width_all(2)
	add_theme_stylebox_override("pressed", pr)
	add_theme_stylebox_override("hover_pressed", pr)
	add_theme_color_override("font_pressed_color", UI.PLAYER)
	add_theme_color_override("font_hover_pressed_color", UI.PLAYER)
	add_theme_font_size_override("font_size", 20)
	pressed.connect(func(): Sfx.play("ui"))


func _draw() -> void:
	var s := 30.0
	var r := Rect2(Vector2(16, (size.y - s) * 0.5), Vector2(s, s))
	var c := r.get_center()
	match tool:
		0:
			draw_rect(r, BoardView.FLOOR_A, true)
			draw_rect(r, UI.LINE, false, 1.0)
		1:
			draw_rect(r, BoardView.WALL_SIDE, true)
			draw_rect(Rect2(r.position, Vector2(s, s * 0.8)), BoardView.WALL_TOP, true)
		2:
			var k := s * 0.32
			draw_polyline(PackedVector2Array([c + Vector2(0, -k), c + Vector2(k, 0), c + Vector2(0, k), c + Vector2(-k, 0), c + Vector2(0, -k)]), BoardView.GOAL_COLOR, 2.0, true)
		3:
			var br := r.grow(-3)
			draw_rect(br, BoardView.BOX_COLOR, true)
			draw_rect(br, BoardView.BOX_DARK, false, 2.0)
			draw_line(br.position + Vector2(5, 5), br.end - Vector2(5, 5), BoardView.BOX_DARK, 1.5)
		4:
			draw_circle(c, s * 0.36, UI.PLAYER)
		5:
			draw_rect(r, Color("07090c"), true)
			draw_rect(r.grow(-5), Color(0, 0, 0, 0.6), true)
		6, 7, 8:
			var col: Color = UI.GATE_COLORS[tool - 6]
			draw_rect(r.grow(-3), Color(col, 0.2), true)
			draw_rect(r.grow(-3), col, false, 2.0)
		9, 10, 11:
			var col2: Color = UI.GATE_COLORS[tool - 9]
			for i in 3:
				draw_rect(Rect2(r.position + Vector2(4 + i * 9, 1), Vector2(5, s - 2)), col2, true)
