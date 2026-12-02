extends Node
## 存档：每关通关状态、最少拍数、星级、最佳解法；已看过的提示；最近玩的关。
## 写入先写临时文件再改名，避免写到一半损坏。带版本号，读旧版本时迁移。

signal progress_changed

const VERSION := 1
var path := "user://save.json"

var levels: Dictionary = {}
var seen_tips: Dictionary = {}
var last_level := ""


func _ready() -> void:
	load_save()


func load_save() -> void:
	levels = {}
	seen_tips = {}
	last_level = ""
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary):
		push_warning("save file unreadable, keeping a backup")
		DirAccess.copy_absolute(path, path + ".bad")
		return
	d = _migrate(d)
	var lv = d.get("levels", {})
	levels = lv if lv is Dictionary else {}
	var tips = d.get("seen_tips", [])
	if tips is Array:
		for t in tips:
			seen_tips[str(t)] = true
	last_level = str(d.get("last_level", ""))


func _migrate(d: Dictionary) -> Dictionary:
	var v := int(d.get("version", 0))
	if v < 1:
		# v0（开发期格式）："stars" 存在 "best" 里
		for id in d.get("levels", {}):
			var e: Dictionary = d["levels"][id]
			if e.has("best") and not e.has("beats"):
				e["beats"] = e["best"]
		d["version"] = 1
	return d


func save() -> void:
	var d := {
		"version": VERSION,
		"levels": levels,
		"seen_tips": seen_tips.keys(),
		"last_level": last_level,
	}
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("cannot write save: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify(d, "\t"))
	f.close()
	var dir := DirAccess.open(path.get_base_dir())
	if FileAccess.file_exists(path):
		dir.remove(path.get_file())
	dir.rename(tmp.get_file(), path.get_file())
	progress_changed.emit()


func entry(id: String) -> Dictionary:
	return levels.get(id, {})


func is_done(id: String) -> bool:
	return bool(entry(id).get("done", false))


func stars(id: String) -> int:
	return int(entry(id).get("stars", 0))


func best_beats(id: String) -> int:
	return int(entry(id).get("beats", -1))


static func stars_for(beats: int, par: int, used_hint: bool) -> int:
	var s := 1
	if par > 0:
		if beats <= par:
			s = 3
		elif float(beats) <= float(par) * 1.3:
			s = 2
	if used_hint:
		s = mini(s, 2)
	return s


## 记录一次通关。返回 {"stars", "new_best", "first"}
func record_win(id: String, beats: int, par: int, used_hint: bool, solution: Dictionary) -> Dictionary:
	var e := entry(id).duplicate()
	var first := not bool(e.get("done", false))
	var st := stars_for(beats, par, used_hint)
	var old := int(e.get("beats", -1))
	var new_best := old < 0 or beats < old
	e["done"] = true
	e["stars"] = maxi(int(e.get("stars", 0)), st)
	if new_best:
		e["beats"] = beats
		e["solution"] = solution
	levels[id] = e
	save()
	return {"stars": st, "new_best": new_best and not first, "first": first}


func mark_played(id: String) -> void:
	if last_level != id:
		last_level = id
		save()


func tip_seen(key: String) -> bool:
	return seen_tips.has(key)


func mark_tip(key: String) -> void:
	if not seen_tips.has(key):
		seen_tips[key] = true
		save()


func reset_all() -> void:
	levels = {}
	seen_tips = {}
	last_level = ""
	save()
