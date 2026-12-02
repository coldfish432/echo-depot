extends Control
## 入口：挂载画面切换根节点，进入标题画面。


func _ready() -> void:
	theme = UI.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	get_window().min_size = Vector2i(1024, 600)
	Nav.attach(self)
	Nav.goto("title", {}, false)


func _exit_tree() -> void:
	theme = null
	UI.release()
