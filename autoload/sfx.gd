extends Node
## 程序合成的音效和背景音乐（没有任何外部音频文件）。

const RATE := 22050
const POOL := 10

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _music: AudioStreamPlayer
var _music_thread: Thread
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 7
	for i in POOL:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	_music.volume_db = -6.0
	add_child(_music)
	_build_effects()
	if DisplayServer.get_name() != "headless":
		_music_thread = Thread.new()
		_music_thread.start(_build_music)


func _exit_tree() -> void:
	if _music_thread != null and _music_thread.is_started():
		_music_thread.wait_to_finish()
	_music_thread = null
	_music.stream = null
	for p in _players:
		p.stream = null
	_streams.clear()


## 音乐在后台线程合成；完成后在主线程取回并播放（不用 call_deferred，退出时不会留下悬空对象）
func _process(_delta: float) -> void:
	if _music_thread == null or _music_thread.is_alive():
		return
	var stream: AudioStreamWAV = _music_thread.wait_to_finish()
	_music_thread = null
	_music.stream = stream
	_music.play()


func play(name: String, pitch := 1.0) -> void:
	var s: AudioStreamWAV = _streams.get(name)
	if s == null:
		return
	var p := _players[_next]
	_next = (_next + 1) % POOL
	p.stream = s
	p.pitch_scale = pitch * _rng.randf_range(0.97, 1.03)
	p.play()


# ---------------------------------------------------------------- 合成

static func _wav(samples: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


func _tone(dur: float, f0: float, f1: float, amp: float, decay: float, noise := 0.0, shape := 0) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := float(i) / n
		var f := lerpf(f0, f1, k)
		phase += TAU * f / RATE
		var v := sin(phase)
		if shape == 1:
			v = signf(v) * 0.6 + v * 0.4
		elif shape == 2:
			v = sin(phase) * 0.7 + sin(phase * 2.0) * 0.3
		if noise > 0.0:
			lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.25)
			v = v * (1.0 - noise) + lp * noise
		var env := exp(-t * decay) * minf(1.0, t * 400.0)
		out[i] = v * env * amp
	return out


static func _mix(a: PackedFloat32Array, b: PackedFloat32Array, offset := 0) -> PackedFloat32Array:
	var out := a.duplicate()
	if out.size() < b.size() + offset:
		out.resize(b.size() + offset)
	for i in b.size():
		out[i + offset] += b[i]
	return out


func _build_effects() -> void:
	_streams["step"] = _wav(_tone(0.05, 220, 160, 0.25, 70, 0.7))
	_streams["push"] = _wav(_mix(_tone(0.12, 110, 70, 0.5, 30), _tone(0.12, 300, 200, 0.18, 25, 0.9)))
	_streams["bump"] = _wav(_tone(0.08, 95, 70, 0.45, 45))
	_streams["goal"] = _wav(_mix(_tone(0.35, 880, 880, 0.22, 9), _tone(0.35, 1320, 1320, 0.12, 12)))
	_streams["ungoal"] = _wav(_tone(0.12, 520, 380, 0.15, 25))
	_streams["fall"] = _wav(_mix(_tone(0.3, 420, 110, 0.35, 8), _tone(0.3, 200, 80, 0.2, 10, 0.8)))
	_streams["gate_open"] = _wav(_tone(0.18, 240, 620, 0.22, 10, 0.0, 2))
	_streams["gate_close"] = _wav(_tone(0.18, 560, 220, 0.22, 10, 0.0, 2))
	var rw := _tone(0.55, 900, 140, 0.3, 3.5, 0.55)
	rw = _mix(rw, _tone(0.4, 300, 1200, 0.12, 5), 2000)
	_streams["rewind"] = _wav(rw)
	_streams["undo"] = _wav(_tone(0.09, 600, 420, 0.16, 30))
	_streams["ui"] = _wav(_tone(0.04, 1200, 1000, 0.12, 80))
	_streams["ui_back"] = _wav(_tone(0.05, 800, 600, 0.12, 70))
	_streams["hint"] = _wav(_mix(_tone(0.2, 660, 660, 0.15, 14), _tone(0.2, 990, 990, 0.1, 14), 1500))
	var win := PackedFloat32Array()
	var notes := [523.25, 659.25, 783.99, 1046.5]
	for i in notes.size():
		win = _mix(win, _tone(0.6, notes[i], notes[i], 0.2, 5.0, 0.0, 2), int(i * 0.11 * RATE))
	_streams["win"] = _wav(win)


## 慢速和弦铺底：Am – F – C – G，每个和弦 4 秒，循环 16 秒
func _build_music() -> AudioStreamWAV:
	var dur := 16.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var chords := [[220.0, 261.63, 329.63], [174.61, 220.0, 261.63], [196.0, 261.63, 329.63], [196.0, 246.94, 293.66]]
	var seg := n / chords.size()
	for ci in chords.size():
		for f in chords[ci]:
			for i in seg:
				var t := float(i) / RATE
				var gi := ci * seg + i
				var env := sin(PI * float(i) / seg)
				env = env * env
				var v := sin(TAU * f * (float(gi) / RATE)) * 0.6 + sin(TAU * f * 0.5 * (float(gi) / RATE)) * 0.4
				v *= 1.0 + 0.15 * sin(TAU * 0.25 * t)
				out[gi] += v * env * 0.06
	return _wav(out, true)
