extends SceneTree
## 离线出关：按章节规格批量生成候选关卡，筛选 + 最小化后写成 JSON。
##   Godot --headless --path . --script res://tools/make_levels.gd -- <规格名> <数量> <种子> <输出目录> [预算秒]
## 规格见 SPECS。多开几个进程用不同种子并行跑，再人工挑选放进 levels/。

const SPECS := {
	"c1_easy": {"w": [4, 4], "h": [3, 4], "boxes": 1, "echoes": 1, "min_beats": 5, "max_beats": 14, "min_coop": 1, "min_ratio": 0.5},
	"c1": {"w": [4, 5], "h": [4, 5], "boxes": 1, "echoes": 1, "min_beats": 8, "max_beats": 22, "min_coop": 2, "min_ratio": 0.5},
	"c2": {"w": [5, 6], "h": [4, 5], "boxes": 2, "echoes": 1, "min_beats": 10, "max_beats": 30, "min_coop": 2, "min_ratio": 0.5},
	"c2_three": {"w": [5, 6], "h": [5, 5], "boxes": 3, "echoes": 1, "min_beats": 12, "max_beats": 36, "min_coop": 2, "min_ratio": 0.5},
	# 塌陷区：最优解里回声要跳坑垫路
	"c3_jump": {"w": [5, 6], "h": [4, 5], "boxes": 1, "pits": 1, "echoes": 1, "min_beats": 7, "max_beats": 30, "min_coop": 1, "min_ratio": 0.5, "min_jumps": 1},
	"c3_jump2": {"w": [5, 6], "h": [4, 5], "boxes": 1, "pits": 2, "echoes": 1, "min_beats": 8, "max_beats": 30, "min_coop": 1, "min_ratio": 0.5, "min_jumps": 1},
	"c3": {"w": [5, 6], "h": [4, 5], "boxes": 1, "pits": 1, "echoes": 1, "min_beats": 8, "max_beats": 30, "min_coop": 1, "min_ratio": 0.5},
	"c3_two": {"w": [5, 6], "h": [4, 5], "boxes": 2, "pits": 1, "echoes": 1, "min_beats": 10, "max_beats": 34, "min_coop": 2, "min_ratio": 0.5},
	"c4": {"w": [5, 6], "h": [4, 5], "boxes": 1, "gates": 1, "echoes": 1, "min_beats": 7, "max_beats": 30, "min_coop": 1, "min_ratio": 0.5},
	"c4_two": {"w": [5, 6], "h": [4, 5], "boxes": 2, "gates": 1, "echoes": 1, "min_beats": 10, "max_beats": 34, "min_coop": 2, "min_ratio": 0.5},
	"c4_pit": {"w": [5, 6], "h": [4, 5], "boxes": 1, "pits": 1, "gates": 1, "echoes": 1, "min_beats": 10, "max_beats": 34, "min_coop": 2, "min_ratio": 0.5},
	"c5": {"w": [4, 5], "h": [3, 4], "boxes": 1, "echoes": 2, "min_beats": 6, "max_beats": 24, "min_coop": 2, "min_ratio": 0.5},
	"c5_gate": {"w": [4, 5], "h": [4, 4], "boxes": 1, "gates": 1, "plates_per_color": 2, "echoes": 2, "min_beats": 6, "max_beats": 24, "min_coop": 2, "min_ratio": 0.5},
	"c5_gate_two": {"w": [4, 5], "h": [4, 5], "boxes": 2, "gates": 1, "plates_per_color": 2, "echoes": 2, "min_beats": 8, "max_beats": 30, "min_coop": 2, "min_ratio": 0.5},
	"c5_gate_pit": {"w": [4, 5], "h": [4, 5], "boxes": 1, "pits": 1, "gates": 1, "plates_per_color": 2, "echoes": 2, "min_beats": 8, "max_beats": 30, "min_coop": 2, "min_ratio": 0.5},
	"c5_two": {"w": [4, 5], "h": [4, 4], "boxes": 2, "echoes": 2, "min_beats": 8, "max_beats": 28, "min_coop": 2, "min_ratio": 0.5},
	"c5_pit": {"w": [4, 5], "h": [4, 5], "boxes": 1, "pits": 1, "echoes": 2, "min_beats": 6, "max_beats": 28, "min_coop": 2, "min_ratio": 0.5},
	# 第六章挑战：三种以上元素（坑 / 闸门 / 多箱 / 双回声），地图更大
	"c6_a": {"w": [6, 8], "h": [5, 6], "boxes": 2, "pits": 1, "gates": 1, "echoes": 1, "min_beats": 14, "max_beats": 50, "min_coop": 3, "min_ratio": 0.5},
	"c6_b": {"w": [5, 7], "h": [5, 6], "boxes": 2, "gates": 1, "plates_per_color": 2, "echoes": 2, "min_beats": 10, "max_beats": 50, "min_coop": 3, "min_ratio": 0.5},
	"c6_c": {"w": [6, 7], "h": [5, 6], "boxes": 1, "pits": 1, "gates": 1, "plates_per_color": 2, "echoes": 2, "min_beats": 10, "max_beats": 50, "min_coop": 3, "min_ratio": 0.5},
	"c6_d": {"w": [6, 8], "h": [6, 7], "boxes": 3, "pits": 1, "gates": 1, "echoes": 1, "min_beats": 16, "max_beats": 60, "min_coop": 3, "min_ratio": 0.5},
}


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var spec_name := a[0] if a.size() > 0 else "c1"
	var count := int(a[1]) if a.size() > 1 else 3
	var seed := int(a[2]) if a.size() > 2 else 1
	var out_dir := a[3] if a.size() > 3 else "res://tools/candidates"
	var budget := int(a[4]) * 1000 if a.size() > 4 else 600000
	DirAccess.make_dir_recursive_absolute(out_dir)
	var base: Dictionary = SPECS[spec_name]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var gen := Generator.new()
	gen.max_states = 400000
	var t0 := Time.get_ticks_msec()
	var made := 0
	var seen := {}
	while made < count and Time.get_ticks_msec() - t0 < budget:
		var spec := base.duplicate()
		for k in ["w", "h"]:
			var r: Array = base[k]
			spec[k] = rng.randi_range(r[0], r[1])
		var res := gen.generate(spec, rng, 30000)
		if res.is_empty():
			continue
		var l: LevelData = gen.minimize(res["level"], spec, 30000)
		var key := "\n".join(l.to_rows())
		if seen.has(key):
			continue
		seen[key] = true
		var a2 := gen.analyze(l)
		if not Generator.passes(a2, spec, l.echoes):
			continue
		l.par = a2["beats"]
		l.solution = a2["solution"]
		l.verified = true
		l.id = "%s_%d_%d" % [spec_name, seed, made]
		var d := l.to_dict()
		d["meta"] = {"spec": spec_name, "coop": a2["coop"], "ratio": a2["echo_ratio"], "states": a2["states"], "seed": seed}
		var f := FileAccess.open(out_dir.path_join(l.id + ".json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(d, "\t"))
		f.close()
		made += 1
		print("%s beats=%d coop=%d ratio=%.2f states=%d
%s
" % [l.id, a2["beats"], a2["coop"], a2["echo_ratio"], a2["states"], key])
	print("done %d in %d s" % [made, (Time.get_ticks_msec() - t0) / 1000])
	quit()
