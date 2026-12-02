class_name Repair
extends RefCounted
## 定向修改不合格的候选图：看 Generator.evaluate 为什么拒绝，朝那个方向改，再验证。最多改 steps 轮。
##   少一个回声也一样快 → 在"少一个回声的解法"用到、"完整解法"没用到的格子上加墙，堵掉捷径
##   元素没用上        → 把坑 / 闸门挪到最优解经过的格子上（闸门要在割点上）
##   状态太多（超上限）→ 在开阔处加墙，缩小状态空间
##   无解              → 在箱子旁边打通一格墙
##   拍数太少          → 把目标挪到离箱子更远的地方
## 其余原因（合作不够、回声动作太少）不修。


## l 是刚被 gen.evaluate 拒绝的候选（gen.last_reject 等还是它的）。通过返回 {"level", "analysis"}，否则 {}
static func run(gen: Generator, l: LevelData, spec: Dictionary, rng: RandomNumberGenerator, steps := 3) -> Dictionary:
	var cur := l
	for i in steps:
		if gen.cancel_requested:
			return {}
		var fixed := _fix(gen, cur, rng)
		if fixed == null:
			return {}
		if not Generator._connected(fixed) or Validator.has_errors(Validator.check(fixed)):
			return {}
		var r := gen.evaluate(fixed, spec)
		if not r.is_empty():
			return r
		cur = fixed
	return {}


static func _fix(gen: Generator, l: LevelData, rng: RandomNumberGenerator) -> LevelData:
	var why := gen.last_reject
	var m := l.duplicate_level()
	m.solution = {}
	m.verified = false
	if why == "fewer_not_needed":
		return _block_shortcut(gen, m, rng)
	if why == "unused":
		return _move_unused(gen, m, rng)
	if why.ends_with("_limit"):
		return _add_walls(m, rng, rng.randi_range(1, 3))
	if why == "main_unsolvable":
		return _open_wall(m, rng)
	if why == "short":
		return _move_goal_far(m, rng)
	return null


## 一套解法走过的格子（含录制阶段）
static func _cells_of(l: LevelData, res: Dictionary) -> Dictionary:
	if res.get("status", "") != "solved":
		return {}
	var plan := {"tapes": res["tapes"], "player": res["player"]}
	var sim := RouteGen.simulate(l, plan)
	return sim.get("visited", {})


static func _is_plain(l: LevelData, p: Vector2i) -> bool:
	return l.get_tile(p) == LevelData.Tile.FLOOR and p != l.player and not l.has_box(p)


static func _block_shortcut(gen: Generator, l: LevelData, rng: RandomNumberGenerator) -> LevelData:
	var fewer := _cells_of(l, gen.last_fewer)
	var a: Dictionary = gen.last_analysis
	var full := {}
	if a.get("ok", false):
		var sol: Dictionary = a["solution"]
		var tapes: Array = []
		for t in sol.get("tapes", []):
			tapes.append(LevelData.actions_from_string(str(t)))
		full = _cells_of(l, {"status": "solved", "tapes": tapes, "player": LevelData.actions_from_string(str(sol["player"]))})
	var cands: Array[Vector2i] = []
	for p in fewer:
		if not full.has(p) and _is_plain(l, p):
			cands.append(p)
	if cands.is_empty():
		return null
	l.set_tile(cands[rng.randi_range(0, cands.size() - 1)], LevelData.Tile.WALL)
	return l


static func _move_unused(gen: Generator, l: LevelData, rng: RandomNumberGenerator) -> LevelData:
	var a: Dictionary = gen.last_analysis
	if not a.get("ok", false):
		return null
	var sol: Dictionary = a["solution"]
	var tapes: Array = []
	for t in sol.get("tapes", []):
		tapes.append(LevelData.actions_from_string(str(t)))
	var path := _cells_of(l, {"status": "solved", "tapes": tapes, "player": LevelData.actions_from_string(str(sol["player"]))})
	var cands: Array[Vector2i] = []
	for p in path:
		if _is_plain(l, p):
			cands.append(p)
	Generator._shuffle(cands, rng)
	if not a["uses_pit"]:
		var pits: Array[Vector2i] = _cells_with(l, [LevelData.Tile.PIT])
		if pits.is_empty() or cands.is_empty():
			return null
		l.set_tile(pits[rng.randi_range(0, pits.size() - 1)], LevelData.Tile.FLOOR)
		l.set_tile(cands[0], LevelData.Tile.PIT)
		return l
	# 闸门：挪到解法经过的割点上
	var gates: Array[Vector2i] = _cells_with(l, [LevelData.Tile.GATE_A, LevelData.Tile.GATE_B, LevelData.Tile.GATE_C])
	if gates.is_empty():
		return null
	var g: Vector2i = gates[rng.randi_range(0, gates.size() - 1)]
	var t := l.get_tile(g)
	l.set_tile(g, LevelData.Tile.FLOOR)
	for p in cands:
		l.set_tile(p, LevelData.Tile.WALL)
		var cut := not Generator._connected(l)
		l.set_tile(p, LevelData.Tile.FLOOR)
		if cut:
			l.set_tile(p, t)
			return l
	return null


static func _cells_with(l: LevelData, tiles: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in l.height:
		for x in l.width:
			if l.get_tile(Vector2i(x, y)) in tiles:
				out.append(Vector2i(x, y))
	return out


## 在开阔处（周围地板多的格子）加墙
static func _add_walls(l: LevelData, rng: RandomNumberGenerator, n: int) -> LevelData:
	var cands: Array[Vector2i] = []
	for y in l.height:
		for x in l.width:
			var p := Vector2i(x, y)
			if not _is_plain(l, p):
				continue
			var open := 0
			for d in Board.DIRS:
				if l.get_tile(p + d) != LevelData.Tile.WALL:
					open += 1
			if open >= 3:
				cands.append(p)
	Generator._shuffle(cands, rng)
	var done := 0
	for p in cands:
		if done >= n:
			break
		l.set_tile(p, LevelData.Tile.WALL)
		if Generator._connected(l):
			done += 1
		else:
			l.set_tile(p, LevelData.Tile.FLOOR)
	return l if done > 0 else null


## 在某只箱子旁边打通一格墙（不打外圈）
static func _open_wall(l: LevelData, rng: RandomNumberGenerator) -> LevelData:
	var cands: Array[Vector2i] = []
	for b in l.boxes:
		for d in Board.DIRS:
			var p: Vector2i = b + d
			if p.x > 0 and p.y > 0 and p.x < l.width - 1 and p.y < l.height - 1 and l.get_tile(p) == LevelData.Tile.WALL:
				cands.append(p)
	if cands.is_empty():
		return null
	l.set_tile(cands[rng.randi_range(0, cands.size() - 1)], LevelData.Tile.FLOOR)
	return l


## 把一个目标挪到离所有箱子都远的空地板上
static func _move_goal_far(l: LevelData, rng: RandomNumberGenerator) -> LevelData:
	var goals := _cells_with(l, [LevelData.Tile.GOAL])
	if goals.is_empty():
		return null
	var best := Vector2i(-1, -1)
	var best_d := -1
	for y in l.height:
		for x in l.width:
			var p := Vector2i(x, y)
			if not _is_plain(l, p):
				continue
			var d := 999
			for b in l.boxes:
				d = mini(d, absi(p.x - b.x) + absi(p.y - b.y))
			d += rng.randi_range(0, 1)
			if d > best_d:
				best_d = d
				best = p
	if best.x < 0:
		return null
	l.set_tile(goals[rng.randi_range(0, goals.size() - 1)], LevelData.Tile.FLOOR)
	l.set_tile(best, LevelData.Tile.GOAL)
	return l
