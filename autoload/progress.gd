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


## 记录一次通关。返回 {"stars", "new_best", "first"}。map：关卡的地图指纹（LevelData.map_key）
func record_win(id: String, beats: int, par: int, used_hint: bool, solution: Dictionary, map := "") -> Dictionary:
	var e := entry(id).duplicate()
	if map != "":
		e["map"] = map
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


## 关卡改过之后，旧记录（通关、星级、最佳解法）对不上新地图：作废。
## 有指纹的按指纹比；没有指纹的旧存档，把存的解法按现在的规则走一遍，能通关就补上指纹。
## levels_by_id: id -> LevelData（内置关卡）。返回作废了几关。
func sync_with_levels(levels_by_id: Dictionary) -> int:
	var dropped := 0
	var changed := false
	for id in levels.keys():
		var l: LevelData = levels_by_id.get(id)
		if l == null:
			continue
		var e: Dictionary = levels[id]
		var key := l.map_key()
		if e.has("map"):
			if str(e["map"]) != key:
				levels.erase(id)
				dropped += 1
				changed = true
			continue
		if _solution_wins(l, e.get("solution", {})):
			e["map"] = key
		else:
			levels.erase(id)
			dropped += 1
		changed = true
	if changed:
		save()
	return dropped


static func _solution_wins(l: LevelData, sol) -> bool:
	if not (sol is Dictionary) or not sol.has("player"):
		return false
	var s := PlaySession.new(l)
	var tapes: Array = []
	for t in sol.get("tapes", []):
		tapes.append(LevelData.actions_from_string(str(t)))
	if tapes.size() != l.echoes:
		return false
	for k in tapes.size():
		for a in tapes[k]:
			s.apply(a)
		if s.phase == PlaySession.Phase.RECORD and s.recording == k + 1:
			s.rewind()
	for a in LevelData.actions_from_string(str(sol["player"])):
		s.apply(a)
	return s.won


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
