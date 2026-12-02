class_name TestCase
extends RefCounted
## 测试基类：check / eq 记录失败但不中断，方便一次看到所有问题。

var failures: Array[String] = []


func check(cond: bool, msg: String = "check failed") -> bool:
	if not cond:
		failures.append(msg)
	return cond


func eq(actual, expected, msg: String = "") -> bool:
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%s expected <%s> got <%s>" % [msg, str(expected), str(actual)])
		return false
	return true


static func level(rows: Array, echoes: int = 1, tape: int = 8) -> LevelData:
	var l := LevelData.from_rows(PackedStringArray(rows))
	l.echoes = echoes
	l.tape = tape
	return l


## 按动作串跑一局（正式回放阶段），返回最终局面
static func run(b: Board, player: String, tapes: Array = []) -> PackedInt32Array:
	var s := Rules.make_initial(b, 1 + tapes.size())
	var p := LevelData.actions_from_string(player)
	var tp: Array = []
	for t in tapes:
		tp.append(LevelData.actions_from_string(t))
	for i in p.size():
		var acts := PackedInt32Array([p[i]])
		for k in tp.size():
			var tk: PackedInt32Array = tp[k]
			acts.append(tk[i] if i < tk.size() else 0)
		s = Rules.beat(b, s, acts)
	return s
