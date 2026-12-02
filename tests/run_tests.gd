extends SceneTree
## 无界面测试入口：
##   Godot --headless --path . --script res://tests/run_tests.gd [-- 过滤词]
## 收集 tests/ 下所有 test_*.gd，执行其中 test_ 开头的方法。失败时退出码为 1。

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	var files := DirAccess.get_files_at("res://tests")
	var total := 0
	var failed := 0
	var t0 := Time.get_ticks_msec()
	for f in files:
		if not (f.begins_with("test_") and f.ends_with(".gd")):
			continue
		var script: GDScript = load("res://tests/" + f)
		for m in script.get_script_method_list():
			var name: String = m["name"]
			if not name.begins_with("test_"):
				continue
			if filter != "" and not (f + ":" + name).contains(filter):
				continue
			var inst = script.new()
			total += 1
			var t1 := Time.get_ticks_msec()
			await inst.call(name)
			var errs: Array = inst.failures
			if errs.is_empty():
				print("  ok   %s:%s (%d ms)" % [f, name, Time.get_ticks_msec() - t1])
			else:
				failed += 1
				print("  FAIL %s:%s" % [f, name])
				for e in errs:
					print("       - ", e)
	print("%d tests, %d failed, %d ms" % [total, failed, Time.get_ticks_msec() - t0])
	quit(1 if failed > 0 else 0)
