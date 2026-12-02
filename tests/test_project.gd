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
			# 走真实的录制流程（录制时跳坑会自动倒带），证明录像录得出来
			var ps := PlaySession.new(l)
			var tapes: Array = []
			for t in sol.get("tapes", []):
				tapes.append(LevelData.actions_from_string(t))
			for k in tapes.size():
				for a in tapes[k]:
					ps.apply(a)
				if ps.phase == PlaySession.Phase.RECORD and ps.recording == k + 1:
					ps.rewind()
				check(LevelData.actions_to_string(ps.tapes[k]) == LevelData.actions_to_string(tapes[k]), "tape %d records as stored %s" % [k + 1, l.id])
			for a in LevelData.actions_from_string(sol["player"]):
				ps.apply(a)
			check(ps.won, "stored solution does not win " + l.id)
			eq(ps.beats(), l.par, "par matches stored solution " + l.id)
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


## 关卡用到的元素：坑 / 闸门 / 多箱（两个以上目标）/ 双回声
static func elements(l: LevelData) -> Array:
	var b := Board.new(l)
	var out: Array = []
	if b.pits.size() > 0:
		out.append("pit")
	if b.gate_cells.size() > 0:
		out.append("gate")
	if b.goals.size() >= 2:
		out.append("multi")
	if l.echoes >= 2:
		out.append("echo2")
	return out


## 章节顺序：昨日之我 → 塌陷区（坑）→ 闸门 → 搬运队（多箱）→ 双重回声 → 挑战。
## 前五章每关最多两种元素，元素不能早于它的章节出现；第六章每关三种以上元素。
func test_each_chapter_starts_with_a_tutorial() -> void:
	# 第 1–5 章的第一关是教学关，教本章的新内容；引导提示的步骤号都在操作序列里
	const NEW := ["", "pit", "gate", "multi", "echo2"]
	const GameScreen := preload("res://ui/game_screen.gd")
	var chs := _chapters()
	for ci in 5:
		var first: String = (chs[ci]["levels"] as Array)[0]
		var l := LevelData.from_json(FileAccess.get_file_as_string("res://levels/" + first))
		check(l.tutorial, "chapter %d starts with a tutorial (%s)" % [ci + 1, l.id])
		if NEW[ci] != "":
			check(NEW[ci] in elements(l), "%s teaches %s" % [l.id, NEW[ci]])
			check(GameScreen.TEACH.has(l.id), "%s has step prompts" % l.id)
			check(GameScreen.ELEMENT_CARDS.has(l.id), "%s explains its element in words" % l.id)
		var g := TutorialGuide.new(l)
		# 照引导一步步做，能通关、不会走偏
		var s := PlaySession.new(l)
		for i in 200:
			var op := g.next_op(s)
			if op.is_empty():
				break
			if op["op"] == TutorialGuide.Op.REWIND:
				s.rewind()
			else:
				s.apply(op["action"])
		check(s.won, "%s: following the guide wins" % l.id)
		for k in GameScreen.TEACH.get(l.id, {}):
			check(int(k) < g.ops.size(), "%s prompt step %d exists" % [l.id, k])
	for ci in range(5, chs.size()):
		for file in chs[ci]["levels"]:
			check(not LevelData.from_json(FileAccess.get_file_as_string("res://levels/" + file)).tutorial, "no tutorial in the challenge chapter")


func test_chapter_element_rules() -> void:
	const INTRO := {"pit": 1, "gate": 2, "multi": 3, "echo2": 4}
	var chs := _chapters()
	eq(chs.size(), 6, "six chapters")
	for ci in chs.size():
		var ch: Dictionary = chs[ci]
		var any_new := false
		for file in ch["levels"]:
			var l := LevelData.from_json(FileAccess.get_file_as_string("res://levels/" + file))
			var el := elements(l)
			if ci < 5:
				check(el.size() <= 2, "%s: at most two elements, got %s" % [l.id, str(el)])
				for e in el:
					check(INTRO[e] <= ci, "%s: %s appears before its chapter" % [l.id, e])
					if INTRO[e] == ci:
						any_new = true
			else:
				check(el.size() >= 3, "%s: challenge needs three or more elements, got %s" % [l.id, str(el)])
		if ci >= 1 and ci < 5:
			check(any_new, "chapter %d uses its new element" % (ci + 1))
	check(bool(chs[5].get("challenge", false)), "chapter 6 is the challenge")
	check((chs[5]["levels"] as Array).size() > (chs[4]["levels"] as Array).size(), "challenge has more levels")
