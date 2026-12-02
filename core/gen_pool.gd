class_name GenPool
extends RefCounted
## 多线程自动生成：几个生成器各用自己的随机种子同时跑，谁先找到就用谁的，其余取消。
## 用法同 SolverJob 的 canceller：run() 在后台线程里调用，request_cancel() 取消全部。

## 单个候选最多搜多少状态：超过就换下一张图（大状态空间的候选最花时间）
var max_states := 40000
## 每次尝试用"先有路线再有地图"的比例（其余用变异 / 随机）。实测两者出图速度相近，各一半
var route_share := 0.5
## 不合格的候选按拒绝原因定向修改几轮（0 = 不修，-1 = 自动：三种以上元素才修）。
## 实测：最难的组合修了能多出图，简单组合修了反而慢（修一张坏图的时间不如试一张新图）
var repair_steps := -1
## 覆盖规格（见 Generator.overrides）
var overrides := {}
## 严格尺寸（见 Generator.exact_size）
var exact_size := Vector2i.ZERO


static func auto_repair_steps(elements: Array) -> int:
	return 2 if elements.size() >= 3 else 0

var _gens: Array = []
var _mutex := Mutex.new()
var _result := {}


func request_cancel() -> void:
	for g in _gens:
		g.request_cancel()


static func thread_count() -> int:
	# GDScript 多线程有锁竞争：实测 6 个线程吞吐最高（单线程的 3.4 倍），8 个就开始下降，16 个比单线程还慢
	return clampi(OS.get_processor_count() - 2, 1, 6)


## seeds：变异用的好关卡（LevelLibrary.seeds_for），可以为空
func run(elements: Array, size: int, seed: int, threads := 0, seeds: Array = []) -> Dictionary:
	if threads <= 0:
		threads = thread_count()
	for i in threads:
		var g := Generator.new()
		g.max_states = max_states
		g.overrides = overrides
		g.exact_size = exact_size
		g.repair_steps = repair_steps if repair_steps >= 0 else auto_repair_steps(elements)
		_gens.append(g)
	var ths: Array = []
	for i in threads:
		var th := Thread.new()
		th.start(_worker.bind(_gens[i], elements, size, seed + i * 7919, seeds))
		ths.append(th)
	for th in ths:
		th.wait_to_finish()
	return _result


func _worker(g: Generator, elements: Array, size: int, seed: int, seeds: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var rg := RouteGen.new(g)
	var r := {}
	while not g.cancel_requested:
		# 大部分时间"先有路线再有地图"，其余在库里相近的关卡附近变异 / 随机出图
		var c := rg.attempt(elements, size, rng) if rng.randf() < route_share else g.try_once(elements, size, rng, seeds)
		if c.is_empty():
			continue
		r = g.finalize(c, elements, size, rng)
		if not r.is_empty():
			break
	if r.is_empty():
		return
	_mutex.lock()
	var first := _result.is_empty()
	if first:
		_result = r
	_mutex.unlock()
	if first:
		request_cancel()
