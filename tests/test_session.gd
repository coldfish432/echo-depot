extends TestCase
## 一局流程：录制 → 倒带 → 回放；录像不限长；撤销跨阶段；重开可撤销；提示；解法回放。

const ROWS := ["#########", "#@--a#--#", "#-$--A-.#", "#----#--#", "#########"]


func _session(echoes := 1) -> PlaySession:
	return PlaySession.new(level(ROWS, echoes))


func _apply(s: PlaySession, acts: String) -> void:
	for a in LevelData.actions_from_string(acts):
		s.apply(a)


func test_classic_level_starts_in_play() -> void:
	var s := _session(0)
	eq(s.phase, PlaySession.Phase.PLAY)
	check(not s.can_rewind(), "no rewind without echoes")
	eq(Rules.actor_count(s.state), 1)


func test_record_then_rewind() -> void:
	var s := _session()
	eq(s.phase, PlaySession.Phase.RECORD)
	_apply(s, "RRR")
	eq(s.inputs.size(), 3)
	check(s.rewind(), "rewind works")
	eq(s.phase, PlaySession.Phase.PLAY)
	eq(Rules.actor_count(s.state), 2, "echo appears")
	eq(s.beats(), 0, "back to beat 0")
	eq(LevelData.actions_to_string(s.tapes[0]), "RRR")
	eq(s.echo_next_action(1), Rules.R, "echo will move right")


func test_tape_has_no_length_limit() -> void:
	var s := _session(1)
	_apply(s, "RRDDLLUURRDDLLUURRDDW")
	eq(s.phase, PlaySession.Phase.RECORD, "recording continues until Tab")
	eq(s.inputs.size(), 21)
	check(s.rewind())
	eq((s.tapes[0] as PackedInt32Array).size(), 21, "whole recording kept")


func test_jumping_into_pit_while_recording_rewinds() -> void:
	var s := PlaySession.new(level(["#######", "#@^$-.#", "#######"], 1))
	var ev := s.apply(Rules.R)
	eq(s.phase, PlaySession.Phase.PLAY, "jumping in ends the recording")
	eq(LevelData.actions_to_string(s.tapes[0]), "R", "the jump is the last step of the tape")
	var kinds: Array = []
	for e in ev:
		kinds.append(e["kind"])
	check(kinds.has("jump") and kinds.has("rewind"), "jump then auto rewind")
	check(PlaySession.recording_ends_in_pit(s.board, s.tapes, 1))
	_apply(s, "WRRR")
	check(s.won, "echo fills the pit, player crosses and pushes")
	s.undo()
	s.undo()
	s.undo()
	s.undo()
	s.undo()
	eq(s.phase, PlaySession.Phase.RECORD, "undo goes back across the auto rewind")


func test_two_echo_flow() -> void:
	var s := _session(2)
	_apply(s, "RR")
	s.rewind()
	eq(s.phase, PlaySession.Phase.RECORD)
	eq(s.recording, 2)
	eq(Rules.actor_count(s.state), 2, "echo 1 replays while recording echo 2")
	_apply(s, "D")
	s.rewind()
	eq(s.phase, PlaySession.Phase.PLAY)
	eq(Rules.actor_count(s.state), 3)


func test_undo_crosses_phase_boundary() -> void:
	var s := _session()
	_apply(s, "RD")
	s.rewind()
	check(s.undo(), "undo rewind")
	eq(s.phase, PlaySession.Phase.RECORD, "back to recording")
	eq(LevelData.actions_to_string(s.inputs), "RD", "recording kept")
	check(s.redo(), "redo rewind")
	eq(s.phase, PlaySession.Phase.PLAY)


func test_restart_is_undoable() -> void:
	var s := _session()
	_apply(s, "RR")
	s.rewind()
	_apply(s, "D")
	s.restart()
	eq(s.phase, PlaySession.Phase.RECORD)
	eq(s.tapes.size(), 0)
	s.undo()
	eq(s.phase, PlaySession.Phase.PLAY)
	eq(s.beats(), 1)


func test_win_and_solution_replay() -> void:
	var l := level(ROWS, 1)
	var sol := Solver.new().solve(Board.new(l))
	var s := PlaySession.new(l)
	var tape: PackedInt32Array = sol["tapes"][0]
	for a in tape:
		s.apply(a)
	s.rewind()
	for a in sol["player"]:
		s.apply(a)
	check(s.won, "solver solution wins through the session flow")
	eq(s.beats(), sol["beats"])
	eq(s.apply(Rules.R), [], "no input after win")
	var saved := s.solution()
	eq(saved["player"], LevelData.actions_to_string(sol["player"]))


func test_hint_queries() -> void:
	var l := level(ROWS, 1)
	var s := PlaySession.new(l)
	var q := s.solver_query()
	var r := Solver.new().solve(s.board, q)
	var h := s.hint_from_result(r)
	check(h.has("action"), "hint in recording phase gives the next input")
	s.apply(Rules.L)
	s.rewind()
	q = s.solver_query()
	r = Solver.new().solve(s.board, q)
	eq(r["status"], "unsolvable", "a one-step tape that walks into the wall cannot win")
	check(s.hint_from_result(r).has("restart"), "hint suggests restarting")


## 缓存最优解给提示：一路照提示走能通关；走岔了提示撤销几步
func _follow_cached(l: LevelData) -> bool:
	var s := PlaySession.new(l)
	for i in 400:
		if s.won:
			return true
		var h := s.cached_hint(l.solution)
		if h.has("rewind"):
			s.rewind()
		elif h.has("action"):
			s.apply(h["action"])
		else:
			return false
	return s.won


func test_cached_hint() -> void:
	for ch in Levels.chapters:
		for l in ch["levels"]:
			check(_follow_cached(l), "following cached hints wins " + l.id)
	var l: LevelData = Levels.get_level("c1_02")
	var s := PlaySession.new(l)
	var first: int = s.cached_hint(l.solution)["action"]
	var wrong := Rules.W if first != Rules.W else Rules.U
	s.apply(wrong)
	s.apply(wrong)
	eq(s.cached_hint(l.solution), {"undo": 2}, "off the optimal path: undo back to it")
	s.undo()
	s.undo()
	eq(s.cached_hint(l.solution), {"action": first}, "back on the path")


func test_preview_paths() -> void:
	var s := _session()
	_apply(s, "RRD")
	s.rewind()
	var paths := s.preview_paths()
	eq(paths.size(), 1)
	eq((paths[0] as Array).size(), 4, "current cell + 3 future cells")
