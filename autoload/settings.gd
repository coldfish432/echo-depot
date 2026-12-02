extends Node
## 设置：读写 user://settings.cfg，应用音量/窗口/语言，注册按键。

signal settings_changed

const PATH := "user://settings.cfg"
const EnStrings := preload("res://i18n/en.gd")

enum AnimSpeed { NORMAL, FAST, OFF }

var music_volume := 0.6
var sfx_volume := 0.8
var fullscreen := false
var anim_speed: int = AnimSpeed.NORMAL
var rewind_fx := true
var dead_hint := true
var key_repeat := true
var locale := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	_setup_translations()
	_setup_input()
	load_settings()
	apply()


func _setup_buses() -> void:
	for bus in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")


func _setup_translations() -> void:
	var t := Translation.new()
	t.locale = "en"
	for k in EnStrings.TABLE:
		t.add_message(k, EnStrings.TABLE[k])
	TranslationServer.add_translation(t)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		locale = "en" if not OS.get_locale_language().begins_with("zh") else "zh"
		return
	music_volume = clampf(float(cfg.get_value("audio", "music", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx", sfx_volume)), 0.0, 1.0)
	fullscreen = bool(cfg.get_value("video", "fullscreen", fullscreen))
	anim_speed = clampi(int(cfg.get_value("game", "anim_speed", anim_speed)), 0, 2)
	rewind_fx = bool(cfg.get_value("game", "rewind_fx", rewind_fx))
	dead_hint = bool(cfg.get_value("game", "dead_hint", dead_hint))
	key_repeat = bool(cfg.get_value("game", "key_repeat", key_repeat))
	locale = str(cfg.get_value("game", "locale", "zh"))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("game", "anim_speed", anim_speed)
	cfg.set_value("game", "rewind_fx", rewind_fx)
	cfg.set_value("game", "dead_hint", dead_hint)
	cfg.set_value("game", "key_repeat", key_repeat)
	cfg.set_value("game", "locale", locale)
	cfg.save(PATH)


func apply() -> void:
	_set_bus("Music", music_volume)
	_set_bus("SFX", sfx_volume)
	TranslationServer.set_locale(locale if locale != "" else "zh")
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want and not (want == DisplayServer.WINDOW_MODE_WINDOWED and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MAXIMIZED):
			DisplayServer.window_set_mode(want)
	settings_changed.emit()


func set_value(key: String, value) -> void:
	set(key, value)
	apply()
	save_settings()


func _set_bus(bus: String, v: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0:
		return
	AudioServer.set_bus_mute(i, v <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.001)))


## 动画时长倍率：正常 1，快 0.5，关 0
func anim_scale() -> float:
	match anim_speed:
		AnimSpeed.FAST: return 0.5
		AnimSpeed.OFF: return 0.0
	return 1.0


func is_english() -> bool:
	return TranslationServer.get_locale().begins_with("en")


# ---------------------------------------------------------------- 按键

func _key(code: Key, ctrl := false) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.ctrl_pressed = ctrl
	return e


func _joy(btn: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = btn
	return e


func _axis(axis: JoyAxis, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = v
	return e


func _setup_input() -> void:
	var map := {
		"move_up": [_key(KEY_UP), _key(KEY_W), _joy(JOY_BUTTON_DPAD_UP), _axis(JOY_AXIS_LEFT_Y, -1.0)],
		"move_down": [_key(KEY_DOWN), _key(KEY_S), _joy(JOY_BUTTON_DPAD_DOWN), _axis(JOY_AXIS_LEFT_Y, 1.0)],
		"move_left": [_key(KEY_LEFT), _key(KEY_A), _joy(JOY_BUTTON_DPAD_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)],
		"move_right": [_key(KEY_RIGHT), _key(KEY_D), _joy(JOY_BUTTON_DPAD_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)],
		"wait": [_key(KEY_SPACE), _key(KEY_PERIOD), _joy(JOY_BUTTON_A)],
		"rewind": [_key(KEY_TAB), _key(KEY_Q), _joy(JOY_BUTTON_Y)],
		"undo": [_key(KEY_Z), _key(KEY_Z, true), _key(KEY_BACKSPACE), _joy(JOY_BUTTON_LEFT_SHOULDER)],
		"redo": [_key(KEY_Y), _key(KEY_Y, true), _joy(JOY_BUTTON_RIGHT_SHOULDER)],
		"restart": [_key(KEY_R), _joy(JOY_BUTTON_BACK)],
		"hint": [_key(KEY_H)],
		"preview": [_key(KEY_SHIFT), _joy(JOY_BUTTON_X)],
		"pause": [_key(KEY_ESCAPE), _joy(JOY_BUTTON_START)],
	}
	for action in map:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.5)
		InputMap.action_erase_events(action)
		for ev in map[action]:
			InputMap.action_add_event(action, ev)
