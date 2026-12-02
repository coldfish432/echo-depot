extends TestCase
## 求解器测试：与 JS 原型逐关比对；解法回放；固定开头；双回声；性能。

const TWO_ECHO_ROWS := [
	"#########",
	"#a--@--a#",
	"####A####",
	"####-####",
	"###-$-###",
	"###-.-###",
	"#########",
]


func _replay_ok(b: Board, res: Dictionary) -> bool:
	var tapes: Array = []
	for t in res["tapes"]:
		tapes.append(LevelData.actions_to_string(t))
	var s := run(b, LevelData.actions_to_string(res["player"]), tapes)
	return Rules.is_won(b, s)


## 解法里有没有回声跳坑（JS 参考数据是在加这条规则之前算的）
func _uses_jump(b: Board, res: Dictionary) -> bool:
	var tapes: Array = res["tapes"]
	var player: PackedInt32Array = res["player"]
	var s := Rules.make_initial(b, 1 + tapes.size())
	for i in player.size():
		var acts := PackedInt32Array([player[i]])
		for tp in tapes:
			acts.append(tp[i] if i < (tp as PackedInt32Array).size() else Rules.W)
		var ev: Array = []
		s = Rules.beat(b, s, acts, ev)
		for e in ev:
			if e["kind"] == "jump":
				return true
	return false


func test_classic_sokoban_optimal() -> void:
	var b := Board.new(level([
		"######",
		"#@---#",
		"#-$$-#",
		"#-..-#",
		"######"], 0))
	var r := Solver.new().solve(b)
	eq(r["status"], "solved")
	eq(r["beats"], 5, "optimal moves")
	check(_replay_ok(b, r), "classic solution replays to a win")


func test_unsolvable_is_proven() -> void:
	var l := level(["######", "#@-$.#", "#-####", "######"], 0)
	var r := Solver.new().solve(Board.new(l))
	eq(r["status"], "solved")
	l = level(["#####", "#$--#", "#-@.#", "#####"], 0)
	r = Solver.new().solve(Board.new(l))
	eq(r["status"], "unsolvable", "box in corner")


func test_matches_js_reference() -> void:
	var f := FileAccess.open("res://tests/fixtures/js_reference.json", FileAccess.READ)
	if not check(f != null, "fixture missing"):
		return
	var data: Array = JSON.parse_string(f.get_as_text())
	var mismatches := 0
	var jumps := 0
	for item in data:
		# 参考数据是按固定录像长度算的，这里传同样的上限做对照
		var l := level(item["rows"], 1)
		var b := Board.new(l)
		var solo := Solver.new().solve(b, {"echoes": 0})
		var echo := Solver.new().solve(b, {"tape": int(item["tape"])})
		var solo_ok: bool = solo["status"] == "solved"
		var beats: int = echo["beats"] if echo["status"] == "solved" else -1
		if echo["status"] == "solved" and beats != int(item["echo_beats"]) and _uses_jump(b, echo):
			# 回声跳坑是后加的规则：只允许它让解法更短或变得可解
			jumps += 1
			check(int(item["echo_beats"]) < 0 or beats < int(item["echo_beats"]), "jump only helps " + str(item["rows"]))
		elif solo_ok != bool(item["solo"]) or beats != int(item["echo_beats"]):
			mismatches += 1
			failures.append("%s %s: solo %s/%s beats %d/%d" % [item["tag"], str(item["rows"]), solo_ok, item["solo"], beats, item["echo_beats"]])
		elif echo["status"] == "solved" and not _replay_ok(b, echo):
			failures.append("replay failed " + str(item["rows"]))
		check(echo["status"] != "limit", "search limit hit")
	print("       js reference: %d levels, %d mismatches, %d differ only by echo jumps" % [data.size(), mismatches, jumps])


func test_echo_jump_bridges_a_pit() -> void:
	# 玩家过不去坑，只能让回声跳下去垫路
	var b := Board.new(level(["#######", "#@^$-.#", "#######"], 1))
	eq(Solver.new().solve(b, {"echoes": 0})["status"], "unsolvable", "no way across alone")
	var r := Solver.new().solve(b)
	eq(r["status"], "solved")
	eq(r["beats"], 4, "wait while the echo jumps, then cross and push twice")
	check(_replay_ok(b, r), "replays")


func test_two_echoes_required() -> void:
	var l := level(TWO_ECHO_ROWS, 2)
	var b := Board.new(l)
	eq(Solver.new().solve(b, {"echoes": 1})["status"], "unsolvable", "one echo is not enough")
	var r := Solver.new().solve(b)
	eq(r["status"], "solved")
	eq(r["beats"], 5, "tapes are unlimited")
	eq(Solver.new().solve(b, {"tape": 4})["beats"], 6, "optional tape cap still works")
	check(_replay_ok(b, r), "two-echo solution replays")


func test_fixed_tape_prefix() -> void:
	var l := level(TWO_ECHO_ROWS, 2)
	var b := Board.new(l)
	# 回声 1 已经录了 "W"（先等一拍）：最优解多一拍，且录像开头保留
	var r := Solver.new().solve(b, {"tape_prefix": [PackedInt32Array([0])], "tape": 4})
	eq(r["status"], "solved")
	eq(r["beats"], 7)
	eq(r["tapes"][0][0], 0, "prefix kept")
	# 回声 1 录完且只走了一步：无解
	r = Solver.new().solve(b, {"tape_prefix": [PackedInt32Array([3])], "tape_closed": [true]})
	eq(r["status"], "unsolvable")


func test_from_mid_state() -> void:
	var l := level(TWO_ECHO_ROWS, 2)
	var b := Board.new(l)
	var tapes := [LevelData.actions_from_string("LLL"), LevelData.actions_from_string("RRR")]
	var s := Rules.make_initial(b, 3)
	for i in 2:
		s = Rules.beat(b, s, PackedInt32Array([0, tapes[0][i], tapes[1][i]]))
	var r := Solver.new().solve(b, {"start_state": s, "tape_prefix": tapes, "tape_closed": [true, true]})
	eq(r["status"], "solved")
	eq(r["beats"], 4, "W then D D D from beat 2")


func test_cancel() -> void:
	var l := LevelData.create_empty(10, 10)
	l.player = Vector2i(1, 1)
	l.echoes = 1
	for p in [Vector2i(3, 3), Vector2i(5, 5), Vector2i(6, 3)]:
		l.boxes.append(p)
	for p in [Vector2i(8, 8), Vector2i(8, 7), Vector2i(7, 8)]:
		l.set_tile(p, LevelData.Tile.GOAL)
	var sv := Solver.new()
	var r := sv.solve(Board.new(l), {"max_states": 20000})
	check(r["status"] == "limit" or r["status"] == "solved", "limit respected: " + str(r["status"]))
	check(r["states"] <= 20200, "state cap")
