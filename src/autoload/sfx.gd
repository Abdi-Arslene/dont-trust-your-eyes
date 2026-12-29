extends Node
## Autoload "Sfx": every sound and the ambient music are synthesized at
## startup (no audio files), plus short phone vibrations.

const RATE := 22050
const MUSIC_RATE := 11025
const MUSIC_DB := -14.0
## The loops, one mood each (see Look.THEMES). Per track: seconds per bar, one chord per bar
## (frequencies), how loud the held chord is, then plucked notes: every `step` seconds, the
## chord's note number `arp[i]` (-1: silence; 3 and up: an octave higher), and a soft bass.
const TRACKS := {
	"house": {"bar": 4.0, "chords": [[130.81, 164.81, 196.0], [98.0, 123.47, 146.83], [110.0, 130.81, 164.81], [87.31, 110.0, 130.81]], "pad": 0.07, "glass": 7},
	"garden": {"bar": 2.4, "chords": [[130.81, 164.81, 196.0], [174.61, 220.0, 261.63], [146.83, 196.0, 246.94], [130.81, 164.81, 196.0], [110.0, 130.81, 164.81], [174.61, 220.0, 261.63], [146.83, 196.0, 246.94], [130.81, 164.81, 196.0]], "pad": 0.025, "step": 0.3, "arp": [0, 2, 4, 2, 3, 2, 1, -1], "pluck": 0.07, "octave": 2.0, "bass": 0.09},
	"night": {"bar": 4.5, "chords": [[110.0, 130.81, 164.81], [146.83, 174.61, 220.0], [123.47, 164.81, 207.65], [110.0, 130.81, 164.81]], "pad": 0.06, "glass": 9, "bass": 0.05},
	"workshop": {"bar": 2.0, "chords": [[130.81, 155.56, 196.0], [130.81, 155.56, 196.0], [174.61, 207.65, 261.63], [146.83, 196.0, 246.94]], "pad": 0.0, "step": 0.25, "arp": [0, -1, 2, 0, -1, 1, 2, -1], "pluck": 0.09, "octave": 1.0, "bass": 0.12, "tick": 0.035, "repeat": 2},
	"ice": {"bar": 3.6, "chords": [[130.81, 164.81, 246.94], [174.61, 220.0, 329.63], [110.0, 164.81, 196.0], [146.83, 196.0, 293.66]], "pad": 0.035, "step": 0.45, "arp": [3, 5, 4, -1, 5, 3, -1, 4], "pluck": 0.06, "octave": 2.0, "glass": 4},
	"castle": {"bar": 2.4, "chords": [[146.83, 174.61, 220.0], [146.83, 174.61, 220.0], [98.0, 116.54, 146.83], [110.0, 138.59, 164.81], [146.83, 174.61, 220.0], [116.54, 146.83, 174.61], [110.0, 138.59, 164.81], [146.83, 174.61, 220.0]], "pad": 0.02, "step": 0.3, "arp": [0, -1, 2, 1, 3, -1, 2, -1], "pluck": 0.08, "octave": 1.0, "bass": 0.13, "tick": 0.02},
}

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _music := AudioStreamPlayer.new()
var _music_task := -1
var _rendered := {}  # track name -> AudioStreamWAV, made the first time it is needed
var _fresh: AudioStreamWAV  # written by the thread, filed in _rendered once it is done
var _fresh_name := ""
var _track := "house"  # the one that should be playing
var _fade: Tween


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_music.volume_db = MUSIC_DB
	_music.finished.connect(_music.play)  # loop by replaying: WAV loop points crashed the Android mixer
	add_child(_music)
	_build_sounds()
	set_music("house")


func _process(_delta: float) -> void:
	if _music_task != -1 and WorkerThreadPool.is_task_completed(_music_task):
		WorkerThreadPool.wait_for_task_completion(_music_task)
		_music_task = -1
		_rendered[_fresh_name] = _fresh
		set_music(_track)  # or the next one, if the screen changed meanwhile


func _exit_tree() -> void:
	if _music_task != -1:
		WorkerThreadPool.wait_for_task_completion(_music_task)


func play(sound: String, pitch := 1.0, volume_db := 0.0) -> void:
	if not Save.sound or not _streams.has(sound):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[sound]
	p.pitch_scale = pitch
	p.volume_db = volume_db
	p.play()


func vibrate(ms: int) -> void:
	if Save.haptics and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)


## Cross-fades to a track of TRACKS (rendered on a thread the first time).
func set_music(track: String) -> void:
	_track = track
	if not _rendered.has(track):
		if _music_task == -1:
			_fresh_name = track
			_music_task = WorkerThreadPool.add_task(func(): _fresh = _render_music(track))
		return
	if _music.stream == _rendered[track]:
		return
	if _fade:
		_fade.kill()
	_fade = create_tween()
	if _music.playing:
		_fade.tween_property(_music, "volume_db", -50.0, 0.5)
	_fade.tween_callback(func():
		_music.stop()
		_music.stream = _rendered[_track] if _rendered.has(_track) else _rendered[track]
		_music.volume_db = MUSIC_DB
		update_music())


func update_music() -> void:
	if _music.stream == null:
		return
	if Save.music and not _music.playing:
		_music.play()
	elif not Save.music:
		_music.stop()


func _build_sounds() -> void:
	var s := {}
	s.step = _mix([[0, 0.07, 240, 150, 45, 0.35, "sine", 0.12]])
	s.bump = _mix([[0, 0.14, 120, 55, 22, 0.6, "sine", 0.25]])
	s.blocked = _mix([[0, 0.12, 200, 160, 25, 0.3, "square"]])
	s.cracked = _mix([[0, 0.14, 120, 55, 22, 0.5, "sine", 0.25], [0.02, 0.12, 0, 0, 30, 0.2, "hiss"]])
	s.lie = _mix([[0, 0.45, 311, 294, 5, 0.16, "square"], [0, 0.45, 330, 300, 5, 0.16, "square"], [0, 0.1, 110, 60, 30, 0.4, "sine"]])
	s.chalk = _mix([[0, 0.3, 0, 0, 8, 0.25, "hiss"], [0.18, 0.6, 1320, 1320, 6, 0.18, "sine"]])
	s.win = _mix([[0, 0.7, 523.25, 523.25, 5, 0.22, "tri"], [0.07, 0.7, 659.25, 659.25, 5, 0.2, "tri"], [0.14, 0.7, 783.99, 783.99, 5, 0.2, "tri"], [0.21, 0.9, 1046.5, 1046.5, 4, 0.2, "tri"]])
	s.fall = _mix([[0, 0.8, 520, 70, 2.5, 0.35, "tri"]])
	s.tint = _mix([[0, 0.45, 0, 0, 4, 0.12, "hiss"], [0, 0.45, 180, 420, 4, 0.2, "sine"]])
	s.portal = _mix([[0, 0.6, 300, 1100, 3, 0.2, "tri"], [0.05, 0.6, 450, 1650, 3, 0.12, "sine"]])
	s.drop = _mix([[0, 0.12, 150, 90, 30, 0.5, "sine", 0.3], [0.08, 0.12, 150, 90, 30, 0.4, "sine", 0.3]])
	s.unlock = _mix([[0, 0.25, 1200, 1200, 14, 0.15, "square"], [0.09, 0.4, 1800, 1800, 10, 0.12, "square"]])
	s.turn = _mix([[0, 0.04, 1400, 1100, 80, 0.06, "tri"]])
	s.crumble = _mix([[0, 0.5, 0, 0, 5, 0.25, "hiss"], [0, 0.6, 220, 60, 4, 0.35, "sine", 0.3]])
	s.pickup = _mix([[0, 0.25, 880, 880, 10, 0.15, "tri"], [0.08, 0.35, 1320, 1320, 8, 0.15, "tri"]])
	s.slide = _mix([[0, 0.4, 0, 0, 5, 0.1, "hiss"], [0, 0.4, 900, 1400, 6, 0.06, "sine"]])
	s.push = _mix([[0, 0.18, 90, 70, 14, 0.45, "sine", 0.35], [0, 0.16, 0, 0, 18, 0.08, "hiss"]])
	s.gate = _mix([[0, 0.3, 300, 600, 8, 0.18, "square"], [0.1, 0.3, 900, 900, 12, 0.08, "tri"]])
	s.boing = _mix([[0, 0.35, 180, 620, 7, 0.3, "sine"], [0.02, 0.3, 360, 1240, 9, 0.08, "tri"]])
	s.belt = _mix([[0, 0.3, 0, 0, 10, 0.06, "hiss"], [0, 0.3, 140, 140, 10, 0.12, "square"]])
	s.gem = _mix([[0, 0.3, 1568, 1568, 9, 0.14, "tri"], [0.06, 0.4, 2093, 2093, 8, 0.12, "tri"], [0.12, 0.5, 2637, 2637, 7, 0.08, "sine"]])
	s.gate_shut = _mix([[0, 0.25, 500, 220, 10, 0.18, "square"], [0.12, 0.12, 120, 60, 30, 0.3, "sine", 0.2]])
	s.shrink = _mix([[0, 0.4, 900, 1900, 6, 0.16, "tri"], [0.08, 0.4, 1200, 2500, 7, 0.1, "sine"]])
	s.grow = _mix([[0, 0.45, 700, 200, 5, 0.2, "tri"], [0.06, 0.4, 350, 110, 5, 0.2, "sine"]])
	s.shy = _mix([[0, 0.14, 700, 1250, 14, 0.18, "tri"], [0.12, 0.2, 1250, 1800, 12, 0.14, "tri"], [0.2, 0.25, 0, 0, 14, 0.08, "hiss"]])
	s.creep = _mix([[0, 0.09, 0, 0, 30, 0.07, "hiss"], [0.02, 0.08, 190, 150, 35, 0.12, "sine"]])
	s.sneeze = _mix([[0, 0.3, 300, 620, 2, 0.14, "tri"], [0.32, 0.4, 0, 0, 7, 0.45, "hiss"], [0.32, 0.35, 420, 110, 7, 0.35, "tri", 0.3]])
	s.undo = _mix([[0, 0.12, 620, 420, 18, 0.18, "tri"], [0.07, 0.12, 480, 330, 18, 0.15, "tri"]])
	s.type = _mix([[0, 0.02, 900, 700, 150, 0.05, "square"]])
	s.ui = _mix([[0, 0.08, 660, 700, 30, 0.25, "tri"]])
	s.star = _mix([[0, 0.5, 1046.5, 1046.5, 6, 0.25, "tri"], [0, 0.5, 1568, 1568, 7, 0.1, "sine"]])
	s.hint = _mix([[0, 0.5, 880, 1320, 5, 0.15, "sine"], [0.1, 0.5, 1320, 1760, 5, 0.1, "sine"]])
	var arpeggio := []
	for i in 6:
		var f: float = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5][i]
		arpeggio.append([i * 0.06, 0.6, f, f, 5, 0.16, "tri"])
	s.secret = _mix(arpeggio)
	var giggle := []  # Filou: "hi hi hi"
	for i in 4:
		giggle.append([i * 0.09, 0.08, 1250.0 + i * 90.0, 1500.0 + i * 90.0, 30, 0.13, "tri"])
	s.giggle = _mix(giggle)
	s.boing = _mix([[0, 0.35, 160, 520, 7, 0.3, "sine"], [0.02, 0.3, 320, 1040, 9, 0.08, "tri"]])
	_streams = s


## Each voice: [start s, duration s, freq from, freq to, decay, gain, wave, noise].
static func _mix(voices: Array) -> AudioStreamWAV:
	var out := PackedFloat32Array()
	for v in voices:
		_voice(out, v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7] if v.size() > 7 else 0.0)
	return _wav(out, RATE)


static func _voice(out: PackedFloat32Array, start: float, dur: float, f0: float, f1: float, decay: float, gain: float, wave: String, noise: float) -> void:
	var first := int(start * RATE)
	var n := int(dur * RATE)
	if out.size() < first + n:
		out.resize(first + n)
	var phase := 0.0
	var last_noise := 0.0
	for i in n:
		var t := float(i) / RATE
		phase += TAU * lerpf(f0, f1, t / dur) / RATE
		var s := 0.0
		if wave == "sine":
			s = sin(phase)
		elif wave == "tri":
			s = 2.0 / PI * asin(sin(phase))
		elif wave == "square":
			s = 0.5 * signf(sin(phase))
		else:  # "hiss": high-passed noise, sounds like chalk or wind
			var r := randf_range(-1.0, 1.0)
			s = r - last_noise
			last_noise = r
		if noise > 0.0:
			s = lerpf(s, randf_range(-1.0, 1.0), noise)
		out[first + i] += s * gain * minf(1.0, t / 0.004) * exp(-decay * t)


static func _wav(samples: PackedFloat32Array, rate: int) -> AudioStreamWAV:
	samples.resize(samples.size() + 256)  # trailing silence: the resampler reads a little past the end
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


## One loop of TRACKS: held chords that breathe, plucked notes, a bass, and a few glassy notes.
static func _render_music(name: String) -> AudioStreamWAV:
	var track: Dictionary = TRACKS[name]
	var chords: Array = []
	for k in track.get("repeat", 1):
		chords.append_array(track.chords)
	var bar_len := int(track.bar * MUSIC_RATE)
	var out := PackedFloat32Array()
	out.resize(bar_len * chords.size())
	var pad: float = track.pad
	var held := {}  # chord -> its bar of held notes, often used again
	for c in chords.size():
		if pad > 0.0:
			if not held.has(chords[c]):
				held[chords[c]] = _held_chord(chords[c], bar_len, pad)
			var bar: PackedFloat32Array = held[chords[c]]
			for i in bar_len:
				out[c * bar_len + i] += bar[i]
		if track.has("step"):
			var beats := roundi(track.bar / track.step)
			for k in beats:
				var start := c * bar_len + int(k * track.step * MUSIC_RATE)
				var note: int = track.arp[k % track.arp.size()]
				if note >= 0:
					var f: float = chords[c][note % 3] * (2.0 if note >= 3 else 1.0) * track.octave
					_pluck(out, start, f, track.pluck, 5.0)
				if track.has("tick") and k % 2 == 1:
					_pluck(out, start, 2600.0, track.tick, 45.0)
		if track.has("bass"):
			for half in 2:
				var f: float = chords[c][0 if half == 0 else 2] * (0.5 if chords[c][0] > 120.0 else 1.0)
				_pluck(out, c * bar_len + half * bar_len / 2, f, track.bass, 3.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var length: float = track.bar * chords.size()
	var last: Array = chords[0]
	for k in track.get("glass", 0):
		var at := rng.randf_range(0.5, length - 2.0)
		last = chords[int(at / track.bar)]
		_pluck(out, int(at * MUSIC_RATE), last[rng.randi() % 3] * 4.0, 0.05, 2.2)
	return _wav(out, MUSIC_RATE)


## Three held notes that swell and fade over a bar. Each one is a pair slightly out of tune,
## which beats slowly: 2 sin(a) cos(b), with b tiny. The sines are computed by recurrence
## (s[n+1] = 2 cos(w) s[n] - s[n-1]), far cheaper on a phone than calling sin() each time.
static func _held_chord(chord: Array, n: int, gain: float) -> PackedFloat32Array:
	var w0: float = TAU * chord[0] * 1.002 / MUSIC_RATE
	var w1: float = TAU * chord[1] * 1.002 / MUSIC_RATE
	var w2: float = TAU * chord[2] * 1.002 / MUSIC_RATE
	var k0 := 2.0 * cos(w0)
	var k1 := 2.0 * cos(w1)
	var k2 := 2.0 * cos(w2)
	var a0 := -sin(w0)
	var a1 := -sin(w1)
	var a2 := -sin(w2)
	var b0 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	var bar := PackedFloat32Array()
	bar.resize(n)
	var level := 0.0
	for i in n:
		if i % 64 == 0:  # the swell and the beat change slowly
			level = sin(PI * i / n) * cos(w1 * 0.002 * i) * 2.0 * gain
		bar[i] = (b0 + b1 + b2) * level
		var next := k0 * b0 - a0
		a0 = b0
		b0 = next
		next = k1 * b1 - a1
		a1 = b1
		b1 = next
		next = k2 * b2 - a2
		a2 = b2
		b2 = next
	return bar


## A plucked note: a sine that dies away, by the same recurrence with a loss at each step.
## It wraps around the end of the loop, so that the loop has no seam.
static func _pluck(out: PackedFloat32Array, start: int, freq: float, gain: float, decay: float) -> void:
	var w := TAU * freq / MUSIC_RATE
	var loss := exp(-decay / MUSIC_RATE)
	var k := 2.0 * cos(w) * loss
	var k2 := loss * loss
	var before := 0.0
	var now := sin(w) * loss * gain
	var size := out.size()
	var at := start % size
	for i in int(minf(1.8, 4.5 / decay) * MUSIC_RATE):
		out[at] += now
		var next := k * now - k2 * before
		before = now
		now = next
		at += 1
		if at == size:
			at = 0
