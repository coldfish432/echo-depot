class_name GenPool
extends RefCounted
## 多线程自动生成：几个生成器各用自己的随机种子同时跑，谁先找到就用谁的，其余取消。
## 用法同 SolverJob 的 canceller：run() 在后台线程里调用，request_cancel() 取消全部。

## 单个候选最多搜多少状态：超过就换下一张图（大状态空间的候选最花时间）
const MAX_STATES := 80000

var _gens: Array = []
var _mutex := Mutex.new()
var _result := {}


func request_cancel() -> void:
	for g in _gens:
		g.request_cancel()


static func thread_count() -> int:
	return clampi(OS.get_processor_count() - 2, 1, 8)


func run(elements: Array, size: int, seed: int, threads := 0) -> Dictionary:
	if threads <= 0:
		threads = thread_count()
	for i in threads:
		var g := Generator.new()
		g.max_states = MAX_STATES
		_gens.append(g)
	var ths: Array = []
	for i in threads:
		var th := Thread.new()
		th.start(_worker.bind(_gens[i], elements, size, seed + i * 7919))
		ths.append(th)
	for th in ths:
		th.wait_to_finish()
	return _result


func _worker(g: Generator, elements: Array, size: int, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var r := g.generate_until(elements, size, rng)
	if r.is_empty():
		return
	_mutex.lock()
	var first := _result.is_empty()
	if first:
		_result = r
	_mutex.unlock()
	if first:
		request_cancel()
