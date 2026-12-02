extends SceneTree
## 离线给"自动生成"的关卡库出图：按元素组合 + 地图大小（Generator.spec_for）批量生成，写成 JSON。
##   Godot --headless --path . --script res://tools/make_library.gd -- <元素,逗号分隔 或 -> <大小 0/1/2> <种子> <输出目录> <预算秒>
## 之后用 tools/build_library.py 合并成 levels/library.json。


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var els: Array = [] if a[0] == "-" else Array(a[0].split(","))
	var size := int(a[1])
	var seed := int(a[2])
	var out_dir := a[3]
	var budget := int(a[4]) * 1000
	DirAccess.make_dir_recursive_absolute(out_dir)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var gen := Generator.new()
	gen.max_states = 300000
	var t0 := Time.get_ticks_msec()
	var made := 0
	while Time.get_ticks_msec() - t0 < budget:
		var spec := Generator.spec_for(els, size, rng)
		var res := gen.generate(spec, rng, 20000)
		if res.is_empty():
			continue
		var l: LevelData = gen.minimize(res["level"], spec, 30000)
		var d := l.to_dict()
		d["elements"] = Generator.elements_of(l)
		var fn := "%s/%s_%d_%d_%d.json" % [out_dir, a[0].replace(",", "+"), size, seed, made]
		var f := FileAccess.open(fn, FileAccess.WRITE)
		f.store_string(JSON.stringify(d, "\t"))
		f.close()
		made += 1
		print("made ", fn, " par=", l.par)
	quit()
