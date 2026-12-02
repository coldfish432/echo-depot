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


func test_mutate_adds_missing_elements() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var src: LevelData = Levels.get_level("c1_03")
	var made := 0
	for i in 200:
		var target: Array = [["pit"], ["gate"], ["multi"], ["echo2"]][i % 4]
		var l := Generator.mutate(src, target, rng)
		if l == null:
			continue
		made += 1
		check(not Validator.has_errors(Validator.check(l)), "mutant is a valid level")
		eq(Generator.elements_of(l), target, "mutant has exactly the asked elements")
	check(made > 50, "most mutations are valid (%d/200)" % made)


func test_seeded_generation_keeps_size() -> void:
	var e: Dictionary = LevelLibrary.entries()[0]
	var pool := GenPool.new()
	pool.max_states = 20000
	var seeds := LevelLibrary.seeds_for(e["elements"], int(e["size"]))
	check(seeds.size() > 0, "library gives seeds")
	var r := pool.run(e["elements"], int(e["size"]), 4, 2, seeds)
	var l: LevelData = r["level"]
	eq(LevelLibrary.size_of(l), int(e["size"]), "generated at the asked size")
	check(LevelLibrary._same(Generator.elements_of(l), e["elements"]), "generated with the asked elements")
	check(Progress._solution_wins(l, l.solution), "generated level wins")


func test_route_first_generation() -> void:
	# 先有路线再有地图：出来的图一定照存的解法能通关、元素正确
	var g := Generator.new()
	g.max_states = 40000
	var rg := RouteGen.new(g)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var got := 0
	for i in 400:
		var r := rg.attempt(["gate"], 1, rng)
		if r.is_empty():
			continue
		var l: LevelData = r["level"]
		check(Progress._solution_wins(l, l.solution), "route level wins")
		eq(Generator.elements_of(l), ["gate"], "route level has the gate")
		eq(LevelLibrary.size_of(l), 1, "route level size")
		got += 1
		if got >= 3:
			break
	check(got >= 3, "route-first finds gate levels quickly (%d)" % got)


func test_route_plan_survives_carving() -> void:
	# 路线没进过的格子改成墙之后，同一套路线结果不变
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var rg := RouteGen.new(Generator.new())
	for i in 30:
		var room := LevelData.create_empty(8, 7)
		room.player = Vector2i(2, 2)
		room.boxes = [Vector2i(3, 3)]
		var plan := rg._random_plan(room, rng)
		var a := RouteGen.simulate(room, plan)
		var carved := room.duplicate_level()
		RouteGen._carve(carved, a["visited"])
		var b := RouteGen.simulate(carved, plan)
		eq(b["boxes_end"], a["boxes_end"], "same outcome after carving")
		eq(b["final"].size(), a["final"].size(), "same beat count after carving")


func test_repair_output_is_valid() -> void:
	# 定向修改：修出来的图要么不出，要么一定通过验证
	var g := Generator.new()
	g.max_states = 20000
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var tried := 0
	for i in 300:
		var spec := Generator.spec_for(["gate"], 1, rng)
		var l := Generator.random_candidate(rng, spec)
		if l == null or not g.evaluate(l, spec).is_empty():
			continue
		tried += 1
		var r := Repair.run(g, l, spec, rng, 2)
		if not r.is_empty():
			var m: LevelData = r["level"]
			check(m.verified and Progress._solution_wins(m, m.solution), "repaired level verified (was %s)" % g.last_reject)
		if tried >= 15:
			break
	check(tried > 0, "found rejected candidates to repair")


func test_exact_size_generation() -> void:
	# 编辑器"按当前尺寸生成"：正好是设定的尺寸，每一行、每一列都有可走的格子
	var pool := GenPool.new()
	pool.overrides = {"w": 5, "h": 5, "boxes": 1, "echoes": 1, "min_beats": 6, "min_coop": 1, "min_ratio": 0.4}
	pool.exact_size = Vector2i(7, 7)
	var r := pool.run(["gate"], -1, 3, 2)
	var l: LevelData = r["level"]
	eq(Vector2i(l.width, l.height), Vector2i(7, 7), "exact size")
	for x in range(1, 6):
		check(Generator._line_open(l, Vector2i(x, -1)), "column %d used" % x)
	for y in range(1, 6):
		check(Generator._line_open(l, Vector2i(-1, y)), "row %d used" % y)
	check(Progress._solution_wins(l, l.solution), "exact-size level wins")


func test_live_generation() -> void:
	var r := GenPool.new().run([], 0, 3, 2)
	check(r.has("level"), "live generation finds a small plain level")
	var l: LevelData = r["level"]
	check(l.verified and Progress._solution_wins(l, l.solution), "generated level verified")
	check(Generator.elements_of(l).is_empty(), "no elements asked, none used")
