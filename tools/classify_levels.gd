extends SceneTree
## 重算候选关卡（录像不限长）并按元素分类，结果给 select_levels.py 用。
##   Godot --headless --path . --script res://tools/classify_levels.gd -- <分片> <分片数> <输出.json> <目录>...
## 元素：坑 pit / 闸门 gate / 多箱 multi（两个以上目标）/ 双回声 echo2
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var shard := int(a[0]); var count := int(a[1]); var out := a[2]
	var files: Array = []
	for i in range(3, a.size()):
		for f in DirAccess.get_files_at(a[i]):
			if f.ends_with(".json") and f != "chapters.json":
				files.append(a[i].path_join(f))
	files.sort()
	var gen := Generator.new()
	gen.max_states = 1500000
	var res: Array = []
	for i in files.size():
		if i % count != shard:
			continue
		var d = JSON.parse_string(FileAccess.get_file_as_string(files[i]))
		if not (d is Dictionary):
			continue
		var l := LevelData.from_dict(d)
		var b := Board.new(l)
		var an := gen.analyze(l)
		var el: Array = []
		if b.pits.size() > 0: el.append("pit")
		if b.gate_cells.size() > 0: el.append("gate")
		if b.goals.size() >= 2: el.append("multi")
		if l.echoes >= 2: el.append("echo2")
		var r := {"file": files[i], "id": l.id, "title": l.title, "title_en": l.title_en, "elements": el, "w": l.width, "h": l.height,
			"echoes": l.echoes, "ok": an.get("ok", false), "status": an.get("status", ""), "beats": an.get("beats", -1),
			"fewer": an.get("fewer", ""), "fewer_beats": an.get("fewer_beats", -1), "fewer_ok": an.get("fewer_ok", false),
			"coop": an.get("coop", 0), "jumps": an.get("jumps", 0), "ratio": an.get("echo_ratio", 0.0), "states": an.get("states", 0),
			"solution": an.get("solution", {}), "rows": d["rows"], "tutorial": l.tutorial}
		res.append(r)
	var fa := FileAccess.open(out, FileAccess.WRITE)
	fa.store_string(JSON.stringify(res, "\t"))
	fa.close()
	quit()
