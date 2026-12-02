extends TestCase
## 数据：关卡文本/JSON/分享码往返；存档读写、迁移、星级规则；解锁规则。

const ProgressScript := preload("res://autoload/progress.gd")


func test_rows_round_trip() -> void:
	var rows := ["#######", "#@$.a-#", "#-^*A-#", "#######"]
	var l := LevelData.from_rows(PackedStringArray(rows))
	eq(Array(l.to_rows()), rows)
	eq(l.boxes.size(), 2)
	eq(l.get_tile(Vector2i(3, 2)), LevelData.Tile.GOAL, "* is box on goal")


func test_json_round_trip() -> void:
	var l := level(["#####", "#@$.#", "#####"], 2)
	l.title = "测试"
	l.title_en = "Test"
	l.par = 3
	l.solution = {"player": "R", "tapes": ["W"]}
	var back := LevelData.from_json(l.to_json())
	eq(back.to_dict(), l.to_dict())


func test_share_code_round_trip_and_rejects_garbage() -> void:
	var l := level(["######", "#@$-.#", "#-a-A#", "######"], 2)
	l.title = "分享"
	var code := l.to_share_code()
	check(code.begins_with(LevelData.SHARE_PREFIX))
	var back := LevelData.from_share_code("  " + code + "\n")
	check(back != null, "decode")
	if back:
		eq(Array(back.to_rows()), Array(l.to_rows()))
		eq(back.title, "分享")
		eq(back.echoes, 2)
	check(LevelData.from_share_code("hello") == null, "garbage rejected")
	check(LevelData.from_share_code("ECHO1:AAAA") == null, "truncated rejected")


func test_stars_rule() -> void:
	eq(ProgressScript.stars_for(10, 10, false), 3)
	eq(ProgressScript.stars_for(13, 10, false), 2)
	eq(ProgressScript.stars_for(14, 10, false), 1)
	eq(ProgressScript.stars_for(10, 10, true), 2, "hint caps at 2")
	eq(ProgressScript.stars_for(5, -1, false), 1, "unknown par")


func test_progress_drops_records_of_changed_levels() -> void:
	var p = ProgressScript.new()
	p.path = "user://test_save_sync.json"
	if FileAccess.file_exists(p.path):
		DirAccess.remove_absolute(p.path)
	p.load_save()
	var l: LevelData = Levels.get_level("c1_02")
	var other: LevelData = Levels.get_level("c1_03")
	# 指纹对得上：保留；对不上（关卡改过）：作废
	p.record_win("c1_02", l.par, l.par, false, l.solution, l.map_key())
	p.record_win("c1_03", other.par, other.par, false, other.solution, "stale")
	# 没有指纹的旧记录：解法能通关就补指纹，不能就作废
	p.levels["c1_04"] = {"done": true, "stars": 3, "beats": 5, "solution": Levels.get_level("c1_04").solution}
	p.levels["c1_05"] = {"done": true, "stars": 3, "beats": 5, "solution": {"tapes": ["R"], "player": "L"}}
	var by_id := {}
	for id in ["c1_02", "c1_03", "c1_04", "c1_05"]:
		by_id[id] = Levels.get_level(id)
	eq(p.sync_with_levels(by_id), 2)
	check(p.is_done("c1_02"), "matching fingerprint kept")
	check(not p.is_done("c1_03"), "changed level dropped")
	check(p.is_done("c1_04") and p.entry("c1_04")["map"] == Levels.get_level("c1_04").map_key(), "old record verified and fingerprinted")
	check(not p.is_done("c1_05"), "old record with a losing solution dropped")
	DirAccess.remove_absolute(p.path)


func test_progress_save_load_and_migrate() -> void:
	var p = ProgressScript.new()
	p.path = "user://test_save.json"
	if FileAccess.file_exists(p.path):
		DirAccess.remove_absolute(p.path)
	p.load_save()
	var r: Dictionary = p.record_win("c1_01", 12, 10, false, {"player": "R"})
	check(r["first"], "first clear")
	eq(r["stars"], 2)
	r = p.record_win("c1_01", 10, 10, false, {"player": "L"})
	check(r["new_best"], "new best")
	r = p.record_win("c1_01", 15, 10, false, {"player": "U"})
	check(not r["new_best"], "worse run is not a record")
	p.mark_tip("move")
	var q = ProgressScript.new()
	q.path = p.path
	q.load_save()
	eq(q.best_beats("c1_01"), 10)
	eq(q.stars("c1_01"), 3)
	eq(q.entry("c1_01")["solution"]["player"], "L", "best solution kept")
	check(q.tip_seen("move"))
	check(not FileAccess.file_exists(p.path + ".tmp"), "temp file renamed away")
	# 旧格式（v0）迁移
	var f := FileAccess.open(p.path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"levels": {"x": {"done": true, "best": 7, "stars": 1}}}))
	f.close()
	q.load_save()
	eq(q.best_beats("x"), 7, "v0 'best' migrated to 'beats'")
	# 损坏的存档不崩溃，并留备份
	f = FileAccess.open(p.path, FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	q.load_save()
	eq(q.levels.size(), 0)
	check(FileAccess.file_exists(p.path + ".bad"), "corrupt save backed up")
	DirAccess.remove_absolute(p.path)
	DirAccess.remove_absolute(p.path + ".bad")
	p.free()
	q.free()
