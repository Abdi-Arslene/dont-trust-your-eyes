extends SceneTree
## Simulated players: they explore, hesitate, fall, and sometimes see the way. They look for what
## makes a child give up: silent dead ends, far too many moves, falls in a row.
## They help fix the game before real testers play. They are not testers, and prove nothing to Google.
##   godot --headless -s tests/players.gd -- 1/12 [runs per profile]
## One line "PLAYER {json}" per level. Read them all with: node tools/play/simulate.mjs

const PROFILES := {"débutant": 0.15, "moyen": 0.4, "à l'aise": 0.7}  # how often they see the right move
const PATIENCE := 500  # moves before giving up
const LOST_TIME := 15  # moves wandered when nothing says the level can no longer be won


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var share: String = args[0] if args.size() > 0 else "1/1"
	var runs := int(args[1]) if args.size() > 1 else 2
	var levels := Levels.all()
	for i in levels.size():
		if i % int(share.get_slice("/", 1)) != int(share.get_slice("/", 0)) - 1:
			continue
		var out := {"level": i + 1, "id": levels[i].id, "title": levels[i].title, "par": levels[i].par, "games": 0, "won": 0, "moves": [], "falls": 0, "dead_ends": {}, "silent": 0, "unknown": 0, "ms": 0}
		var began := Time.get_ticks_msec()
		# State -> a move that leads to the door, "" in a dead end. Shared by all the games of the level.
		var ways := {}
		var walker := Board.from_level(levels[i])
		for action in Solver.par_route(walker):
			ways[walker.state_key()] = action
			Solver.apply(walker, action)
		for profile in PROFILES:
			for n in runs:
				var rng := RandomNumberGenerator.new()
				rng.seed = hash("%s/%s/%d" % [levels[i].id, profile, n])  # the same game every time
				_play(levels[i], PROFILES[profile], rng, out, ways)
		out.ms = Time.get_ticks_msec() - began
		print("PLAYER ", JSON.stringify(out))
	print("PLAYERS DONE")
	quit()


func _play(level: Dictionary, insight: float, rng: RandomNumberGenerator, out: Dictionary, ways: Dictionary) -> void:
	var board := Board.from_level(level)
	var visits := {}
	var moves := 0
	out.games += 1
	while moves < PATIENCE:
		var action := ""
		if rng.randf() < insight:
			action = _way(board, ways)
		var explored := action == ""
		if explored:
			action = _explore(board, visits, rng)
		var events := Solver.apply(board, action)
		moves += 1
		var key := board.state_key()
		visits[key] = visits.get(key, 0) + 1
		if board.won:
			out.won += 1
			out.moves.append(moves)
			return
		if board.lost:
			out.falls += 1
		elif explored and _way(board, ways) == "":
			var cause := "+".join(events)
			out.dead_ends[cause] = out.dead_ends.get(cause, 0) + 1
			if ways.values().count("") >= Solver.DEAD_END_STATES:
				out.unknown += 1  # maybe too big for the game to tell
			if not board.can_trap():  # the game does not look for dead ends in such a level (Game._on_swipe)
				out.silent += 1
				moves += LOST_TIME
		else:
			continue
		board = Board.from_level(level)


## The move to make from here, "" in a dead end. Explores until it meets a state already known to lead
## to the door, so only the first searches of a level are long.
func _way(start: Board, ways: Dictionary) -> String:
	var first := start.state_key()
	if ways.has(first):
		return ways[first]
	var boards: Array[Board] = [start]
	var keys: Array[PackedInt32Array] = [first]
	var parents := PackedInt32Array([-1])
	var actions := PackedStringArray([""])
	var met := {first: true}
	var node := 0
	while node < boards.size():
		for action in Solver.DIRS:
			var next := boards[node].clone()
			Solver.apply(next, action)
			if next.lost:
				continue
			var key := next.state_key()
			if next.won or ways.get(key, "") != "":
				var move: String = action
				var i := node
				while i != -1:  # the whole path that led here is good
					ways[keys[i]] = move
					move = actions[i]
					i = parents[i]
				return ways[first]
			if met.has(key) or ways.has(key):
				continue
			met[key] = true
			boards.append(next)
			keys.append(key)
			parents.append(node)
			actions.append(action)
		node += 1
	for key in keys:  # everything was explored: nothing reachable from here leads to the door
		ways[key] = ""
	return ""


## Goes where it has been least, mostly avoids the holes it can see, and is not always careful.
func _explore(board: Board, visits: Dictionary, rng: RandomNumberGenerator) -> String:
	var best := ""
	var lowest := INF
	for action in Solver.DIRS:
		var next := board.clone()
		Solver.apply(next, action)
		var score: float = visits.get(next.state_key(), 0) + rng.randf() * 1.5
		if next.pos == board.pos and not next.won:
			score += 1.0
		if next.lost:
			score += 6.0 if rng.randf() < 0.9 else 0.0
		if score < lowest:
			lowest = score
			best = action
	return best
