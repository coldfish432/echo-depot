extends TestCase
## 一局流程：录制 → 倒带 → 回放；自动倒带；撤销跨阶段；重开可撤销；提示；解法回放。

const ROWS := ["#########", "#@--a#--#", "#-$--A-.#", "#----#--#", "#########"]


func _session(echoes := 1, tape := 6) -> PlaySession:
	return PlaySession.new(level(ROWS, echoes, tape))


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


func test_auto_rewind_when_tape_full() -> void:
	var s := _session(1, 3)
	_apply(s, "RR")
	eq(s.phase, PlaySession.Phase.RECORD)
	var ev := s.apply(Rules.D)
	eq(s.phase, PlaySession.Phase.PLAY, "auto rewind after 3 inputs")
	var kinds: Array = []
	for e in ev:
		kinds.append(e["kind"])
	check(kinds.has("rewind"), "rewind event emitted")


func test_two_echo_flow() -> void:
	var s := _session(2, 3)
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
	var l := level(ROWS, 1, 6)
	var sol := Solver.new().solve(Board.new(l))
	var s := PlaySession.new(l)
	var tape: PackedInt32Array = sol["tapes"][0]
	for a in tape:
		s.apply(a)
	if s.phase == PlaySession.Phase.RECORD:
		s.rewind()
	for a in sol["player"]:
		s.apply(a)
	check(s.won, "solver solution wins through the session flow")
	eq(s.beats(), sol["beats"])
	eq(s.apply(Rules.R), [], "no input after win")
	var saved := s.solution()
	eq(saved["player"], LevelData.actions_to_string(sol["player"]))


func test_hint_queries() -> void:
	var l := level(ROWS, 1, 6)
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


func test_preview_paths() -> void:
	var s := _session()
	_apply(s, "RRD")
	s.rewind()
	var paths := s.preview_paths()
	eq(paths.size(), 1)
	eq((paths[0] as Array).size(), 4, "current cell + 3 future cells")
