class_name Rules
extends RefCounted
## 唯一的规则来源。游戏、编辑器、求解器、生成器都调用这里。
##
## 局面是一个 PackedInt32Array：
##   [0] T       本阶段已经过的拍数（回声按 T 读取录像带）
##   [1] PITS    已填平的坑（位掩码，按 Board.pits 顺序）
##   [2] GATES   开着的闸门（位掩码，按 Board.gate_cells 顺序）
##   [3] A       人的数量：1 个玩家 + 在场的回声
##   [4 .. 4+A)  人的位置：下标 0 是玩家，1 是回声 1（最早录的），2 是回声 2；-1 表示回声已经跳进坑
##   [4+A .. )   箱子位置，-1 表示已经掉进坑
##
## 一拍的顺序：玩家 → 最新的回声 → … → 回声 1，每个人动完都重算闸门。
##
## 坑：走进开着的坑会跳下去把坑填平，自己离场。回声照录像走进坑就跳；录制时的玩家（录制者）也会跳，
## 跳了这段录像就到此为止、自动倒带；正式回放时玩家走不进坑（算撞墙）。

enum { W, U, D, L, R }

const T := 0
const PITS := 1
const GATES := 2
const ACOUNT := 3
const HEAD := 4

enum Step { NONE, MOVED, PUSHED }


static func make_initial(b: Board, actors: int) -> PackedInt32Array:
	var s := PackedInt32Array()
	s.resize(HEAD + actors + b.box_start.size())
	s[ACOUNT] = actors
	for i in actors:
		s[HEAD + i] = b.start
	for i in b.box_start.size():
		s[HEAD + actors + i] = b.box_start[i]
	recompute_gates(b, s, null)
	return s


static func actor_count(s: PackedInt32Array) -> int:
	return s[ACOUNT]


static func box_offset(s: PackedInt32Array) -> int:
	return HEAD + s[ACOUNT]


static func box_count(s: PackedInt32Array) -> int:
	return s.size() - HEAD - s[ACOUNT]


static func actor_pos(s: PackedInt32Array, i: int) -> int:
	return s[HEAD + i]


static func box_at(s: PackedInt32Array, cell: int) -> int:
	for i in range(HEAD + s[ACOUNT], s.size()):
		if s[i] == cell:
			return i - HEAD - s[ACOUNT]
	return -1


static func actor_at(s: PackedInt32Array, cell: int, except: int = -1) -> bool:
	for i in s[ACOUNT]:
		if i != except and s[HEAD + i] == cell:
			return true
	return false


static func occupied(s: PackedInt32Array, cell: int) -> bool:
	for i in range(HEAD, s.size()):
		if s[i] == cell:
			return true
	return false


static func is_gate_closed(b: Board, s: PackedInt32Array, cell: int) -> bool:
	var gi := b.gate_index[cell]
	return gi >= 0 and ((s[GATES] >> gi) & 1) == 0


static func is_pit_open(b: Board, s: PackedInt32Array, cell: int) -> bool:
	var pi := b.pit_index[cell]
	return pi >= 0 and ((s[PITS] >> pi) & 1) == 0


static func recompute_gates(b: Board, s: PackedInt32Array, events) -> void:
	if b.gate_cells.is_empty():
		return
	var pressed := [false, false, false]
	for col in Board.COLORS:
		var plates: PackedInt32Array = b.plates_by_color[col]
		if plates.is_empty():
			continue
		var all := true
		for c in plates:
			if not occupied(s, c):
				all = false
				break
		pressed[col] = all
	var old := s[GATES]
	var nw := 0
	for gi in b.gate_cells.size():
		var was_open := ((old >> gi) & 1) == 1
		if pressed[b.gate_colors[gi]] or (was_open and occupied(s, b.gate_cells[gi])):
			nw |= 1 << gi
	if nw != old:
		s[GATES] = nw
		if events != null:
			for gi in b.gate_cells.size():
				var o := (old >> gi) & 1
				var c := (nw >> gi) & 1
				if o != c:
					events.append({"kind": "gate", "gate": gi, "open": c == 1})


## 让第 i 个人执行一个动作，原地修改 s。返回 Step。
## recorder_jumps：录制阶段，玩家（下标 0）走进坑也会跳下去
static func step_actor(b: Board, s: PackedInt32Array, i: int, action: int, events, recorder_jumps := false) -> int:
	if action == W:
		return Step.NONE
	var d := action - 1
	var p := s[HEAD + i]
	if p < 0:
		return Step.NONE
	var q := b.nb[p * 4 + d]
	if q >= 0 and (i > 0 or recorder_jumps) and is_pit_open(b, s, q) and not is_gate_closed(b, s, q):
		# 跳坑：坑填平，这个人离场
		s[HEAD + i] = -1
		s[PITS] |= 1 << b.pit_index[q]
		if events != null:
			events.append({"kind": "move", "actor": i, "from": p, "to": q})
			events.append({"kind": "jump", "actor": i, "pit": q})
		recompute_gates(b, s, events)
		return Step.MOVED
	if q < 0 or is_gate_closed(b, s, q) or is_pit_open(b, s, q):
		if events != null:
			events.append({"kind": "bump", "actor": i, "dir": d})
		return Step.NONE
	var bi := box_at(s, q)
	if bi < 0:
		s[HEAD + i] = q
		if events != null:
			events.append({"kind": "move", "actor": i, "from": p, "to": q})
		recompute_gates(b, s, events)
		return Step.MOVED
	var r := b.nb[q * 4 + d]
	if r < 0 or is_gate_closed(b, s, r) or box_at(s, r) >= 0 or actor_at(s, r, i):
		if events != null:
			events.append({"kind": "bump", "actor": i, "dir": d, "box": bi})
		return Step.NONE
	var bo := HEAD + s[ACOUNT] + bi
	s[HEAD + i] = q
	if events != null:
		events.append({"kind": "push", "actor": i, "from": p, "to": q, "box": bi, "box_from": q, "box_to": r})
	if is_pit_open(b, s, r):
		s[bo] = -1
		s[PITS] |= 1 << b.pit_index[r]
		if events != null:
			events.append({"kind": "fall", "box": bi, "pit": r})
	else:
		s[bo] = r
	recompute_gates(b, s, events)
	return Step.PUSHED


## 一拍。actions[i] 是第 i 个人的动作。返回新局面，不修改输入。
## recorder_jumps：录制阶段（玩家走进坑也会跳）
static func beat(b: Board, s: PackedInt32Array, actions: PackedInt32Array, events = null, recorder_jumps := false) -> PackedInt32Array:
	var ns := s.duplicate()
	var a := ns[ACOUNT]
	step_actor(b, ns, 0, actions[0], events, recorder_jumps)
	for i in range(a - 1, 0, -1):
		step_actor(b, ns, i, actions[i], events)
	ns[T] += 1
	return ns


static func is_won(b: Board, s: PackedInt32Array) -> bool:
	if b.goals.is_empty():
		return false
	for g in b.goals:
		if box_at(s, g) < 0:
			return false
	return true


## 活箱子不够填满所有目标 → 必然无解
static func is_hopeless(b: Board, s: PackedInt32Array) -> bool:
	var need := b.goals.size()
	var have := 0
	for i in range(HEAD + s[ACOUNT], s.size()):
		var c := s[i]
		if c >= 0 and b.live[c]:
			have += 1
	return have < need


static func goals_filled(b: Board, s: PackedInt32Array) -> int:
	var k := 0
	for g in b.goals:
		if box_at(s, g) >= 0:
			k += 1
	return k
