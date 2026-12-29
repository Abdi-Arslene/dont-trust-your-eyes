class_name Editor
extends Control
## Draws one level: pick a tool, tap or drag on the board. After each change the solver
## says, in the background, whether the level can be finished. Saved when leaving.

signal back_pressed
signal play_pressed(index: int)

const WIDTH := 8
const HEIGHT := 9
const MAX_STATES := 60000
const CHECK_DELAY := 0.4
## The tools, in the order of the story: [cell, what it is]. Only those already met are shown.
const TOOLS := [
	[".", "Le sol (pour effacer)"], ["#", "Un mur"], ["@", "Le départ de Pico"], ["D", "La porte"], ["d", "Une porte dessinée"],
	["c", "Une porte à la craie"], ["_", "Un trou"], ["-", "La planche"], ["L", "Une porte fermée à clé"], ["k", "La clé"],
	["r", "Rouge : tout est à l'envers"], ["b", "Bleu : un quart de tour"], ["w", "Blanc : tout redevient normal"],
	["^", "Un escalier"], [">", "Un escalier"], ["v", "Un escalier"], ["<", "Un escalier"],
	["X", "Un passage secret"], ["i", "La glace"], ["o", "Une caisse"], ["p", "Un bouton"], ["g", "Une grille"],
	["f", "Le sol fissuré"], ["s", "Un interrupteur"], ["y", "Un bloc debout"], ["u", "Un bloc couché"],
	["j", "Un ressort"], ["N", "Un tapis roulant"], ["E", "Un tapis roulant"], ["S", "Un tapis roulant"], ["W", "Un tapis roulant"],
	["*", "Une gemme"], ["G", "La porte au trésor"], ["m", "Le reflet de Pico"],
	["q", "La potion"], ["h", "Un trou de souris"], ["T", "La porte timide (il en faut plusieurs)"], ["z", "Un mouton de poussière"],
]
const DOORS := "DdcLGT"  # what the outer wall accepts, besides walls and secret passages
const SINGLE := "@m"  # only one of these per level: placing it again moves it
const NAMES_A := ["Le piège", "La maison", "Le couloir", "Le château", "Le secret", "La farce", "La cave", "Le jardin", "Le casse-tête", "Le rêve"]
const NAMES_B := ["de la mort qui rit", "du dragon", "tout mou", "de minuit", "à l'envers", "des fous", "du pirate", "qui gratte", "sans fin", "de Pico", "au chocolat", "des nuages"]

var index := -1  # in Save.creations; -1: not saved yet
var _rows: Array = []
var _title := ""
var _tool := "#"
var _par := 0  # 0: not finishable as far as we know
var _won := false
var _painting := false
var _last := Vector2i(-1, -1)
var _check_in := 0.0
var _task := -1
var _task_rows := []
var _route: Variant
var _checked := false  # _par is about the rows as they are now

var _view := BoardView.new()
var _area := Control.new()
var _name := Button.new()
var _status := Label.new()
var _play := Button.new()
var _tools := {}  # cell -> ToolButton


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	if index >= 0:
		var level: Dictionary = Save.creations[index]
		_title = level.title
		_rows = level.rooms.main.duplicate()
		_par = level.par
		_won = level.get("won", false)
		_checked = true
	else:
		_title = _random_name()
		_rows = _blank()

	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	column.offset_left = 24
	column.offset_right = -24
	column.offset_top = 40
	column.offset_bottom = -20
	column.add_theme_constant_override("separation", 12)
	add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	column.add_child(header)
	var back := IconButton.new("back")
	back.pressed.connect(_on_back)
	header.add_child(back)
	_name.size_flags_horizontal = SIZE_EXPAND_FILL
	_name.clip_text = true
	_name.add_theme_font_size_override("font_size", 28)
	_name.pressed.connect(_on_rename)  # no keyboard: another funny name at each tap
	header.add_child(_name)
	var clear := IconButton.new("trash")
	clear.pressed.connect(_ask_clear)
	header.add_child(clear)

	_area.size_flags_vertical = SIZE_EXPAND_FILL
	_area.custom_minimum_size.y = 300
	_area.gui_input.connect(_on_area_input)
	_area.resized.connect(_fit)
	column.add_child(_area)
	_view.editing = true
	_view.show_fakes = true
	_view.calm = true
	_view.skin = Skins.get_skin(Save.skin)
	_area.add_child(_view)

	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 25)
	column.add_child(_status)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 262
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var palette := HFlowContainer.new()
	palette.size_flags_horizontal = SIZE_EXPAND_FILL
	palette.add_theme_constant_override("h_separation", 6)
	palette.add_theme_constant_override("v_separation", 6)
	scroll.add_child(palette)
	var learned := Levels.learned(Save.results.keys())
	for entry in TOOLS:
		var known: String = "^" if Board.ARROWS.has(entry[0]) else entry[0]
		if not (learned.has(known) or entry[0] in [".", "#", "@", "D"]) or (entry[0] == "X" and not Save.walls_revealed):
			continue
		var button := ToolButton.new(entry[0])
		button.pressed.connect(_pick.bind(entry[0], entry[1]))
		palette.add_child(button)
		_tools[entry[0]] = button

	_play.text = "Essayer"
	_play.custom_minimum_size.y = 92
	_play.add_theme_stylebox_override("normal", Look.box(Look.GOLD, 26))
	_play.pressed.connect(_on_play)
	column.add_child(_play)

	_name.text = _title
	_tools[_tool].chosen = true
	_redraw()
	_show_status()
	if not _checked:
		_check_in = 0.01


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)


static func _blank() -> Array:
	var rows := []
	for y in HEIGHT:
		rows.append("#".repeat(WIDTH) if y in [0, HEIGHT - 1] else "#" + ".".repeat(WIDTH - 2) + "#")
	rows[HEIGHT - 2] = "#@" + rows[HEIGHT - 2].substr(2)
	rows[0] = rows[0].substr(0, WIDTH - 2) + "D#"
	return rows


static func _random_name() -> String:
	return "%s %s" % [NAMES_A[randi() % NAMES_A.size()], NAMES_B[randi() % NAMES_B.size()]]


# --- Drawing the level -------------------------------------------------------

func _pick(cell: String, what: String) -> void:
	Sfx.play("ui")
	_tools[_tool].chosen = false
	_tool = cell
	_tools[_tool].chosen = true
	_status.text = what
	_status.add_theme_color_override("font_color", Color.WHITE)


func _on_area_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_painting = event.pressed
		_last = Vector2i(-1, -1)
		if event.pressed:
			_paint(_area.get_global_transform() * event.position)
	elif event is InputEventMouseMotion and _painting:
		_paint(_area.get_global_transform() * event.position)


func _paint(point: Vector2) -> void:
	var p := _view.cell_at(point)
	if p == _last:
		return
	_last = p
	if put(p, _tool):
		Sfx.play("step", randf_range(1.1, 1.4))


## Places a cell if it may go there. Returns true if the level changed.
func put(p: Vector2i, cell: String) -> bool:
	if p.x < 0 or p.y < 0 or p.x >= WIDTH or p.y >= HEIGHT:
		return false
	var border := p.x == 0 or p.y == 0 or p.x == WIDTH - 1 or p.y == HEIGHT - 1
	var corner := (p.x == 0 or p.x == WIDTH - 1) and (p.y == 0 or p.y == HEIGHT - 1)
	if corner:
		return false
	if border and not cell in DOORS:
		cell = "#"  # the outer wall never opens, except for doors
	var old: String = _rows[p.y][p.x]
	if old == cell or old == Board.START:  # Pico is moved by placing him elsewhere, never erased
		return false
	if cell in SINGLE:
		for y in HEIGHT:
			_rows[y] = _rows[y].replace(cell, Board.FLOOR)
	_rows[p.y] = _rows[p.y].substr(0, p.x) + cell + _rows[p.y].substr(p.x + 1)
	_par = 0
	_won = false
	_checked = false
	_check_in = CHECK_DELAY
	_redraw()
	_show_status()
	return true


func level() -> Dictionary:
	return {"title": _title, "par": _par, "won": _won, "say": {"start": "~Un niveau fait par toi ? Même pas peur !"}, "rooms": {"main": _rows.duplicate()}}


func _redraw() -> void:
	_view.board = Board.from_level(level())
	_view.reset()
	_fit()


func _fit() -> void:
	if _view.board and _area.size.x > 0.0:
		_view.fit(Rect2(Vector2.ZERO, _area.size))


# --- Can it be finished? -----------------------------------------------------

func _process(delta: float) -> void:
	if _task != -1:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _task_rows == _rows:  # else it changed meanwhile: checked again below
			_par = _route.size() if _route != null else 0
			_checked = true
			_show_status()
	if _checked:
		return
	_check_in -= delta
	if _check_in <= 0.0:
		_task_rows = _rows.duplicate()
		var board := Board.from_level(level())
		_task = WorkerThreadPool.add_task(func(): _route = Solver.solve(board, [], MAX_STATES))


func _show_status() -> void:
	_play.disabled = _par <= 0
	if not _checked:
		_status.text = "Filou vérifie ton niveau..."
		_status.add_theme_color_override("font_color", Color.WHITE)
	elif _par > 0:
		_status.text = "Possible en %d pas !%s" % [_par, " C'est un peu court..." if _par < 8 else ""]
		_status.add_theme_color_override("font_color", Color("b6ffcf"))
	else:
		_status.text = "Impossible de sortir ! Change quelque chose."
		_status.add_theme_color_override("font_color", Color("ffd6a5"))


# --- Buttons -----------------------------------------------------------------

func save() -> void:
	index = Save.store_creation(index, level())


func _on_play() -> void:
	Sfx.play("ui")
	save()
	play_pressed.emit(index)


func _on_rename() -> void:
	Sfx.play("ui")
	_title = _random_name()
	_name.text = _title


func _ask_clear() -> void:
	Sfx.play("ui")
	var ask := ConfirmPanel.new("Tout effacer et recommencer ?", "Effacer", "Garder")
	ask.confirmed.connect(_clear)
	add_child(ask)


func _clear() -> void:
	_rows = _blank()
	_won = false
	_par = 0
	_checked = false
	_check_in = 0.01
	_redraw()
	_show_status()


func _on_back() -> void:
	Sfx.play("ui")
	if index >= 0 or _rows != _blank():  # an untouched new level is not worth keeping
		save()
	back_pressed.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if get_children().any(func(c): return c is ConfirmPanel):
			return  # the panel closes itself
		_on_back()


## One tool of the palette, drawn exactly like on the board.
class ToolButton:
	extends Button

	const SIZE := 78.0

	var chosen := false:
		set(on):
			chosen = on
			queue_redraw()
	var _view := BoardView.new()

	func _init(cell: String) -> void:
		custom_minimum_size = Vector2(SIZE, SIZE)
		focus_mode = FOCUS_NONE
		mouse_filter = MOUSE_FILTER_PASS  # lets the palette scroll from a button too
		_view.icon = true
		_view.show_fakes = true
		_view.skin = Skins.get_skin(Save.skin)
		_view.board = Board.from_level({"rooms": {"main": [cell + ("" if cell == "@" else "#@*")]}})

	func _ready() -> void:
		add_child(_view)
		_view.fit(Rect2(0, 0, 1000, SIZE - 20))  # the height decides the size of the tile
		_view.position = Vector2(10, 8)

	func _draw() -> void:
		if chosen:
			var ring := StyleBoxFlat.new()
			ring.draw_center = false
			ring.border_color = Look.GOLD
			ring.set_border_width_all(7)
			ring.set_corner_radius_all(22)
			draw_style_box(ring, Rect2(Vector2.ZERO, size))
