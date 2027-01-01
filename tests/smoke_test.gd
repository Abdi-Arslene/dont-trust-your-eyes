extends SceneTree
## Plays every level through the real UI (menu -> game screen), feeding it the
## solver's route, then checks the win card. Also exercises the hint eye, the
## daily challenge, an endless run down to its last life, and the collection.
## Catches UI/runtime errors the rule tests can't see.
##   godot --headless -s tests/smoke_test.gd
## Parts can run side by side: add `-- levels 1/4` (a quarter of the levels) or `-- modes` (the rest).

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var save: Node = root.get_node("Save")
	save.path = "user://test-%d.cfg" % OS.get_process_id()  # the real progress is never touched
	save.results = {}
	save.secrets = {}
	save.walls_revealed = false
	save.daily = {}
	save.last_daily = ""
	save.streak = 0
	save.best_dreams = 0
	save.best_survival = 0
	save.creations = []
	save.skins_seen = {"classic": true}
	var part := OS.get_cmdline_user_args()
	change_scene_to_file("res://scenes/main.tscn")
	await _wait(0.6)
	var main := current_scene
	var levels := Levels.all()

	var share: String = part[1] if part.size() > 1 else "1/1"
	for i in levels.size():
		if not part.is_empty() and (part[0] != "levels" or i % int(share.get_slice("/", 1)) != int(share.get_slice("/", 0)) - 1):
			continue
		main._play(i)
		await _wait(0.6)
		var game = main._screen  # untyped: typing it would compile game.gd before the autoloads exist
		await _play_route(game)
		var fills_screen: bool = game.size == main.size and game._view.tile > 30.0
		_report("%2d %-14s" % [i + 1, levels[i].id], fills_screen and game._board.won and game._win.visible)

	if part.is_empty() or part[0] == "modes":
		await _test_modes(main, save, levels)

	DirAccess.remove_absolute(save.path)
	print("\n%s" % ("SMOKE TEST PASSED" if _failures == 0 else "%d FAILURE(S)" % _failures))
	quit(1 if _failures else 0)


func _test_modes(main, save: Node, levels: Array) -> void:
	for level in levels:  # as if the story was finished, whatever part of the levels was played
		if not save.is_done(level.id):
			save.results[level.id] = {"moves": level.par, "stars": 3}
	save.walls_revealed = true

	# Cracked floor: wander into a dead end, it falls in behind, Filou sees you are stuck.
	main._play(levels.map(func(l): return l.id).find("dark"))
	await _wait(0.6)
	var trapped = main._screen
	for dir in [Vector2i.RIGHT, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.DOWN, Vector2i.RIGHT, Vector2i.RIGHT, Vector2i.RIGHT, Vector2i.RIGHT, Vector2i.UP, Vector2i.UP]:
		trapped._on_swipe(dir)
		await process_frame
	await _wait(0.5)
	_report("stuck for good", trapped._stuck and not trapped._board.lost)

	# A crate in a corner: no hole to jump into, so Filou says it and the undo button blinks, until it is undone.
	main._play(levels.map(func(l): return l.id).find("corner"))
	await _wait(0.6)
	var cornered = main._screen
	cornered._on_swipe(Vector2i.RIGHT)
	cornered._on_swipe(Vector2i.DOWN)
	await _wait(0.5)
	_report("no false alarm", not cornered._stuck_told and cornered._bar._pulses.is_empty())
	cornered._on_swipe(Vector2i.DOWN)
	await _wait(0.5)
	_report("trapped by a crate", cornered._stuck_told and cornered._bar._pulses.size() == 1 and "Annule" in cornered._narrator._line)
	cornered._on_swipe(Vector2i.LEFT)
	cornered._on_undo()
	await _wait(0.5)
	_report("one undo, still trapped", cornered._stuck_told)
	cornered._on_undo()
	await _wait(0.5)
	_report("undone, free again", not cornered._stuck_told and cornered._bar._pulses.is_empty())

	# The story ends after its last level; the bonus chapters have their own ending.
	main._after_level(Levels.story_end())
	await _wait(0.6)
	var ending = main._screen
	_report("story ending", ending.get_script().get_global_name() == "Ending" and not ending.final)
	main._after_level(levels.size() - 1)
	await _wait(0.6)
	ending = main._screen
	_report("final ending", ending.get_script().get_global_name() == "Ending" and ending.final)

	# The bulb: two written hints, then it points at the next move (computed on a thread).
	main._play(levels.map(func(l): return l.id).find("top_bar"))
	await _wait(0.6)
	var game = main._screen
	for k in 3:
		game._on_hint()
	await _wait(0.5)
	var first_move: Vector2i = Solver.DIRS[Solver.par_route(Board.from_level(game._level))[0]]
	_report("hint bulb", game._view._hint_swipe == first_move and game._hinted)

	# Daily challenge: generated, played, streak counted.
	main._start_daily()
	game = await _next_game(main)
	await _play_route(game)
	_report("daily challenge", game._board.won and game._win.visible and save.streak == 1 and save.daily_done())

	# Dreams: cross two, then lose every life.
	main._start_dreams()
	for k in 2:
		game = await _next_game(main)
		await _play_route(game)
		var crossed: bool = game._board.won and game._win.visible and game._run.depth == k + 1
		_report("dream %d" % (k + 1), crossed)
		game._on_win_right()
	game = await _next_game(main)
	for k in 3:
		game._moves = 1  # restarting a level already started costs a life
		game._on_restart_pressed()
		await process_frame
	_report("waking up", game._over and game._win.visible and save.best_dreams == 2)
	game._on_win_left()
	await _wait(0.6)

	# Survival: cross one level, then bump into walls until the energy runs out.
	main._start_dreams(true)
	game = await _next_game(main)
	await _play_route(game)
	_report("survival 1", game._board.won and game._win.visible and game._run.depth == 1)
	game._on_win_right()
	game = await _next_game(main)
	var full: int = game._run.energy
	for k in 400:
		if game._over:
			break
		if game._board.lost:
			await _wait(0.2)  # a fall: wait for the level to restart
			continue
		game._on_swipe([Vector2i.UP, Vector2i.LEFT, Vector2i.DOWN, Vector2i.RIGHT][k % 4])
		await process_frame
	await _wait(0.8)
	_report("out of energy", full > 0 and game._over and game._win.visible and save.best_survival == 1)
	game._on_win_left()
	await _wait(0.6)

	# Undo: one move back, out of a hole, and after a restart by mistake.
	main._play(levels.map(func(l): return l.id).find("top_bar"))
	await _wait(0.6)
	game = main._screen
	var start: PackedInt32Array = game._board.state_key()
	game._on_swipe(Vector2i.RIGHT)
	game._on_swipe(Vector2i.RIGHT)
	var before_restart: PackedInt32Array = game._board.state_key()
	var moves_before: int = game._moves
	game._on_restart_pressed()
	game._on_undo()
	var restart_undone: bool = game._board.state_key() == before_restart and game._moves == moves_before
	game._on_undo()
	game._on_undo()
	_report("undo", restart_undone and game._board.state_key() == start and game._moves == 0 and game._bar._undo.disabled)
	main._play(levels.map(func(l): return l.id).find("sheep"))
	await _wait(0.6)
	game = main._screen
	for dir in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.RIGHT, Vector2i.RIGHT, Vector2i.RIGHT]:
		if not game._board.lost:
			game._on_swipe(dir)
	var sneezed: bool = game._board.lost
	game._on_undo()
	await _wait(1.5)  # the restart planned by the sneeze must not happen anymore
	_report("undo a sneeze", sneezed and not game._board.lost and game._moves > 0)

	# Skipping: two levels may stay unfinished, never a tutorial.
	var kept: Dictionary = save.results
	save.results = {}
	for i in 30:
		save.results[levels[i].id] = {"moves": 1, "stars": 1}
	_report("skip two levels", save.is_unlocked(30) and save.is_unlocked(32) and not save.is_unlocked(33) and save.can_skip(30))
	save.results.erase(levels[2].id)
	_report("not the tutorials", not save.is_unlocked(5 + 25) and save.next_level() == 2)
	save.results = kept

	# The workshop: draw a level, the solver checks it, play it, it counts as won.
	main._edit(-1)
	await _wait(1.2)
	var editor = main._screen
	var possible: bool = editor._par > 0 and not editor._play.disabled
	for x in range(1, editor.WIDTH - 1):
		editor.put(Vector2i(x, 4), "#")
	await _wait(1.0)
	var blocked: bool = editor._par == 0 and editor._play.disabled
	editor.put(Vector2i(3, 4), "h")
	editor.put(Vector2i(2, 6), "q")
	editor.put(Vector2i(0, 3), "z")  # refused on the outer wall
	editor.put(Vector2i(5, 2), "j")
	await _wait(1.0)
	_report("editor", possible and blocked and editor._par > 0 and editor._rows[3][0] == "#" and editor._tools.size() == editor.TOOLS.size())
	editor._on_play()
	await _wait(0.8)
	game = main._screen
	await _play_route(game)
	_report("own level", game._board.won and game._win.visible and save.creations[0].won and save.skins_seen.has("artist"))
	game._on_win_right()
	await _wait(0.6)
	main._screen._on_back()
	await _wait(0.6)
	_report("workshop", main._screen._list.get_child_count() == 2)
	main._screen._delete(0)
	_report("throw away", save.creations.is_empty())

	main._show_collection()
	await _wait(0.6)
	_report("collection", main._screen.get("_cards") != null and main._screen._cards.size() == Skins.ALL.size())
	main._show_levels()
	await _wait(0.6)
	main._show_menu()
	await _wait(0.6)
	main._screen._on_settings()
	await _wait(0.3)



func _play_route(game) -> void:
	for action in Solver.par_route(Board.from_level(game._level)):
		game._on_swipe(Solver.DIRS[action])
		await process_frame
	await _wait(1.0)


## Waits for the next game screen (levels may first be generated).
func _next_game(main):
	var before = main._screen
	for k in 600:
		await process_frame
		if main._screen != before and main._screen.has_method("_on_swipe") and not main._busy:
			await _wait(0.3)
			return main._screen
		if main._screen != before and not main._screen.has_method("_on_swipe"):
			before = main._screen  # the dozing eye: keep waiting
	return main._screen


func _report(what: String, ok: bool) -> void:
	print("  %-18s %s" % [what, "OK" if ok else "FAIL"])
	_failures += 0 if ok else 1


func _wait(seconds: float) -> Signal:
	return create_timer(seconds).timeout
