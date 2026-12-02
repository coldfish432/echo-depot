extends Node
## 关卡库：内置章节（res://levels）和玩家自制关卡（user://levels）。负责解锁规则。

signal custom_changed

const CHAPTERS_PATH := "res://levels/chapters.json"
## 每章通关这么多关即可进入下一章
const CHAPTER_UNLOCK := 5

var custom_dir := "user://levels"
## [{ "id", "title", "title_en", "levels": [LevelData] }]
var chapters: Array = []
var _by_id: Dictionary = {}


func _ready() -> void:
	load_builtin()
	Progress.sync_with_levels(_by_id)
	DirAccess.make_dir_recursive_absolute(custom_dir)


func load_builtin() -> void:
	chapters = []
	_by_id = {}
	var f := FileAccess.open(CHAPTERS_PATH, FileAccess.READ)
	if f == null:
		push_error("missing " + CHAPTERS_PATH)
		return
	var d = JSON.parse_string(f.get_as_text())
	for ch in d.get("chapters", []):
		var entry := {"id": ch["id"], "title": ch.get("title", ""), "title_en": ch.get("title_en", ""), "challenge": bool(ch.get("challenge", false)), "levels": []}
		for file in ch.get("levels", []):
			var lf := FileAccess.open("res://levels/" + str(file), FileAccess.READ)
			if lf == null:
				push_error("missing level " + str(file))
				continue
			var l := LevelData.from_json(lf.get_as_text())
			if l == null:
				push_error("bad level " + str(file))
				continue
			entry["levels"].append(l)
			_by_id[l.id] = l
		chapters.append(entry)


func get_level(id: String) -> LevelData:
	return _by_id.get(id)


func chapter_title(ch: Dictionary) -> String:
	if Settings.is_english() and str(ch.get("title_en", "")) != "":
		return ch["title_en"]
	return ch["title"]


func chapter_index_of(id: String) -> int:
	for i in chapters.size():
		for l in chapters[i]["levels"]:
			if l.id == id:
				return i
	return -1


func chapter_done_count(i: int) -> int:
	var k := 0
	for l in chapters[i]["levels"]:
		if Progress.is_done(l.id):
			k += 1
	return k


func chapter_stars(i: int) -> int:
	var k := 0
	for l in chapters[i]["levels"]:
		k += Progress.stars(l.id)
	return k


## 挑战章一开始就全部开放（章节和关卡都不锁）
func is_chapter_unlocked(i: int) -> bool:
	if i <= 0 or chapters[i].get("challenge", false):
		return true
	var prev: Array = chapters[i - 1]["levels"]
	return chapter_done_count(i - 1) >= mini(CHAPTER_UNLOCK, prev.size())


## 章节已解锁，且关号 ≤ 本章已通关数 + 1（总有两关可选，卡住一关可以先跳过）；挑战章不锁
func is_level_unlocked(id: String) -> bool:
	var ci := chapter_index_of(id)
	if ci < 0:
		return true
	if not is_chapter_unlocked(ci):
		return false
	if chapters[ci].get("challenge", false):
		return true
	var ls: Array = chapters[ci]["levels"]
	var done := chapter_done_count(ci)
	for i in ls.size():
		if ls[i].id == id:
			return i <= done + 1 or Progress.is_done(id)
	return false


func next_level(id: String) -> LevelData:
	var ci := chapter_index_of(id)
	if ci < 0:
		return null
	var ls: Array = chapters[ci]["levels"]
	for i in ls.size():
		if ls[i].id == id:
			if i + 1 < ls.size():
				return ls[i + 1]
			if ci + 1 < chapters.size() and is_chapter_unlocked(ci + 1):
				return chapters[ci + 1]["levels"][0]
			return null
	return null


## "继续"：最近玩过且未通关的关；否则第一个已解锁未通关的关
func continue_level() -> LevelData:
	var last := get_level(Progress.last_level)
	if last != null and not Progress.is_done(last.id) and is_level_unlocked(last.id):
		return last
	for ch in chapters:
		for l in ch["levels"]:
			if not Progress.is_done(l.id) and is_level_unlocked(l.id):
				return l
	return last


func total_levels() -> int:
	return _by_id.size()


func total_done() -> int:
	var k := 0
	for id in _by_id:
		if Progress.is_done(id):
			k += 1
	return k


# ---------------------------------------------------------------- 自制关卡

func list_custom() -> Array:
	var out: Array = []
	var dir := DirAccess.open(custom_dir)
	if dir == null:
		return out
	for f in dir.get_files():
		if not f.ends_with(".json"):
			continue
		var fa := FileAccess.open(custom_dir.path_join(f), FileAccess.READ)
		if fa == null:
			continue
		var l := LevelData.from_json(fa.get_as_text())
		if l == null:
			continue
		l.id = f.get_basename()
		out.append({"level": l, "modified": FileAccess.get_modified_time(custom_dir.path_join(f))})
	out.sort_custom(func(a, b): return a["modified"] > b["modified"])
	var levels: Array = []
	for e in out:
		levels.append(e["level"])
	return levels


func new_custom_id() -> String:
	var base := "lv_%d" % Time.get_unix_time_from_system()
	var id := base
	var k := 1
	while FileAccess.file_exists(custom_dir.path_join(id + ".json")):
		id = "%s_%d" % [base, k]
		k += 1
	return id


func save_custom(l: LevelData) -> void:
	if l.id == "" or not l.id.begins_with("lv_"):
		l.id = new_custom_id()
	var p := custom_dir.path_join(l.id + ".json")
	var tmp := p + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("cannot save level")
		return
	f.store_string(l.to_json())
	f.close()
	var dir := DirAccess.open(custom_dir)
	if FileAccess.file_exists(p):
		dir.remove(p.get_file())
	dir.rename(tmp.get_file(), p.get_file())
	custom_changed.emit()


func delete_custom(id: String) -> void:
	var p := custom_dir.path_join(id + ".json")
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
	custom_changed.emit()


func is_custom(l: LevelData) -> bool:
	return l != null and l.id.begins_with("lv_")
