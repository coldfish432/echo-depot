class_name RouteGen
extends RefCounted
## 先有路线、再有地图：
##   1. 在一间空房里随机"玩"一遍（每段录像 + 正式回放），按规则模拟，偏向推箱子、走没走过的格子；
##   2. 正式回放里被推动过的箱子，最终停的位置就是目标；没动过的箱子去掉；
##   3. 路线没进入过的格子全改成墙（这不会让任何一步的结果改变，所以这套路线一定还能通关）；
##   4. 按要求的元素往路线上放机关：
##        闸门 —— 放在玩家正式回放时穿过、且刚好是地图割点的格子上，压力板放在回声停下的位置；
##        坑   —— 回声录像最后一步走进的格子（回声跳下去填平，之后玩家要从上面走），
##                或者某只箱子最后被推进的格子（箱子掉下去填平）；
##      放完重新模拟，路线还能通关才保留；
##   5. 交给 Generator.evaluate 验证（最少拍数、每个回声都必需、元素都用上）。
## 地图贴着路线、格子少，状态空间小，验证很快；"根本无解"的候选不会出现。

var gen: Generator
var stats := {}


func _init(g: Generator) -> void:
	gen = g


func _count(k: String) -> void:
	stats[k] = int(stats.get(k, 0)) + 1


## 一次尝试。成功返回 {"level", "analysis"}，失败返回 {}
func attempt(elements: Array, size: int, rng: RandomNumberGenerator) -> Dictionary:
	var spec := gen.make_spec(elements, size, rng)
	var iw := int(spec["w"])
	var ih := int(spec["h"])
	var room := LevelData.create_empty(iw + 2, ih + 2)
	room.echoes = int(spec["echoes"])
	var want_goals := int(spec["boxes"])
	var pit := "pit" in elements
	# 坑：一半让箱子掉进去（多一只箱子），一半让回声跳进去
	var box_pit := pit and rng.randf() < 0.5
	var n_boxes := want_goals + (1 if box_pit else 0)
	var cells: Array[Vector2i] = []
	for y in range(1, ih + 1):
		for x in range(1, iw + 1):
			cells.append(Vector2i(x, y))
	Generator._shuffle(cells, rng)
	room.player = cells[0]
	var inner: Array[Vector2i] = []
	for i in range(1, cells.size()):
		var p: Vector2i = cells[i]
		if p.x > 1 and p.y > 1 and p.x < iw and p.y < ih:
			inner.append(p)
	if inner.size() < n_boxes:
		return {}
	for i in n_boxes:
		room.boxes.append(inner[i])

	var plan := _random_plan(room, rng)
	var sim := simulate(room, plan)
	if sim.is_empty():
		_count("sim_fail")
		return {}
	# 正式回放里动过的箱子 → 目标；没动过的去掉
	var start_boxes: Array = room.boxes.duplicate()
	var end_pos: Array = sim["boxes_end"]
	var moved: Array = []
	for i in start_boxes.size():
		if end_pos[i] != start_boxes[i] and end_pos[i] != Vector2i(-1, -1):
			moved.append(i)
	if moved.size() < n_boxes:
		_count("boxes_unmoved")
		return {}
	var l := room.duplicate_level()
	l.boxes = []
	Generator._shuffle(moved, rng)
	moved.resize(n_boxes)
	for k in moved.size():
		var i: int = moved[k]
		l.boxes.append(start_boxes[i])
		if box_pit and k == 0:
			l.set_tile(end_pos[i], LevelData.Tile.PIT)
		else:
			l.set_tile(end_pos[i], LevelData.Tile.GOAL)
	if pit and not box_pit:
		if not _add_echo_pit(l, plan, rng):
			_count("no_echo_pit")
			return {}
	if pit and l.echoes >= 2:
		# 双回声：尽量让每个回声各填一个坑（玩家之后要从上面走），这样两个回声都是必需的
		_add_echo_pit(l, plan, rng)
	sim = simulate(l, plan)
	if sim.is_empty() or not sim["won"]:
		_count("lost_after_goals")
		return {}
	_carve(l, sim["visited"])
	if "gate" in elements:
		if not _add_gate(l, plan, sim, rng):
			_count("no_gate")
			return {}
	Generator._trim(l)
	if gen.exact_size != Vector2i.ZERO and Vector2i(l.width, l.height) != gen.exact_size:
		_count("size")
		return {}
	if size >= 0 and LevelLibrary.size_of(l) != size:
		_count("size")
		return {}
	if not LevelLibrary._same(Generator.elements_of(l), elements):
		_count("elements")
		return {}
	if Validator.has_errors(Validator.check(l)):
		_count("invalid")
		return {}
	var t0 := Time.get_ticks_msec()
	var r := gen.evaluate_or_repair(l, spec, rng)
	stats["eval_ms"] = int(stats.get("eval_ms", 0)) + Time.get_ticks_msec() - t0
	if r.is_empty():
		_count("rej_" + gen.last_reject)
		return {}
	_count("PASS")
	return r


# ---------------------------------------------------------------- 随机路线

## 在空房里随机玩一遍：每段录像 3–10 拍，正式回放 6–28 拍。返回 {"tapes": [PackedInt32Array], "player": PackedInt32Array}
func _random_plan(l: LevelData, rng: RandomNumberGenerator) -> Dictionary:
	var s := PlaySession.new(l)
	var b := s.board
	var seen := {}
	var tapes: Array = []
	for k in l.echoes:
		var tp := PackedInt32Array()
		var last := -1
		for i in rng.randi_range(3, 10):
			var a := _pick(b, s.state, seen, last, false, rng)
			tp.append(a)
			s.apply(a)
			_mark(b, s.state, seen)
			if a != Rules.W:
				last = a
		tapes.append(tp)
		s.rewind()
	var player := PackedInt32Array()
	var last := -1
	for i in rng.randi_range(6, 28):
		var a := _pick(b, s.state, seen, last, true, rng)
		player.append(a)
		s.apply(a)
		_mark(b, s.state, seen)
		if a != Rules.W:
			last = a
	return {"tapes": tapes, "player": player}


static func _mark(b: Board, st: PackedInt32Array, seen: Dictionary) -> void:
	for i in range(Rules.HEAD, st.size()):
		if st[i] >= 0:
			seen[st[i]] = true


## 选一步：偏向推箱子（正式回放时更偏）、走没走过的格子、保持方向；撞墙/推不动的不选
static func _pick(b: Board, st: PackedInt32Array, seen: Dictionary, last: int, final: bool, rng: RandomNumberGenerator) -> int:
	var p := st[Rules.HEAD]
	var weights := [0.25, 0.0, 0.0, 0.0, 0.0]
	for d in 4:
		var q := b.nb[p * 4 + d]
		if q < 0:
			continue
		var w := 1.0
		if Rules.box_at(st, q) >= 0:
			var r := b.nb[q * 4 + d]
			if r < 0 or Rules.box_at(st, r) >= 0:
				continue
			w = 3.5 if final else 1.5
		elif not seen.has(q):
			w = 2.0
		else:
			w = 0.7
		if d + 1 == last:
			w *= 1.6
		weights[d + 1] = w
	var total := 0.0
	for w in weights:
		total += w
	var x := rng.randf() * total
	for a in 5:
		x -= weights[a]
		if x <= 0.0:
			return a
	return Rules.W


# ---------------------------------------------------------------- 模拟

## 照计划真实走一遍（含录制阶段的规则：录制时跳坑自动倒带）。录像提前断掉就算失败（返回 {}）。
## 返回 {"won", "visited": {Vector2i: true}, "boxes_end": [Vector2i]（正式回放结束时，按箱子原顺序；掉坑为 (-1,-1)），
##       "final": [每拍的局面]（正式回放阶段，含起点）, "board"}
static func simulate(l: LevelData, plan: Dictionary) -> Dictionary:
	var s := PlaySession.new(l)
	var b := s.board
	var visited := {}
	_visit(b, s.state, visited)
	var tapes: Array = plan["tapes"]
	for k in tapes.size():
		for a in tapes[k]:
			if s.phase != PlaySession.Phase.RECORD or s.recording != k + 1:
				return {}
			s.apply(a)
			_visit(b, s.state, visited)
		if s.phase == PlaySession.Phase.RECORD and s.recording == k + 1:
			s.rewind()
			_visit(b, s.state, visited)
	if s.phase != PlaySession.Phase.PLAY:
		return {}
	var final: Array = [s.state.duplicate()]
	for a in plan["player"]:
		if s.won:
			break
		s.apply(a)
		_visit(b, s.state, visited)
		final.append(s.state.duplicate())
	var off := Rules.box_offset(s.state)
	var ends: Array = []
	for i in Rules.box_count(s.state):
		var c := s.state[off + i]
		ends.append(b.cell_pos[c] if c >= 0 else Vector2i(-1, -1))
	return {"won": s.won, "visited": visited, "boxes_end": ends, "final": final, "board": b}


static func _visit(b: Board, st: PackedInt32Array, visited: Dictionary) -> void:
	for i in range(Rules.HEAD, st.size()):
		if st[i] >= 0:
			visited[b.cell_pos[st[i]]] = true


# ---------------------------------------------------------------- 挖墙 / 放机关

## 路线没进入过的格子都改成墙（机关格保留）
static func _carve(l: LevelData, visited: Dictionary) -> void:
	for y in l.height:
		for x in l.width:
			var p := Vector2i(x, y)
			var t := l.get_tile(p)
			if t == LevelData.Tile.FLOOR and not visited.has(p) and p != l.player:
				l.set_tile(p, LevelData.Tile.WALL)


## 回声跳坑：某段录像最后一步走进的格子改成坑（回声跳下去填平），要求玩家正式回放时之后还走到那里
func _add_echo_pit(l: LevelData, plan: Dictionary, rng: RandomNumberGenerator) -> bool:
	var tapes: Array = plan["tapes"]
	var order: Array = range(tapes.size())
	Generator._shuffle(order, rng)
	for k in order:
		var tp: PackedInt32Array = tapes[k]
		# 去掉末尾的等待，最后一个动作就是跳坑那一步
		var n := tp.size()
		while n > 0 and tp[n - 1] == Rules.W:
			n -= 1
		if n == 0:
			continue
		var sim := simulate(l, plan)
		if sim.is_empty():
			return false
		var final: Array = sim["final"]
		var b: Board = sim["board"]
		if n >= final.size():
			continue
		var q: int = final[n][Rules.HEAD + k + 1]
		var prev: int = final[n - 1][Rules.HEAD + k + 1]
		if q < 0 or q == prev:
			continue
		var qp := b.cell_pos[q]
		if l.get_tile(qp) != LevelData.Tile.FLOOR or qp == l.player:
			continue
		# 玩家之后要经过这个格子，坑才有意义
		var later := false
		for t in range(n + 1, final.size()):
			if final[t][Rules.HEAD] == q:
				later = true
		if not later:
			continue
		var trial := l.duplicate_level()
		trial.set_tile(qp, LevelData.Tile.PIT)
		var p2 := plan.duplicate(true)
		p2["tapes"][k] = tp.slice(0, n)
		var s2 := simulate(trial, p2)
		if s2.is_empty() or not s2["won"]:
			continue
		l.set_tile(qp, LevelData.Tile.PIT)
		plan["tapes"][k] = p2["tapes"][k]
		return true
	return false


## 闸门：放在玩家正式回放时穿过、所有回声都已停下、并且是地图割点的格子上；压力板放在回声停下的位置
func _add_gate(l: LevelData, plan: Dictionary, sim: Dictionary, rng: RandomNumberGenerator) -> bool:
	var final: Array = sim["final"]
	var b: Board = sim["board"]
	var tapes: Array = plan["tapes"]
	var rest_t := 0
	for tp in tapes:
		rest_t = maxi(rest_t, (tp as PackedInt32Array).size())
	if rest_t >= final.size():
		return false
	var plates: Array[Vector2i] = []
	for k in tapes.size():
		var c: int = final[rest_t][Rules.HEAD + k + 1]
		if c < 0:
			return false
		var p := b.cell_pos[c]
		if l.get_tile(p) != LevelData.Tile.FLOOR or p == l.player or l.has_box(p) or p in plates:
			return false
		plates.append(p)
	var cands: Array[Vector2i] = []
	for t in range(rest_t + 1, final.size()):
		var c: int = final[t][Rules.HEAD]
		var p := b.cell_pos[c]
		if p in cands or p in plates or p == l.player or l.has_box(p) or l.get_tile(p) != LevelData.Tile.FLOOR:
			continue
		cands.append(p)
	Generator._shuffle(cands, rng)
	for q in cands:
		l.set_tile(q, LevelData.Tile.WALL)
		var cut := not Generator._connected(l)
		l.set_tile(q, LevelData.Tile.FLOOR)
		if not cut:
			continue
		var trial := l.duplicate_level()
		trial.set_tile(q, LevelData.Tile.GATE_A)
		for p in plates:
			trial.set_tile(p, LevelData.Tile.PLATE_A)
		var s2 := simulate(trial, plan)
		if s2.is_empty() or not s2["won"]:
			continue
		l.tiles = trial.tiles
		return true
	return false
