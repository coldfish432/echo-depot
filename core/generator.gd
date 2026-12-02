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
## evaluate 不通过时按原因定向修改几轮（Repair）；0 = 不修
var repair_steps := 0
## 覆盖 spec_for 给出的规格（编辑器"按当前尺寸生成"：固定尺寸、箱子数、回声数）
var overrides := {}
## 严格尺寸（含外圈墙）：结果必须正好这么大，而且每一行、每一列都有可走的格子（不靠补墙凑尺寸）。
## (0, 0) = 不限，按大小档
var exact_size := Vector2i.ZERO
## 上一次 evaluate 没通过的原因（fewer_limit / main_<状态> / fewer_not_needed / unused / short / long / coop / ratio / jumps）
var last_reject := ""
## evaluate 最近一次的结果（含求解得到的最优解、少一个回声的解），给定向修改用
var last_analysis: Dictionary = {}
var last_fewer: Dictionary = {}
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


## passes 不通过的原因
static func reject_reason(a: Dictionary, spec: Dictionary, echoes: int) -> String:
	if not a.get("ok", false):
		return "main_" + str(a.get("status", "?"))
	if not fewer_ok(a, echoes):
		return "fewer_not_needed"
	if not (a["uses_gate"] and a["uses_pit"]):
		return "unused"
	if int(a["beats"]) < int(spec.get("min_beats", 6)):
		return "short"
	if int(a["beats"]) > int(spec.get("max_beats", 60)):
		return "long"
	if int(a["coop"]) < int(spec.get("min_coop", 1)):
		return "coop"
	if echoes > 0 and float(a["echo_ratio"]) < float(spec.get("min_ratio", 0.5)):
		return "ratio"
	return "jumps"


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


## spec_for + overrides
func make_spec(elements: Array, size: int, rng: RandomNumberGenerator) -> Dictionary:
	var spec := spec_for(elements, size, rng)
	spec.merge(overrides, true)
	return spec


## 按 spec_for 一直生成直到找到为止（或被取消）。seeds：附近找图用的好关卡（LevelData）。返回 {"level", "analysis"} 或 {}
func generate_until(elements: Array, size: int, rng: RandomNumberGenerator, seeds: Array = []) -> Dictionary:
	while not cancel_requested:
		var r := try_once(elements, size, rng, seeds)
		if r.is_empty():
			continue
		var m := finalize(r, elements, size, rng)
		if not m.is_empty():
			return m
	return {}


## 试一张候选：有种子时大部分在种子附近变异，否则随机出图。通过返回 {"level", "analysis"}
## size = -1：不限大小档（尺寸由 overrides 给定）
func try_once(elements: Array, size: int, rng: RandomNumberGenerator, seeds: Array = []) -> Dictionary:
	var spec := make_spec(elements, size, rng)
	var l: LevelData = null
	if not seeds.is_empty() and rng.randf() < 0.8:
		l = mutate(seeds[rng.randi_range(0, seeds.size() - 1)], elements, rng)
		if l != null and size >= 0 and LevelLibrary.size_of(l) != size:
			l = null
	else:
		l = random_candidate(rng, spec)
	if l == null or not fits_exact(l):
		return {}
	return evaluate_or_repair(l, spec, rng)


## evaluate；不通过且开了 repair_steps 时，按拒绝原因定向修改再验证
func evaluate_or_repair(l: LevelData, spec: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var r := evaluate(l, spec)
	if r.is_empty() and repair_steps > 0:
		r = Repair.run(self, l, spec, rng, repair_steps)
	return r


## 通过的候选做地图最小化；结果的大小必须正好是 size（缩到更小一档就用没缩的）。不合格返回 {}
func finalize(r: Dictionary, elements: Array, size: int, rng: RandomNumberGenerator) -> Dictionary:
	var spec := make_spec(elements, size, rng)
	var m := minimize(r["level"], spec, 8000)
	if exact_size != Vector2i.ZERO:
		return {"level": m, "analysis": r["analysis"]} if Vector2i(m.width, m.height) == exact_size else {}
	if size >= 0 and LevelLibrary.size_of(m) != size:
		m = r["level"]
		_trim(m)
		if LevelLibrary.size_of(m) != size:
			return {}
	return {"level": m, "analysis": r["analysis"]}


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
		var r := evaluate(l, spec)
		if not r.is_empty():
			return r
	return {}


## 检查一张候选图：先算少一个回声（超时直接丢），再算最优解和质量门槛。通过返回 {"level", "analysis"}，否则 {}
func evaluate(l: LevelData, spec: Dictionary) -> Dictionary:
	var b := Board.new(l)
	var f := {}
	last_analysis = {}
	last_fewer = {}
	if l.echoes > 0:
		f = _solve(b, {"echoes": l.echoes - 1, "max_states": mini(200000, max_states)})
		last_fewer = f
		if f["status"] != "unsolvable" and f["status"] != "solved":
			last_reject = "fewer_" + str(f["status"])
			return {}
	var a := analyze(l, false)
	last_analysis = a
	a["fewer"] = f.get("status", "none")
	if f.get("status", "") == "solved":
		a["fewer_beats"] = f["beats"]
	a["fewer_ok"] = fewer_ok(a, l.echoes)
	if not passes(a, spec, l.echoes):
		last_reject = reject_reason(a, spec, l.echoes)
		return {}
	l.par = a["beats"]
	l.solution = a["solution"]
	l.verified = true
	return {"level": l, "analysis": a}


## 在一张好关卡附近找新关卡：补上缺的元素，再随机改 1–3 处（墙/地板互换、挪起点/箱子/目标）。
## 好关卡的"邻居"通过门槛的概率比完全随机的图高得多。不合法返回 null
static func mutate(src: LevelData, elements: Array, rng: RandomNumberGenerator) -> LevelData:
	var l := src.duplicate_level()
	l.solution = {}
	l.verified = false
	l.par = 0
	var have := elements_of(l)
	for e in elements:
		if e in have:
			continue
		match e:
			"echo2":
				l.echoes = 2
				# 双回声的闸门：每种颜色再加一块板
				for col in 3:
					if _has_tile(l, LevelData.Tile.GATE_A + col):
						var p := _free_cell(l, rng)
						if p.x < 0:
							return null
						l.set_tile(p, LevelData.Tile.PLATE_A + col)
			"multi", "pit":
				var p := _free_cell(l, rng)
				if p.x < 0:
					return null
				l.set_tile(p, LevelData.Tile.GOAL if e == "multi" else LevelData.Tile.PIT)
				var q := _free_cell(l, rng)
				if q.x < 0:
					return null
				l.boxes.append(q)
			"gate":
				var cut := Vector2i(-1, -1)
				for i in 40:
					var p := _free_cell(l, rng)
					if p.x < 0:
						break
					l.set_tile(p, LevelData.Tile.WALL)
					var is_cut := not _connected(l)
					l.set_tile(p, LevelData.Tile.FLOOR)
					if is_cut:
						cut = p
						break
				if cut.x < 0:
					return null
				l.set_tile(cut, LevelData.Tile.GATE_A)
				for i in (2 if l.echoes >= 2 else 1):
					var p := _free_cell(l, rng)
					if p.x < 0:
						return null
					l.set_tile(p, LevelData.Tile.PLATE_A)
	for i in rng.randi_range(1, 3):
		match rng.randi_range(0, 3):
			0:
				var p := Vector2i(rng.randi_range(1, l.width - 2), rng.randi_range(1, l.height - 2))
				var t := l.get_tile(p)
				if t == LevelData.Tile.WALL:
					l.set_tile(p, LevelData.Tile.FLOOR)
				elif t == LevelData.Tile.FLOOR and p != l.player and not l.has_box(p):
					l.set_tile(p, LevelData.Tile.WALL)
			1:
				var p := _free_cell(l, rng)
				if p.x >= 0:
					l.player = p
			2:
				var p := _free_cell(l, rng)
				if p.x >= 0 and not l.boxes.is_empty():
					l.boxes[rng.randi_range(0, l.boxes.size() - 1)] = p
			3:
				var goals: Array[Vector2i] = []
				for y in l.height:
					for x in l.width:
						if l.get_tile(Vector2i(x, y)) == LevelData.Tile.GOAL:
							goals.append(Vector2i(x, y))
				var p := _free_cell(l, rng)
				if p.x >= 0 and not goals.is_empty():
					l.set_tile(goals[rng.randi_range(0, goals.size() - 1)], LevelData.Tile.FLOOR)
					l.set_tile(p, LevelData.Tile.GOAL)
	if not _connected(l) or Validator.has_errors(Validator.check(l)):
		return null
	return l


static func _has_tile(l: LevelData, t: int) -> bool:
	return t in l.tiles


## 随机一个空地板（不是起点、没有箱子）；找不到返回 (-1, -1)
static func _free_cell(l: LevelData, rng: RandomNumberGenerator) -> Vector2i:
	var cells: Array[Vector2i] = []
	for y in l.height:
		for x in l.width:
			var p := Vector2i(x, y)
			if l.get_tile(p) == LevelData.Tile.FLOOR and p != l.player and not l.has_box(p):
				cells.append(p)
	if cells.is_empty():
		return Vector2i(-1, -1)
	return cells[rng.randi_range(0, cells.size() - 1)]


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
				# 严格尺寸：不能把某一行 / 某一列变成全是墙（那样地图就缩了）
				if ok and exact_size != Vector2i.ZERO:
					ok = _line_open(cur, Vector2i(x, -1)) and _line_open(cur, Vector2i(-1, y))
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


## 第 x 列（p.y < 0）或第 y 行（p.x < 0）上还有不是墙的格子
static func _line_open(l: LevelData, p: Vector2i) -> bool:
	if p.y < 0:
		for y in l.height:
			if l.get_tile(Vector2i(p.x, y)) != LevelData.Tile.WALL:
				return true
		return false
	for x in l.width:
		if l.get_tile(Vector2i(x, p.y)) != LevelData.Tile.WALL:
			return true
	return false


## 裁掉多余的墙之后正好是 exact_size（每行每列都用上）
func fits_exact(l: LevelData) -> bool:
	if exact_size == Vector2i.ZERO:
		return true
	var t := l.duplicate_level()
	_trim(t)
	return Vector2i(t.width, t.height) == exact_size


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
