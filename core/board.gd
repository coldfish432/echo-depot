class_name Board
extends RefCounted
## 编译后的关卡：只给非墙格编号，预先算好邻接表、机关索引、死格。
## 规则、求解器、生成器都只读这个结构。

const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]
const COLORS := 3

var level: LevelData
var w: int
var h: int
var n: int = 0
var cell_pos: Array[Vector2i] = []
var cell_at: PackedInt32Array = PackedInt32Array()
## nb[c * 4 + d]：c 朝 d 方向的邻格，-1 表示墙
var nb: PackedInt32Array = PackedInt32Array()
var is_goal: PackedByteArray = PackedByteArray()
var pit_index: PackedInt32Array = PackedInt32Array()
var plate_color: PackedInt32Array = PackedInt32Array()
var gate_index: PackedInt32Array = PackedInt32Array()
var gate_cells: PackedInt32Array = PackedInt32Array()
var gate_colors: PackedInt32Array = PackedInt32Array()
var plates_by_color: Array[PackedInt32Array] = []
var goals: PackedInt32Array = PackedInt32Array()
var pits: PackedInt32Array = PackedInt32Array()
## 活格：箱子在这里还有可能被推到某个目标
var live: PackedByteArray = PackedByteArray()
var start: int = -1
var box_start: PackedInt32Array = PackedInt32Array()
var echoes: int = 0
var tape: int = 0


static func opposite(d: int) -> int:
	return [1, 0, 3, 2][d]


func _init(l: LevelData) -> void:
	level = l
	w = l.width
	h = l.height
	echoes = l.echoes
	tape = l.tape
	cell_at.resize(w * h)
	cell_at.fill(-1)
	for y in h:
		for x in w:
			if l.tiles[y * w + x] != LevelData.Tile.WALL:
				cell_at[y * w + x] = n
				cell_pos.append(Vector2i(x, y))
				n += 1
	nb.resize(n * 4)
	is_goal.resize(n)
	pit_index.resize(n)
	pit_index.fill(-1)
	plate_color.resize(n)
	plate_color.fill(-1)
	gate_index.resize(n)
	gate_index.fill(-1)
	for i in COLORS:
		plates_by_color.append(PackedInt32Array())
	for c in n:
		var p := cell_pos[c]
		for d in 4:
			nb[c * 4 + d] = index_of(p + DIRS[d])
		var t := l.tiles[p.y * w + p.x]
		match t:
			LevelData.Tile.GOAL:
				is_goal[c] = 1
				goals.append(c)
			LevelData.Tile.PIT:
				pit_index[c] = pits.size()
				pits.append(c)
			LevelData.Tile.PLATE_A, LevelData.Tile.PLATE_B, LevelData.Tile.PLATE_C:
				var col := t - LevelData.Tile.PLATE_A
				plate_color[c] = col
				plates_by_color[col].append(c)
			LevelData.Tile.GATE_A, LevelData.Tile.GATE_B, LevelData.Tile.GATE_C:
				gate_index[c] = gate_cells.size()
				gate_cells.append(c)
				gate_colors.append(t - LevelData.Tile.GATE_A)
	start = index_of(l.player)
	for b in l.boxes:
		box_start.append(index_of(b))
	_compute_live()


func index_of(p: Vector2i) -> int:
	if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
		return -1
	return cell_at[p.y * w + p.x]


func _compute_live() -> void:
	# 从目标反向"拉"：箱子从 prev 被推到 c，需要人站在 prev 后面那一格。
	# 坑、门、压力板都按可通行算（乐观估计，保证剪枝是安全的）。
	live.resize(n)
	var q: Array[int] = []
	for g in goals:
		live[g] = 1
		q.append(g)
	var k := 0
	while k < q.size():
		var c: int = q[k]
		k += 1
		for d in 4:
			var od := opposite(d)
			var prev := nb[c * 4 + od]
			if prev < 0 or live[prev]:
				continue
			if nb[prev * 4 + od] < 0:
				continue
			live[prev] = 1
			q.append(prev)
