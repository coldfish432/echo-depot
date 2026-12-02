extends Node
## 画面切换：所有画面都是 Control，用脚本创建；切换时淡入淡出。

const SCREENS := {
	"title": "res://ui/title_screen.gd",
	"chapters": "res://ui/chapter_screen.gd",
	"levels": "res://ui/level_select.gd",
	"game": "res://ui/game_screen.gd",
	"custom": "res://ui/custom_levels.gd",
	"editor": "res://editor/editor_screen.gd",
	"settings": "res://ui/settings_screen.gd",
}

var root: Control
var current: Control
var current_name := ""
var _fade: ColorRect
var _layer: CanvasLayer
var _busy := false
var _history: Array = []
var _pending: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 100
	add_child(_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.04, 0.05, 0.07, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_fade)


func attach(r: Control) -> void:
	root = r


## params 会传给画面的 setup(params)
func goto(name: String, params: Dictionary = {}, remember := true) -> void:
	if root == null:
		return
	if _busy:
		# 切换动画进行中：记下最新的请求，结束后再执行
		_pending = [name, params, remember]
		return
	_busy = true
	if remember and current_name != "" and current_name != name:
		_history.append({"name": current_name, "params": current.get_meta("params", {}) if current else {}})
		if _history.size() > 16:
			_history.pop_front()
	var dur := 0.14 if Settings.anim_scale() > 0.0 else 0.0
	if current != null and dur > 0.0:
		_fade.mouse_filter = Control.MOUSE_FILTER_STOP
		var tw := create_tween()
		tw.tween_property(_fade, "color:a", 1.0, dur)
		await tw.finished
	if current != null:
		current.queue_free()
		current = null
	var script: GDScript = load(SCREENS[name])
	var scr: Control = script.new()
	scr.set_meta("params", params)
	scr.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(scr)
	if scr.has_method("setup"):
		scr.setup(params)
	current = scr
	current_name = name
	if dur > 0.0:
		var tw2 := create_tween()
		tw2.tween_property(_fade, "color:a", 0.0, dur)
		await tw2.finished
	_fade.color.a = 0.0
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false
	if not _pending.is_empty():
		var p: Array = _pending
		_pending = []
		goto(p[0], p[1], p[2])


func back(fallback := "title") -> void:
	if _history.is_empty():
		goto(fallback, {}, false)
		return
	var h: Dictionary = _history.pop_back()
	goto(h["name"], h["params"], false)


func clear_history() -> void:
	_history.clear()
