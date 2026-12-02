class_name Generator
extends RefCounted
## 关卡分析、随机生成候选、地图最小化。编辑器的"生成候选/最小化"和离线出关工具共用。
##
## 分析内容（策划案 §4.1）：
##   - 用设定的回声数可解（最优拍数）；少一个回声无解（必须是"证明"，不能是超时）
##   - 合作次数：推箱子的人在玩家/回声间切换（同一拍多人推只算 1 次）+ 有人压板时另一人穿门
##   - 回声有效动作比例：录像带里真正让回声移动或推箱子的输入占多少
##   - 机关是否用上：有门就必须有东西穿过门；有坑就必须填过坑

var cancel_requested := false
var max_states := 1500000
var _solver: Solver


func request_cancel() -> void:
	cancel_requested = true
	if _solver != null:
		_solver.request_cancel()


func _solve(b: Board, opts: Dictionary) -> Dictionary:
	_solver = Solver.new()
	if cancel_requested:
		return {"status": "cancelled"}
	if not opts.has("max_states"):
		opts["max_states"] = max_states
	var r := _solver.solve(b, opts)
	_solver = null
	return r


## 返回 {"ok": bool, "status", "beats", "solution", "fewer": status, "coop", "echo_ratio", "uses_gate", "uses_pit", "states"}
func analyze(l: LevelData, need_fewer := true) -> Dictionary:
	var out := {"ok": false}
	if Validator.has_errors(Validator.check(l)):
		out["status"] = "invalid"
		return out
	var b := Board.new(l)
	var r := _solve(b, {})
	out["status"] = r["status"]
	out["states"] = r.get("states", 0)
	if r["status"] != "solved":
		return out
	out["beats"] = r["beats"]
	var tapes: Array = []
	for t in r["tapes"]:
		tapes.append(LevelData.actions_to_string(t))
	out["solution"] = {"player": LevelData.actions_to_string(r["player"]), "tapes": tapes}
	if need_fewer:
		var fewer_status := "none"
		if l.echoes > 0:
			var f := _solve(b, {"echoes": l.echoes - 1})
			fewer_status = f["status"]
			if fewer_status == "solved":
				out["fewer_beats"] = f["beats"]
		out["fewer"] = fewer_status
		out["fewer_ok"] = fewer_ok(out, l.echoes)
	_metrics(b, r, out)
	out["ok"] = true
	return out


func _metrics(b: Board, r: Dictionary, out: Dictionary) -> void:
	var player: PackedInt32Array = r["player"]
	var tapes: Array = r["tapes"]
	var A := 1 + tapes.size()
	var s := Rules.make_initial(b, A)
	var last_owner := -1
	var coop := 0
	var effective := 0
	var tape_used := 0
	for t in tapes:
		tape_used += (t as PackedInt32Array).size()
	var uses_gate := false
	var uses_pit := false
	var jumps := 0
	for i in player.size():
		var acts := PackedInt32Array([player[i]])
		for k in tapes.size():
			var tp: PackedInt32Array = tapes[k]
			acts.append(tp[i] if i < tp.size() else Rules.W)
		var ev: Array = []
		s = Rules.beat(b, s, acts, ev)
		var pushers: Array = []
		var gate_entries: Array = []
		for e in ev:
			var kind: String = e["kind"]
			if kind == "push" or kind == "move":
				if e["actor"] > 0:
					var tp2: PackedInt32Array = tapes[e["actor"] - 1]
					if i < tp2.size():
						effective += 1
				if b.gate_index[e["to"]] >= 0:
					gate_entries.append([e["to"], e["actor"]])
			if kind == "push":
				pushers.append(e["actor"])
				if b.gate_index[e["box_to"]] >= 0:
					gate_entries.append([e["box_to"], e["actor"]])
			if kind == "fall" or kind == "jump":
				uses_pit = true
			if kind == "jump":
				jumps += 1
		if not gate_entries.is_empty():
			uses_gate = true
		if not pushers.is_empty():
			if last_owner >= 0 and (pushers.size() > 1 or not pushers.has(last_owner)):
				coop += 1
			last_owner = pushers[pushers.size() - 1]
		# 撑门：有人穿门时，同色压力板上站着另一个人
		var held := false
		for ge in gate_entries:
			var col := b.gate_colors[b.gate_index[ge[0]]]
			for pc in b.plates_by_color[col]:
				for k in A:
					if k != ge[1] and Rules.actor_pos(s, k) == pc:
						held = true
		if held:
			coop += 1
	out["coop"] = coop
	out["jumps"] = jumps
	out["echo_ratio"] = float(effective) / maxf(1.0, float(tape_used))
	out["uses_gate"] = uses_gate or b.gate_cells.is_empty()
	out["uses_pit"] = uses_pit or b.pits.is_empty()


## 每个回声都必需：少一个回声要么无解，要么最少拍数变多（拿不到三星）
static func fewer_ok(a: Dictionary, echoes: int) -> bool:
	if echoes == 0:
		return true
	match a.get("fewer", ""):
		"unsolvable":
			return true
		"solved":
			return int(a.get("fewer_beats", 0)) > int(a.get("beats", 0))
	return false


## 质量门槛（内置关卡用）。spec: min_beats, min_coop, min_ratio, min_jumps（最优解里回声跳坑的次数）
static func passes(a: Dictionary, spec: Dictionary, echoes: int) -> bool:
	if not a.get("ok", false):
		return false
	if not fewer_ok(a, echoes):
		return false
	if int(a["beats"]) < int(spec.get("min_beats", 6)) or int(a["beats"]) > int(spec.get("max_beats", 60)):
		return false
	if int(a["coop"]) < int(spec.get("min_coop", 1)):
		return false
	if echoes > 0 and float(a["echo_ratio"]) < float(spec.get("min_ratio", 0.5)):
		return false
	if int(a.get("jumps", 0)) < int(spec.get("min_jumps", 0)):
		return false
	return a["uses_gate"] and a["uses_pit"]


## 自制关卡"自动生成"的规格。elements 取自 pit / gate / multi / echo2；size：0 小、1 中、2 大
const SIZES := [[[4, 5], [3, 4]], [[5, 6], [4, 5]], [[6, 8], [5, 6]]]


static func spec_for(elements: Array, size: int, rng: RandomNumberGenerator) -> Dictionary:
	var sz: Array = SIZES[clampi(size, 0, SIZES.size() - 1)]
	var n := elements.size()
	var spec := {
		"w": rng.randi_range(sz[0][0], sz[0][1]), "h": rng.randi_range(sz[1][0], sz[1][1]),
		"boxes": 1, "echoes": 1, "min_beats": 6 + n, "max_beats": 40 + 10 * n,
		"min_coop": 1, "min_ratio": 0.4,
	}
	# 元素多、地图大时多放墙，状态空间小一些，生成快
	spec["density"] = rng.randf_range(0.6, 0.82) - 0.04 * (size + maxi(n - 1, 0))
	if "multi" in elements:
		spec["boxes"] = rng.randi_range(2, 3) if size >= 2 else 2
	if "pit" in elements:
		spec["pits"] = 1
	if "gate" in elements:
		spec["gates"] = 1
	if "echo2" in elements:
		spec["echoes"] = 2
		if "gate" in elements:
			spec["plates_per_color"] = 2
	return spec


## 关卡用到了哪些元素：pit / gate / multi（两个以上目标）/ echo2（两个以上回声）
static func elements_of(l: LevelData) -> Array:
	var pit := false
	var gate := false
	var goals := 0
	for y in l.height:
		for x in l.width:
			var t := l.get_tile(Vector2i(x, y))
			if t == LevelData.Tile.PIT:
				pit = true
			elif t >= LevelData.Tile.GATE_A:
				gate = true
			elif t == LevelData.Tile.GOAL:
				goals += 1
	var out: Array = []
	if pit:
		out.append("pit")
	if gate:
		out.append("gate")
	if goals >= 2:
		out.append("multi")
	if l.echoes >= 2:
		out.append("echo2")
	return out


## 按 spec_for 一直生成直到找到为止（或被取消）。返回 {"level", "analysis"} 或 {}
func generate_until(elements: Array, size: int, rng: RandomNumberGenerator) -> Dictionary:
	while not cancel_requested:
		var spec := spec_for(elements, size, rng)
		var r := generate(spec, rng, 4000)
		if r.is_empty():
			continue
		return {"level": minimize(r["level"], spec, 8000), "analysis": r["analysis"]}
	return {}


# ---------------------------------------------------------------- 随机候选

## spec: w, h（内部尺寸）, boxes, pits, gates（压力板颜色数 0–2）, plates_per_color, echoes, density
static func random_candidate(rng: RandomNumberGenerator, spec: Dictionary) -> LevelData:
	var iw := int(spec.get("w", 5))
	var ih := int(spec.get("h", 5))
	var l := LevelData.create_empty(iw + 2, ih + 2)
	l.echoes = int(spec.get("echoes", 1))
	var density := float(spec.get("density", rng.randf_range(0.62, 0.85)))
	var cells: Array[Vector2i] = []
	for y in range(1, ih + 1):
		for x in range(1, iw + 1):
			var p := Vector2i(x, y)
			if rng.randf() < density:
				cells.append(p)
			else:
				l.set_tile(p, LevelData.Tile.WALL)
	if not _connected(l):
		return null
	var pits := int(spec.get("pits", 0))
	var boxes := int(spec.get("boxes", 1))
	var gates := int(spec.get("gates", 0))
	var ppc := int(spec.get("plates_per_color", 1))
	var need := 1 + boxes * 2 + pits * 2 + gates * (1 + ppc) + 2
	if cells.size() < need:
		return null
	_shuffle(cells, rng)
	var k := 0
	for g in gates:
		# 闸门放在割点上（去掉它地图就断开），这样门才真的挡路
		var placed := false
		for j in range(k, cells.size()):
			var p: Vector2i = cells[j]
			l.set_tile(p, LevelData.Tile.WALL)
			var cut := not _connected(l)
			l.set_tile(p, LevelData.Tile.FLOOR)
			if cut:
				l.set_tile(p, LevelData.Tile.GATE_A + g)
				cells[j] = cells[k]
				cells[k] = p
				k += 1
				placed = true
				break
		if not placed:
			return null
		for q in ppc:
			l.set_tile(cells[k], LevelData.Tile.PLATE_A + g)
			k += 1
	for i in pits:
		l.set_tile(cells[k], LevelData.Tile.PIT)
		k += 1
	l.player = cells[k]
	k += 1
	for i in boxes + pits:
		l.boxes.append(cells[k])
		k += 1
	for i in boxes:
		l.set_tile(cells[k], LevelData.Tile.GOAL)
		k += 1
	if Validator.has_errors(Validator.check(l)):
		return null
	return l


static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


static func _connected(l: LevelData) -> bool:
	var start := Vector2i(-1, -1)
	var count := 0
	for y in l.height:
		for x in l.width:
			if l.get_tile(Vector2i(x, y)) != LevelData.Tile.WALL:
				count += 1
				if start.x < 0:
					start = Vector2i(x, y)
	if count == 0:
		return false
	var seen := {start: true}
	var q: Array[Vector2i] = [start]
	var i := 0
	while i < q.size():
		var p := q[i]
		i += 1
		for d in Board.DIRS:
			var n := p + d
			if l.in_bounds(n) and l.get_tile(n) != LevelData.Tile.WALL and not seen.has(n):
				seen[n] = true
				q.append(n)
	return q.size() == count


## 随机生成直到找到一个通过门槛的关卡或超时。返回 {"level", "analysis"} 或 {}
func generate(spec: Dictionary, rng: RandomNumberGenerator, budget_ms := 8000) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < budget_ms and not cancel_requested:
		var l := random_candidate(rng, spec)
		if l == null:
			continue
		# 先算少一个回声的情况：超时的直接丢掉
		var b := Board.new(l)
		var f := {}
		if l.echoes > 0:
			f = _solve(b, {"echoes": l.echoes - 1, "max_states": mini(200000, max_states)})
			if f["status"] != "unsolvable" and f["status"] != "solved":
				continue
		var a := analyze(l, false)
		a["fewer"] = f.get("status", "none")
		if f.get("status", "") == "solved":
			a["fewer_beats"] = f["beats"]
		a["fewer_ok"] = fewer_ok(a, l.echoes)
		if passes(a, spec, l.echoes):
			l.par = a["beats"]
			l.solution = a["solution"]
			l.verified = true
			return {"level": l, "analysis": a}
	return {}


## 逐格把无关的地板改成墙，只要"可解、最优拍数不变、每个回声仍必需、质量门槛仍满足"就保留
func minimize(l: LevelData, spec: Dictionary, budget_ms := 20000) -> LevelData:
	var t0 := Time.get_ticks_msec()
	var cur := l.duplicate_level()
	var base := analyze(cur)
	if not base.get("ok", false):
		return cur
	var beats: int = base["beats"]
	var changed := true
	while changed and not cancel_requested and Time.get_ticks_msec() - t0 < budget_ms:
		changed = false
		for y in range(cur.height):
			for x in range(cur.width):
				if cancel_requested or Time.get_ticks_msec() - t0 >= budget_ms:
					break
				var p := Vector2i(x, y)
				if cur.get_tile(p) != LevelData.Tile.FLOOR or p == cur.player or cur.has_box(p):
					continue
				cur.set_tile(p, LevelData.Tile.WALL)
				var ok := _connected(cur)
				var a: Dictionary = {}
				if ok:
					a = analyze(cur)
					ok = a.get("ok", false) and int(a["beats"]) == beats
					if ok and cur.echoes > 0:
						ok = a["fewer_ok"]
					if ok and not spec.is_empty():
						ok = passes(a, spec, cur.echoes)
				if ok:
					changed = true
					cur.solution = a["solution"]
				else:
					cur.set_tile(p, LevelData.Tile.FLOOR)
	_trim(cur)
	cur.par = beats
	cur.verified = true
	return cur


## 去掉四周多余的整行整列墙（保留一圈）
static func _trim(l: LevelData) -> void:
	var minx := l.width
	var miny := l.height
	var maxx := -1
	var maxy := -1
	for y in l.height:
		for x in l.width:
			if l.get_tile(Vector2i(x, y)) != LevelData.Tile.WALL:
				minx = mini(minx, x)
				miny = mini(miny, y)
				maxx = maxi(maxx, x)
				maxy = maxi(maxy, y)
	if maxx < 0:
		return
	var nx := maxi(minx - 1, 0)
	var ny := maxi(miny - 1, 0)
	var nw := mini(maxx + 2, l.width) - nx
	var nh := mini(maxy + 2, l.height) - ny
	if nx == 0 and ny == 0 and nw == l.width and nh == l.height:
		return
	var tiles := PackedByteArray()
	tiles.resize(nw * nh)
	for y in nh:
		for x in nw:
			tiles[y * nw + x] = l.get_tile(Vector2i(x + nx, y + ny))
	l.tiles = tiles
	l.width = nw
	l.height = nh
	l.player -= Vector2i(nx, ny)
	for i in l.boxes.size():
		l.boxes[i] -= Vector2i(nx, ny)
