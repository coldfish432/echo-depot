class_name PlaySession
extends RefCounted
## 一局游戏的流程状态：录制第 k 段 → 倒带 → … → 正式回放；撤销/重做；提示参数。
## 不依赖节点，可以在无界面模式下测试。表现层只读 state 和 apply 返回的事件列表。

enum Phase { RECORD, PLAY }

signal changed

var level: LevelData
var board: Board
var phase: int = Phase.PLAY
## 正在录第几段（1 起）；PLAY 阶段为 0
var recording: int = 0
## 已经录完的录像，下标 0 = 回声 1
var tapes: Array = []
## 本阶段玩家的输入（录制阶段即正在录的这段录像）
var inputs: PackedInt32Array = PackedInt32Array()
var state: PackedInt32Array
var won := false
var used_hint := false
var total_inputs := 0
var _undo: Array = []
var _redo: Array = []


func _init(l: LevelData) -> void:
	level = l
	board = Board.new(l)
	_reset_to_start()


func _reset_to_start() -> void:
	tapes = []
	inputs = PackedInt32Array()
	won = false
	if level.echoes > 0:
		phase = Phase.RECORD
		recording = 1
	else:
		phase = Phase.PLAY
		recording = 0
	state = Rules.make_initial(board, 1)


func echo_count_present() -> int:
	return Rules.actor_count(state) - 1


func beats() -> int:
	return state[Rules.T]


func can_rewind() -> bool:
	return phase == Phase.RECORD and not won


## 第 i 个回声（1 起）下一拍要执行的动作
func echo_next_action(i: int) -> int:
	if i < 1 or i > tapes.size():
		return Rules.W
	var tp: PackedInt32Array = tapes[i - 1]
	var t := beats()
	return tp[t] if t < tp.size() else Rules.W


func echo_tape_done(i: int) -> bool:
	var tp: PackedInt32Array = tapes[i - 1]
	return beats() >= tp.size()


func _actions_for(player_action: int) -> PackedInt32Array:
	var acts := PackedInt32Array([player_action])
	for i in range(1, Rules.actor_count(state)):
		acts.append(echo_next_action(i))
	return acts


func _snapshot() -> Dictionary:
	return {
		"phase": phase, "recording": recording, "tapes": tapes.duplicate(true),
		"inputs": inputs.duplicate(), "state": state.duplicate(), "won": won,
	}


func _restore(snap: Dictionary) -> void:
	phase = snap["phase"]
	recording = snap["recording"]
	tapes = snap["tapes"].duplicate(true)
	inputs = snap["inputs"].duplicate()
	state = snap["state"].duplicate()
	won = snap["won"]


## 玩家执行一个动作（0=等待，1–4=上下左右）。返回本拍事件。录像不限长，按 Tab 结束录制；
## 录制时跳进坑，这段录像到此为止，自动倒带（事件里带 rewind）。
func apply(action: int) -> Array:
	if won:
		return []
	_undo.append(_snapshot())
	_redo.clear()
	var events: Array = []
	state = Rules.beat(board, state, _actions_for(action), events, phase == Phase.RECORD)
	inputs.append(action)
	total_inputs += 1
	if Rules.is_won(board, state):
		won = true
		events.append({"kind": "won"})
	elif phase == Phase.RECORD and Rules.actor_pos(state, 0) < 0:
		_do_rewind()
		events.append({"kind": "rewind", "auto": true, "jump": true})
	changed.emit()
	return events


## 第 k 段录像（1 起）录制时，最后一步是不是跳进了坑（跳了就自动倒带，不用再按 Tab）
static func recording_ends_in_pit(b: Board, tapes: Array, k: int) -> bool:
	var tp: PackedInt32Array = tapes[k - 1]
	var s := Rules.make_initial(b, k)
	for i in tp.size():
		var acts := PackedInt32Array([tp[i]])
		for j in range(1, k):
			var e: PackedInt32Array = tapes[j - 1]
			acts.append(e[i] if i < e.size() else Rules.W)
		s = Rules.beat(b, s, acts, null, true)
		if Rules.actor_pos(s, 0) < 0:
			return i == tp.size() - 1
	return false


## 结束当前这段录制，回到起点进入下一段 / 正式回放
func rewind() -> bool:
	if not can_rewind():
		return false
	_undo.append(_snapshot())
	_redo.clear()
	_do_rewind()
	changed.emit()
	return true


func _do_rewind() -> void:
	tapes.append(inputs.duplicate())
	inputs = PackedInt32Array()
	if recording < level.echoes:
		recording += 1
		phase = Phase.RECORD
	else:
		recording = 0
		phase = Phase.PLAY
	state = Rules.make_initial(board, 1 + tapes.size())


## 重开：清空所有录像。可以撤销。
func restart() -> void:
	_undo.append(_snapshot())
	_redo.clear()
	_reset_to_start()
	changed.emit()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo() -> bool:
	if _undo.is_empty():
		return false
	_redo.append(_snapshot())
	_restore(_undo.pop_back())
	changed.emit()
	return true


func redo() -> bool:
	if _redo.is_empty():
		return false
	_undo.append(_snapshot())
	_restore(_redo.pop_back())
	changed.emit()
	return true


## 通关后的解法：本阶段玩家输入 + 已录完的录像
func solution() -> Dictionary:
	var tp: Array = []
	for t in tapes:
		tp.append(LevelData.actions_to_string(t))
	return {"player": LevelData.actions_to_string(inputs), "tapes": tp}


# ---------------------------------------------------------------- 提示 / 死局检查

## 给求解器的参数。返回空字典表示不需要求解。
func solver_query() -> Dictionary:
	if won:
		return {}
	var q := {"echoes": level.echoes}
	if phase == Phase.PLAY:
		var closed: Array = []
		for t in tapes:
			closed.append(true)
		q["tape_prefix"] = tapes.duplicate(true)
		q["tape_closed"] = closed
		q["start_state"] = state.duplicate()
		q["echoes"] = tapes.size()
	else:
		var prefix: Array = tapes.duplicate(true)
		var closed: Array = []
		for t in tapes:
			closed.append(true)
		prefix.append(inputs.duplicate())
		closed.append(false)
		q["tape_prefix"] = prefix
		q["tape_closed"] = closed
	return q


## 根据求解结果给出下一步建议：{"action": 0–4} 或 {"rewind": true} 或 {"restart": true}
func hint_from_result(res: Dictionary) -> Dictionary:
	if res.get("status", "") != "solved":
		return {"restart": true} if res.get("status", "") == "unsolvable" else {}
	if phase == Phase.PLAY:
		var p: PackedInt32Array = res["player"]
		return {"action": p[0]} if p.size() > 0 else {}
	var k := recording - 1
	var tp: PackedInt32Array = res["tapes"][k]
	var t := inputs.size()
	if t < tp.size():
		return {"action": tp[t]}
	return {"rewind": true}


## 用缓存的最优解给提示，不跑求解器。sol 是关卡自带的最优解 {"tapes", "player"}。
## 还在最优解的路上：给下一步 {"action"} / {"rewind"}；走岔了：{"undo": n}，撤销 n 步回到岔路口。
func cached_hint(sol: Dictionary) -> Dictionary:
	if won or not sol.has("player"):
		return {}
	var sol_tapes: Array = []
	for t in sol.get("tapes", []):
		sol_tapes.append(LevelData.actions_from_string(str(t)))
	var want := _ops_of(sol_tapes, LevelData.actions_from_string(str(sol["player"])))
	var cur := _ops_of(tapes, inputs)
	var same := 0
	while same < cur.size() and same < want.size() and cur[same] == want[same]:
		same += 1
	if same < cur.size():
		return {"undo": cur.size() - same}
	if same >= want.size():
		return {}
	var nxt = want[same]
	if nxt is String:
		return {"rewind": true}
	return {"action": int(nxt)}


## 一局的操作序列：每段录完的录像按键 + 倒带（以跳坑结束的录像自动倒带，不算一步），再接本阶段输入。
func _ops_of(tps: Array, tail: PackedInt32Array) -> Array:
	var ops: Array = []
	for k in tps.size():
		for a in tps[k]:
			ops.append(a)
		if not recording_ends_in_pit(board, tps, k + 1):
			ops.append("rewind")
	for a in tail:
		ops.append(a)
	return ops


## 预演：玩家原地不动时，各回声接下来的位置序列（含当前位置）
func preview_paths() -> Array:
	var paths: Array = []
	var n := Rules.actor_count(state)
	for i in range(1, n):
		var c0 := Rules.actor_pos(state, i)
		paths.append([c0] if c0 >= 0 else [])
	var s := state
	var longest := 0
	for t in tapes:
		longest = maxi(longest, t.size())
	var steps := longest - beats()
	for k in steps:
		var acts := PackedInt32Array([Rules.W])
		for i in range(1, n):
			var tp: PackedInt32Array = tapes[i - 1]
			var tt := s[Rules.T]
			acts.append(tp[tt] if tt < tp.size() else Rules.W)
		s = Rules.beat(board, s, acts)
		for i in range(1, n):
			var c := Rules.actor_pos(s, i)
			if c >= 0:
				paths[i - 1].append(c)
	return paths
