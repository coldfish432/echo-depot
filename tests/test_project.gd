extends TestCase
## 工程完整性：每个脚本都能编译；内置关卡全部合法、可解、解法可回放、最少拍数与记录一致。


static func _all_files(dir: String, ext: String, out: Array) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(ext):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if d.begins_with(".") or FileAccess.file_exists(dir.path_join(d).path_join(".gdignore")):
			continue
		_all_files(dir.path_join(d), ext, out)


func test_all_scripts_compile() -> void:
	var files: Array = []
	_all_files("res://", ".gd", files)
	check(files.size() > 20, "found scripts")
	for f in files:
		if f.begins_with("res://tests/run_tests") or f.begins_with("res://tools/"):
			continue
		var s: GDScript = load(f)
		check(s != null and s.can_instantiate(), "compile error in " + f)


func test_builtin_levels_valid_and_solved() -> void:
	var f := FileAccess.open("res://levels/chapters.json", FileAccess.READ)
	if not check(f != null, "chapters.json missing"):
		return
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	var ids := {}
	var count := 0
	for ch in d["chapters"]:
		for file in ch["levels"]:
			var lf := FileAccess.open("res://levels/" + file, FileAccess.READ)
			if not check(lf != null, "missing " + file):
				continue
			var l := LevelData.from_json(lf.get_as_text())
			count += 1
			check(not ids.has(l.id), "duplicate id " + l.id)
			ids[l.id] = true
			check(not Validator.has_errors(Validator.check(l)), "invalid level " + l.id)
			check(l.verified and l.par > 0, "unverified " + l.id)
			# 存的解法回放必须通关，拍数等于 par
			var sol := l.solution
			if not check(sol.has("player"), "no solution " + l.id):
				continue
			var b := Board.new(l)
			var s := run(b, sol["player"], sol.get("tapes", []))
			check(Rules.is_won(b, s), "stored solution does not win " + l.id)
			eq(s[Rules.T], l.par, "par matches stored solution " + l.id)
	check(count > 0, "has levels")


func test_builtin_levels_need_every_echo_and_par_is_optimal() -> void:
	for ch in _chapters():
		for file in ch["levels"]:
			var l := LevelData.from_json(FileAccess.get_file_as_string("res://levels/" + file))
			var b := Board.new(l)
			var full := Solver.new().solve(b)
			eq(full["status"], "solved", l.id)
			if full["status"] == "solved":
				eq(full["beats"], l.par, "par is optimal " + l.id)
			if l.echoes > 0:
				var fewer := Solver.new().solve(b, {"echoes": l.echoes - 1})
				# 少一个回声要么无解，要么拿不到三星（最少拍数必须用上所有回声）
				var ok: bool = fewer["status"] == "unsolvable" or (fewer["status"] == "solved" and int(fewer["beats"]) > l.par)
				check(ok, "every echo is needed for the optimal solution " + l.id)


func _chapters() -> Array:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/chapters.json"))
	return d["chapters"]
