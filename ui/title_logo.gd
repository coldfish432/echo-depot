class_name TitleLogo
extends Control
## 标题字：主字 + 两层延迟的"回声"残影。

var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var zh := TranslationServer.get_locale().begins_with("zh")
	var title := "回声仓库" if zh else "ECHO DEPOT"
	var sub := "ECHO DEPOT" if zh else "回声仓库"
	var f := UI.font(800)
	var fs := 128 if zh else 112
	var base := Vector2(0, fs * 1.0)
	var off1 := Vector2(10 + 4 * sin(_t * 1.3), -6 + 2 * cos(_t * 1.1))
	var off2 := Vector2(20 + 6 * sin(_t * 1.1 + 1.0), -12 + 3 * cos(_t * 0.9 + 0.5))
	draw_string(f, base + off2, title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(UI.ECHO2, 0.22))
	draw_string(f, base + off1, title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(UI.ECHO1, 0.35))
	draw_string(f, base, title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UI.TEXT)
	var w := f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_rect(Rect2(Vector2(4, base.y + 44), Vector2(w * 0.34, 6)), UI.PLAYER, true)
	draw_string(UI.font(700), Vector2(w * 0.34 + 24, base.y + 58), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, UI.DIM)
