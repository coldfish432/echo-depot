extends TestCase
## 教学关：引导进度、走偏判定、倒带一步、残影推演（含箱子落点）。


func _tutorial() -> LevelData:
	return LevelData.from_json(FileAccess.get_file_as_string("res://levels/c1_01.json"))


func test_first_level_is_tutorial() -> void:
	var l := _tutorial()
	check(l.tutorial, "c1_01 is the tutorial")
	check(str(l.solution["player"]).contains("W"), "teaches waiting with Space")
	check((l.solution["tapes"][0] as String).length() < l.tape, "tape has room so the player must press Tab")


func test_guide_follows_solution_to_the_end() -> void:
	var l := _tutorial()
	var s := PlaySession.new(l)
	var g := TutorialGuide.new(l)
	var steps := 0
	while not s.won and steps < 50:
		var op := g.next_op(s)
		if not check(not op.is_empty(), "guide has a next step at %d" % steps):
			return
		if op["op"] == TutorialGuide.Op.REWIND:
			check(s.phase == PlaySession.Phase.RECORD, "rewind asked while recording")
			s.rewind()
		else:
			s.apply(op["action"])
		check(not g.progress(s)["off"], "stays on track")
		steps += 1
	check(s.won, "following the guide wins")
	eq(g.progress(s)["index"], g.ops.size(), "guide finished")
	check(g.next_op(s).is_empty())


func test_off_track_and_undo_recovers() -> void:
	var l := _tutorial()
	var s := PlaySession.new(l)
	var g := TutorialGuide.new(l)
	var first: int = g.next_op(s)["action"]
	var wrong := Rules.U if first != Rules.U else Rules.D
	s.apply(wrong)
	check(g.progress(s)["off"], "wrong key is off track")
	s.undo()
	check(not g.progress(s)["off"], "undo is back on track")
	eq(g.next_op(s)["action"], first)


func test_ghosts_show_future_positions_and_box_moves() -> void:
	var l := _tutorial()
	var s := PlaySession.new(l)
	var g := TutorialGuide.new(l)
	var gh := g.ghosts(s, 3)
	eq(gh.size(), 3, "three afterimages ahead")
	# 一直走到会推箱子的那一步，残影要带上箱子落点
	var found_push := false
	var guard := 0
	while not s.won and guard < 40:
		guard += 1
		var next := g.ghosts(s, 1)
		if not next.is_empty() and not (next[0]["boxes"] as Array).is_empty():
			found_push = true
			break
		var op := g.next_op(s)
		if op["op"] == TutorialGuide.Op.REWIND:
			s.rewind()
		else:
			s.apply(op["action"])
	check(found_push, "some afterimage shows where a crate will go")
	# 残影不跨倒带
	var s2 := PlaySession.new(l)
	var tape: String = l.solution["tapes"][0]
	for a in LevelData.actions_from_string(tape):
		s2.apply(a)
	eq(g.ghosts(s2).size(), 0, "no afterimages when the next step is rewinding")
