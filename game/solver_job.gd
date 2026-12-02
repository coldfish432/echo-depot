class_name SolverJob
extends RefCounted
## 在后台线程跑求解器（或生成器）。一次只跑一个；新任务会先取消旧任务。
## 主线程每帧调用 poll()，完成时发出 finished。

signal finished(tag: String, result: Variant)

var _thread: Thread
var _canceller: Object
var _tag := ""


func start(tag: String, board: Board, opts: Dictionary) -> void:
	var s := Solver.new()
	start_callable(tag, func(): return s.solve(board, opts), s)


## fn 在线程里执行，返回值经 finished 发出；canceller.request_cancel() 用于取消
func start_callable(tag: String, fn: Callable, canceller: Object) -> void:
	cancel()
	_tag = tag
	_canceller = canceller
	_thread = Thread.new()
	_thread.start(fn)


func running() -> bool:
	return _thread != null


func tag() -> String:
	return _tag if _thread != null else ""


func explored() -> int:
	if _canceller is Solver:
		return (_canceller as Solver).explored
	return 0


func poll() -> void:
	if _thread == null or _thread.is_alive():
		return
	var res = _thread.wait_to_finish()
	_thread = null
	var t := _tag
	_tag = ""
	finished.emit(t, res)


func cancel() -> void:
	if _thread == null:
		return
	if _canceller != null:
		_canceller.request_cancel()
	_thread.wait_to_finish()
	_thread = null
	_tag = ""
