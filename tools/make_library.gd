extends SceneTree
## 离线给"自动生成"的关卡库出图：按元素组合 + 地图大小，多线程连续出图（和游戏里现场生成同一套方法：
## 先有路线再有地图 / 库里相近关卡变异 / 随机，难的组合加定向修改），每出一张写一个 JSON。
##   Godot --headless --path . --script res://tools/make_library.gd -- <元素,逗号分隔 或 -> <大小 0/1/2> <种子> <输出目录> <预算秒> [线程数]
## 之后用 tools/build_library.py 合并成 levels/library.json。

var _stop := false
var _made := 0
var _mutex := Mutex.new()
var _args: PackedStringArray


func _work(i: int, els: Array, size: int, seed: int, out_dir: String, seeds: Array) -> void:
	var g := Generator.new()
	g.max_states = 40000
	g.repair_steps = GenPool.auto_repair_steps(els)
	var rg := RouteGen.new(g)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 1009 + i
	while not _stop:
		var c := rg.attempt(els, size, rng) if rng.randf() < 0.5 else g.try_once(els, size, rng, seeds)
		if c.is_empty():
			continue
		var r := g.finalize(c, els, size, rng)
		if r.is_empty():
			continue
		var l: LevelData = r["level"]
		var d := l.to_dict()
		d["elements"] = Generator.elements_of(l)
		_mutex.lock()
		var fn := "%s/%s_%d_%d_%d.json" % [out_dir, _args[0].replace(",", "+"), size, seed, _made]
		_made += 1
		_mutex.unlock()
		var f := FileAccess.open(fn, FileAccess.WRITE)
		f.store_string(JSON.stringify(d, "\t"))
		f.close()
		print("made ", fn, " par=", l.par)


func _initialize() -> void:
	_args = OS.get_cmdline_user_args()
	var els: Array = [] if _args[0] == "-" else Array(_args[0].split(","))
	var size := int(_args[1])
	var seed := int(_args[2])
	var out_dir := _args[3]
	var budget := int(_args[4]) * 1000
	var threads := int(_args[5]) if _args.size() > 5 else GenPool.thread_count()
	DirAccess.make_dir_recursive_absolute(out_dir)
	var seeds := LevelLibrary.seeds_for(els, size)
	var ths: Array = []
	for i in threads:
		var t := Thread.new()
		t.start(_work.bind(i, els, size, seed, out_dir, seeds))
		ths.append(t)
	OS.delay_msec(budget)
	_stop = true
	for t in ths:
		t.wait_to_finish()
	quit()
