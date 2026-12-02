class_name BoardView
extends Control
## 棋盘绘制与动画。只负责"看起来是什么样"，规则判定全部来自 Rules。
## 两种用法：
##   游戏：bind_session(session) 后，每拍调用 play_events(events)
##   编辑器：show_level(level)，显示静态关卡（可叠加悬停格、错误标记）

signal cell_clicked(cell: Vector2i, button: int)
signal cell_hovered(cell: Vector2i)
signal cell_dragged(cell: Vector2i, button: int)
signal mouse_released(cell: Vector2i, button: int)

const BOX_COLOR := Color("b8956a")
const BOX_DARK := Color("6e5638")
const FLOOR_A := Color("1b2029")
const FLOOR_B := Color("1d232c")
const WALL_TOP := Color("3a4351")
const WALL_SIDE := Color("272e39")
const GOAL_COLOR := Color("9fb3c8")

var session: PlaySession
var level: LevelData
var board: Board
var editor_mode := false
var max_cell := 112.0
var show_grid := false
var thumbnail := false
var sel_rect := Rect2i()
var sel_color := Color.WHITE

var hover_cell := Vector2i(-1, -1)
var marks: Dictionary = {}           # Vector2i -> Color（编辑器错误标记）
var preview_paths: Array = []        # 每个回声的预演格子序列
var hint: Dictionary = {}
## 教学残影：TutorialGuide.ghosts() 的结果
var guide: Array = []

var cell := 64.0
var origin := Vector2.ZERO

# 视觉状态（单位：格）
var _actor_vis: Array = []           # [{pos: Vector2, face: int, trail: Array}]
var _box_vis: Array = []             # [{pos: Vector2, scale: float, alpha: float}]
var _gate_open: PackedFloat32Array = PackedFloat32Array()
var _pit_fill: PackedFloat32Array = PackedFloat32Array()
var _goal_glow: PackedFloat32Array = PackedFloat32Array()
var _anims: Array = []
var _time := 0.0
var _win_t := -1.0
var _spawn_t := -1.0
var _drag_button := 0


func _ready() -> void:
	# 缩略图只是展示：不接收鼠标，不画悬停框
	mouse_filter = Control.MOUSE_FILTER_IGNORE if thumbnail else Control.MOUSE_FILTER_STOP
	resized.connect(_layout)
	set_process(true)


# ---------------------------------------------------------------- 绑定

func bind_session(s: PlaySession) -> void:
	session = s
	level = s.level
	board = s.board
	editor_mode = false
	snap()


func show_level(l: LevelData) -> void:
	level = l
	board = null
	session = null
	editor_mode = true
	_layout()
	queue_redraw()


## 立即对齐到当前逻辑局面（撤销、重开、倒带后）
func snap(spawn := false) -> void:
	_anims.clear()
	_win_t = -1.0
	var s := session.state
	_actor_vis = []
	for i in Rules.actor_count(s):
		var c := Rules.actor_pos(s, i)
		if c < 0:
			# 已经跳进坑的回声
			_actor_vis.append({"pos": Vector2(-10, -10), "face": 1, "trail": [], "bump": Vector2.ZERO, "alpha": 0.0, "scale": 1.0})
		else:
			_actor_vis.append({"pos": Vector2(board.cell_pos[c]), "face": 1, "trail": [], "bump": Vector2.ZERO, "alpha": 1.0, "scale": 1.0})
	_box_vis = []
	var off := Rules.box_offset(s)
	for i in Rules.box_count(s):
		var c := s[off + i]
		if c < 0:
			_box_vis.append({"pos": Vector2(-10, -10), "scale": 0.0, "alpha": 0.0})
		else:
			_box_vis.append({"pos": Vector2(board.cell_pos[c]), "scale": 1.0, "alpha": 1.0})
	_gate_open.resize(board.gate_cells.size())
	for gi in board.gate_cells.size():
		_gate_open[gi] = 1.0 if ((s[Rules.GATES] >> gi) & 1) == 1 else 0.0
	_pit_fill.resize(board.pits.size())
	for pi in board.pits.size():
		_pit_fill[pi] = 1.0 if ((s[Rules.PITS] >> pi) & 1) == 1 else 0.0
	_goal_glow.resize(board.goals.size())
	for gi in board.goals.size():
		_goal_glow[gi] = 1.0 if Rules.box_at(s, board.goals[gi]) >= 0 else 0.0
	_spawn_t = _time if spawn else -1.0
	_layout()
	queue_redraw()


func is_animating() -> bool:
	return not _anims.is_empty()


# ---------------------------------------------------------------- 动画

func play_events(events: Array) -> void:
	var scale := Settings.anim_scale()
	if scale <= 0.0:
		snap()
		for e in events:
			if e["kind"] == "won":
				_win_t = _time
		return
	var dur := 0.11 * scale
	# 动作顺序：玩家 → 回声 N → … → 回声 1，每个人稍微错开，表现结算顺序
	var order_delay := {}
	var n := Rules.actor_count(session.state)
	order_delay[0] = 0.0
	var k := 1
	for i in range(n - 1, 0, -1):
		order_delay[i] = 0.045 * k * scale
		k += 1
	var cur_actor := 0
	for e in events:
		var kind: String = e["kind"]
		if e.has("actor"):
			cur_actor = e["actor"]
		var delay: float = order_delay.get(cur_actor, 0.0)
		match kind:
			"move", "push":
				var a: Dictionary = _actor_vis[e["actor"]]
				var to := Vector2(board.cell_pos[e["to"]])
				a["face"] = _dir_of(board.cell_pos[e["from"]], board.cell_pos[e["to"]])
				var trail: Array = a["trail"]
				trail.push_front({"pos": Vector2(board.cell_pos[e["from"]]), "t": _time + delay})
				if trail.size() > 4:
					trail.resize(4)
				_anim_actor(e["actor"], to, delay, dur)
				if kind == "push":
					_anim_box(e["box"], Vector2(board.cell_pos[e["box_to"]]), delay, dur)
					Sfx.play("push", 1.0 if e["actor"] == 0 else 0.85)
				elif e["actor"] == 0:
					Sfx.play("step")
			"bump":
				_actor_vis[e["actor"]]["face"] = e["dir"] + 1
				_anims.append({"type": "bump", "i": e["actor"], "dir": Vector2(Board.DIRS[e["dir"]]), "t0": _time + delay, "dur": dur * 1.2})
				if e["actor"] == 0:
					Sfx.play("bump")
			"jump":
				_anims.append({"type": "jump", "i": e["actor"], "t0": _time + delay + dur * 0.7, "dur": dur * 2.2})
				_anims.append({"type": "pit", "i": board.pit_index[e["pit"]], "t0": _time + delay + dur * 1.6, "dur": dur * 1.5})
				Sfx.play("fall", 0.8)
			"fall":
				_anims.append({"type": "fall", "i": e["box"], "t0": _time + delay + dur * 0.7, "dur": dur * 2.2})
				_anims.append({"type": "pit", "i": board.pit_index[e["pit"]], "t0": _time + delay + dur * 1.6, "dur": dur * 1.5})
				Sfx.play("fall")
			"gate":
				_anims.append({"type": "gate", "i": e["gate"], "to": 1.0 if e["open"] else 0.0, "from": _gate_open[e["gate"]], "t0": _time + delay, "dur": dur * 1.6})
				Sfx.play("gate_open" if e["open"] else "gate_close")
			"won":
				_win_t = _time + dur
	# 目标亮灯
	var s := session.state
	for gi in board.goals.size():
		var on := 1.0 if Rules.box_at(s, board.goals[gi]) >= 0 else 0.0
		if on != _goal_glow[gi]:
			_anims.append({"type": "glow", "i": gi, "from": _goal_glow[gi], "to": on, "t0": _time + dur, "dur": dur * 2.0})
			Sfx.play("goal" if on > 0.5 else "ungoal")
	queue_redraw()


func _dir_of(a: Vector2i, b: Vector2i) -> int:
	var d := b - a
	for i in 4:
		if Board.DIRS[i] == d:
			return i + 1
	return 1


func _anim_actor(i: int, to: Vector2, delay: float, dur: float) -> void:
	_anims.append({"type": "actor", "i": i, "from": _actor_vis[i]["pos"], "to": to, "t0": _time + delay, "dur": dur})


func _anim_box(i: int, to: Vector2, delay: float, dur: float) -> void:
	_anims.append({"type": "box", "i": i, "from": _box_vis[i]["pos"], "to": to, "t0": _time + delay, "dur": dur})


func _process(delta: float) -> void:
	_time += delta
	var any := false
	var keep: Array = []
	for a in _anims:
		var k := clampf((_time - a["t0"]) / maxf(a["dur"], 0.0001), 0.0, 1.0)
		if _time < a["t0"]:
			keep.append(a)
			any = true
			continue
		var e := _ease(k)
		match a["type"]:
			"actor":
				_actor_vis[a["i"]]["pos"] = (a["from"] as Vector2).lerp(a["to"], e)
			"box":
				_box_vis[a["i"]]["pos"] = (a["from"] as Vector2).lerp(a["to"], e)
			"bump":
				_actor_vis[a["i"]]["bump"] = a["dir"] * sin(k * PI) * 0.14
			"fall":
				_box_vis[a["i"]]["scale"] = lerpf(1.0, 0.25, k)
				_box_vis[a["i"]]["alpha"] = 1.0 - k
			"jump":
				_actor_vis[a["i"]]["scale"] = lerpf(1.0, 0.3, k)
				_actor_vis[a["i"]]["alpha"] = 1.0 - k
			"pit":
				_pit_fill[a["i"]] = k
			"gate":
				_gate_open[a["i"]] = lerpf(a["from"], a["to"], e)
			"glow":
				_goal_glow[a["i"]] = lerpf(a["from"], a["to"], k)
		if k < 1.0:
			keep.append(a)
		any = true
	_anims = keep
	if any or _win_t >= 0.0 or _spawn_t >= 0.0 or not preview_paths.is_empty() or not hint.is_empty() or session != null:
		queue_redraw()


static func _ease(k: float) -> float:
	return 1.0 - pow(1.0 - k, 3.0)


# ---------------------------------------------------------------- 布局与输入

func _layout() -> void:
	if level == null:
		return
	var pad := 4.0 if thumbnail else 24.0
	var avail := size - Vector2(pad, pad) * 2.0
	cell = floorf(minf(avail.x / level.width, avail.y / level.height))
	cell = clampf(cell, 12.0, max_cell)
	var board_px := Vector2(level.width, level.height) * cell
	origin = ((size - board_px) * 0.5).floor()
	queue_redraw()


func cell_to_px(p: Vector2) -> Vector2:
	return origin + p * cell


func px_to_cell(px: Vector2) -> Vector2i:
	var p := (px - origin) / cell
	return Vector2i(floori(p.x), floori(p.y))


func _gui_input(event: InputEvent) -> void:
	if level == null:
		return
	if event is InputEventMouseMotion:
		var c := px_to_cell(event.position)
		if c != hover_cell:
			hover_cell = c
			cell_hovered.emit(c)
			if _drag_button != 0 and level.in_bounds(c):
				cell_dragged.emit(c, _drag_button)
			queue_redraw()
	elif event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if event.pressed:
				var c := px_to_cell(event.position)
				_drag_button = event.button_index
				if level.in_bounds(c):
					cell_clicked.emit(c, event.button_index)
			elif event.button_index == _drag_button:
				_drag_button = 0
				mouse_released.emit(px_to_cell(event.position), event.button_index)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		hover_cell = Vector2i(-1, -1)
		queue_redraw()


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	if level == null:
		return
	_draw_tiles()
	if editor_mode:
		_draw_editor_entities()
	elif session != null:
		_draw_preview()
		_draw_boxes()
		_draw_guide()
		_draw_actors()
		_draw_hint()
		_draw_win()
	if editor_mode and not thumbnail and level.in_bounds(hover_cell):
		var r := Rect2(cell_to_px(Vector2(hover_cell)), Vector2(cell, cell))
		draw_rect(r.grow(-1), Color(1, 1, 1, 0.5), false, 2.0)
	if sel_rect.size != Vector2i.ZERO:
		var sr := Rect2(cell_to_px(Vector2(sel_rect.position)), Vector2(sel_rect.size) * cell)
		draw_rect(sr, Color(sel_color, 0.12), true)
		draw_rect(sr, sel_color, false, 2.0)
	for p in marks:
		var r := Rect2(cell_to_px(Vector2(p)), Vector2(cell, cell)).grow(-3)
		draw_rect(r, Color(marks[p], 0.18), true)
		draw_rect(r, marks[p], false, 2.5)


func _is_solid(p: Vector2i) -> bool:
	return level.get_tile(p) == LevelData.Tile.WALL


func _near_floor(p: Vector2i) -> bool:
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var q := p + Vector2i(dx, dy)
			if level.in_bounds(q) and not _is_solid(q):
				return true
	return false


func _draw_tiles() -> void:
	var w := level.width
	var h := level.height
	# 地板
	for y in h:
		for x in w:
			var p := Vector2i(x, y)
			if _is_solid(p):
				continue
			var r := Rect2(cell_to_px(Vector2(p)), Vector2(cell, cell))
			draw_rect(r, FLOOR_A if (x + y) % 2 == 0 else FLOOR_B, true)
	# 墙：只画贴着地板的墙，外面是虚空
	for y in h:
		for x in w:
			var p := Vector2i(x, y)
			if not _is_solid(p) or (not editor_mode and not _near_floor(p)):
				continue
			if editor_mode and not _near_floor(p):
				if thumbnail:
					continue
				var er := Rect2(cell_to_px(Vector2(p)), Vector2(cell, cell))
				draw_rect(er.grow(-1), Color(1, 1, 1, 0.025), true)
				continue
			_draw_wall(p)
	# 机关
	var gate_i := 0
	var pit_i := 0
	var goal_i := 0
	for y in h:
		for x in w:
			var p := Vector2i(x, y)
			var t := level.get_tile(p)
			var r := Rect2(cell_to_px(Vector2(p)), Vector2(cell, cell))
			match t:
				LevelData.Tile.GOAL:
					var glow := 0.0
					if board != null and goal_i < _goal_glow.size():
						glow = _goal_glow[goal_i]
					_draw_goal(r, glow)
					goal_i += 1
				LevelData.Tile.PIT:
					var fill := 0.0
					if board != null and pit_i < _pit_fill.size():
						fill = _pit_fill[pit_i]
					_draw_pit(r, fill)
					pit_i += 1
				LevelData.Tile.PLATE_A, LevelData.Tile.PLATE_B, LevelData.Tile.PLATE_C:
					var col := t - LevelData.Tile.PLATE_A
					var pressed := false
					if session != null:
						pressed = Rules.occupied(session.state, board.index_of(p))
					_draw_plate(r, col, pressed)
				LevelData.Tile.GATE_A, LevelData.Tile.GATE_B, LevelData.Tile.GATE_C:
					var open := 0.0
					if board != null and gate_i < _gate_open.size():
						open = _gate_open[gate_i]
					_draw_gate(r, t - LevelData.Tile.GATE_A, open)
					gate_i += 1
	if show_grid:
		for x in w + 1:
			draw_line(cell_to_px(Vector2(x, 0)), cell_to_px(Vector2(x, h)), Color(1, 1, 1, 0.05), 1.0)
		for y in h + 1:
			draw_line(cell_to_px(Vector2(0, y)), cell_to_px(Vector2(w, y)), Color(1, 1, 1, 0.05), 1.0)


func _draw_wall(p: Vector2i) -> void:
	# 墙体连成一片：顶面统一颜色，只在朝向地板的边上画立面和描边
	var r := Rect2(cell_to_px(Vector2(p)), Vector2(cell, cell))
	var open := func(d: Vector2i) -> bool:
		var q := p + d
		return level.in_bounds(q) and not _is_solid(q)
	var below_open: bool = open.call(Vector2i(0, 1))
	var face := cell * 0.24 if below_open else 0.0
	draw_rect(Rect2(r.position, Vector2(cell, cell - face)), WALL_TOP, true)
	# 很淡的砖缝，让大片墙不显得空
	if (p.x + p.y * 3) % 5 == 0:
		draw_rect(Rect2(r.position + Vector2(cell * 0.18, cell * 0.2), Vector2(cell * 0.4, cell * 0.06)), Color(1, 1, 1, 0.03), true)
	var edge := Color(1, 1, 1, 0.13)
	var lw := maxf(1.5, cell * 0.035)
	if open.call(Vector2i(0, -1)):
		draw_line(r.position, r.position + Vector2(cell, 0), edge, lw)
	if open.call(Vector2i(-1, 0)):
		draw_line(r.position, r.position + Vector2(0, cell - face), edge, lw)
	if open.call(Vector2i(1, 0)):
		draw_line(r.position + Vector2(cell, 0), r.position + Vector2(cell, cell - face), edge, lw)
	if below_open:
		var fr := Rect2(r.position + Vector2(0, cell - face), Vector2(cell, face))
		draw_rect(fr, WALL_SIDE, true)
		draw_line(fr.position, fr.position + Vector2(cell, 0), Color(1, 1, 1, 0.08), lw)
		var sr := Rect2(cell_to_px(Vector2(p + Vector2i(0, 1))), Vector2(cell, cell * 0.16))
		draw_rect(sr, Color(0, 0, 0, 0.3), true)


func _draw_goal(r: Rect2, glow: float) -> void:
	var c := r.get_center()
	var col := GOAL_COLOR.lerp(UI.GOOD, glow)
	var s := cell * 0.30
	var pts := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, 0), c + Vector2(0, s), c + Vector2(-s, 0), c + Vector2(0, -s)])
	draw_polyline(pts, Color(col, 0.85), maxf(2.0, cell * 0.045), true)
	draw_circle(c, cell * 0.06, Color(col, 0.8))
	if glow > 0.0:
		draw_circle(c, cell * 0.46, Color(UI.GOOD, 0.10 * glow))


func _draw_pit(r: Rect2, fill: float) -> void:
	var inner := r.grow(-cell * 0.06)
	draw_rect(inner, Color("07090c"), true)
	for i in 4:
		var g := inner.grow(-cell * 0.07 * (i + 1))
		draw_rect(g, Color(0, 0, 0, 0.35), true)
	draw_rect(inner, Color(1, 1, 1, 0.06), false, 1.5)
	if fill > 0.0:
		var f := inner.grow(-cell * 0.02)
		draw_rect(f, Color(BOX_DARK.darkened(0.25), fill), true)
		var a := Color(BOX_COLOR.darkened(0.45), fill)
		draw_line(f.position, f.end, a, maxf(1.5, cell * 0.04))
		draw_line(Vector2(f.end.x, f.position.y), Vector2(f.position.x, f.end.y), a, maxf(1.5, cell * 0.04))


func _draw_plate(r: Rect2, col: int, pressed: bool) -> void:
	var c: Color = UI.GATE_COLORS[col]
	var pr := r.grow(-cell * (0.2 if pressed else 0.16))
	draw_rect(pr, Color(c, 0.22 if pressed else 0.12), true)
	draw_rect(pr, Color(c, 0.95 if pressed else 0.6), false, maxf(2.0, cell * 0.04))
	_draw_symbol(r.get_center(), col, cell * 0.12, Color(c, 1.0 if pressed else 0.75))


func _draw_gate(r: Rect2, col: int, open: float) -> void:
	var c: Color = UI.GATE_COLORS[col]
	var frame := r.grow(-cell * 0.04)
	draw_rect(Rect2(frame.position, Vector2(cell * 0.1, frame.size.y)), Color(c, 0.5), true)
	draw_rect(Rect2(Vector2(frame.end.x - cell * 0.1, frame.position.y), Vector2(cell * 0.1, frame.size.y)), Color(c, 0.5), true)
	var bars := 3
	var span := frame.size.x - cell * 0.2
	for i in bars:
		var x := frame.position.x + cell * 0.1 + span * (i + 0.5) / bars
		var hgt := frame.size.y * (1.0 - open)
		if hgt > 1.0:
			draw_rect(Rect2(Vector2(x - cell * 0.05, frame.position.y), Vector2(cell * 0.1, hgt)), c.darkened(0.1), true)
	if open < 0.5:
		var sc := r.get_center()
		draw_circle(sc, cell * 0.15, Color("12151b"))
		_draw_symbol(sc, col, cell * 0.09, c)
	else:
		draw_rect(frame.grow(-cell * 0.12), Color(c, 0.06 * open), true)


func _draw_symbol(c: Vector2, col: int, s: float, color: Color) -> void:
	match col:
		0:
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.95, s * 0.75), c + Vector2(-s * 0.95, s * 0.75)]), color)
		1:
			draw_circle(c, s * 0.85, color)
		2:
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, 0), c + Vector2(0, s), c + Vector2(-s, 0)]), color)


func _draw_box_at(p: Vector2, scale := 1.0, alpha := 1.0, on_goal := false) -> void:
	var size := cell * 0.78 * scale
	var r := Rect2(cell_to_px(p) + Vector2(cell, cell) * 0.5 - Vector2(size, size) * 0.5, Vector2(size, size))
	var sh := StyleBoxFlat.new()
	draw_rect(Rect2(r.position + Vector2(0, cell * 0.06), r.size), Color(0, 0, 0, 0.3 * alpha), true)
	sh.bg_color = Color(BOX_COLOR if not on_goal else BOX_COLOR.lerp(UI.GOOD, 0.35), alpha)
	sh.set_corner_radius_all(int(cell * 0.1))
	sh.border_color = Color(BOX_DARK if not on_goal else UI.GOOD.darkened(0.2), alpha)
	sh.set_border_width_all(maxi(2, int(cell * 0.05)))
	sh.anti_aliasing = true
	draw_style_box(sh, r)
	var inner := r.grow(-size * 0.2)
	var lc := Color(BOX_DARK, 0.7 * alpha)
	draw_rect(inner, lc, false, maxf(1.5, cell * 0.03))
	draw_line(inner.position, inner.end, lc, maxf(1.5, cell * 0.03))
	if on_goal:
		draw_rect(r.grow(cell * 0.04), Color(UI.GOOD, 0.35 * alpha), false, 2.0)


func _draw_boxes() -> void:
	for i in _box_vis.size():
		var b: Dictionary = _box_vis[i]
		if b["alpha"] <= 0.01:
			continue
		var on_goal := false
		var gp := Vector2i(roundi(b["pos"].x), roundi(b["pos"].y))
		if (b["pos"] - Vector2(gp)).length() < 0.05 and level.get_tile(gp) == LevelData.Tile.GOAL:
			on_goal = true
		_draw_box_at(b["pos"], b["scale"], b["alpha"], on_goal)


func actor_color(i: int) -> Color:
	if i == 0:
		return UI.PLAYER
	return UI.ECHO1 if i == 1 else UI.ECHO2


func _draw_actor_body(center: Vector2, col: Color, face: int, alpha: float, label := "") -> void:
	var rad := cell * 0.30
	draw_circle(center + Vector2(0, cell * 0.06), rad, Color(0, 0, 0, 0.3 * alpha))
	draw_circle(center, rad, Color(col, alpha))
	draw_circle(center, rad * 0.72, Color(col.lightened(0.18), alpha))
	var dir := Vector2(Board.DIRS[clampi(face - 1, 0, 3)])
	var eye := center + dir * rad * 0.42
	draw_circle(eye, rad * 0.2, Color(Color("10131a"), alpha))
	if label != "":
		var f := UI.font(700)
		var fs := int(cell * 0.22)
		var ts := f.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		draw_string(f, center - dir * rad * 0.35 - Vector2(ts.x * 0.5, -fs * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(Color("10131a"), alpha * 0.85))


func _draw_actors() -> void:
	var n := _actor_vis.size()
	var spawn := 1.0
	if _spawn_t >= 0.0:
		spawn = clampf((_time - _spawn_t) / 0.35, 0.0, 1.0)
		if spawn >= 1.0:
			_spawn_t = -1.0
	# 回声先画（在下面），玩家最后画
	for i in range(n - 1, -1, -1):
		var a: Dictionary = _actor_vis[i]
		if a["alpha"] <= 0.0:
			continue
		var col := actor_color(i)
		var center := cell_to_px(a["pos"] + a["bump"]) + Vector2(cell, cell) * 0.5
		if i > 0:
			for tp in a["trail"]:
				var age: float = _time - tp["t"]
				var fade := clampf(1.0 - age / 0.35, 0.0, 1.0)
				if fade > 0.0:
					draw_circle(cell_to_px(tp["pos"]) + Vector2(cell, cell) * 0.5, cell * 0.22, Color(col, 0.18 * fade))
			var pulse := 0.72 + 0.06 * sin(_time * 3.0 + i)
			if a["scale"] < 1.0:
				# 跳坑：缩小、淡出
				draw_set_transform(center * (1.0 - a["scale"]), 0.0, Vector2.ONE * a["scale"])
			_draw_actor_body(center, col, a["face"], pulse * spawn * a["alpha"], str(i))
			draw_set_transform(Vector2.ZERO)
			if a["alpha"] >= 1.0:
				_draw_echo_next(i, center, col)
		else:
			# 录制时跳坑：缩小、淡出（随后自动倒带）
			if a["scale"] < 1.0:
				draw_set_transform(center * (1.0 - a["scale"]), 0.0, Vector2.ONE * a["scale"])
			_draw_actor_body(center, col, a["face"], a["alpha"])
			draw_set_transform(Vector2.ZERO)


func _draw_echo_next(i: int, center: Vector2, col: Color) -> void:
	if session == null or is_animating():
		return
	var top := center + Vector2(0, -cell * 0.5)
	if session.echo_tape_done(i):
		var s := cell * 0.07
		draw_rect(Rect2(top - Vector2(s, s), Vector2(s, s) * 2.0), Color(col, 0.7), true)
		return
	var act := session.echo_next_action(i)
	if act == Rules.W:
		draw_circle(top, cell * 0.05, Color(col, 0.85))
		draw_circle(top + Vector2(cell * 0.12, 0), cell * 0.05, Color(col, 0.85))
		draw_circle(top - Vector2(cell * 0.12, 0), cell * 0.05, Color(col, 0.85))
		return
	var d := Vector2(Board.DIRS[act - 1])
	var pushes := false
	var me := Rules.actor_pos(session.state, i)
	if me < 0:
		return
	var q := board.nb[me * 4 + act - 1]
	if q >= 0 and Rules.box_at(session.state, q) >= 0:
		pushes = true
	var c := UI.PLAYER if pushes else col
	var tip := center + d * cell * 0.5
	_draw_arrow(center + d * cell * 0.3, tip, c, cell * 0.12)


func _draw_arrow(from: Vector2, to: Vector2, c: Color, head: float, width := 0.0) -> void:
	var d := (to - from).normalized()
	var n := Vector2(-d.y, d.x)
	if width > 0.0:
		draw_line(from, to - d * head * 0.8, c, width, true)
	draw_colored_polygon(PackedVector2Array([to, to - d * head * 1.4 + n * head, to - d * head * 1.4 - n * head]), c)


func _draw_preview() -> void:
	for k in preview_paths.size():
		var path: Array = preview_paths[k]
		var col := actor_color(k + 1)
		var pts := PackedVector2Array()
		for c in path:
			pts.append(cell_to_px(Vector2(board.cell_pos[c])) + Vector2(cell, cell) * 0.5)
		if pts.size() >= 2:
			draw_polyline(pts, Color(col, 0.55), maxf(2.0, cell * 0.05), true)
		for j in range(1, pts.size()):
			draw_circle(pts[j], cell * 0.07, Color(col, 0.75))
		if pts.size() >= 1:
			draw_circle(pts[pts.size() - 1], cell * 0.13, Color(col, 0.5))


func _draw_guide() -> void:
	if guide.is_empty() or session == null or is_animating():
		return
	var pulse := 0.5 + 0.5 * sin(_time * 4.0)
	var prev := cell_to_px(_actor_vis[0]["pos"]) + Vector2(cell, cell) * 0.5
	for j in guide.size():
		var g: Dictionary = guide[j]
		var fade: float = [1.0, 0.55, 0.3][mini(j, 2)]
		var c := cell_to_px(Vector2(board.cell_pos[g["cell"]])) + Vector2(cell, cell) * 0.5
		# 箱子落点
		for bm in g["boxes"]:
			var br := Rect2(cell_to_px(Vector2(board.cell_pos[bm[1]])), Vector2(cell, cell)).grow(-cell * 0.12)
			draw_rect(br, Color(BOX_COLOR, 0.12 * fade), true)
			_dashed_rect(br, Color(BOX_COLOR, 0.75 * fade), maxf(2.0, cell * 0.035))
		if g["wait"]:
			var r := cell * (0.40 + 0.06 * pulse)
			draw_arc(c, r, 0, TAU, 40, Color(UI.STAR, (0.5 + 0.4 * pulse) * fade), maxf(2.0, cell * 0.04), true)
			var bw := cell * 0.06
			var bh := cell * 0.2
			draw_rect(Rect2(c + Vector2(-bw * 1.8, -bh * 0.5 - cell * 0.5), Vector2(bw, bh)), Color(UI.STAR, 0.9 * fade), true)
			draw_rect(Rect2(c + Vector2(bw * 0.8, -bh * 0.5 - cell * 0.5), Vector2(bw, bh)), Color(UI.STAR, 0.9 * fade), true)
		else:
			_dotted_line(prev, c, Color(UI.STAR, 0.5 * fade), cell * 0.05)
			var a := (0.38 + 0.22 * pulse) * fade if j == 0 else 0.3 * fade
			draw_circle(c, cell * 0.28, Color(UI.PLAYER, a * 0.45))
			draw_arc(c, cell * 0.28, 0, TAU, 40, Color(UI.STAR, a + 0.2), maxf(2.0, cell * 0.035), true)
		prev = c


func _dashed_rect(r: Rect2, c: Color, w: float) -> void:
	var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
	for i in 4:
		_dotted_line(pts[i], pts[i + 1], c, w, true)


func _dotted_line(a: Vector2, b: Vector2, c: Color, w: float, dashes := false) -> void:
	var dist := a.distance_to(b)
	if dist < 1.0:
		return
	var step := cell * (0.16 if dashes else 0.18)
	var d := (b - a) / dist
	var t := cell * 0.32 if not dashes else 0.0
	var end := dist - (cell * 0.3 if not dashes else 0.0)
	while t < end:
		if dashes:
			draw_line(a + d * t, a + d * minf(t + step * 0.6, dist), c, w)
		else:
			draw_circle(a + d * t, w, c)
		t += step


func _draw_hint() -> void:
	if hint.is_empty() or session == null or _actor_vis.is_empty():
		return
	var a: Dictionary = _actor_vis[0]
	var center := cell_to_px(a["pos"]) + Vector2(cell, cell) * 0.5
	var pulse := 0.6 + 0.4 * sin(_time * 6.0)
	var c := Color(UI.STAR, pulse)
	if hint.has("action"):
		var act: int = hint["action"]
		if act == Rules.W:
			draw_arc(center, cell * 0.46, 0, TAU, 32, c, 3.0, true)
		else:
			var d := Vector2(Board.DIRS[act - 1])
			_draw_arrow(center + d * cell * 0.45, center + d * cell * 0.95, c, cell * 0.16, cell * 0.08)
	elif hint.has("rewind"):
		draw_arc(center, cell * 0.5, -PI * 0.2, PI * 1.4, 32, c, 4.0, true)
		var tip := center + Vector2(cos(-PI * 0.2), sin(-PI * 0.2)) * cell * 0.5
		_draw_arrow(tip + Vector2(-cell * 0.15, -cell * 0.12), tip, c, cell * 0.12)


func _draw_win() -> void:
	if _win_t < 0.0 or _time < _win_t:
		return
	var k := clampf((_time - _win_t) / 0.9, 0.0, 1.0)
	for g in board.goals:
		var c := cell_to_px(Vector2(board.cell_pos[g])) + Vector2(cell, cell) * 0.5
		draw_arc(c, cell * (0.4 + k * 0.9), 0, TAU, 40, Color(UI.GOOD, 0.6 * (1.0 - k)), 3.0, true)


func _draw_editor_entities() -> void:
	for b in level.boxes:
		_draw_box_at(Vector2(b), 1.0, 1.0, level.get_tile(b) == LevelData.Tile.GOAL)
	if level.in_bounds(level.player):
		var center := cell_to_px(Vector2(level.player)) + Vector2(cell, cell) * 0.5
		_draw_actor_body(center, UI.PLAYER, 2, 1.0)
