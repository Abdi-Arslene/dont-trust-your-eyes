class_name Board
extends RefCounted
## Pure game rules: the grid state and what one action does to it.
## No rendering, no input: the view reads it, the solver clones it.
##
## Each room is a grid of 1-char cells (see docs/LEVELS.md for the legend).
## The grids never change: what does (opened doors, filled holes, turned stairs,
## pushed crates) lives in small overlays, so cloning a board is cheap.

const WALL := "#"
const FLOOR := "."
const VOID := "_"
const DOOR := "D"
const PAINTED_DOOR := "d"
const CHALK_DOOR := "c"
const FAKE_WALL := "X"
const CRACKED_WALL := "x"  # looks like a revealed fake wall, but is solid
const LOCKED_DOOR := "L"
const START := "@"
const ICE := "i"  # you slide until something stops you
const CRATE := "o"  # pushed one cell; it fills a hole it is pushed into
const PLATE := "p"  # a button: pressed while Pico or a crate stands on it
const GATE := "g"  # bars, open while every button of its room is pressed
const FILLED := "="  # a hole filled by a crate: floor from now on
const PLANK := "-"  # a plank lying there: walk on it to take it
const KEY := "k"  # a key lying there: walk on it to take it
const BRIDGE := "+"  # a hole with a plank laid over it: floor from now on
const FRAGILE := "f"  # cracked floor: it holds once, then falls in behind you (a hole)
const SWITCH := "s"  # stepping on it flips every block: yellow ones go down, purple ones up (or back)
const YELLOW := "y"  # a block, down (walkable) while the switches are on
const PURPLE := "u"  # a block, down (walkable) while the switches are off
const SPRING := "j"  # bounces Pico over the next cell (a hole, a crate, a gate...)
const GEM := "*"  # a gem lying there: Pico (or his reflection) takes it by walking on it
const TREASURE := "G"  # the treasure door: a door once every gem of the level is taken, a wall before
const TWIN := "m"  # where Pico's reflection starts: it moves like him, but left and right swapped
const SHY := "T"  # a spot of the shy door: it is a real door in one spot, a wall in the others
const SHEEP := "z"  # a dust sheep: creeps towards Pico while he is not looking at it
const POTION := "q"  # walking on it makes Pico tiny, or big again
const MOUSE_HOLE := "h"  # a hole in the wall: only a tiny Pico fits through

const ARROWS := {"^": Vector2i.UP, ">": Vector2i.RIGHT, "v": Vector2i.DOWN, "<": Vector2i.LEFT}
const ARROW_ORDER := ["^", ">", "v", "<"]  # clockwise
const PAINTS := {"w": "white", "r": "red", "b": "blue"}
const TINT_CODES := {"white": 0, "red": 1, "blue": 2}
const PICKUPS := {PLANK: "plank", KEY: "key"}  # cell -> item it gives
const BELTS := {"N": Vector2i.UP, "E": Vector2i.RIGHT, "S": Vector2i.DOWN, "W": Vector2i.LEFT}  # conveyor belts
const TWIN_GROUND := [FLOOR, FILLED, BRIDGE, PLATE, GEM, VOID]  # where the reflection walks (it falls into holes)
const SHEEP_GROUND := [FLOOR, FILLED, BRIDGE, PLATE, GEM]  # where dust sheep walk (never into a hole)
const MAX_CARRY := 64  # a ride on belts, ice and springs never lasts longer (belts in a loop)
## With none of these, every move can be walked back: no dead end (tests/players.gd checks it).
const TRAPS := [CRATE, FRAGILE, PLANK, KEY, GATE, TWIN, SHEEP, POTION, ICE, SPRING, SWITCH]
const CRATE_GROUND := [FLOOR, FILLED, BRIDGE, ICE, PLATE, VOID]  # where a crate can be pushed (and open gates)

var room := ""
var pos := Vector2i.ZERO
var facing := Vector2i.DOWN
var tint := "white"
var items: Array[String] = []  # what Pico carries (shown in the top bar)
var won := false
var lost := false
var last_push: Array[Vector2i] = []  # [from, to] of the crate pushed by the last move, for the view
var crumbled := Vector2i(-1, -1)  # the cracked floor that fell in during the last move, for the view

var _layout: Layout  # what never changes, shared by all clones
var _ri := 0  # index of the current room
var _over: Dictionary  # Vector3i -> cell that replaced the grid's (chalk opened, hole filled, lock used)
var _turns: PackedByteArray  # per stair: index in ARROW_ORDER
var _crates: Dictionary  # Vector3i -> true
var switched := false  # flipped by every switch Pico steps on
var twin := Vector2i(-1, -1)  # the reflection, in its own room (see Layout.twin_room)
var twin_facing := Vector2i.DOWN
var small := false  # tiny Pico: fits in mouse holes and is light, but too weak for crates and buttons
var _door := 0  # the spot of Layout.shy where the shy door is now
var _sheep: Array[Vector3i] = []  # in level order: they move one after the other


## The level as loaded. Positions are Vector3i(x, y, room index).
class Layout:
	var names := PackedStringArray()  # room names, in level order
	var grids := []  # per room: Array of PackedStringArray rows
	var stairs: Array[Vector3i] = []  # they turn but never move
	var stair_at := {}  # Vector3i -> index in stairs
	var plates: Array[Vector3i] = []
	var exits: Array[Vector2i] = []  # cells that are or may become doors (one room, no ice), for estimate()
	var gems: Array[Vector3i] = []
	var shy: Array[Vector3i] = []  # the spots of the shy door, clockwise: the order it flees in
	var twin_room := -1  # the room of Pico's reflection, -1 if there is none
	var traps := false  # a move may put the door out of reach for good
	var fast := false  # ice, belts or springs: one action may move several cells


static func from_level(level: Dictionary) -> Board:
	var b := Board.new()
	var l := Layout.new()
	b._layout = l
	var found_start := false
	for room_name in level.rooms:
		var ri := l.names.size()
		l.names.append(room_name)
		var grid := []
		var lines: Array = level.rooms[room_name]
		for y in lines.size():
			var row := PackedStringArray()
			var line: String = lines[y]
			for x in line.length():
				var ch := line[x]
				var at := Vector3i(x, y, ri)
				l.traps = l.traps or ch in TRAPS or BELTS.has(ch)
				if ch == START:
					b.room = room_name
					b._ri = ri
					b.pos = Vector2i(x, y)
					found_start = true
					ch = FLOOR
				elif ch == CRATE:
					b._crates[at] = true
					ch = FLOOR
				elif ch == SHEEP:
					b._sheep.append(at)
					ch = FLOOR
				elif ch == SHY:
					l.shy.append(at)
				elif ARROWS.has(ch):
					l.stair_at[at] = l.stairs.size()
					l.stairs.append(at)
					b._turns.append(ARROW_ORDER.find(ch))
				if ch == PLATE:
					l.plates.append(at)
				elif ch == GEM:
					l.gems.append(at)
				elif ch == TWIN:
					l.twin_room = ri
					b.twin = Vector2i(x, y)
					ch = FLOOR
				l.fast = l.fast or ch in [ICE, SPRING] or BELTS.has(ch)
				row.append(ch)
			grid.append(row)
		l.grids.append(grid)
	b.items.assign(level.get("items", []))
	assert(found_start, "level has no start '@'")
	if l.shy.size() > 1:
		var center := Vector2.ZERO
		for at in l.shy:
			center += Vector2(at.x, at.y) / l.shy.size()
		var first := l.shy[0]  # the door starts at the first spot of the grid, in reading order
		l.shy.sort_custom(func(m, n): return (Vector2(m.x, m.y) - center).angle() < (Vector2(n.x, n.y) - center).angle())
		b._door = l.shy.find(first)
	if l.grids.size() == 1 and not l.fast:
		for y in l.grids[0].size():
			var row: PackedStringArray = l.grids[0][y]
			for x in row.size():
				if row[x] in [DOOR, CHALK_DOOR, LOCKED_DOOR, TREASURE, SHY]:
					l.exits.append(Vector2i(x, y))
	return b


func clone() -> Board:
	var b := Board.new()
	b.room = room
	b.pos = pos
	b.facing = facing
	b.tint = tint
	b.items = items.duplicate()
	b.won = won
	b.lost = lost
	b._layout = _layout
	b._ri = _ri
	b._over = _over.duplicate()
	b._turns = _turns.duplicate()
	b._crates = _crates.duplicate()
	b.switched = switched
	b.twin = twin
	b.twin_facing = twin_facing
	b.small = small
	b._door = _door
	b._sheep = _sheep.duplicate()
	return b


## Everything that can change, packed: two boards with the same key behave the same.
## Facing only matters after the move, through what was looked at: to stairs (they stay still).
func state_key() -> PackedInt32Array:
	var dir := facing if not _layout.stairs.is_empty() else Vector2i.ZERO
	var key := PackedInt32Array([_ri, pos.x, pos.y, dir.x, dir.y, TINT_CODES[tint], items.size()])
	var carried := PackedInt32Array()
	for item in items:
		carried.append(item.hash())
	carried.sort()  # a plank then a key, or a key then a plank: the same bag
	key.append_array(carried)
	key.append_array(_packed(_over))
	key.append(-1)
	key.append_array(_packed(_crates))
	key.append(-1)
	key.append(int(switched))
	key.append(twin.x)
	key.append(twin.y)
	key.append(int(small) + 2 * _door)
	for sheep in _sheep:
		key.append((sheep.z << 16) | (sheep.y << 8) | sheep.x)
	for t in _turns:
		key.append(t)
	return key


static func _packed(cells: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c: Vector3i in cells:
		out.append((c.z << 16) | (c.y << 8) | c.x)
	out.sort()
	return out


## Orientation of every stair, flattened: changes whenever one turns.
func stairs_signature() -> String:
	return _turns.hex_encode()


func cell(p: Vector2i, in_room: String = "") -> String:
	var ri := _ri if in_room == "" else _layout.names.find(in_room)
	var grid: Array = _layout.grids[ri]
	if p.y < 0 or p.y >= grid.size() or p.x < 0 or p.x >= grid[p.y].size():
		return WALL
	var at := Vector3i(p.x, p.y, ri)
	if _over.has(at):
		return _over[at]
	if grid[p.y][p.x] == SHY and _layout.shy[_door] == at:
		return DOOR
	if _layout.stair_at.has(at):
		return ARROW_ORDER[_turns[_layout.stair_at[at]]]
	return grid[p.y][p.x]


func room_size(in_room: String = "") -> Vector2i:
	var grid: Array = _layout.grids[_ri if in_room == "" else _layout.names.find(in_room)]
	var w := 0
	for row: PackedStringArray in grid:
		w = maxi(w, row.size())
	return Vector2i(w, grid.size())


## A lower bound on the actions left: the walk to the nearest way out.
## One action moves one cell at most, except on ice, belts, springs or through a hut: there it says 0.
func estimate() -> int:
	if _layout.exits.is_empty():
		return 0
	var best := 1 << 20
	for e in _layout.exits:
		best = mini(best, absi(e.x - pos.x) + absi(e.y - pos.y))
	return best


## Which room is shown: changes when Pico goes through a hut.
func room_index() -> int:
	return _ri


## Stairs of the current room, wherever they point.
func stairs_here() -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for at in _layout.stairs:
		if at.z == _ri:
			found.append(Vector2i(at.x, at.y))
	return found


func has_crate(p: Vector2i) -> bool:
	return _crates.has(Vector3i(p.x, p.y, _ri))


func crates() -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for c: Vector3i in _crates:
		if c.z == _ri:
			found.append(Vector2i(c.x, c.y))
	return found


func can_trap() -> bool:
	return _layout.traps


func has_crates() -> bool:
	return not _crates.is_empty()


## The gates of this room are open while every button of the room is pressed (by Pico or a crate).
func gates_open() -> bool:
	var any := false
	for plate in _layout.plates:
		if plate.z != _ri:
			continue
		any = true
		var p := Vector2i(plate.x, plate.y)
		if not presses(p):
			return false
	return any


## Is something heavy enough standing on this button? Tiny Pico is too light.
func presses(p: Vector2i) -> bool:
	return has_crate(p) or (p == pos and not small) or _twin_at(p) or has_sheep(p)


## The screen colour decides what a swipe means.
func steer(swipe: Vector2i) -> Vector2i:
	match tint:
		"red":
			return -swipe
		"blue":
			return Vector2i(-swipe.y, swipe.x)
	return swipe


## One swipe. Returns the events that happened, in order, for the view and narrator.
## On ice, Pico keeps sliding in the same direction until something stops him.
func move(swipe: Vector2i) -> Array[String]:
	var events: Array[String] = []
	if won or lost:
		return events
	var dir := steer(swipe)
	facing = dir
	last_push = []
	crumbled = Vector2i(-1, -1)
	var left := Vector3i(pos.x, pos.y, _ri)
	var on_fragile := cell(pos) == FRAGILE and not small  # tiny Pico is too light to break it
	var with_twin := twin_here()
	var moved := _step(dir, events)
	var went := moved
	var ride := 0
	while moved and not (won or lost) and ride < MAX_CARRY:  # ice, belts and springs carry Pico on
		ride += 1
		var here := cell(pos)
		if here == ICE:
			moved = _step(dir, events, "slide")
		elif here == SPRING:
			moved = _step(dir, events, "hop", 2)
		elif BELTS.has(here):
			moved = _step(BELTS[here], events, "belt")
		else:
			break
	if went and on_fragile:  # no way back over it
		_over[left] = VOID
		if left.z == _ri:
			crumbled = Vector2i(left.x, left.y)
		events.append("crumble")
	if with_twin and twin_here() and not (won or lost):
		_move_twin(Vector2i(-dir.x, dir.y), events)
	if not (won or lost):
		_move_sheep(events)
		_scare_door(events)
	_turn_unwatched_arrows()
	return events


## One cell forward: blocked, pushed into, or walked onto. Returns true if Pico moved.
## `ride` is how Pico is carried: "" (he walks), "slide" (ice), "hop" (a spring throws him
## `reach` cells ahead, over what lies between) or "belt". Only a walk bumps loudly.
func _step(dir: Vector2i, events: Array[String], ride := "", reach := 1) -> bool:
	var target := pos + dir * reach
	var ch := cell(target)
	var quiet := ride != ""

	if ride == "hop":
		var over := pos + dir
		if is_opaque(cell(over)) or is_raised(cell(over)) or has_crate(target) or _twin_at(target):
			return false  # too high to jump over, or something where he would land: he stays on the spring
	if _twin_at(target):
		events.append("twin_bump")
		return false
	if has_crate(target):
		if small:
			if not quiet:
				events.append("too_small")
			return false
		if ride == "belt" or not _push_crate(target, dir, events):
			if not quiet:
				events.append("crate_blocked")
			return false
	elif ch == WALL or ch == SHY:
		if not quiet:
			events.append("bump")
		return false
	elif ch == CRACKED_WALL:
		events.append("cracked")
		return false
	elif ch == PAINTED_DOOR:
		events.append("painted_door")
		return false
	elif ch == LOCKED_DOOR:
		if "key" in items:  # Pico unlocks it, then walks in with the next move
			items.erase("key")
			_set_cell(target, DOOR)
			events.append("unlock")
		else:
			events.append("locked")
		return false
	elif ch == VOID and "plank" in items:  # Pico lays his plank over the hole instead of falling
		items.erase("plank")
		_set_cell(target, BRIDGE)
		events.append("drop")
		return false
	elif ch == CHALK_DOOR:
		_set_cell(target, DOOR)
		events.append("chalk_open")
		return false
	elif ARROWS.has(ch) and ARROWS[ch] != dir:
		events.append("arrow_blocked")
		return false
	elif is_raised(ch):
		events.append("block")
		return false
	elif ch == MOUSE_HOLE and not small:
		events.append("too_big")
		return false
	elif ch == GATE and not gates_open():
		events.append("gate_closed")
		return false
	elif ch == TREASURE and gems_left() > 0:
		events.append("treasure_locked")
		return false

	var was_pressed := gates_open()
	pos = target
	events.append({"": "step", "slide": "slide", "hop": "hop", "belt": "belt"}[ride])
	if has_sheep(target):
		lost = true
		events.append("sneeze")
	elif ch == FAKE_WALL:
		events.append("fake_wall")
	elif ch == VOID:
		lost = true
		events.append("fall")
	elif ch == DOOR or ch == TREASURE:
		won = true
		events.append("win")
	elif PAINTS.has(ch):
		tint = PAINTS[ch]
		events.append("tint")
	elif ch.is_valid_int():
		_teleport(ch)
		events.append("portal")
	elif ch == SWITCH:
		switched = not switched
		events.append("toggle")
	elif ch == POTION:
		small = not small
		events.append("shrink" if small else "grow")
	elif PICKUPS.has(ch):
		items.append(PICKUPS[ch])
		_set_cell(target, FLOOR)
		events.append("pickup")
	elif ch == GEM:
		_take_gem(Vector3i(target.x, target.y, _ri), "gem", events)
	if gates_open() != was_pressed and not _layout.plates.is_empty():
		events.append("gates_open" if gates_open() else "gates_shut")
	return true


## A crate moves one cell (and keeps sliding on ice). Into a hole, it fills it.
func _push_crate(at: Vector2i, dir: Vector2i, events: Array[String]) -> bool:
	var was_open := gates_open()
	var to := at + dir
	if not _crate_can_enter(to):
		return false
	_crates.erase(Vector3i(at.x, at.y, _ri))
	while cell(to) == ICE and _crate_can_enter(to + dir):
		to += dir
	last_push = [at, to]
	if cell(to) == VOID:
		_set_cell(to, FILLED)
		events.append("crate_fill")
	else:
		_crates[Vector3i(to.x, to.y, _ri)] = true
		events.append("push")
	if gates_open() != was_open:
		events.append("gates_open" if gates_open() else "gates_shut")
	return true


func _crate_can_enter(p: Vector2i) -> bool:
	if has_crate(p) or p == pos or _twin_at(p) or has_sheep(p):
		return false
	var ch := cell(p)
	return ch in CRATE_GROUND or (ch == GATE and gates_open())


## The cell under the player, then straight ahead until something opaque.
func watched_cells() -> Array[Vector2i]:
	var seen: Array[Vector2i] = [pos]
	var p := pos + facing
	while not is_opaque(cell(p)) and not has_crate(p) and not is_raised(cell(p)):
		seen.append(p)
		p += facing
	return seen


## A switch block standing up: a wall for now.
func is_raised(ch: String) -> bool:
	return (ch == YELLOW and not switched) or (ch == PURPLE and switched)


static func is_opaque(ch: String) -> bool:
	return ch in [WALL, FAKE_WALL, CRACKED_WALL, DOOR, PAINTED_DOOR, CHALK_DOOR, LOCKED_DOOR, TREASURE, SHY, MOUSE_HOLE] or ch.is_valid_int()


# --- Gems and the treasure door ------------------------------------------------

func gems_left() -> int:
	var n := 0
	for g in _layout.gems:
		if not _over.has(g):
			n += 1
	return n


func has_treasure() -> bool:
	return not _layout.gems.is_empty()


func _take_gem(at: Vector3i, event: String, events: Array[String]) -> void:
	_over[at] = FLOOR
	events.append(event)
	if gems_left() == 0:
		events.append("treasure_open")


# --- Pico's reflection: it moves with him, left and right swapped ---------------

## True when the reflection is in the room shown.
func twin_here() -> bool:
	return _layout.twin_room == _ri and twin.x >= 0


func has_twin() -> bool:
	return _layout.twin_room != -1


func _twin_at(p: Vector2i) -> bool:
	return twin_here() and p == twin


## One cell, never more: it walks on plain floor only, presses buttons, takes gems,
## and falls into holes (the level is lost). Walls, crates and Pico stop it.
func _move_twin(dir: Vector2i, events: Array[String]) -> void:
	twin_facing = dir
	var target := twin + dir
	var ch := cell(target, _layout.names[_layout.twin_room])
	var walkable := ch in TWIN_GROUND or (ch == GATE and gates_open()) or ((ch == YELLOW or ch == PURPLE) and not is_raised(ch))
	if not walkable or target == pos or has_crate(target) or has_sheep(target):
		return
	var was_pressed := gates_open()
	twin = target
	events.append("twin_step")
	if ch == VOID:
		lost = true
		events.append("twin_fall")
		return
	if ch == GEM:
		_take_gem(Vector3i(target.x, target.y, _layout.twin_room), "twin_gem", events)
	if gates_open() != was_pressed:
		events.append("gates_open" if gates_open() else "gates_shut")


# --- Dust sheep: they creep up while nobody watches ------------------------------

func has_sheep(p: Vector2i) -> bool:
	return not _sheep.is_empty() and Vector3i(p.x, p.y, _ri) in _sheep


## Sheep of the current room, as [index, cell]: the index never changes, to animate them.
func sheep_here() -> Array:
	var found := []
	for i in _sheep.size():
		if _sheep[i].z == _ri:
			found.append([i, Vector2i(_sheep[i].x, _sheep[i].y)])
	return found


## Each sheep of the room Pico is not looking at takes one step towards him, along the
## longer side first (left or right when equal). Touching him makes him sneeze: lost.
func _move_sheep(events: Array[String]) -> void:
	if _sheep.is_empty():
		return
	var seen := watched_cells()
	var was_pressed := gates_open()
	for i in _sheep.size():
		var at := Vector2i(_sheep[i].x, _sheep[i].y)
		if _sheep[i].z != _ri or at in seen:
			continue
		var gap := pos - at
		var ways := [Vector2i(signi(gap.x), 0), Vector2i(0, signi(gap.y))]
		if absi(gap.y) > absi(gap.x):
			ways.reverse()
		for way: Vector2i in ways:
			if way == Vector2i.ZERO or not _sheep_can_enter(at + way):
				continue
			_sheep[i] = Vector3i(at.x + way.x, at.y + way.y, _ri)
			if not "creep" in events:
				events.append("creep")
			break
		if has_sheep(pos):
			lost = true
			events.append("sneeze")
			return
	if gates_open() != was_pressed:
		events.append("gates_open" if gates_open() else "gates_shut")


func _sheep_can_enter(p: Vector2i) -> bool:
	if has_crate(p) or has_sheep(p) or _twin_at(p):
		return false
	var ch := cell(p)
	return ch in SHEEP_GROUND or (ch == GATE and gates_open()) or ((ch == YELLOW or ch == PURPLE) and not is_raised(ch))


# --- The shy door: look at it and it runs to its next spot ------------------------

func has_shy_door() -> bool:
	return not _layout.shy.is_empty()


## Where the shy door is, (-1, -1) when it is not in this room.
func shy_door() -> Vector2i:
	if _layout.shy.is_empty() or _layout.shy[_door].z != _ri:
		return Vector2i(-1, -1)
	return Vector2i(_layout.shy[_door].x, _layout.shy[_door].y)


## After the move: is the shy door at the end of Pico's gaze? Then it flees. So it can
## only be caught from the side: step beside it looking elsewhere, then turn and walk in.
func _scare_door(events: Array[String]) -> void:
	if _layout.shy.size() < 2:
		return
	var p := pos + facing
	while not is_opaque(cell(p)) and not has_crate(p) and not is_raised(cell(p)):
		p += facing
	if p == shy_door() and not has_crate(p):
		_door = (_door + 1) % _layout.shy.size()
		events.append("shy")


## Stairs you are not looking at turn a quarter clockwise, in every room.
func _turn_unwatched_arrows() -> void:
	if _layout.stairs.is_empty():
		return
	var seen := watched_cells()
	for i in _layout.stairs.size():
		var at := _layout.stairs[i]
		if not (at.z == _ri and Vector2i(at.x, at.y) in seen):
			_turns[i] = (_turns[i] + 1) % 4


## A digit links two cells in two different rooms.
func _teleport(link: String) -> void:
	for ri in _layout.grids.size():
		if ri == _ri:
			continue
		var grid: Array = _layout.grids[ri]
		for y in grid.size():
			var x: int = grid[y].find(link)
			if x != -1:
				_ri = ri
				room = _layout.names[ri]
				pos = Vector2i(x, y)
				return


func _set_cell(p: Vector2i, ch: String) -> void:
	_over[Vector3i(p.x, p.y, _ri)] = ch
