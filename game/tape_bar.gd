class_name TapeBar
extends Control
## 录像带：每个回声一行。录像不限长：格数随录制增长，太多时格子缩小，再多就滚动跟随光标。

var session: PlaySession
var dead := false
var _t := 0.0
const SLOT := 40.0
const GAP := 6.0
const LABEL_W := 120.0
const MIN_SLOTS := 8
const MIN_SLOT := 22.0


func bind(s: PlaySession) -> void:
	session = s
	_resize()
	queue_redraw()


func _resize() -> void:
	if session == null or session.level.echoes == 0:
		custom_minimum_size = Vector2.ZERO
		return
	var rows := session.level.echoes
	custom_minimum_size = Vector2(LABEL_W + MIN_SLOTS * (SLOT + GAP), rows * (SLOT + GAP) - GAP)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	if session == null or session.level.echoes == 0:
		return
	# 格数：最长的录像，或者正在录的这段再加一格空位
	var L := MIN_SLOTS
	for tp in session.tapes:
		L = maxi(L, (tp as PackedInt32Array).size())
	if session.phase == PlaySession.Phase.RECORD:
		L = maxi(L, session.inputs.size() + 1)
	var avail := maxf(size.x - LABEL_W, MIN_SLOT)
	var slot := clampf(avail / L - GAP, MIN_SLOT, SLOT)
	var step := slot + GAP
	var shown := mini(L, int((avail + GAP) / step))
	# 放不下时滚动，保证光标（录制位置 / 回放进度）在视野里
	var focus := session.inputs.size() if session.phase == PlaySession.Phase.RECORD else session.beats()
	var first := clampi(focus - shown + 2, 0, maxi(L - shown, 0))
	var f := UI.font(700)
	var total_w := LABEL_W + shown * step - GAP
	var x0 := (size.x - total_w) * 0.5
	for k in session.level.echoes:
		var y := k * (SLOT + GAP)
		var col: Color = UI.ECHO1 if k == 0 else UI.ECHO2
		var recording_this := session.phase == PlaySession.Phase.RECORD and session.recording == k + 1
		var recorded := k < session.tapes.size()
		var tape: PackedInt32Array
		if recorded:
			tape = session.tapes[k]
		elif recording_this:
			tape = session.inputs
		else:
			tape = PackedInt32Array()
		var name := TranslationServer.translate("回声 %d") % (k + 1)
		var lc := col if (recorded or recording_this) else UI.FAINT
		draw_string(f, Vector2(x0, y + SLOT * 0.68), name, HORIZONTAL_ALIGNMENT_LEFT, LABEL_W - 10, 20, lc)
		if recording_this:
			var blink := 0.5 + 0.5 * sin(_t * 6.0)
			draw_circle(Vector2(x0 + LABEL_W - 18, y + SLOT * 0.5), 6, Color(UI.DANGER, blink))
		var cursor := session.beats() if (recorded and session.phase == PlaySession.Phase.PLAY) or (recorded and k + 1 < session.recording) else -1
		for i in range(first, first + shown):
			var r := Rect2(Vector2(x0 + LABEL_W + (i - first) * step, y + (SLOT - slot) * 0.5), Vector2(slot, slot))
			var bg := UI.PANEL2
			var border := UI.LINE
			if i < tape.size():
				bg = Color(col, 0.16)
				border = Color(col, 0.55)
			elif recording_this and i == tape.size():
				border = Color(col, 0.5 + 0.4 * sin(_t * 6.0))
			if i == cursor:
				bg = Color(col, 0.42)
				border = col
			if dead and (recording_this or session.phase == PlaySession.Phase.PLAY):
				border = border.lerp(UI.DANGER, 0.5 + 0.5 * sin(_t * 5.0))
			var sb := UI.box(bg, 6, border, 2, 0)
			draw_style_box(sb, r)
			if i < tape.size():
				_draw_action(r.get_center(), tape[i], Color(col.lightened(0.3), 0.95 if i >= cursor else 0.45), slot / SLOT)
			elif recorded:
				draw_circle(r.get_center(), 2.5, Color(UI.FAINT, 0.6))


func _draw_action(c: Vector2, a: int, col: Color, k := 1.0) -> void:
	if a == Rules.W:
		draw_circle(c, 4.0 * k, col)
		return
	var d := Vector2(Board.DIRS[a - 1])
	var n := Vector2(-d.y, d.x)
	var tip := c + d * 11.0 * k
	draw_colored_polygon(PackedVector2Array([tip, c - d * 6.0 * k + n * 9.0 * k, c - d * 6.0 * k - n * 9.0 * k]), col)
