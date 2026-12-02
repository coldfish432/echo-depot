extends TestCase
## 规则测试：覆盖策划案 §2.3 规则表与 §2.4 交互边界。


func _box(b: Board, s: PackedInt32Array, i: int) -> Vector2i:
	var c := s[Rules.box_offset(s) + i]
	return Vector2i(-1, -1) if c < 0 else b.cell_pos[c]


func _actor(b: Board, s: PackedInt32Array, i: int) -> Vector2i:
	return b.cell_pos[Rules.actor_pos(s, i)]


func test_push_basic_and_wall() -> void:
	var b := Board.new(level(["#####", "#@$-#", "#####"], 0))
	var s := run(b, "R")
	eq(_actor(b, s, 0), Vector2i(2, 1), "player after push")
	eq(_box(b, s, 0), Vector2i(3, 1), "box after push")
	s = run(b, "RR")
	eq(_actor(b, s, 0), Vector2i(2, 1), "push into wall blocked")
	eq(_box(b, s, 0), Vector2i(3, 1))
	eq(s[Rules.T], 2, "failed input still consumes a beat")


func test_no_chain_push() -> void:
	var b := Board.new(level(["######", "#@$$-#", "######"], 0))
	var s := run(b, "R")
	eq(_actor(b, s, 0), Vector2i(1, 1), "two boxes in a row cannot be pushed")
	eq(_box(b, s, 0), Vector2i(2, 1))


func test_actors_overlap() -> void:
	var b := Board.new(level(["#####", "#@--#", "#####"], 1))
	var s := run(b, "R", ["R"])
	eq(_actor(b, s, 0), _actor(b, s, 1), "player and echo may share a cell")


func test_box_cannot_enter_echo_cell() -> void:
	var b := Board.new(level(["#####", "#@$-#", "#---#", "#####"], 1))
	# 回声 D R R U 停到 (3,1)，第 5 拍玩家向右推，箱子前面是回声
	var s := run(b, "WWWWR", ["DRRU"])
	eq(_actor(b, s, 1), Vector2i(3, 1), "echo parked in front of box")
	eq(_box(b, s, 0), Vector2i(2, 1), "box blocked by echo")
	eq(_actor(b, s, 0), Vector2i(1, 1), "player did not move")


func test_order_player_before_echo_leaving() -> void:
	# 同一拍：回声正要离开箱子前方那格，但玩家先动，所以仍被挡住
	var b := Board.new(level(["#####", "#@$-#", "#---#", "#####"], 1))
	var s := run(b, "WWWWR", ["DRRUD"])
	eq(_box(b, s, 0), Vector2i(2, 1), "player acts first: echo still blocks")
	eq(_actor(b, s, 1), Vector2i(3, 2), "echo moved away afterwards")


func test_order_echo_reacts_to_player_push() -> void:
	# 同一拍：玩家先把箱子推进 (3,1)，回声随后向上走进 (3,1) → 变成推箱子，上方是墙 → 撞
	var b := Board.new(level(["#####", "#@$-#", "#---#", "#####"], 1))
	var s := run(b, "WWWWR", ["DRRWU"])
	eq(_box(b, s, 0), Vector2i(3, 1))
	eq(_actor(b, s, 0), Vector2i(2, 1))
	eq(_actor(b, s, 1), Vector2i(3, 2), "echo bumped into the freshly pushed box")


func test_win_judged_at_end_of_beat() -> void:
	var rows := ["#####", "#---#", "#@$.#", "#---#", "#####"]
	var b := Board.new(level(rows, 1))
	var s := run(b, "WWWR", ["DRRU"])
	eq(_box(b, s, 0), Vector2i(3, 1), "echo pushed the box off the goal in the same beat")
	check(not Rules.is_won(b, s), "not won: judged after the whole beat")
	s = run(b, "WWWR", ["DRR"])
	check(Rules.is_won(b, s), "won when echo does not interfere")


func test_gate_closes_before_echo_moves() -> void:
	var b := Board.new(level(["#######", "#@a-A-#", "#######"], 1))
	var s := run(b, "RWL", ["RRR"])
	eq(_actor(b, s, 1), Vector2i(3, 1), "player left plate first, gate closed, echo bumps")
	s = run(b, "RWW", ["RRR"])
	eq(_actor(b, s, 1), Vector2i(4, 1), "gate still open, echo passes")


func test_gate_held_open_while_occupied() -> void:
	var b := Board.new(level(["#######", "#@a-A-#", "#######"], 1))
	var gate_cell := b.index_of(Vector2i(4, 1))
	var s := run(b, "RRRW", ["RWWL"])
	eq(_actor(b, s, 0), Vector2i(4, 1), "player standing in gate")
	check(not Rules.is_gate_closed(b, s, gate_cell), "gate stays open while occupied")
	s = run(b, "RRRWR", ["RWWL"])
	check(Rules.is_gate_closed(b, s, gate_cell), "gate closes after the cell empties")


func test_frozen_echo_keeps_plate_pressed() -> void:
	var b := Board.new(level(["########", "#@a--A-#", "########"], 1))
	var s := run(b, "WRRRRR", ["R"])
	eq(_actor(b, s, 1), Vector2i(2, 1), "echo stopped after tape")
	eq(_actor(b, s, 0), Vector2i(6, 1), "player walked through the held gate")


func test_box_presses_plate() -> void:
	var b := Board.new(level(["#######", "#@$a-A-", "#######"], 0))
	var s := run(b, "R")
	check(not Rules.is_gate_closed(b, s, b.index_of(Vector2i(5, 1))), "box on plate opens gate")


func test_pits() -> void:
	var b := Board.new(level(["######", "#@^--#", "######"], 0))
	var s := run(b, "R")
	eq(_actor(b, s, 0), Vector2i(1, 1), "cannot walk into open pit")
	b = Board.new(level(["######", "#@$^-#", "######"], 0))
	s = run(b, "R")
	eq(s[Rules.box_offset(s)], -1, "box fell into pit")
	check(not Rules.is_pit_open(b, s, b.index_of(Vector2i(3, 1))), "pit filled")
	s = run(b, "RRR")
	eq(_actor(b, s, 0), Vector2i(4, 1), "walk over filled pit")


func test_echo_jumps_into_pit() -> void:
	var b := Board.new(level(["######", "#@^--#", "######"], 1))
	var pit := b.index_of(Vector2i(2, 1))
	var ev: Array = []
	var s := Rules.beat(b, Rules.make_initial(b, 2), PackedInt32Array([Rules.R, Rules.R]), ev)
	eq(_actor(b, s, 0), Vector2i(1, 1), "player still cannot enter the pit (moves before the echo)")
	eq(Rules.actor_pos(s, 1), -1, "echo jumped in and left the board")
	check(not Rules.is_pit_open(b, s, pit), "echo filled the pit")
	var kinds: Array = []
	for e in ev:
		kinds.append(e["kind"])
	check(kinds.has("jump"), "jump event")
	s = run(b, "WRR", ["RRR"])
	eq(_actor(b, s, 0), Vector2i(3, 1), "player walks over the pit the echo filled")
	eq(Rules.actor_pos(s, 1), -1, "rest of the tape is ignored")
	# 录制阶段，玩家（录制者）走进坑也会跳
	s = Rules.beat(b, Rules.make_initial(b, 1), PackedInt32Array([Rules.R]), null, true)
	eq(Rules.actor_pos(s, 0), -1, "recorder jumps in while recording")
	s = Rules.beat(b, Rules.make_initial(b, 1), PackedInt32Array([Rules.R]))
	eq(_actor(b, s, 0), Vector2i(1, 1), "player cannot enter a pit during playback")
	# 跳坑的回声不再压板
	b = Board.new(level(["#######", "#@^a-A#", "#######"], 1))
	check(Rules.is_pit_open(b, Rules.make_initial(b, 2), b.index_of(Vector2i(2, 1))))


func test_echo_replays_inputs_not_positions() -> void:
	# 录制时回声第 1 拍向右会推箱子；回放时玩家已先把箱子推走，回声只是走一格
	var b := Board.new(level(["######", "#@$--#", "#----#", "######"], 1))
	var s := run(b, "R", ["R"])
	eq(_box(b, s, 0), Vector2i(3, 1), "only the player pushed")
	eq(_actor(b, s, 1), Vector2i(2, 1), "echo simply stepped right (overlapping the player)")


func test_two_echoes_order_newest_first() -> void:
	# 第 2 拍回声2（在箱子左边）向右推、回声1（在箱子下面）向上推，抢同一个箱子。
	# 玩家 → 回声2 → 回声1：回声2 先推走箱子，回声1 只是走进空出来的格子。
	var b := Board.new(level(["#####", "#---#", "#-$-#", "#@--#", "#####"], 2))
	var s := run(b, "WW", ["RU", "UR"])
	eq(_box(b, s, 0), Vector2i(3, 2), "newest echo pushes first")
	eq(_actor(b, s, 1), Vector2i(2, 2), "echo 1 walked into the vacated cell")
	var events: Array = []
	var s0 := Rules.make_initial(b, 3)
	Rules.beat(b, s0, PackedInt32Array([0, 1, 4]), events)
	var order: Array = []
	for e in events:
		if e.has("actor"):
			order.append(e["actor"])
	eq(order, [2, 1], "echo 2 acts before echo 1")


func test_events_and_initial_gates() -> void:
	var b := Board.new(level(["######", "#+a-A#", "######"], 0))
	var s := Rules.make_initial(b, 1)
	check(Rules.is_gate_closed(b, s, b.index_of(Vector2i(4, 1))))
	var ev: Array = []
	s = Rules.beat(b, s, PackedInt32Array([4]), ev)
	var kinds: Array = []
	for e in ev:
		kinds.append(e["kind"])
	eq(kinds, ["move", "gate"], "move then gate-open event")


func test_dead_square_live_map() -> void:
	var b := Board.new(level(["#####", "#@--#", "#-$-#", "#--.#", "#####"], 0))
	check(b.live[b.index_of(Vector2i(3, 3))] == 1, "goal is live")
	check(b.live[b.index_of(Vector2i(1, 1))] == 0, "corner is dead")
	check(b.live[b.index_of(Vector2i(2, 2))] == 1, "centre is live")
