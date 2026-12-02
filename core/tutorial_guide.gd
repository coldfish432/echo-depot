class_name TutorialGuide
extends RefCounted
## 教学关引导：把关卡解法展开成一串操作（录制输入 → 倒带 → 回放输入），
## 根据 PlaySession 的历史判断进行到哪一步、有没有走偏，并推演接下来几步的残影位置。

enum Op { INPUT, REWIND }

var level: LevelData
## [{"op": Op, "action": int, "phase": int}]  phase：录制第几段（1 起），0 = 正式回放
var ops: Array = []
var _tapes: Array = []
var _player: PackedInt32Array
## 每段录像是不是以跳坑结束（自动倒带，没有 REWIND 这一步）
var _auto: Array = []


func _init(l: LevelData) -> void:
	level = l
	for t in l.solution.get("tapes", []):
		_tapes.append(LevelData.actions_from_string(str(t)))
	_player = LevelData.actions_from_string(str(l.solution.get("player", "")))
	var b := Board.new(l)
	for k in _tapes.size():
		var tp: PackedInt32Array = _tapes[k]
		for a in tp:
			ops.append({"op": Op.INPUT, "action": a, "phase": k + 1})
		_auto.append(PlaySession.recording_ends_in_pit(b, _tapes, k + 1))
		if not _auto[k]:
			ops.append({"op": Op.REWIND, "action": -1, "phase": k + 1})
	for a in _player:
		ops.append({"op": Op.INPUT, "action": a, "phase": 0})


static func _is_prefix(a: PackedInt32Array, b: PackedInt32Array) -> bool:
	if a.size() > b.size():
		return false
	for i in a.size():
		if a[i] != b[i]:
			return false
	return true


## 返回 {"index": 下一步在 ops 里的下标（== ops.size() 表示做完了）, "off": 是否走偏}
func progress(s: PlaySession) -> Dictionary:
	var index := 0
	for k in s.tapes.size():
		if k >= _tapes.size() or s.tapes[k] != _tapes[k]:
			return {"index": index, "off": true}
		index += (_tapes[k] as PackedInt32Array).size() + (0 if _auto[k] else 1)
	var script: PackedInt32Array = _player if s.phase == PlaySession.Phase.PLAY else (_tapes[s.recording - 1] if s.recording - 1 < _tapes.size() else PackedInt32Array())
	if not _is_prefix(s.inputs, script):
		return {"index": index, "off": true}
	return {"index": index + s.inputs.size(), "off": false}


func next_op(s: PlaySession) -> Dictionary:
	var p := progress(s)
	if p["off"] or p["index"] >= ops.size():
		return {}
	return ops[p["index"]]


## 接下来最多 count 步（不跨倒带）的残影：[{"cell": 玩家位置, "wait": bool, "boxes": [[从, 到]], "falls": [格]}]
func ghosts(s: PlaySession, count := 3) -> Array:
	var out: Array = []
	var p := progress(s)
	if p["off"]:
		return out
	var st := s.state
	var i: int = p["index"]
	while out.size() < count and i < ops.size():
		var op: Dictionary = ops[i]
		if op["op"] != Op.INPUT:
			break
		var acts := PackedInt32Array([op["action"]])
		for e in range(1, Rules.actor_count(st)):
			var tp: PackedInt32Array = s.tapes[e - 1]
			var t := st[Rules.T]
			acts.append(tp[t] if t < tp.size() else Rules.W)
		var ev: Array = []
		var ns := Rules.beat(s.board, st, acts, ev, s.phase == PlaySession.Phase.RECORD)
		var boxes: Array = []
		var falls: Array = []
		for e in ev:
			if e["kind"] == "push":
				boxes.append([e["box_from"], e["box_to"]])
			elif e["kind"] == "fall":
				falls.append(e["pit"])
		out.append({"cell": Rules.actor_pos(ns, 0), "wait": op["action"] == Rules.W, "boxes": boxes, "falls": falls})
		st = ns
		i += 1
	return out
