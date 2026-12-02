class_name LevelData
extends RefCounted
## 关卡数据：地形、起点、箱子、回声数、离线解法。录像不限长。
## 文本格式沿用经典 XSB 推箱子符号，并扩展了坑、压力板、闸门：
##   #  墙        -/空格  地板      .  目标
##   @  玩家      +  玩家在目标      $  箱子     *  箱子在目标
##   ^  坑        a b c  压力板      A B C  闸门（与同字母小写的压力板配对）

enum Tile { WALL, FLOOR, GOAL, PIT, PLATE_A, PLATE_B, PLATE_C, GATE_A, GATE_B, GATE_C }

const FORMAT_VERSION := 1
const SHARE_PREFIX := "ECHO1:"
const ACTION_CHARS := "WUDLR"
const MIN_SIZE := 3
const MAX_SIZE := 16
const MAX_ECHOES := 2

var id: String = ""
var title: String = ""
var title_en: String = ""
var author: String = ""
var echoes: int = 1
var width: int = 0
var height: int = 0
var tiles: PackedByteArray = PackedByteArray()
var player: Vector2i = Vector2i(-1, -1)
var boxes: Array[Vector2i] = []
## 求解器算出的最少拍数；-1 表示未知
var par: int = -1
## 最优解：{"player": "UDLR...", "tapes": ["...", "..."]}
var solution: Dictionary = {}
var verified: bool = false
## 教学关：按 solution 显示残影引导和按键提示
var tutorial: bool = false


static func create_empty(w: int, h: int) -> LevelData:
	var l := LevelData.new()
	l.width = w
	l.height = h
	l.tiles.resize(w * h)
	for y in h:
		for x in w:
			var border := x == 0 or y == 0 or x == w - 1 or y == h - 1
			l.tiles[y * w + x] = Tile.WALL if border else Tile.FLOOR
	return l


func duplicate_level() -> LevelData:
	return LevelData.from_dict(to_dict())


func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height


func get_tile(p: Vector2i) -> int:
	if not in_bounds(p):
		return Tile.WALL
	return tiles[p.y * width + p.x]


func set_tile(p: Vector2i, t: int) -> void:
	if in_bounds(p):
		tiles[p.y * width + p.x] = t


func has_box(p: Vector2i) -> bool:
	return boxes.has(p)


func display_title() -> String:
	if title_en != "" and TranslationServer.get_locale().begins_with("en"):
		return title_en
	return title


# ---------------------------------------------------------------- 文本行

static func tile_from_char(c: String) -> int:
	match c:
		"#": return Tile.WALL
		".", "+", "*": return Tile.GOAL
		"^": return Tile.PIT
		"a": return Tile.PLATE_A
		"b": return Tile.PLATE_B
		"c": return Tile.PLATE_C
		"A": return Tile.GATE_A
		"B": return Tile.GATE_B
		"C": return Tile.GATE_C
		" ", "-", "_", "@", "$": return Tile.FLOOR
	return -1


static func from_rows(rows: PackedStringArray) -> LevelData:
	var l := LevelData.new()
	l.height = rows.size()
	var w := 0
	for r in rows:
		w = maxi(w, r.length())
	l.width = w
	l.tiles.resize(w * l.height)
	for y in l.height:
		var r: String = rows[y]
		for x in w:
			var c := r[x] if x < r.length() else "#"
			var t := tile_from_char(c)
			if t < 0:
				push_warning("LevelData: unknown char '%s' at %d,%d" % [c, x, y])
				t = Tile.WALL
			l.tiles[y * w + x] = t
			if c == "@" or c == "+":
				l.player = Vector2i(x, y)
			elif c == "$" or c == "*":
				l.boxes.append(Vector2i(x, y))
	return l


func to_rows() -> PackedStringArray:
	var out := PackedStringArray()
	for y in height:
		var s := ""
		for x in width:
			var p := Vector2i(x, y)
			var t := get_tile(p)
			var c := "#"
			match t:
				Tile.FLOOR: c = "-"
				Tile.GOAL: c = "."
				Tile.PIT: c = "^"
				Tile.PLATE_A: c = "a"
				Tile.PLATE_B: c = "b"
				Tile.PLATE_C: c = "c"
				Tile.GATE_A: c = "A"
				Tile.GATE_B: c = "B"
				Tile.GATE_C: c = "C"
			if p == player:
				c = "+" if t == Tile.GOAL else "@"
			elif has_box(p):
				c = "*" if t == Tile.GOAL else "$"
			s += c
		out.append(s)
	return out


# ---------------------------------------------------------------- JSON

## 旋转 rot 次 90°（顺时针）再按需左右翻转，得到等价的新关卡；最优解跟着换方向。
func transformed(rot: int, flip: bool) -> LevelData:
	var g: Array = []
	for r in to_rows():
		g.append(r)
	var sol_p := str(solution.get("player", ""))
	var sol_t: Array = []
	for t in solution.get("tapes", []):
		sol_t.append(str(t))
	for i in posmod(rot, 4):
		var h := g.size()
		var w: int = g[0].length()
		var ng: Array = []
		for y in w:
			var row := ""
			for x in h:
				row += g[h - 1 - x][y]
			ng.append(row)
		g = ng
		sol_p = _map_dirs(sol_p, "URDL", "RDLU")
		for k in sol_t.size():
			sol_t[k] = _map_dirs(sol_t[k], "URDL", "RDLU")
	if flip:
		for y in g.size():
			g[y] = String(g[y]).reverse()
		sol_p = _map_dirs(sol_p, "LR", "RL")
		for k in sol_t.size():
			sol_t[k] = _map_dirs(sol_t[k], "LR", "RL")
	var l := LevelData.from_rows(PackedStringArray(g))
	l.echoes = echoes
	l.par = par
	l.verified = verified
	if not solution.is_empty():
		l.solution = {"player": sol_p, "tapes": sol_t}
	return l


static func _map_dirs(s: String, from: String, to: String) -> String:
	var out := ""
	for ch in s:
		var i := from.find(ch)
		out += to[i] if i >= 0 else ch
	return out


## 地图指纹：地形 + 回声数。存档用它判断关卡有没有改过
func map_key() -> String:
	return ("
".join(to_rows()) + "|%d" % echoes).md5_text()


func to_dict() -> Dictionary:
	var d := {
		"format": FORMAT_VERSION,
		"id": id,
		"title": title,
		"author": author,
		"echoes": echoes,
		"rows": Array(to_rows()),
		"par": par,
		"verified": verified,
	}
	if title_en != "":
		d["title_en"] = title_en
	if tutorial:
		d["tutorial"] = true
	if not solution.is_empty():
		d["solution"] = solution.duplicate(true)
	return d


static func from_dict(d: Dictionary) -> LevelData:
	var rows := PackedStringArray()
	for r in d.get("rows", []):
		rows.append(str(r))
	var l := from_rows(rows)
	l.id = str(d.get("id", ""))
	l.title = str(d.get("title", ""))
	l.title_en = str(d.get("title_en", ""))
	l.author = str(d.get("author", ""))
	l.echoes = clampi(int(d.get("echoes", 1)), 0, MAX_ECHOES)
	l.par = int(d.get("par", -1))
	l.verified = bool(d.get("verified", false))
	l.tutorial = bool(d.get("tutorial", false))
	var sol = d.get("solution", {})
	if sol is Dictionary:
		l.solution = sol.duplicate(true)
	return l


func to_json() -> String:
	return JSON.stringify(to_dict(), "\t")


static func from_json(text: String) -> LevelData:
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return null
	return from_dict(parsed)


# ---------------------------------------------------------------- 分享码

func to_share_code() -> String:
	var d := to_dict()
	d.erase("id")
	var raw := JSON.stringify(d).to_utf8_buffer()
	var packed := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	var header := PackedByteArray()
	header.resize(4)
	header.encode_u32(0, raw.size())
	return SHARE_PREFIX + Marshalls.raw_to_base64(header + packed)


static func from_share_code(code: String) -> LevelData:
	var s := code.strip_edges().replace("\n", "").replace("\r", "").replace(" ", "")
	if not s.begins_with(SHARE_PREFIX):
		return null
	var bytes := Marshalls.base64_to_raw(s.substr(SHARE_PREFIX.length()))
	if bytes.size() < 5:
		return null
	var size := bytes.decode_u32(0)
	if size <= 0 or size > 1 << 20:
		return null
	var raw := bytes.slice(4).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != size:
		return null
	var l := from_json(raw.get_string_from_utf8())
	if l == null or l.width < MIN_SIZE or l.height < MIN_SIZE or l.width > MAX_SIZE or l.height > MAX_SIZE:
		return null
	return l


# ---------------------------------------------------------------- 动作串

static func actions_to_string(a: PackedInt32Array) -> String:
	var s := ""
	for v in a:
		s += ACTION_CHARS[v]
	return s


static func actions_from_string(s: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	for ch in s:
		var i := ACTION_CHARS.find(ch)
		out.append(maxi(i, 0))
	return out
