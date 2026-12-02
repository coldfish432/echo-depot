extends TestCase
## 自动生成：关卡库每张都能照存的最优解通关、元素和大小标得对；旋转/翻转后仍然成立；现场生成能出图。


func test_library_entries_win() -> void:
	var entries := LevelLibrary.entries()
	check(entries.size() > 0, "library loaded")
	var buckets := {}
	for e in entries:
		var l := LevelLibrary.to_level(e)
		check(Progress._solution_wins(l, l.solution), "library level wins: %s" % "/".join(e["rows"]))
		eq(LevelData.actions_from_string(str(l.solution["player"])).size(), l.par, "par is the final beat count")
		var el := Generator.elements_of(l)
		check(LevelLibrary._same(el, e["elements"]), "elements labelled right")
		eq(LevelLibrary.size_of(l), int(e["size"]), "size labelled right")
		buckets["+".join(e["elements"]) + str(e["size"])] = true
	check(buckets.size() >= 20, "library covers many element/size buckets (%d)" % buckets.size())


func test_transform_keeps_solution() -> void:
	for id in ["c2_02", "c3_04", "c5_03", "c6_01"]:
		var l: LevelData = Levels.get_level(id)
		var key := LevelLibrary.canonical_key(l)
		for rot in 4:
			for flip in [false, true]:
				var t := l.transformed(rot, flip)
				check(Progress._solution_wins(t, t.solution), "%s rot=%d flip=%s still wins" % [id, rot, flip])
				eq(LevelLibrary.canonical_key(t), key, "canonical key ignores rotation")


func test_pick_skips_owned() -> void:
	var e: Dictionary = LevelLibrary.entries()[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var all := LevelLibrary.matching(e["elements"], int(e["size"]))
	var have := {}
	for x in all:
		have[LevelLibrary.canonical_key(LevelLibrary.to_level(x))] = true
	eq(LevelLibrary.pick(e["elements"], int(e["size"]), rng, have), null, "nothing left when all are owned")
	var l := LevelLibrary.pick(e["elements"], int(e["size"]), rng)
	check(l != null and Progress._solution_wins(l, l.solution), "picked level wins")


func test_live_generation() -> void:
	var r := GenPool.new().run([], 0, 3, 2)
	check(r.has("level"), "live generation finds a small plain level")
	var l: LevelData = r["level"]
	check(l.verified and Progress._solution_wins(l, l.solution), "generated level verified")
	check(Generator.elements_of(l).is_empty(), "no elements asked, none used")
