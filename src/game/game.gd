class_name Game
extends Control
## One level being played: input -> Board rules -> view, sound, narrator, score.
## Modes: "story" (levels.json), "daily" (today's challenge), "dream" (endless, lives),
## "survival" (endless, an energy gauge that each action drains), "custom" (made in the workshop).

signal menu_requested
signal next_requested
signal retry_requested  # dreams and survival: start a new run after losing

## Narrator lines when the level doesn't define its own (see "say" in levels.json).
const DEFAULT_SAY := {
	"painted_door": "Hi hi ! C'est juste un dessin !",
	"locked": "Fermée à clé !",
	"chalk_open": "Oh non ! Le dessin devient une vraie porte !",
	"fake_wall": "~Hé ! Tu n'as rien vu !",
	"cracked": "Hi hi ! Celui-là est solide !",
	"arrow_blocked": "Pas dans ce sens !",
	"crate_blocked": "Trop lourd ! Hi hi !",
	"crate_fill": "La caisse bouche le trou !",
	"gate_closed": "Hi hi ! La grille est fermée !",
	"crumble": "Crac ! Le sol s'est effondré derrière toi ! Hi hi !",
	"stuck": "Hi hi hi ! Tu es coincé pour toujours ! Il ne te reste plus qu'à sauter dans le trou...",
	"trapped": "Hi hi ! Te voilà coincé ! Annule avec la flèche, ou recommence !",
	"trapped_run": "Hi hi ! Te voilà coincé ! Il faut recommencer !",  # no undo in dreams and survival
	"too_small": "Hi hi ! Tu es trop petit pour pousser ça !",
	"too_big": "Hi hi ! Tu es trop gros pour ce trou de souris !",
	"shrink": ["Oh ! Tu es minuscule !", ""],
	"grow": ["Te revoilà grand !", ""],
	"shy": ["Ma porte est timide. Tu lui as fait peur !", "Hi hi ! Elle s'enfuit encore !", ""],
	"sneeze": "Atchoum ! Un mouton de poussière t'a touché !",
	"fall": "Plouf ! On recommence !",
	"treasure_locked": "Hi hi ! Il te manque des gemmes !",
	"treasure_open": "Oh non ! La porte au trésor s'ouvre !",
	"twin_bump": "Ton reflet te bloque le passage !",
	"twin_fall": "Plouf ! Ton reflet est tombé ! Hi hi !",
	"win": "Grrr... Tu as trouvé la sortie !",
}
## How Filou reacts: he laughs when you fall for a trick, sulks when you win.
const FILOU_MOODS := {
	"painted_door": "laugh", "fall": "laugh", "cracked": "laugh", "arrow_blocked": "laugh", "locked": "laugh",
	"crate_blocked": "laugh", "gate_closed": "laugh", "crumble": "laugh", "treasure_locked": "laugh", "twin_fall": "laugh",
	"too_small": "laugh", "too_big": "laugh", "shy": "laugh", "sneeze": "laugh",
	"treasure_open": "surprised",
	"fake_wall": "surprised", "chalk_open": "surprised", "gates_open": "surprised", "win": "grumpy",
}
const CHEERS := ["Bravo !", "Génial !", "Super !", "Trop fort !", "Bien joué !"]
const C_HINT_TEXT := Color("1d6fd8")
const TINTS := {"white": Color(1, 1, 1, 0), "red": Color(1, 0.1, 0.15, 0.22), "blue": Color(0.15, 0.4, 1, 0.22)}
const SOUNDS := {
	"step": "step", "bump": "bump", "cracked": "cracked", "arrow_blocked": "blocked", "painted_door": "lie",
	"locked": "bump", "chalk_open": "chalk", "fake_wall": "secret", "tint": "tint", "portal": "portal",
	"fall": "fall", "win": "win", "slide": "slide", "push": "push", "crate_fill": "drop", "crate_blocked": "bump",
	"gate_closed": "blocked", "gates_open": "gate", "gates_shut": "gate_shut",
	"pickup": "pickup", "drop": "drop", "unlock": "unlock", "crumble": "crumble", "toggle": "gate", "block": "bump",
	"hop": "boing", "belt": "belt", "gem": "gem", "twin_gem": "gem", "treasure_open": "unlock", "treasure_locked": "blocked",
	"twin_bump": "bump", "twin_fall": "fall",
	"too_small": "bump", "too_big": "bump", "shrink": "shrink", "grow": "grow", "shy": "shy", "sneeze": "sneeze", "creep": "creep",
}
const VIBRATIONS := {
	"bump": 12, "cracked": 12, "painted_door": 40, "locked": 12, "arrow_blocked": 12, "chalk_open": 30, "fall": 120, "win": 60,
	"push": 15, "crate_fill": 30, "crate_blocked": 12, "gate_closed": 12, "gates_open": 20,
	"pickup": 20, "drop": 25, "unlock": 25, "crumble": 40, "toggle": 25, "block": 12,
	"hop": 18, "gem": 20, "twin_gem": 20, "treasure_open": 40, "treasure_locked": 12, "twin_bump": 12, "twin_fall": 120,
	"too_small": 12, "too_big": 12, "shrink": 25, "grow": 25, "shy": 18, "sneeze": 120,
}
const NARRATOR_HEIGHT := 240.0
const FAILS_BEFORE_HELP := 3
const FAILS_BEFORE_SKIP := 6
const MAX_UNDO := 400

var _level: Dictionary
var _index := 0
var _mode := "story"
var _run: DreamRun
var _board: Board
var _moves := 0
var _pushes := 0  # crates pushed in this try, counted for the collection when the level is won
var _hinted := false  # the eye showed a move: stars capped at 2
var _hint_step := 0  # how many written hints were read (kept across restarts)
var _hint_task := -1
var _stuck_task := -1  # after a move: is the door still reachable?
var _stuck := false
var _stuck_told := false  # Filou said it: nothing more to work out until an undo or a restart
var _stuck_again := false  # Pico moved on while the answer was being worked out
var _stuck_search: Solver.Outcome
var _stuck_event := "trapped"  # what Filou says: "stuck" after the floor fell in
var _tries := 0  # restarts so far: a late answer about an old try is ignored
var _hint_result := ""
var _fails := 0
var _offered_help := false
var _offered_skip := false
var _over := false  # dreams and survival: the run is lost
var _warned := false  # survival: Filou already said the gauge is nearly empty
var _said := {}  # event -> times its line list was used, kept across restarts
var _fall_tween: Tween
var _history := []  # what each move can be undone to: {board, moves, pushes, hinted}
var _top := 0.0

var _theme: Dictionary
var _view := BoardView.new()
var _swipe := SwipeArea.new()
var _bar := TopBar.new()
var _narrator := Narrator.new()
var _filou := Filou.new()
var _tint := TintLayer.new()
var _win := WinPanel.new()
var _card := Label.new()


func setup(level: Dictionary, index: int, mode := "story", run: DreamRun = null) -> void:
	_level = level
	_index = index
	_mode = mode
	_run = run


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_top = _safe_top() + 16.0
	_theme = _pick_theme()
	add_child(Look.gradient_rect(_theme.bg[0], _theme.bg[1]))

	_view.dark = _level.get("dark", false)
	_view.calm = Save.calm
	_view.skin = Skins.get_skin(Save.skin)
	_view.theme = _theme
	add_child(_view)

	_swipe.swiped.connect(_on_swipe)
	add_child(_swipe)

	_bar.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	_bar.offset_left = 20
	_bar.offset_right = -20
	_bar.offset_top = _top
	_bar.offset_bottom = _top + TopBar.HEIGHT
	_bar.menu_pressed.connect(menu_requested.emit)
	_bar.hint_pressed.connect(_on_hint)
	_bar.restart_pressed.connect(_on_restart_pressed)
	_bar.undo_pressed.connect(_on_undo)
	add_child(_bar)
	_bar.set_ink(_theme.ink)
	_bar.set_title(_heading())
	_bar.set_help_visible(_run == null)  # endless runs are played without help
	_bar.set_undo_enabled(false)
	Sfx.set_music(_theme.get("music", "house"))

	_card.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_card.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card.add_theme_font_size_override("font_size", 68)
	_card.add_theme_color_override("font_color", _theme.ink)
	_card.mouse_filter = MOUSE_FILTER_IGNORE
	_card.modulate.a = 0.0
	add_child(_card)

	_win.left_pressed.connect(_on_win_left)
	_win.right_pressed.connect(_on_win_right)
	add_child(_win)

	# Filou and his speech bubble, at the bottom.
	var bottom := HBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	bottom.offset_left = 8
	bottom.offset_right = -20
	bottom.offset_top = -NARRATOR_HEIGHT
	bottom.offset_bottom = -24
	bottom.add_theme_constant_override("separation", 14)
	bottom.mouse_filter = MOUSE_FILTER_IGNORE
	_filou.size_flags_vertical = SIZE_SHRINK_END
	bottom.add_child(_filou)
	var bubble := PanelContainer.new()
	bubble.size_flags_horizontal = SIZE_EXPAND_FILL
	bubble.size_flags_vertical = SIZE_SHRINK_CENTER
	bubble.add_theme_stylebox_override("panel", Look.box(Look.CARD, 30, true, 22))
	bubble.mouse_filter = MOUSE_FILTER_IGNORE
	bubble.draw.connect(func(): bubble.draw_colored_polygon(PackedVector2Array([Vector2(2, bubble.size.y * 0.5), Vector2(-20, bubble.size.y * 0.5 + 22), Vector2(2, bubble.size.y * 0.5 + 30)]), Look.CARD))
	bottom.add_child(bubble)
	_narrator.glitch_lies = false  # Filou's nose shows the lies
	_narrator.add_theme_font_size_override("font_size", 38 if Save.big_text else 30)
	_narrator.add_theme_color_override("font_color", Look.INK)
	_narrator.started.connect(_filou.set_lying)
	bubble.add_child(_narrator)
	add_child(bottom)
	add_child(_tint)

	resized.connect(_layout)
	_restart()
	_show_title_card()


func _exit_tree() -> void:
	if _hint_task != -1:
		WorkerThreadPool.wait_for_task_completion(_hint_task)
	if _stuck_task != -1:
		_stuck_search.cancelled = true  # or leaving the level could freeze a slow phone
		WorkerThreadPool.wait_for_task_completion(_stuck_task)


func _process(_delta: float) -> void:
	_filou.talking = _narrator.is_typing()
	if _stuck_task != -1 and WorkerThreadPool.is_task_completed(_stuck_task):
		WorkerThreadPool.wait_for_task_completion(_stuck_task)
		_stuck_task = -1
		if _stuck and not (_board.won or _board.lost):
			_stuck_told = true
			_filou.set_mood("laugh", 2.0)
			Sfx.play("giggle")
			_say("trapped_run" if _stuck_event == "trapped" and _run != null else _stuck_event)
			_bar.pulse_undo(_run == null)
		elif _stuck_again:
			_check_stuck(_stuck_event)
	if _hint_task != -1 and WorkerThreadPool.is_task_completed(_hint_task):
		WorkerThreadPool.wait_for_task_completion(_hint_task)
		_hint_task = -1
		_show_path_hint(_hint_result)


## Story: the theme of the act. Generated levels: the night when dark, else one from the seed.
func _pick_theme() -> Dictionary:
	if _level.get("dark", false):
		return Look.THEMES[5]
	if _mode == "story":
		var chapters := Levels.chapters()
		for i in chapters.size():
			if _index in chapters[i][1]:
				return Look.THEMES[i % Look.THEMES.size()]
	var day_themes := [0, 1, 2, 3, 4, 6]
	return Look.THEMES[day_themes[absi(str(_level.get("id", "")).hash()) % day_themes.size()]]


func _heading() -> String:
	match _mode:
		"daily":
			return "Défi du jour · %s" % _level.title
		"dream":
			return "Rêve %d · %s" % [_index + 1, _level.title]
		"survival":
			return "Survie %d · %s" % [_index + 1, _level.title]
		"custom":
			return _level.title
	return "%d. %s" % [_index + 1, _level.title]


func _restart() -> void:
	if _fall_tween:
		_fall_tween.kill()
	_board = Board.from_level(_level)
	_tries += 1
	_forget_stuck()
	_view.board = _board
	_view.show_fakes = Save.walls_revealed
	_view.reset()
	_moves = 0
	_pushes = 0
	_hinted = false
	_win.hide()
	_bar.set_items(_board.items)
	_bar.set_moves(0, Levels.goal(_level))
	_warned = false
	_show_run()
	_tint.snap(TINTS.white)
	_bar.set_tint("white")
	_layout()
	if _mode == "story" and _fails >= FAILS_BEFORE_SKIP and not _offered_skip and Save.can_skip(_index):
		_offered_skip = true
		_tell("Trop dur ? Pas grave ! Le niveau suivant est déjà ouvert dans la liste des niveaux.", true)
	elif _run == null and _fails >= FAILS_BEFORE_HELP and not _offered_help:
		_offered_help = true
		_bar.pulse_hint(true)
		_tell("Besoin d'aide ? Touche l'ampoule, en haut !", true)
	else:
		_say("start")
	if _mode == "story" and _index == 0 and not Save.is_done(_level.id):
		_view.show_hint_swipe(Vector2i.RIGHT)  # first-time tutorial: which way to swipe


func _layout() -> void:
	if _board == null or size.x <= 0.0:
		return
	var top := _top + TopBar.HEIGHT + 20.0
	_view.fit(Rect2(24, top, size.x - 48, size.y - top - NARRATOR_HEIGHT - 20))


func _show_title_card() -> void:
	var number: String = {"custom": "Ton niveau", "daily": "Défi du jour", "dream": "Rêve %d" % (_index + 1), "survival": "Survie %d" % (_index + 1)}.get(_mode, str(_index + 1))
	_card.text = "%s\n%s" % [number, _level.title]
	_view.modulate.a = 0.0
	var t := create_tween()
	t.tween_property(_card, "modulate:a", 1.0, 0.25)
	t.tween_interval(0.5)
	t.tween_property(_card, "modulate:a", 0.0, 0.4)
	t.parallel().tween_property(_view, "modulate:a", 1.0, 0.4)


func _unhandled_input(event: InputEvent) -> void:
	for action in ["ui_up", "ui_right", "ui_down", "ui_left"]:
		if event.is_action_pressed(action, true):
			_on_swipe({"ui_up": Vector2i.UP, "ui_right": Vector2i.RIGHT, "ui_down": Vector2i.DOWN, "ui_left": Vector2i.LEFT}[action])
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("ui_cancel"):
		menu_requested.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:  # Android back button
		menu_requested.emit()


# --- Playing -------------------------------------------------------------------

func _on_swipe(dir: Vector2i) -> void:
	if _board.won or _board.lost or _win.visible:
		return
	_clear_hints()
	_remember()
	_moves += 1
	var stairs_before := _board.stairs_signature()
	var state_before := _board.state_key()
	var events := _board.move(dir)
	_pay(1)
	var reacted := {}
	for event in events:
		if not reacted.has(event):  # a long slide is one sound, not one per cell
			reacted[event] = true
			_react(event)
	if not "step" in events or ["tint", "portal", "push", "slide", "toggle", "hop", "belt", "twin_bump", "shrink", "grow", "shy", "creep"].any(func(e): return e in events):
		_swipe.stop_hold()  # holding the finger walks on, but never into a wall, a crate, ice or a new colour
	if _board.can_trap() and _board.state_key() != state_before:
		_check_stuck("stuck" if "crumble" in events else "trapped")
	if _board.stairs_signature() != stairs_before:
		Sfx.play("turn", randf_range(0.9, 1.1))
	_bar.set_moves(_moves, Levels.goal(_level))


func _react(event: String) -> void:
	match event:
		"step":
			_view.step()
		"bump", "cracked", "painted_door", "locked", "arrow_blocked", "crate_blocked", "gate_closed", "block", "treasure_locked", "twin_bump", "too_small", "too_big":
			_view.nudge(_board.facing)
			if event == "painted_door":
				Save.count("painted")
		"slide":
			_view.burst(_board.pos, Color(1, 1, 1, 0.9), 10, 1.2)
		"hop":
			_view.hop()
		"gem":
			_view.burst(_board.pos, BoardView.C_GEM, 18, 1.4)
		"twin_gem":
			_view.burst(_board.twin, BoardView.C_GEM, 18, 1.4)
		"treasure_open":
			_view.shake()
		"shrink", "grow":
			if event == "shrink":
				Save.count("potions")
			_view.burst(_board.pos, BoardView.C_POTION, 24, 1.6)
		"shy":
			_view.door_fled()
		"toggle":
			_view.burst(_board.pos, BoardView.C_BLOCKS.y if _board.switched else BoardView.C_BLOCKS.u, 18, 1.4)
		"crumble":
			if _board.crumbled.x >= 0:
				_view.burst(_board.crumbled, _theme.floor[1].darkened(0.3), 22, 1.0)
		"pickup":
			_view.burst(_board.pos, Look.GOLD, 16, 1.2)
			_bar.set_items(_board.items)
		"drop", "unlock":
			var spot := _board.pos + _board.facing
			_view.burst(spot, BoardView.C_PLANK if event == "drop" else BoardView.C_DOOR, 20, 1.2)
			_bar.set_items(_board.items)
		"push", "crate_fill":
			_view.crate_moved(_board.last_push[0], _board.last_push[1], event == "crate_fill")
			_pushes += 1
			if event == "crate_fill":
				_view.burst(_board.last_push[1], BoardView.C_CRATE, 18, 1.2)
		"chalk_open":
			_view.burst(_board.pos + _board.facing, Color.WHITE, 26, 1.5)
		"fake_wall":
			_view.burst(_board.pos, BoardView.C_WALL, 20, 1.2)
		"tint":
			var color: Color = TINTS[_board.tint]
			_tint.change(color, _view.cell_to_global(_board.pos))
			_bar.set_tint(_board.tint)
			_view.burst(_board.pos, Color(color, 1.0) if color.a > 0.0 else Color.WHITE, 18, 1.6)
		"portal":
			_layout()  # the new room may be a completely different size
			_view.burst(_board.pos, BoardView.C_HUT, 22, 1.6)
		"fall", "twin_fall", "sneeze":
			match event:
				"fall":
					_view.fall()
				"twin_fall":
					_view.twin_fall()
				"sneeze":
					_view.sneeze()
			_fails += 1
			Save.count("falls")
			var alive := _lose_life()
			_fall_tween = create_tween()
			_fall_tween.tween_interval(1.1)
			_fall_tween.tween_callback(_restart if alive else _game_over)
		"win":
			_view.win()
			_finish()
	if SOUNDS.has(event):
		Sfx.play(SOUNDS[event])
	if VIBRATIONS.has(event):
		Sfx.vibrate(VIBRATIONS[event])
	if FILOU_MOODS.has(event):
		_filou.set_mood(FILOU_MOODS[event])
		if FILOU_MOODS[event] == "laugh":
			Sfx.play("giggle", randf_range(0.95, 1.1), -4.0)
	_say(event)


func _finish() -> void:
	if _pushes > 0:
		Save.count("pushes", _pushes)
	var stars := Levels.stars(_level, _moves, _hinted)
	var info := "%d pas · objectif %d" % [_moves, Levels.goal(_level)]
	var cheer: String = CHEERS[randi() % CHEERS.size()]
	var notes := []
	var t := create_tween()
	t.tween_interval(0.7)
	match _mode:
		"story":
			var record: bool = _moves < _level.par
			Save.record(_level, _moves, stars)
			if _level.get("reveals_walls", false):
				Save.reveal_walls()
			if record:
				Sfx.play("secret")
				notes.append("Incroyable ! Tu as trouvé un passage secret !")
			elif _hinted:
				notes.append("L'ampoule t'a aidé : 2 étoiles maximum.")
			elif stars < 3:
				notes.append("Fais l'objectif pour avoir 3 étoiles !")
			var last := _index + 1 >= Levels.all().size() or _index == Levels.story_end()
			t.tween_callback(_win.open.bind(cheer, stars, info, notes, "Rejouer", "Fin" if last else "Suivant"))
		"daily":
			Save.record_daily(stars)
			notes.append("Série : %d jour%s d'affilée. Reviens demain !" % [Save.streak, "s" if Save.streak > 1 else ""])
			if stars < 3:
				notes.append("Rejoue pour avoir 3 étoiles !" if not _hinted else "L'ampoule t'a aidé : 2 étoiles maximum.")
			t.tween_callback(_win.open.bind("Défi réussi !", stars, info, notes, "Rejouer", "Menu"))
		"custom":
			if stars < 3:
				notes.append("Fais l'objectif pour avoir 3 étoiles !")
			else:
				notes.append("Ton niveau est prêt. Fais-le essayer à quelqu'un !")
			Save.creation_won(_index)
			t.tween_callback(_win.open.bind(cheer, stars, info, notes, "Rejouer", "Retour"))
		"dream":
			var perfect: bool = _moves <= Levels.goal(_level)
			var regained := perfect and _run.lives < DreamRun.LIVES
			_run.cleared(perfect)
			_bar.set_lives(_run.lives, DreamRun.LIVES)
			if regained:
				notes.append("Parfait : un cœur en plus !")
			elif not perfect:
				notes.append("Fais l'objectif pour gagner un cœur.")
			t.tween_callback(_win.open.bind(cheer, stars, info, notes, "Menu", "Rêve suivant"))
		"survival":
			_run.cleared(false)
			notes.append("Énergie restante : %d" % _run.energy)
			if _run.energy > DreamRun.CARRY_MAX:
				notes.append("Tu en gardes %d pour la suite." % DreamRun.CARRY_MAX)
			t.tween_callback(_win.open.bind(cheer, stars, info, notes, "Menu", "Niveau suivant"))


## A crate in a corner, a floor that fell in, a sheep in the way: if the door can no longer be
## reached, Filou says so, or a child would wander for nothing (tests/players.gd measures it).
## Worked out on a thread; the answer is dropped if the level restarted or a move was undone meanwhile.
func _check_stuck(event: String) -> void:
	if _stuck_told or _board.won or _board.lost:
		return
	if _stuck_task != -1:  # the answer about the last move is late: drop it and look again from here
		_stuck_search.cancelled = true
		_stuck_again = true
		if event == "stuck":
			_stuck_event = event
		return
	_stuck_again = false
	_stuck_event = event
	_stuck_search = Solver.Outcome.new()
	var search := _stuck_search
	var snapshot := _board.clone()
	var tries := _tries
	_stuck = false
	_stuck_task = WorkerThreadPool.add_task(func(): _stuck = Solver.is_stuck(snapshot, Solver.DEAD_END_STATES, search) and tries == _tries)


func _forget_stuck() -> void:
	_stuck = false
	_stuck_told = false
	_stuck_again = false
	_bar.pulse_undo(false)


## Dreams: a fall or a restart costs a life. Survival: a fall costs energy.
## Returns false when the run is lost.
func _lose_life() -> bool:
	if _run == null:
		return true
	var alive := _run.spend(DreamRun.FALL_COST) if _run.survival else _run.lose_life()
	_show_run()
	return alive


## Survival: every action drains the gauge. Running dry before the door ends the run.
func _pay(amount: int) -> void:
	if _run == null or not _run.survival:
		return
	var alive := _run.spend(amount)
	_show_run()
	if _board.won or _board.lost:  # a fall is handled by _lose_life
		return
	if not alive:
		_swipe.stop_hold()
		_board.lost = true  # no more moves
		_fall_tween = create_tween()
		_fall_tween.tween_interval(0.5)
		_fall_tween.tween_callback(_game_over)
	elif _run.energy <= 5 and not _warned:
		_warned = true
		_filou.set_mood("laugh")
		Sfx.play("giggle")
		_tell("Hi hi ! Tu n'as presque plus d'énergie !")


func _show_run() -> void:
	if _run == null:
		return
	if _run.survival:
		_bar.set_energy(_run.energy, _run.energy_full)
	else:
		_bar.set_lives(_run.lives, DreamRun.LIVES)


func _game_over() -> void:
	_over = true
	var plural := "s" if _run.depth > 1 else ""
	var record: bool
	var best: int
	if _run.survival:
		record = Save.record_survival(_run.depth)
		best = Save.best_survival
	else:
		record = Save.record_dreams(_run.depth)
		best = Save.best_dreams
	var crossed := ("%d niveau%s traversé%s" % [_run.depth, "x" if _run.depth > 1 else "", plural]) if _run.survival else ("%d rêve%s traversé%s" % [_run.depth, plural, plural])
	var note := "Nouveau record !" if record else "Record : %d" % best
	Sfx.play("secret" if record else "fall")
	_filou.set_mood("laugh", 3.0)
	Sfx.play("giggle")
	_narrator.say("Hi hi hi ! Tu es tout épuisé !" if _run.survival else "Hi hi hi ! Tu t'es réveillé !")
	_win.open("Plus d'énergie !" if _run.survival else "Fin du rêve !", -1, crossed, [note], "Menu", "Recommencer")


func _on_restart_pressed() -> void:
	if _over or (_win.visible and _run != null):
		return
	if not _board.won:
		_fails += 1
	Sfx.play("ui")
	if _mode == "dream" and _moves > 0 and not _board.won and not _board.lost and not _lose_life():
		_game_over()
		return
	if _moves > 0 and not _board.won and not _board.lost:
		_remember()  # a restart by mistake can be undone
	_restart()


# --- Undo: one move back, even out of a hole or after a restart --------------

func _remember() -> void:
	if _run != null:
		return  # endless runs are played without a net
	_history.append({"board": _board.clone(), "moves": _moves, "pushes": _pushes, "hinted": _hinted})
	if _history.size() > MAX_UNDO:
		_history.pop_front()
	_bar.set_undo_enabled(true)


func _on_undo() -> void:
	if _history.is_empty() or _board.won or _win.visible:
		return
	if _fall_tween:
		_fall_tween.kill()
	var past: Dictionary = _history.pop_back()
	var same_room: bool = _board.room_index() == past.board.room_index()
	_board = past.board
	_moves = past.moves
	_pushes = past.pushes
	_hinted = _hinted or past.hinted
	_tries += 1  # a "stuck" answer about the move undone is void
	_forget_stuck()
	_view.rewind(_board)
	if not same_room:
		_layout()
	_tint.snap(TINTS[_board.tint])
	_bar.set_tint(_board.tint)
	_bar.set_items(_board.items)
	_bar.set_moves(_moves, Levels.goal(_level))
	_bar.set_undo_enabled(not _history.is_empty())
	if _board.can_trap():
		_check_stuck("trapped")  # one move back may not be enough
	Sfx.play("undo")


func _on_win_left() -> void:
	Sfx.play("ui")
	if _run != null:
		menu_requested.emit()
	else:
		_history.clear()
		_bar.set_undo_enabled(false)
		_restart()


func _on_win_right() -> void:
	Sfx.play("ui")
	if _over:
		retry_requested.emit()
	elif _mode in ["daily", "custom"]:
		menu_requested.emit()
	else:
		next_requested.emit()


# --- Help: written hints first, then the eye shows the next move -----------

func _on_hint() -> void:
	_bar.pulse_hint(false)
	if _board.won or _board.lost or _hint_task != -1:
		return
	Sfx.play("hint")
	var hints: Array = _level.get("hints", [])
	if _hint_step < hints.size():
		_tell("Indice : " + hints[_hint_step], true)
		_hint_step += 1
		return
	_hinted = true
	var snapshot := _board.clone()
	var forbid := [] if Save.walls_revealed else ["fake_wall"]
	_hint_task = WorkerThreadPool.add_task(func(): _hint_result = Solver.next_action(snapshot, forbid))
	_tell("L'ampoule cherche le chemin...", true)


func _show_path_hint(action: String) -> void:
	if _board.won or _board.lost:
		return
	if action == "":
		_tell("Oups, c'est bloqué. Recommence !", true)
		return
	_view.show_hint_swipe(Solver.DIRS[action])
	_tell("Glisse dans le sens de la flèche. Touche encore l'ampoule pour la suite !", true)


func _clear_hints() -> void:
	_view.clear_hint()


## A level line can be a string or a list (shown in order, the last one repeats).
func _say(event: String) -> void:
	var line: Variant = _level.get("say", {}).get(event, DEFAULT_SAY.get(event, ""))
	if line is Array:
		var n: int = _said.get(event, 0)
		_said[event] = n + 1
		line = line[mini(n, line.size() - 1)]
	if line != "":
		_tell(line)


## Filou talks; help lines are blue (they come from the bulb and never lie), and he sulks.
func _tell(line: String, help := false) -> void:
	_narrator.add_theme_color_override("font_color", C_HINT_TEXT if help else Look.INK)
	_narrator.say(line)
	if help:
		_filou.set_mood("grumpy", 1.2)


## Keeps the top bar below the notch / status bar on phones.
func _safe_top() -> float:
	var screen := DisplayServer.screen_get_size()
	if screen.y <= 0:
		return 0.0
	return DisplayServer.get_display_safe_area().position.y * get_viewport_rect().size.y / screen.y
