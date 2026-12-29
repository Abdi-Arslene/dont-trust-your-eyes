class_name BoardView
extends Node2D
## Draws the current room of a Board with plain shapes (no image assets),
## plus the juice: eased movement, squash, faces, particles, turning
## stairs, darkness with a lying memory, and the hint hand.

const C_DOOR := Color("ffc93c")
const C_DOOR_FRAME := Color("8a5a2b")
const C_LOCKED := Color("8fa3bf")
const C_CHALK := Color(1, 1, 1, 0.95)
const C_STAIRS := Color("ff9f1c")
const C_HUT := Color("f4a261")
const C_ROOF := Color("e76f51")
const C_PLANK := Color("b5793f")
const C_HOLE := Color("1e1b4b")
const C_INK := Color("2b2d42")
const C_HINT := Color("ff4d8d")
const C_WALL := Color("a78bfa")  # particles of a wall you walked through
const C_ICE := [Color("d4f1ff"), Color("c2e9fb")]  # checkerboard, like the floor
const C_CRATE := Color("d08c45")
const C_BUTTON := Color("ef476f")
const C_GATE := Color("4a5568")
const C_BLOCKS := {"y": Color("ffc93c"), "u": Color("9b5de5")}
const PAINT_COLORS := {"w": Color("ffffff"), "r": Color("ef233c"), "b": Color("3a86ff")}
const C_SPRING := Color("ff5d8f")
const C_BELT := Color("5c677d")
const C_GEM := Color("3ad1e8")
const C_TREASURE := Color("b388ff")
const C_TWIN := Color("8fe3ff")
const C_POTION := Color("c04dff")
const C_SHY := Color("ff9ecb")
const C_SHEEP := Color("b9b4c7")
const TINY := 0.55  # how big tiny Pico is drawn

var board: Board
var tile := 64.0
var show_fakes := false  # after the big reveal, fake (and cracked) walls show cracks
var dark := false  # only what the player looks at, or stands next to, is lit
var skin: Dictionary = Skins.ALL[0]  # the hero's costume
var theme: Dictionary = Look.THEMES[0]

var _player_px := Vector2.ZERO
var _squash := 0.0
var _shake := 0.0
var _fall := 0.0
var _won := 0.0
var _time := 0.0
var _mood := "idle"
var _mood_time := 0.0
var _particles: Array = []  # {p, v, life, max, color, size}
var _arrow_angles := {}  # Vector3i(x, y, room) -> displayed angle, eased towards the real one
var _memory := {}  # dark rooms: Vector3i(x, y, room) -> cell as last seen (it may have changed since)
var _crate_px := {}  # crate cell -> where it is drawn (it eases towards its cell)
var _sinking: Array = []  # crates going down into a hole: {p (px), cell, t}
var _gates := 0.0  # 0 closed .. 1 open, eased
var _boxes := {}  # rounded boxes for the current tile size (made once, not every frame)
var _hint_swipe := Vector2i.ZERO
var _hop := 0.0  # 1 when a spring throws Pico, eased to 0: he flies in an arc
var _twin_px := Vector2.ZERO
var _twin_fall := 0.0
var _size := 1.0  # Pico's size, eased: the potion makes him tiny
var _sheep_px := {}  # sheep index -> where it is drawn
var _door_hop := 0.0  # 1 when the shy door just fled, eased to 0
var editing := false  # in the workshop: no gaze, a faint grid, every fake wall shown
var icon := false  # a tool of the workshop: only the first cell, and Pico only if he is the tool
var calm := false  # fewer effects: no shaking, few particles (a setting)


## Centers the current room inside `area` with the biggest tiles that fit.
func fit(area: Rect2) -> void:
	var cells := Vector2(board.room_size())
	tile = floorf(minf(minf(area.size.x / cells.x, area.size.y / cells.y), 110.0))
	position = (area.position + (area.size - cells * tile) / 2.0).round()
	_player_px = _cell_center(board.pos)
	_twin_px = _cell_center(board.twin)
	_crate_px.clear()
	_sheep_px.clear()
	_boxes = {
		"shadow": Look.box(Look.SHADOW, int(tile * 0.3), false),
		"hole": Look.box(C_HOLE, int(tile * 0.22), false),
		"hole_rim": Look.box(Color(1, 1, 1, 0.08), int(tile * 0.16), false),
		"stairs": Look.box(C_STAIRS, int(tile * 0.2), false),
		"crate": Look.box(C_CRATE.darkened(0.12), int(tile * 0.14), false),
		"crate_top": Look.box(C_CRATE, int(tile * 0.12), false),
	}


func reset() -> void:
	_particles.clear()
	_arrow_angles.clear()
	_memory.clear()
	_crate_px.clear()
	_sinking.clear()
	_sheep_px.clear()
	_size = TINY if board.small else 1.0
	_door_hop = 0.0
	_gates = 1.0 if board.gates_open() else 0.0
	_fall = 0.0
	_won = 0.0
	_squash = 0.0
	_hop = 0.0
	_twin_fall = 0.0
	_player_px = _cell_center(board.pos)
	_twin_px = _cell_center(board.twin)
	_mood = "idle"
	clear_hint()


## Back to an earlier board (the undo button): no effects, and the dark keeps its memory.
func rewind(to: Board) -> void:
	board = to
	_particles.clear()
	_sinking.clear()
	_crate_px.clear()
	_fall = 0.0
	_twin_fall = 0.0
	_won = 0.0
	_hop = 0.0
	_mood = "idle"
	clear_hint()


func cell_at(global_point: Vector2) -> Vector2i:
	var p := to_local(global_point) / tile
	return Vector2i(floori(p.x), floori(p.y))


func cell_to_global(cell: Vector2i) -> Vector2:
	return to_global(_cell_center(cell))


# --- Effects, triggered by the game -----------------------------------------

func set_mood(mood: String, seconds := 0.6) -> void:
	_mood = mood
	_mood_time = seconds


func step() -> void:
	_squash = 1.0
	burst(board.pos, Color(1, 1, 1, 0.7), 4, 0.6)


func nudge(dir: Vector2i) -> void:
	_player_px += Vector2(dir) * tile * 0.18
	set_mood("bump")


func shake() -> void:
	_shake = 0.0 if calm else 1.0


func fall() -> void:
	_fall = 0.01
	set_mood("fall", 2.0)
	shake()


## A spring threw Pico: he flies over the cell in between.
func hop() -> void:
	_hop = 1.0
	_squash = 1.0


## The reflection fell into a hole.
func twin_fall() -> void:
	_twin_fall = 0.01
	set_mood("fall", 2.0)
	shake()


## A dust sheep touched Pico: a big sneeze.
func sneeze() -> void:
	set_mood("bump", 2.0)
	shake()
	burst(board.pos, C_SHEEP, 40, 2.6)


func door_fled() -> void:
	_door_hop = 1.0
	var door := board.shy_door()
	if door.x >= 0:
		burst(door, C_SHY, 14, 1.2)


func win() -> void:
	_won = 0.01
	set_mood("win", 99.0)
	for color in [C_DOOR, C_HINT, Color("3a86ff"), Color("2ec27e")]:
		burst(board.pos, color, 14, 3.0)


func burst(cell: Vector2i, color: Color, count: int, speed := 1.5) -> void:
	var center := _cell_center(cell)
	for i in ceili(count * 0.3) if calm else count:
		var dir := Vector2.from_angle(randf() * TAU)
		_particles.append({
			"p": center + dir * tile * 0.2,
			"v": dir * tile * randf_range(0.5, 1.0) * speed,
			"life": randf_range(0.35, 0.8), "max": 0.8,
			"color": color, "size": tile * randf_range(0.04, 0.08),
		})


## The last move pushed a crate: it slides from its old cell (and may sink into a hole).
func crate_moved(from: Vector2i, to: Vector2i, sank: bool) -> void:
	var px: Vector2 = _crate_px.get(from, _cell_center(from))
	_crate_px.erase(from)
	if sank:
		_sinking.append({"p": px, "cell": to, "t": 0.0})
	else:
		_crate_px[to] = px


func show_hint_swipe(dir: Vector2i) -> void:
	clear_hint()
	_hint_swipe = dir


func clear_hint() -> void:
	_hint_swipe = Vector2i.ZERO


# --- Animation ---------------------------------------------------------------

func _process(delta: float) -> void:
	if board == null:
		return
	_time += delta
	var target := _cell_center(board.pos)
	_player_px = _player_px.lerp(target, minf(1.0, delta * (11.0 if _hop > 0.0 else 18.0)))
	_hop = maxf(0.0, _hop - delta * 3.2)
	_size = move_toward(_size, TINY if board.small else 1.0, delta * 2.5)
	_door_hop = maxf(0.0, _door_hop - delta * 2.5)
	for sheep in board.sheep_here():
		var goal := _cell_center(sheep[1])
		_sheep_px[sheep[0]] = (_sheep_px.get(sheep[0], goal) as Vector2).lerp(goal, minf(1.0, delta * 9.0))
	if board.has_twin():
		_twin_px = _twin_px.lerp(_cell_center(board.twin), minf(1.0, delta * 18.0))
		if _twin_fall > 0.0:
			_twin_fall = minf(1.0, _twin_fall + delta * 1.4)
	if _player_px.distance_to(target) < 0.5:
		_player_px = target
	_squash = move_toward(_squash, 0.0, delta * 6.0)
	_shake = maxf(0.0, _shake - delta * 3.0)
	if _fall > 0.0:
		_fall = minf(1.0, _fall + delta * 1.4)
	if _won > 0.0:
		_won = minf(1.0, _won + delta * 2.5)
	if _mood_time > 0.0:
		_mood_time -= delta
		if _mood_time <= 0.0:
			_mood = "idle"

	for p in _particles:
		p.p += p.v * delta
		p.v *= 0.9
		p.life -= delta
	_particles = _particles.filter(func(p): return p.life > 0.0)

	for p in board.stairs_here():
		var key := _key(p)
		var goal := Vector2(Board.ARROWS[board.cell(p)]).angle()
		var shown: float = _arrow_angles.get(key, goal)
		_arrow_angles[key] = shown + wrapf(goal - shown, -PI, PI) * minf(1.0, delta * 14.0)

	if board.has_crates() or not _sinking.is_empty():
		var eased := {}
		for c in board.crates():
			var shown: Vector2 = _crate_px.get(c, _cell_center(c))
			eased[c] = shown.lerp(_cell_center(c), minf(1.0, delta * 16.0))
		_crate_px = eased
		for s in _sinking:
			s.t += delta * 2.5
			s.p = s.p.lerp(_cell_center(s.cell), minf(1.0, delta * 16.0))
		_sinking = _sinking.filter(func(s): return s.t < 1.0)
	_gates = move_toward(_gates, 1.0 if board.gates_open() else 0.0, delta * 5.0)
	queue_redraw()


func _cell_center(p: Vector2i) -> Vector2:
	return (Vector2(p) + Vector2.ONE * 0.5) * tile


func _key(p: Vector2i) -> Vector3i:
	return Vector3i(p.x, p.y, board.room_index())


# --- Drawing -----------------------------------------------------------------

func _draw() -> void:
	if board == null:
		return
	var offset := Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * tile * 0.08
	draw_set_transform(offset)
	var cells := board.room_size()
	if icon:
		_draw_icon_cell()
		return
	if not dark:  # the room sits on the table like a toy
		draw_style_box(_boxes.shadow, Rect2(Vector2(0, tile * 0.18), Vector2(cells) * tile))
	var seen := board.watched_cells()
	var lit := _lit_cells(seen)
	var night := Color(theme.bg[1], 0.68)
	for y in cells.y:
		for x in cells.x:
			var p := Vector2i(x, y)
			var r := Rect2(Vector2(p) * tile, Vector2.ONE * tile)
			if not dark or lit.has(p):
				var ch := board.cell(p)
				_memory[_key(p)] = ch
				_draw_cell(ch, p, r, _arrow_angles.get(_key(p), 0.0))
			elif _memory.has(_key(p)):
				var remembered: String = _memory[_key(p)]
				var angle := Vector2(Board.ARROWS[remembered]).angle() if Board.ARROWS.has(remembered) else 0.0
				_draw_cell(remembered, p, r, angle)
				draw_rect(r, night)

	for s in _sinking:  # a crate going down into its hole
		_draw_crate(s.p, 1.0 - s.t * 0.3)
	for c in _crate_px:
		if not dark or lit.has(c):
			if board.cell(c) == Board.PLATE:  # the button under it shows through, pressed
				draw_rect(Rect2(_cell_center(c) - Vector2.ONE * tile * 0.47, Vector2.ONE * tile * 0.94), C_BUTTON, false, tile * 0.06)
			_draw_crate(_crate_px[c])

	if editing:
		for x in range(1, cells.x):
			draw_line(Vector2(x, 0) * tile, Vector2(x, cells.y) * tile, Color(C_INK, 0.12), 2.0)
		for y in range(1, cells.y):
			draw_line(Vector2(0, y) * tile, Vector2(cells.x, y) * tile, Color(C_INK, 0.12), 2.0)
	for i in range(1, 0 if editing else seen.size()):  # the gaze: a soft beam of light ahead
		var fade := 1.0 - float(i) / (seen.size() + 2)
		draw_rect(Rect2(Vector2(seen[i]) * tile, Vector2.ONE * tile).grow(-tile * 0.06), Color(Look.GOLD, 0.22 * fade))

	for p in _particles:
		var k: float = p.life / p.max
		draw_circle(p.p, p.size * (0.5 + k), Color(p.color, p.color.a * k))
	for sheep in board.sheep_here():
		if not dark or lit.has(sheep[1]):
			_draw_sheep(_sheep_px.get(sheep[0], _cell_center(sheep[1])), sheep[0], sheep[1] in seen)
		elif fmod(_time + sheep[0] * 0.8, 3.1) > 0.15:  # in the dark, only its eyes
			for side in [-1, 1]:
				draw_circle(_sheep_px.get(sheep[0], _cell_center(sheep[1])) + Vector2(side * tile * 0.08, 0), tile * 0.05, Color.WHITE, true, -1.0, true)
	if board.twin_here() and (not dark or lit.has(board.twin)):
		_draw_twin(offset)
	_draw_player(offset)
	_draw_hints()
	draw_set_transform(Vector2.ZERO)


func _draw_icon_cell() -> void:
	var first := Vector2i.ZERO
	var r := Rect2(Vector2.ZERO, Vector2.ONE * tile)
	_draw_cell(board.cell(first), first, r, _arrow_angles.get(_key(first), 0.0))
	if board.has_crate(first):
		_draw_crate(r.get_center())
	elif board.has_sheep(first):
		_draw_sheep(r.get_center(), 0, false)
	elif board.twin == first:
		Skins.draw_hero(self, r.get_center(), tile * 0.4, Vector2.DOWN, skin, _time, "idle", 0.5)
	elif board.pos == first:
		Skins.draw_hero(self, r.get_center(), tile * 0.4, Vector2.DOWN, skin, _time)


func _lit_cells(seen: Array[Vector2i]) -> Dictionary:
	var lit := {}
	if not dark:
		return lit
	for p in seen:
		lit[p] = true
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			lit[board.pos + Vector2i(dx, dy)] = true
	return lit


func _draw_player(offset: Vector2) -> void:
	var size := 1.0 - _fall
	if size <= 0.01:
		return
	var hop := -absf(sin(_time * 9.0)) * tile * 0.22 if _won > 0.0 else 0.0  # happy jumps at the door
	hop -= sin(_hop * PI) * tile * 0.55  # thrown by a spring
	size *= _size
	var squash := Vector2(1.0 + 0.18 * _squash, 1.0 - 0.14 * _squash) * size
	hop += (1.0 - _size) * tile * 0.2  # tiny, he stands at the bottom of his cell
	var xf := Transform2D(_fall * 7.0, squash, 0.0, _player_px + offset + Vector2(0, hop))
	draw_set_transform_matrix(xf)
	if dark:
		draw_circle(Vector2.ZERO, tile * 0.95, Color(Look.GOLD, 0.08), true, -1.0, true)
	Skins.draw_hero(self, Vector2.ZERO, tile * 0.4, Vector2(board.facing), skin, _time, _mood)
	draw_set_transform(offset)


## Pico's reflection: see-through, with a cold glow, looking the mirrored way.
func _draw_twin(offset: Vector2) -> void:
	var size := 1.0 - _twin_fall
	if size <= 0.01:
		return
	var c := _twin_px + offset
	draw_circle(c + Vector2(0, tile * 0.3), tile * 0.3, Color(C_TWIN, 0.25), true, -1.0, true)
	draw_set_transform_matrix(Transform2D(_twin_fall * 7.0, Vector2(size, size), 0.0, c))
	draw_circle(Vector2.ZERO, tile * 0.46, Color(C_TWIN, 0.18 + 0.08 * sin(_time * 3.0)), true, -1.0, true)
	Skins.draw_hero(self, Vector2.ZERO, tile * 0.4, Vector2(board.twin_facing), skin, _time + 1.3, "idle", 0.5)
	draw_set_transform(offset)


func _draw_hints() -> void:
	var pulse := 0.55 + 0.45 * sin(_time * 6.0)
	if _hint_swipe != Vector2i.ZERO:
		var dir := Vector2(_hint_swipe)
		var from := _player_px + dir * tile * 0.5
		var to := _player_px + dir * tile * (1.2 + 0.12 * pulse)
		var side := dir.orthogonal() * tile * 0.24
		draw_line(from, to, C_HINT, tile * 0.12, true)
		draw_colored_polygon(PackedVector2Array([to + dir * tile * 0.26, to + side, to - side]), C_HINT)
		var k := fmod(_time * 0.9, 1.0)  # a fingertip showing the swipe, again and again
		_draw_touch(_player_px + dir * tile * 1.4 * ease(k, 0.6), 1.0 - k * 0.7)


## Where a finger touches the screen: a white dot in a pink ring.
func _draw_touch(p: Vector2, alpha: float) -> void:
	draw_circle(p, tile * 0.24, Color(C_HINT, 0.35 * alpha), true, -1.0, true)
	draw_circle(p, tile * 0.15, Color(1, 1, 1, alpha), true, -1.0, true)
	draw_arc(p, tile * 0.15, 0, TAU, 24, Color(C_HINT, alpha), tile * 0.04, true)


func _draw_cell(ch: String, p: Vector2i, r: Rect2, arrow_angle: float) -> void:
	match ch:
		Board.WALL, Board.FAKE_WALL, Board.CRACKED_WALL:
			_draw_wall(r)
			if ch != Board.WALL and show_fakes:
				_draw_crack(r)
		Board.DOOR, Board.PAINTED_DOOR:  # identical on purpose
			_draw_wall(r)
			if p == board.shy_door():
				_draw_shy_door(r)
				return
			var glow := 0.5 + 0.5 * sin(_time * 2.6)
			draw_circle(r.get_center(), tile * (0.42 + 0.05 * glow), Color(C_DOOR, 0.18 + 0.12 * glow), true, -1.0, true)
			_draw_door(r, C_DOOR)
			if fmod(_time * 0.7 + p.x * 0.31 + p.y * 0.17, 1.0) < 0.25:  # sparkle
				_sparkle(r.position + r.size * Vector2(0.78, 0.2), tile * 0.08)
		Board.LOCKED_DOOR:
			_draw_wall(r)
			_draw_door(r, C_LOCKED)
			var lock := r.position + r.size * Vector2(0.5, 0.52)
			draw_arc(lock + Vector2(0, -tile * 0.08), tile * 0.09, PI, TAU, 10, C_INK, tile * 0.04, true)
			draw_rect(Rect2(lock + Vector2(-tile * 0.12, -tile * 0.08), Vector2(tile * 0.24, tile * 0.18)), Look.GOLD)
		Board.CHALK_DOOR:
			_draw_wall(r)
			_draw_chalk(r)
		Board.TREASURE:
			_draw_wall(r)
			var left := board.gems_left()
			if left == 0:  # open: a real door, glowing
				var glow := 0.5 + 0.5 * sin(_time * 2.6)
				draw_circle(r.get_center(), tile * (0.42 + 0.05 * glow), Color(C_DOOR, 0.18 + 0.12 * glow), true, -1.0, true)
				_draw_door(r, C_DOOR)
			else:
				_draw_door(r, C_TREASURE)
				_draw_gem(r.get_center() + Vector2(0, tile * 0.04), tile * 0.17)
				var badge := r.position + r.size * Vector2(0.8, 0.22)  # how many gems are still missing
				draw_circle(badge, tile * 0.19, C_INK, true, -1.0, true)
				draw_circle(badge, tile * 0.16, Color.WHITE, true, -1.0, true)
				var font_size := int(tile * 0.26)
				draw_string(Look.font(700), badge + Vector2(-tile * 0.2, font_size * 0.36), str(left), HORIZONTAL_ALIGNMENT_CENTER, tile * 0.4, font_size, C_INK)
		Board.SHY:  # a spot the shy door may run to
			_draw_wall(r)
			_draw_shy_spot(r)
		Board.MOUSE_HOLE:
			_draw_wall(r)
			_draw_mouse_hole(r)
		Board.ICE:
			draw_rect(r, C_ICE[(p.x + p.y) % 2])
			for streak in [[Vector2(0.18, 0.3), Vector2(0.42, 0.18)], [Vector2(0.5, 0.78), Vector2(0.82, 0.6)]]:
				draw_line(r.position + r.size * streak[0], r.position + r.size * streak[1], Color(1, 1, 1, 0.85), tile * 0.05, true)
		_:
			draw_rect(r, theme.floor[(p.x + p.y) % 2])
			if ch == Board.VOID:
				draw_style_box(_boxes.hole, r.grow(-tile * 0.08))
				draw_style_box(_boxes.hole_rim, r.grow(-tile * 0.22))
			elif C_BLOCKS.has(ch):
				_draw_block(r, C_BLOCKS[ch], board.is_raised(ch))
			elif ch == Board.SWITCH:
				_draw_switch(r)
			elif ch == Board.FRAGILE:  # the floor, crossed with cracks
				draw_rect(r.grow(-tile * 0.04), Color(C_INK, 0.06))
				for crack in [[0.15, 0.3, 0.42, 0.45, 0.5, 0.2], [0.42, 0.45, 0.58, 0.7, 0.85, 0.62], [0.58, 0.7, 0.45, 0.9, 0.3, 0.82]]:
					draw_polyline(PackedVector2Array([r.position + r.size * Vector2(crack[0], crack[1]), r.position + r.size * Vector2(crack[2], crack[3]), r.position + r.size * Vector2(crack[4], crack[5])]), Color(C_INK, 0.55), maxf(2.0, tile * 0.035), true)
			elif ch == Board.BRIDGE:  # the hole, with Pico's plank laid over it
				draw_style_box(_boxes.hole, r.grow(-tile * 0.08))
				draw_item(self, "plank", r)
			elif Board.PICKUPS.has(ch):  # bobbing, to say "take me"
				var bob := Vector2(0, sin(_time * 3.0 + p.x) * tile * 0.05)
				draw_circle(r.get_center(), tile * 0.36, Color(Look.GOLD, 0.25), true, -1.0, true)
				draw_item(self, Board.PICKUPS[ch], Rect2(r.position + bob, r.size).grow(-tile * 0.12))
			elif ch == Board.FILLED:  # the crate, sunk level with the floor
				draw_style_box(_boxes.crate, r.grow(-tile * 0.08))
				draw_rect(r.grow(-tile * 0.22), C_CRATE.darkened(0.3), false, tile * 0.05)
			elif ch == Board.PLATE:
				_draw_button(r, board.presses(p))
			elif ch == Board.GATE:
				_draw_gate(r, 1.0 if board.pos == p or board.has_crate(p) else _gates)  # it cannot close on someone
			elif Board.ARROWS.has(ch):
				_draw_stairs(r, arrow_angle)
			elif Board.PAINTS.has(ch):
				_draw_puddle(r, PAINT_COLORS[ch], ch == "w")
			elif ch.is_valid_int():
				_draw_hut(r)
			elif ch == Board.SPRING:
				_draw_spring(r)
			elif Board.BELTS.has(ch):
				_draw_belt(r, Board.BELTS[ch])
			elif ch == Board.POTION:
				_draw_potion(r)
			elif ch == Board.GEM:
				var bob := sin(_time * 3.0 + p.x * 0.7 + p.y) * tile * 0.05
				draw_circle(r.get_center(), tile * 0.3, Color(C_GEM, 0.22), true, -1.0, true)
				_draw_gem(r.get_center() + Vector2(0, bob), tile * 0.24)


func _draw_wall(r: Rect2) -> void:
	draw_rect(r, theme.wall[1])
	draw_rect(Rect2(r.position, Vector2(r.size.x, r.size.y * 0.8)), theme.wall[0])
	draw_rect(Rect2(r.position, Vector2(r.size.x, r.size.y * 0.08)), Color(1, 1, 1, 0.18))


func _door_rect(r: Rect2) -> Rect2:
	return Rect2(r.position + r.size * Vector2(0.2, 0.16), r.size * Vector2(0.6, 0.64))


## An arched door: a rectangle with a round top, in a wooden frame.
func _draw_door(r: Rect2, color: Color) -> void:
	var d := _door_rect(r)
	var top := d.position + Vector2(d.size.x / 2.0, d.size.x / 2.0)
	for layer in [[C_DOOR_FRAME, tile * 0.05], [color, 0.0]]:
		var grow: float = layer[1]
		draw_circle(top, d.size.x / 2.0 + grow, layer[0], true, -1.0, true)
		draw_rect(Rect2(d.position + Vector2(-grow, d.size.x / 2.0), Vector2(d.size.x + grow * 2.0, d.size.y - d.size.x / 2.0 + grow)), layer[0])
	draw_circle(d.position + d.size * Vector2(0.75, 0.62), tile * 0.05, C_DOOR_FRAME)


func _draw_chalk(r: Rect2) -> void:
	var d := _door_rect(r)
	var radius := d.size.x / 2.0
	var top := d.position + Vector2(radius, radius)
	draw_arc(top, radius, PI, TAU, 14, C_CHALK, 3.0, true)
	for side in [d.position.x, d.end.x]:
		draw_dashed_line(Vector2(side, top.y), Vector2(side, d.end.y), C_CHALK, 3.0, tile * 0.07)
	draw_dashed_line(Vector2(d.position.x, d.end.y), d.end, C_CHALK, 3.0, tile * 0.07)
	draw_arc(d.position + d.size * Vector2(0.75, 0.62), tile * 0.05, 0, TAU, 12, C_CHALK, 2.0)


func _draw_crack(r: Rect2) -> void:
	var pts := PackedVector2Array()
	for p in [Vector2(0.3, 0.05), Vector2(0.45, 0.32), Vector2(0.35, 0.5), Vector2(0.6, 0.75)]:
		pts.append(r.position + r.size * p)
	draw_polyline(pts, Color(C_INK, 0.7), maxf(3.0, tile * 0.05), true)


func _draw_stairs(r: Rect2, angle: float) -> void:
	draw_style_box(_boxes.stairs, r.grow(-tile * 0.08))
	var c := r.get_center()
	var fwd := Vector2.from_angle(angle) * tile
	var side := fwd.orthogonal()
	for step: float in [-0.14, 0.12]:
		var tip := c + fwd * (step + 0.14)
		draw_polyline(PackedVector2Array([tip - fwd * 0.2 + side * 0.24, tip, tip - fwd * 0.2 - side * 0.24]), Color.WHITE, tile * 0.09, true)


## A wooden crate centred on `center` (smaller while it sinks into a hole).
func _draw_crate(center: Vector2, scale := 1.0) -> void:
	var half := tile * 0.42 * scale
	var r := Rect2(center - Vector2(half, half), Vector2(half, half) * 2.0)
	draw_style_box(_boxes.crate, r)
	var top := Rect2(r.position, Vector2(r.size.x, r.size.y * 0.84))
	draw_style_box(_boxes.crate_top, top)
	var plank := C_CRATE.darkened(0.3)
	var inner := top.grow(-half * 0.2)
	draw_rect(inner, plank, false, tile * 0.05)
	draw_line(inner.position, inner.end, plank, tile * 0.06, true)


## A switch block: up, it is a coloured wall; down, a flat tile with its outline.
func _draw_block(r: Rect2, color: Color, raised: bool) -> void:
	if raised:
		var block := r.grow(-tile * 0.04)
		draw_rect(block, color.darkened(0.25))
		draw_rect(Rect2(block.position, Vector2(block.size.x, block.size.y * 0.8)), color)
		draw_rect(block.grow(-tile * 0.16), Color(1, 1, 1, 0.25), false, tile * 0.05)
	else:
		draw_rect(r.grow(-tile * 0.1), Color(color, 0.25))
		draw_rect(r.grow(-tile * 0.1), Color(color, 0.8), false, tile * 0.05)


## A lever on a plate: it leans towards the colour of the blocks that are down.
func _draw_switch(r: Rect2) -> void:
	var c := r.get_center()
	draw_circle(c, tile * 0.34, Color("8d99ae"), true, -1.0, true)
	var down: Color = C_BLOCKS.y if board.switched else C_BLOCKS.u
	var tip := c + Vector2(tile * (0.2 if board.switched else -0.2), -tile * 0.22)
	draw_line(c + Vector2(0, tile * 0.1), tip, C_INK, tile * 0.07, true)
	draw_circle(tip, tile * 0.1, down, true, -1.0, true)


## A round button in a grey ring; pressed down when something stands on it.
func _draw_button(r: Rect2, pressed: bool) -> void:
	var c := r.get_center()
	draw_circle(c, tile * 0.32, Color("8d99ae"), true, -1.0, true)
	if pressed:
		draw_circle(c, tile * 0.22, C_BUTTON.darkened(0.25), true, -1.0, true)
	else:
		draw_circle(c + Vector2(0, tile * 0.05), tile * 0.22, C_BUTTON.darkened(0.35), true, -1.0, true)
		draw_circle(c, tile * 0.22, C_BUTTON, true, -1.0, true)
		draw_circle(c + Vector2(-tile * 0.07, -tile * 0.07), tile * 0.06, Color(1, 1, 1, 0.6), true, -1.0, true)


## Bars that slide up into the top of the cell as the gates open (`open` 0..1).
func _draw_gate(r: Rect2, open: float) -> void:
	var top := r.position.y + tile * 0.06
	var bottom := lerpf(r.end.y - tile * 0.06, top + tile * 0.14, open)
	draw_rect(Rect2(r.position.x + tile * 0.06, top - tile * 0.02, tile * 0.88, tile * 0.12), C_GATE)
	for k in 4:
		var x := r.position.x + tile * (0.2 + k * 0.2)
		draw_line(Vector2(x, top), Vector2(x, bottom), C_GATE, tile * 0.08, true)
	if open < 0.5:
		draw_line(Vector2(r.position.x + tile * 0.1, bottom - tile * 0.12), Vector2(r.end.x - tile * 0.1, bottom - tile * 0.12), C_GATE, tile * 0.06, true)


func _draw_puddle(r: Rect2, paint: Color, white: bool) -> void:
	var c := r.get_center()
	var blobs := [[Vector2.ZERO, 0.3], [Vector2(0.22, 0.12), 0.16], [Vector2(-0.2, 0.14), 0.14], [Vector2(0.05, -0.24), 0.12]]
	if white:  # a white puddle would vanish on a light floor
		for b in blobs:
			draw_circle(c + b[0] * tile, tile * (b[1] + 0.03), Color("b8c0cc"), true, -1.0, true)
	for b in blobs:
		draw_circle(c + b[0] * tile, tile * b[1], paint, true, -1.0, true)
	Skins.ellipse(self, c + Vector2(-0.1, -0.08) * tile, Vector2(tile * 0.09, tile * 0.05), Color(1, 1, 1, 0.6))
	if not white:  # a sign too, for eyes that mix up red and blue
		draw_tint_sign(self, "red" if paint == PAINT_COLORS.r else "blue", c, tile * 0.2, Color.WHITE)


## A pink pad on a zigzag coil, bouncing gently.
func _draw_spring(r: Rect2) -> void:
	var c := r.get_center()
	var squeeze := 0.06 * sin(_time * 5.0)
	draw_circle(c + Vector2(0, tile * 0.28), tile * 0.26, Color(C_INK, 0.12), true, -1.0, true)
	var coil := PackedVector2Array()
	var bottom := tile * 0.3
	var top := -tile * (0.12 + squeeze)
	for i in 7:
		var k := float(i) / 6.0
		coil.append(c + Vector2((tile * 0.16) * (1 if i % 2 == 0 else -1), lerpf(bottom, top, k)))
	draw_polyline(coil, Color("8d99ae"), tile * 0.06, true)
	var pad := Rect2(c + Vector2(-tile * 0.3, top - tile * 0.14), Vector2(tile * 0.6, tile * 0.16))
	draw_rect(pad.grow(tile * 0.02), C_SPRING.darkened(0.3))
	draw_rect(pad, C_SPRING)
	draw_rect(Rect2(pad.position + Vector2(tile * 0.06, tile * 0.03), Vector2(tile * 0.18, tile * 0.04)), Color(1, 1, 1, 0.6))


## A grey belt with chevrons rolling the way it carries.
func _draw_belt(r: Rect2, dir: Vector2i) -> void:
	var inner := r.grow(-tile * 0.06)
	draw_rect(inner, C_BELT)
	var d := Vector2(dir)
	var side := d.orthogonal()
	var c := r.get_center()
	var roll := fmod(_time * 0.9, 1.0)
	for k in 2:
		var along := (fmod(roll + k * 0.5, 1.0) - 0.5) * tile * 0.8
		var tip := c + d * (along + tile * 0.1)
		var fade := 1.0 - absf(along) / (tile * 0.4)
		draw_polyline(PackedVector2Array([tip - d * tile * 0.16 + side * tile * 0.22, tip, tip - d * tile * 0.16 - side * tile * 0.22]), Color(1, 1, 1, 0.35 + 0.5 * fade), tile * 0.08, true)


## A cut gem: a diamond with a light facet.
func _draw_gem(c: Vector2, s: float) -> void:
	var outline := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.85, -s * 0.2), c + Vector2(0, s), c + Vector2(-s * 0.85, -s * 0.2)])
	draw_colored_polygon(outline, C_GEM.darkened(0.25))
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s * 0.8), c + Vector2(s * 0.62, -s * 0.18), c + Vector2(0, s * 0.55), c + Vector2(-s * 0.62, -s * 0.18)]), C_GEM)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.05, -s * 0.7), c + Vector2(s * 0.3, -s * 0.22), c + Vector2(-s * 0.35, -s * 0.22)]), Color(1, 1, 1, 0.7))


## What a colour does to the swipes, as a sign: two opposite arrows (red, everything is
## reversed) or an arrow that turns (blue, a quarter turn).
static func draw_tint_sign(ci: CanvasItem, tint: String, c: Vector2, s: float, color: Color) -> void:
	var width := s * 0.3
	if tint == "red":
		for side in [-1.0, 1.0]:
			var y: float = side * s * 0.42
			var tip := c + Vector2(side * s, y)
			ci.draw_line(c + Vector2(-side * s * 0.9, y), tip - Vector2(side * s * 0.3, 0), color, width, true)
			ci.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-side * s * 0.6, -s * 0.42), tip + Vector2(-side * s * 0.6, s * 0.42)]), color)
	elif tint == "blue":
		ci.draw_arc(c, s * 0.75, -PI * 0.5, PI * 0.75, 16, color, width, true)
		var end := c + Vector2(0, -s * 0.75)
		ci.draw_colored_polygon(PackedVector2Array([end + Vector2(-s * 0.7, 0), end + Vector2(0.0, -s * 0.5), end + Vector2(0.0, s * 0.5)]), color)


## The shy door: pink, blushing, with big worried eyes that avoid yours.
func _draw_shy_door(r: Rect2) -> void:
	var glow := 0.5 + 0.5 * sin(_time * 2.6)
	var pop := 1.0 + 0.25 * sin(_door_hop * PI)
	var shake_x := sin(_time * 22.0) * tile * 0.012
	var box := Rect2(r.get_center() - r.size * pop / 2.0 + Vector2(shake_x, 0), r.size * pop)
	draw_circle(r.get_center(), tile * (0.42 + 0.05 * glow), Color(C_SHY, 0.25 + 0.15 * glow), true, -1.0, true)
	_draw_door(box, C_SHY)
	var c := r.get_center() + Vector2(shake_x, -tile * 0.06)
	var away := Vector2(signf(sin(_time * 0.9)), 0.6) * tile * 0.025
	for side in [-1, 1]:
		var eye := c + Vector2(side * tile * 0.11, 0)
		draw_circle(eye, tile * 0.085, Color.WHITE, true, -1.0, true)
		draw_circle(eye + away, tile * 0.045, C_INK, true, -1.0, true)
		draw_circle(c + Vector2(side * tile * 0.17, tile * 0.12), tile * 0.045, Color("ff4d8d", 0.7), true, -1.0, true)
	draw_arc(c + Vector2(0, tile * 0.2), tile * 0.05, PI * 1.15, PI * 1.85, 8, C_INK, tile * 0.03, true)


## An empty spot: only the outline of the door.
func _draw_shy_spot(r: Rect2) -> void:
	var d := _door_rect(r)
	var radius := d.size.x / 2.0
	var top := d.position + Vector2(radius, radius)
	var line := Color("ffe3f1")
	draw_circle(top, radius, Color(0, 0, 0, 0.16), true, -1.0, true)
	draw_rect(Rect2(d.position + Vector2(0, radius), Vector2(d.size.x, d.size.y - radius)), Color(0, 0, 0, 0.16))
	draw_arc(top, radius, PI, TAU, 14, line, tile * 0.045, true)
	for side in [d.position.x, d.end.x]:
		draw_dashed_line(Vector2(side, top.y), Vector2(side, d.end.y), line, tile * 0.045, tile * 0.09)
	draw_line(Vector2(d.position.x, d.end.y), d.end, line, tile * 0.045)


## A small dark arch at the foot of the wall, with crumbs of cheese.
func _draw_mouse_hole(r: Rect2) -> void:
	draw_rect(Rect2(r.position + Vector2(0, tile * 0.8), Vector2(tile, tile * 0.2)), theme.floor[0])
	var c := r.position + Vector2(tile * 0.5, tile * 0.72)
	for layer in [[Color("fff3d6"), 0.27], [C_HOLE, 0.21]]:
		var radius: float = layer[1] * tile
		draw_circle(c, radius, layer[0], true, -1.0, true)
		draw_rect(Rect2(c.x - radius, c.y, radius * 2.0, r.end.y - c.y), layer[0])
	draw_circle(r.position + Vector2(tile * 0.2, tile * 0.9), tile * 0.04, Look.GOLD, true, -1.0, true)


## A round flask with a bubbling purple brew.
func _draw_potion(r: Rect2) -> void:
	var c := r.get_center() + Vector2(0, tile * 0.1)
	draw_circle(c, tile * 0.36, Color(C_POTION, 0.14 + 0.06 * sin(_time * 3.0)), true, -1.0, true)
	draw_circle(c, tile * 0.25, Color("eef2ff"), true, -1.0, true)
	draw_rect(Rect2(c + Vector2(-tile * 0.08, -tile * 0.4), Vector2(tile * 0.16, tile * 0.22)), Color("eef2ff"))
	draw_rect(Rect2(c + Vector2(-tile * 0.1, -tile * 0.46), Vector2(tile * 0.2, tile * 0.1)), Color("b5793f"))
	var brew := PackedVector2Array()
	for k in 17:
		brew.append(c + Vector2.from_angle(PI * k / 16.0) * tile * 0.21)
	draw_colored_polygon(brew, C_POTION)
	draw_rect(Rect2(c + Vector2(-tile * 0.21, -tile * 0.04), Vector2(tile * 0.42, tile * 0.05)), C_POTION.lightened(0.25))
	for k in 3:
		var up := fmod(_time * 0.6 + k * 0.33, 1.0)
		draw_circle(c + Vector2((k - 1) * tile * 0.1, tile * 0.12 - up * tile * 0.5), tile * 0.03 * (1.0 - up * 0.5), Color(C_POTION.lightened(0.3), 1.0 - up), true, -1.0, true)
	draw_circle(c + Vector2(-tile * 0.1, tile * 0.02), tile * 0.04, Color(1, 1, 1, 0.6), true, -1.0, true)


## A ball of dust with a sleepy face. Watched, it plays innocent: eyes shut, perfectly still.
func _draw_sheep(c: Vector2, index: int, watched: bool) -> void:
	var s := tile * 0.32
	var t := 0.0 if watched else _time * 3.0 + index
	c.y += absf(sin(t)) * -tile * 0.04
	Skins.ellipse(self, c + Vector2(0, s * 0.95), Vector2(s * 0.8, s * 0.16), Color(0, 0, 0, 0.13))
	for side in [-1, 1]:
		draw_line(c + Vector2(side * s * 0.35, s * 0.5), c + Vector2(side * s * 0.35, s * 0.95), C_INK, s * 0.16, true)
	var wool := C_SHEEP if not watched else C_SHEEP.lightened(0.25)
	for layer in [[wool.darkened(0.15), 0.06], [wool, 0.0]]:
		for k in 9:
			var fluff := Vector2.from_angle(k * TAU / 9.0 + sin(t * 0.5) * 0.06) * s * 0.62
			draw_circle(c + fluff, s * (0.36 + layer[1]), layer[0], true, -1.0, true)
	draw_circle(c, s * 0.72, wool, true, -1.0, true)
	Skins.ellipse(self, c + Vector2(0, s * 0.12), Vector2(s * 0.46, s * 0.42), Color("5c5470"))
	for side in [-1, 1]:
		var eye := c + Vector2(side * s * 0.2, s * 0.04)
		if watched:
			draw_arc(eye, s * 0.11, 0.0, PI, 8, Color.WHITE, s * 0.07, true)
		else:
			draw_circle(eye, s * 0.15, Color.WHITE, true, -1.0, true)
			var to_pico := (_player_px - c).limit_length(1.0) * s * 0.06
			draw_circle(eye + to_pico, s * 0.08, C_INK, true, -1.0, true)
	if watched:
		draw_circle(c + Vector2(0, s * 0.33), s * 0.05, Color.WHITE, true, -1.0, true)
	else:
		draw_arc(c + Vector2(0, s * 0.22), s * 0.13, PI * 0.1, PI * 0.9, 8, Color.WHITE, s * 0.06, true)


func _draw_hut(r: Rect2) -> void:
	var at := func(x: float, y: float) -> Vector2: return r.position + r.size * Vector2(x, y)
	draw_rect(Rect2(at.call(0.2, 0.45), r.size * Vector2(0.6, 0.42)), C_HUT)
	draw_colored_polygon(PackedVector2Array([at.call(0.08, 0.5), at.call(0.5, 0.12), at.call(0.92, 0.5)]), C_ROOF)
	draw_rect(Rect2(at.call(0.42, 0.62), r.size * Vector2(0.16, 0.25)), C_INK)
	draw_rect(Rect2(at.call(0.26, 0.55), r.size * Vector2(0.11, 0.11)), Look.GOLD)


func _sparkle(p: Vector2, s: float) -> void:
	draw_line(p - Vector2(s, 0), p + Vector2(s, 0), Color.WHITE, s * 0.35, true)
	draw_line(p - Vector2(0, s), p + Vector2(0, s), Color.WHITE, s * 0.35, true)


## Item art, shared by the top bar and the items lying in the level.
static func draw_item(ci: CanvasItem, item: String, r: Rect2) -> void:
	var at := func(x: float, y: float) -> Vector2: return r.position + r.size * Vector2(x, y)
	match item:
		"plank":
			ci.draw_rect(Rect2(at.call(0.08, 0.34), r.size * Vector2(0.84, 0.32)), C_PLANK)
			ci.draw_rect(Rect2(at.call(0.08, 0.58), r.size * Vector2(0.84, 0.08)), C_PLANK.darkened(0.25))
			for x in [0.3, 0.7]:
				ci.draw_circle(at.call(x, 0.46), r.size.x * 0.04, C_INK)
		"key":
			ci.draw_arc(at.call(0.3, 0.5), r.size.x * 0.14, 0, TAU, 24, Look.GOLD, r.size.x * 0.08, true)
			ci.draw_rect(Rect2(at.call(0.42, 0.46), r.size * Vector2(0.48, 0.09)), Look.GOLD)
			ci.draw_rect(Rect2(at.call(0.74, 0.5), r.size * Vector2(0.07, 0.17)), Look.GOLD)
			ci.draw_rect(Rect2(at.call(0.84, 0.5), r.size * Vector2(0.06, 0.13)), Look.GOLD)
