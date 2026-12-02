class_name Solver
extends RefCounted
## 广度优先求解，按"拍数"最少。穷举完毕 = 证明无解；找到 = 最优解。
##
## 搜索的是"正式回放阶段"的联合计划：玩家每拍的输入 + 每段录像带的内容。
## 录像带不限长，录制时撞墙、撞门、撞箱子也照样录下，所以绝大多数录像都录得出来。
## 唯一的例外是坑：录制时走进开着的坑会跳下去、录像就此结束（自动倒带）。
## 因此地图有坑时，求解器同时推演每段录像"录制当时"的局面（录制世界）：
##   录制世界 k = 正在录第 k 段的人 + 已经录好的回声 1..k-1，从起点开始，和正式回放同拍推进。
##   录制世界里录制者跳进坑 → 第 k 段录像到这一拍为止，之后只能是等待。
##   录制世界里已经没有开着的坑 → 以后再也不会受限，丢掉这个世界。
## 这样联合计划可行 ⇔ 玩家能按这个计划录出来并通关。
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

## 录制世界：节点数据 = 正式局面 + 每段录像的录制世界（固定长度块）+ 标志位
var _track := false
var _final_len := 0
var _rec_off: PackedInt32Array = PackedInt32Array()
var _rec_len: PackedInt32Array = PackedInt32Array()
var _flag_off := 0
const FORCED := 1        # 第 k 段：bit k —— 录制者跳坑，录像已结束
const DROPPED := 1 << 8  # 第 k 段：bit 8+k —— 录制世界已丢掉（不再受限）
## 同一个节点展开时，录制世界只取决于录像这一拍的输入，和玩家的输入无关：按录像输入缓存
var _rec_cache: Dictionary = {}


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
	var from_start := root.is_empty()
	if from_start:
		root = Rules.make_initial(b, _A)
	_final_len = root.size()
	# 有坑、从起点搜、还有没录完的录像 → 推演录制世界
	_track = false
	if from_start and not b.pits.is_empty():
		for k in _E:
			if not _closed[k]:
				_track = true
	_rec_off = PackedInt32Array()
	_rec_len = PackedInt32Array()
	var node := root.duplicate()
	if _track:
		var flags := 0
		for k in _E:
			var w := Rules.make_initial(b, k + 1)
			_rec_off.append(node.size())
			_rec_len.append(w.size())
			if _closed[k]:
				flags |= DROPPED << k
				w.fill(0)
			node.append_array(w)
		_flag_off = node.size()
		node.append(flags)
	_stride = node.size()
	_setup_keys(root)
	_keys = {}
	_data = PackedInt32Array()
	_parent = PackedInt32Array()
	_act = PackedInt32Array()
	_found = -1
	_limit_hit = false
	explored = 0
	cancel_requested = false

	_push(node, -1, 0)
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
	_int_keys = total <= 62 and not _track


static func _bits_for(values: int) -> int:
	var k := 1
	while (1 << k) < values:
		k += 1
	return k


## 一个局面的规范形式：箱子排序（掉坑的记为 n），离场的回声记为 n
func _norm(s: PackedInt32Array, actors: int, t: int) -> PackedInt32Array:
	var off := Rules.HEAD + actors
	var bx := s.slice(off)
	for i in bx.size():
		if bx[i] < 0:
			bx[i] = _b.n
	bx.sort()
	var out := PackedInt32Array([t, s[Rules.PITS], s[Rules.GATES]])
	for i in actors:
		var a := s[Rules.HEAD + i]
		out.append(a if a >= 0 else _b.n)
	out.append_array(bx)
	return out


func _key(node: PackedInt32Array) -> Variant:
	var s := node.slice(0, _final_len)
	var t := mini(s[Rules.T], _tmax)
	if _int_keys:
		var off := Rules.HEAD + _A
		var bx := s.slice(off)
		for i in bx.size():
			if bx[i] < 0:
				bx[i] = _b.n
		bx.sort()
		var k := t
		k = (k << _b.pits.size()) | s[Rules.PITS]
		k = (k << _b.gate_cells.size()) | s[Rules.GATES]
		for i in _A:
			var a := s[Rules.HEAD + i]
			k = (k << _cell_bits) | (a if a >= 0 else _b.n)
		for v in bx:
			k = (k << _cell_bits) | v
		return k
	var out := _norm(s, _A, t)
	if _track:
		var flags := node[_flag_off]
		out.append(flags)
		for k in _E:
			if (flags & (DROPPED << k)) == 0:
				out.append_array(_norm(node.slice(_rec_off[k], _rec_off[k] + _rec_len[k]), k + 1, 0))
	return out


func _push(node: PackedInt32Array, parent: int, act: int) -> bool:
	var k = _key(node)
	if _keys.has(k):
		return false
	var idx := _parent.size()
	_keys[k] = idx
	_data.append_array(node)
	_parent.append(parent)
	_act.append(act)
	if idx >= _max_states:
		_limit_hit = true
	return true


# ---------------------------------------------------------------- 展开

func _choices(actor: int, t: int, flags: int) -> PackedInt32Array:
	if actor == 0:
		return PackedInt32Array([0, 1, 2, 3, 4])
	var k := actor - 1
	var pre: PackedInt32Array = _prefix[k]
	if t < pre.size():
		return PackedInt32Array([pre[t]])
	if _closed[k] or (_L >= 0 and t >= _L) or (flags & (FORCED << k)) != 0:
		return PackedInt32Array([0])
	return PackedInt32Array([0, 1, 2, 3, 4])


func _expand(idx: int) -> void:
	var node := _data.slice(idx * _stride, (idx + 1) * _stride)
	var s := node.slice(0, _final_len)
	var t := s[Rules.T]
	var flags := node[_flag_off] if _track else 0
	# 还在推演录制世界时，回放里"撞了没动"的输入在录制世界里可能有区别，不能当成等待剪掉
	var live := false
	if _track:
		for k in _E:
			if (flags & (DROPPED << k)) == 0:
				live = true
	var opts: Array = []
	for i in _order:
		opts.append(_choices(i, t, flags))
	_rec_cache.clear()
	_rec(idx, node, s, opts, 0, 0, live)


func _rec(parent: int, node: PackedInt32Array, s: PackedInt32Array, opts: Array, depth: int, code: int, live: bool) -> void:
	if _found >= 0 or _limit_hit:
		return
	if depth == _order.size():
		s[Rules.T] += 1
		if Rules.is_hopeless(_b, s):
			return
		var out := s
		if _track:
			out = s.duplicate()
			var tc := code / 5
			var w = _rec_cache.get(tc)
			if w == null:
				w = _advance_recordings(node, code)
				_rec_cache[tc] = w
			out.append_array(w)
		if _push(out, parent, code) and Rules.is_won(_b, s):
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
		if free and a != Rules.W and r == Rules.Step.NONE and not (live and actor > 0):
			continue
		_rec(parent, node, ns, opts, depth + 1, code + a * mul, live)
		if _found >= 0 or _limit_hit:
			return


## 各段录像的录制世界前进一拍。返回新的录制世界块 + 标志位
func _advance_recordings(node: PackedInt32Array, code: int) -> PackedInt32Array:
	var tape_act := PackedInt32Array()
	var rest := code / 5
	for k in _E:
		tape_act.append(rest % 5)
		rest /= 5
	var flags := node[_flag_off]
	var out := PackedInt32Array()
	for k in _E:
		var w := node.slice(_rec_off[k], _rec_off[k] + _rec_len[k])
		if (flags & (DROPPED << k)) == 0:
			# 录制者 = 第 k 段的输入；回声 j（1..k）= 第 j 段的输入
			var acts := PackedInt32Array([tape_act[k]])
			for j in range(1, k + 1):
				acts.append(tape_act[j - 1])
			w = Rules.beat(_b, w, acts, null, true)
			if Rules.actor_pos(w, 0) < 0:
				flags |= (FORCED << k) | (DROPPED << k)
				w.fill(0)
			elif w[Rules.PITS] == (1 << _b.pits.size()) - 1:
				flags |= DROPPED << k
				w.fill(0)
		out.append_array(w)
	out.append(flags)
	return out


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
