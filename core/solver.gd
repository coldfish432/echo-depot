class_name Solver
extends RefCounted
## 广度优先求解，按"拍数"最少。穷举完毕 = 证明无解；找到 = 最优解。
##
## 搜索的是"正式回放阶段"的联合计划：玩家每拍的输入 + 每段录像带的内容。
## 任何录像带都能在录制阶段录出来（每拍都可以任意按键或原地等），
## 所以联合计划可行 ⇔ 玩家能按这个计划通关。录制阶段的通关也包含在内
## （当前玩家原地等，回声复现录制时的操作，顺序与录制时一致）。
##
## opts:
##   echoes       回声数（默认 = 关卡设定）
##   tape         录像带长度上限（默认不限；只给对照测试用）
##   tape_prefix  Array[PackedInt32Array]，每段录像已经录好的开头（下标 0 = 回声 1）
##   tape_closed  Array[bool]，这段录像已经录完（开头之后全是等待）
##   start_state  从这个局面开始搜（正式回放中途求提示）；此时所有录像都应 closed
##   max_states   状态上限（默认 2,000,000）
##   max_ms       时间上限（默认不限）

const DEFAULT_MAX_STATES := 2000000

var cancel_requested := false
var explored := 0

var _b: Board
var _E := 0
## 录像带不限长：录满开头之后回声每拍都可以任意走，所以拍数 ≥ 最长开头后，t 不影响后续
var _tmax := 0
var _L := -1
var _A := 1
var _prefix: Array = []
var _closed: Array = []
var _order: PackedInt32Array
var _cell_bits := 0
var _t_bits := 0
var _int_keys := true
var _keys: Dictionary = {}
var _data: PackedInt32Array
var _parent: PackedInt32Array
var _act: PackedInt32Array
var _stride := 0
var _found := -1
var _max_states := DEFAULT_MAX_STATES
var _limit_hit := false


func request_cancel() -> void:
	cancel_requested = true


func solve(b: Board, opts: Dictionary = {}) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	_b = b
	_E = int(opts.get("echoes", b.echoes))
	_tmax = 0
	_L = int(opts.get("tape", -1)) if _E > 0 else -1
	_A = 1 + _E
	_max_states = int(opts.get("max_states", DEFAULT_MAX_STATES))
	var max_ms := int(opts.get("max_ms", 0))
	_prefix = []
	_closed = []
	var tp: Array = opts.get("tape_prefix", [])
	var tc: Array = opts.get("tape_closed", [])
	for k in _E:
		_prefix.append(tp[k] if k < tp.size() else PackedInt32Array())
		_closed.append(bool(tc[k]) if k < tc.size() else false)
		_tmax = maxi(_tmax, (_prefix[k] as PackedInt32Array).size())
	if _L >= 0:
		_tmax = maxi(_tmax, _L)
	_order = PackedInt32Array([0])
	for k in range(_E, 0, -1):
		_order.append(k)

	var root: PackedInt32Array = opts.get("start_state", PackedInt32Array())
	if root.is_empty():
		root = Rules.make_initial(b, _A)
	_stride = root.size()
	_setup_keys(root)
	_keys = {}
	_data = PackedInt32Array()
	_parent = PackedInt32Array()
	_act = PackedInt32Array()
	_found = -1
	_limit_hit = false
	explored = 0
	cancel_requested = false

	_push(root, -1, 0)
	if Rules.is_won(b, root):
		_found = 0
	var head := 0
	var status := "unsolvable"
	while _found < 0 and head < _parent.size():
		if (head & 1023) == 0:
			explored = _parent.size()
			if cancel_requested:
				status = "cancelled"
				break
			if max_ms > 0 and Time.get_ticks_msec() - t0 > max_ms:
				status = "limit"
				break
		_expand(head)
		if _limit_hit:
			status = "limit"
			break
		head += 1
	explored = _parent.size()
	var result := {"status": status, "states": _parent.size(), "ms": Time.get_ticks_msec() - t0}
	if _found >= 0:
		result["status"] = "solved"
		_reconstruct(result)
	_keys = {}
	_data = PackedInt32Array()
	return result


# ---------------------------------------------------------------- 键

func _setup_keys(root: PackedInt32Array) -> void:
	_cell_bits = _bits_for(_b.n + 1)
	_t_bits = _bits_for(_tmax + 1)
	var boxes := root.size() - Rules.HEAD - _A
	var total := _t_bits + _b.pits.size() + _b.gate_cells.size() + (_A + boxes) * _cell_bits
	_int_keys = total <= 62


static func _bits_for(values: int) -> int:
	var k := 1
	while (1 << k) < values:
		k += 1
	return k


func _key(s: PackedInt32Array) -> Variant:
	var off := Rules.HEAD + _A
	var bx := s.slice(off)
	for i in bx.size():
		if bx[i] < 0:
			bx[i] = _b.n
	bx.sort()
	var t := mini(s[Rules.T], _tmax)
	if _int_keys:
		var k := t
		k = (k << _b.pits.size()) | s[Rules.PITS]
		k = (k << _b.gate_cells.size()) | s[Rules.GATES]
		for i in _A:
			var a := s[Rules.HEAD + i]
			k = (k << _cell_bits) | (a if a >= 0 else _b.n)
		for v in bx:
			k = (k << _cell_bits) | v
		return k
	var out := PackedInt32Array([t, s[Rules.PITS], s[Rules.GATES]])
	out.append_array(s.slice(Rules.HEAD, off))
	out.append_array(bx)
	return out


func _push(s: PackedInt32Array, parent: int, act: int) -> bool:
	var k = _key(s)
	if _keys.has(k):
		return false
	var idx := _parent.size()
	_keys[k] = idx
	_data.append_array(s)
	_parent.append(parent)
	_act.append(act)
	if idx >= _max_states:
		_limit_hit = true
	return true


# ---------------------------------------------------------------- 展开

func _choices(actor: int, t: int) -> PackedInt32Array:
	if actor == 0:
		return PackedInt32Array([0, 1, 2, 3, 4])
	var k := actor - 1
	var pre: PackedInt32Array = _prefix[k]
	if t < pre.size():
		return PackedInt32Array([pre[t]])
	if _closed[k] or (_L >= 0 and t >= _L):
		return PackedInt32Array([0])
	return PackedInt32Array([0, 1, 2, 3, 4])


func _expand(idx: int) -> void:
	var s := _data.slice(idx * _stride, (idx + 1) * _stride)
	var t := s[Rules.T]
	var opts: Array = []
	for i in _order:
		opts.append(_choices(i, t))
	_rec(idx, s, opts, 0, 0)


func _rec(parent: int, s: PackedInt32Array, opts: Array, depth: int, code: int) -> void:
	if _found >= 0 or _limit_hit:
		return
	if depth == _order.size():
		s[Rules.T] += 1
		if Rules.is_hopeless(_b, s):
			return
		if _push(s, parent, code) and Rules.is_won(_b, s):
			_found = _parent.size() - 1
		return
	var actor := _order[depth]
	var choices: PackedInt32Array = opts[depth]
	var free := choices.size() > 1
	var mul := 1
	for i in actor:
		mul *= 5
	for a in choices:
		var ns := s.duplicate()
		var r := Rules.step_actor(_b, ns, actor, a, null)
		if free and a != Rules.W and r == Rules.Step.NONE:
			continue
		_rec(parent, ns, opts, depth + 1, code + a * mul)
		if _found >= 0 or _limit_hit:
			return


func _reconstruct(result: Dictionary) -> void:
	var codes := PackedInt32Array()
	var c := _found
	while _parent[c] >= 0:
		codes.append(_act[c])
		c = _parent[c]
	codes.reverse()
	var player := PackedInt32Array()
	var tapes: Array = []
	for k in _E:
		tapes.append(PackedInt32Array())
	for code in codes:
		player.append(code % 5)
		var rest := code / 5
		for k in _E:
			tapes[k].append(rest % 5)
			rest /= 5
	for k in _E:
		var tp: PackedInt32Array = tapes[k]
		while tp.size() > 0 and tp[tp.size() - 1] == Rules.W:
			tp.resize(tp.size() - 1)
		# 已固定的开头必须原样保留（哪怕是等待）
		var pre: PackedInt32Array = _prefix[k]
		if tp.size() < pre.size():
			tp = pre.duplicate()
		tapes[k] = tp
	result["beats"] = codes.size()
	result["player"] = player
	result["tapes"] = tapes
