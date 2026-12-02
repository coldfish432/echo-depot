class_name LevelLibrary
extends RefCounted
## "自动生成"的关卡库（res://levels/library.json）：离线用生成器批量出好、验证过的关卡，
## 按元素组合和地图大小分桶。游戏里先从库里抽一张、随机旋转/翻转；库里没有合适的再现场生成。

const PATH := "res://levels/library.json"
## 地图大小：内部面积（去掉外圈墙）≤ 16 为小、≤ 30 为中，再大为大
const SMALL_AREA := 16
const MEDIUM_AREA := 30

static var _entries: Array = []
static var _loaded := false


static func entries() -> Array:
	if not _loaded:
		_loaded = true
		var f := FileAccess.open(PATH, FileAccess.READ)
		if f != null:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_entries = d.get("levels", [])
	return _entries


static func size_of(l: LevelData) -> int:
	var area := (l.width - 2) * (l.height - 2)
	return 0 if area <= SMALL_AREA else (1 if area <= MEDIUM_AREA else 2)


static func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for e in a:
		if not e in b:
			return false
	return true


## 库里元素组合正好是 elements、大小是 size 的关卡
static func matching(elements: Array, size: int) -> Array:
	var out: Array = []
	for e in entries():
		if int(e.get("size", -1)) == size and _same(e.get("elements", []), elements):
			out.append(e)
	return out


## 现场生成时拿来变异的种子：同样大小、元素是目标的子集且最多少一种（变异时补上）
static func seeds_for(elements: Array, size: int) -> Array:
	var out: Array = []
	for e in entries():
		if int(e.get("size", -1)) != size:
			continue
		var el: Array = e.get("elements", [])
		var ok := true
		for x in el:
			if not x in elements:
				ok = false
		if ok and elements.size() - el.size() <= 1:
			out.append(to_level(e))
	return out


static func to_level(e: Dictionary) -> LevelData:
	var l := LevelData.from_rows(PackedStringArray(e["rows"]))
	l.echoes = int(e["echoes"])
	l.par = int(e["par"])
	l.solution = e["solution"]
	l.verified = true
	return l


## 不管怎么旋转翻转都一样的地图指纹，用来判断"这张图玩家已经有了"
static func canonical_key(l: LevelData) -> String:
	var best := ""
	for rot in 4:
		for flip in [false, true]:
			var k := "\n".join(l.transformed(rot, flip).to_rows())
			if best == "" or k < best:
				best = k
	return (best + "|%d" % l.echoes).md5_text()


## 抽一张：跳过 exclude（canonical_key 的集合）里已有的，随机旋转/翻转。没有合适的返回 null
static func pick(elements: Array, size: int, rng: RandomNumberGenerator, exclude := {}) -> LevelData:
	var cands: Array = []
	for e in matching(elements, size):
		var l := to_level(e)
		if not exclude.has(canonical_key(l)):
			cands.append(l)
	if cands.is_empty():
		return null
	var l: LevelData = cands[rng.randi_range(0, cands.size() - 1)]
	return l.transformed(rng.randi_range(0, 3), rng.randf() < 0.5)
