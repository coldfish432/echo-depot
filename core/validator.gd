class_name Validator
extends RefCounted
## 编辑器实时校验。返回问题列表：{"level": "error"|"warn", "msg": 中文原文, "args": [], "cells": [Vector2i]}
## error 会阻止试玩；warn 只提醒。

static func check(l: LevelData) -> Array:
	var out: Array = []
	var T := LevelData.Tile
	if not l.in_bounds(l.player) or l.get_tile(l.player) == T.WALL:
		out.append(_e("error", "没有玩家起点"))
	elif l.get_tile(l.player) == T.PIT or _is_gate(l.get_tile(l.player)):
		out.append(_e("error", "起点不能放在坑或闸门上", [], [l.player]))
	var goals := 0
	var plates := [0, 0, 0]
	var gates := [[], [], []]
	for y in l.height:
		for x in l.width:
			var t := l.get_tile(Vector2i(x, y))
			if t == T.GOAL:
				goals += 1
			elif t >= T.PLATE_A and t <= T.PLATE_C:
				plates[t - T.PLATE_A] += 1
			elif _is_gate(t):
				gates[t - T.GATE_A].append(Vector2i(x, y))
	if goals == 0:
		out.append(_e("error", "至少要有一个目标点"))
	if l.boxes.size() < goals:
		out.append(_e("error", "箱子比目标点少（%d / %d）", [l.boxes.size(), goals]))
	var bad_boxes: Array = []
	for b in l.boxes:
		var t := l.get_tile(b)
		if t == T.WALL or t == T.PIT or _is_gate(t):
			bad_boxes.append(b)
	if not bad_boxes.is_empty():
		out.append(_e("error", "箱子不能放在墙、坑或闸门上", [], bad_boxes))
	for c in 3:
		var sym: String = ["▲", "●", "◆"][c]
		if not gates[c].is_empty() and plates[c] == 0:
			out.append(_e("error", "%s 闸门没有同色压力板", [sym], gates[c]))
		elif gates[c].is_empty() and plates[c] > 0:
			out.append(_e("warn", "%s 压力板没有对应的闸门", [sym]))
	var has_error := false
	for e in out:
		if e["level"] == "error":
			has_error = true
	if not has_error and goals > 0:
		var b := Board.new(l)
		var dead: Array = []
		var live := 0
		for bc in b.box_start:
			if bc >= 0 and b.live[bc]:
				live += 1
			elif bc >= 0:
				dead.append(b.cell_pos[bc])
		if live < goals:
			out.append(_e("error", "开局就有箱子卡死，无法填满所有目标", [], dead))
		elif not dead.is_empty() and l.boxes.size() == goals:
			out.append(_e("error", "开局就有箱子卡死，无法填满所有目标", [], dead))
		elif not dead.is_empty():
			out.append(_e("warn", "有箱子推不到任何目标", [], dead))
	return out


static func has_errors(issues: Array) -> bool:
	for e in issues:
		if e["level"] == "error":
			return true
	return false


static func message(e: Dictionary) -> String:
	var m := TranslationServer.translate(e["msg"])
	var args: Array = e.get("args", [])
	return m % args if not args.is_empty() else m


static func _is_gate(t: int) -> bool:
	return t >= LevelData.Tile.GATE_A and t <= LevelData.Tile.GATE_C


static func _e(level: String, msg: String, args: Array = [], cells: Array = []) -> Dictionary:
	return {"level": level, "msg": msg, "args": args, "cells": cells}
