class_name Workshop
extends Control
## The levels made by the player: play one, change it, throw it away, start a new one.
## Everything stays on the device.

signal back_pressed
signal edit_pressed(index: int)  # -1: a new level
signal play_pressed(index: int)

var _list := VBoxContainer.new()
var _count := Label.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	column.offset_left = 32
	column.offset_right = -32
	column.offset_top = 40
	column.offset_bottom = -24
	column.add_theme_constant_override("separation", 16)
	add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	var back := IconButton.new("back")
	back.pressed.connect(_on_back)
	header.add_child(back)
	var title := Label.new()
	title.text = "Atelier"
	title.add_theme_font_size_override("font_size", 48)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	_count.add_theme_color_override("font_color", Look.GOLD)
	header.add_child(_count)
	column.add_child(header)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 16)
	scroll.add_child(_list)
	_fill()


func _fill() -> void:
	for child in _list.get_children():
		child.queue_free()
	_count.text = "%d / %d" % [Save.creations.size(), Save.MAX_CREATIONS]
	if Save.creations.is_empty():
		var intro := Label.new()
		intro.text = "Ici, c'est toi qui inventes les farces ! Dessine un niveau, essaie-le, puis prête ton téléphone à un ami."
		intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(intro)
	for i in Save.creations.size():
		_list.add_child(_make_card(i))
	if Save.creations.size() < Save.MAX_CREATIONS:
		var add := Button.new()
		add.text = "+ Nouveau niveau"
		add.custom_minimum_size.y = 110
		add.add_theme_stylebox_override("normal", Look.box(Look.GOLD, 26))
		add.mouse_filter = MOUSE_FILTER_PASS
		add.pressed.connect(func(): Sfx.play("ui"); edit_pressed.emit(-1))
		_list.add_child(add)


func _make_card(index: int) -> Control:
	var level: Dictionary = Save.creations[index]
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", Look.box(Look.CARD, 26, true, 16))
	card.mouse_filter = MOUSE_FILTER_PASS
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var preview := Preview.new(level)
	row.add_child(preview)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = SIZE_EXPAND_FILL
	text.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(text)
	var status: String = "Pas encore possible"
	if level.par > 0:
		status = "Réussi ! %d pas" % level.par if level.get("won", false) else "Possible en %d pas" % level.par
	for entry in [[level.title, 28, Look.INK], [status, 22, Color("1d8a5a") if level.par > 0 else Color("c2410c")]]:
		var label := Label.new()
		label.text = entry[0]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", entry[1])
		label.add_theme_color_override("font_color", entry[2])
		text.add_child(label)
	var play := _icon("play", row)
	play.disabled = level.par <= 0
	play.add_theme_stylebox_override("normal", Look.box(Look.GOLD, 22))
	play.pressed.connect(func(): Sfx.play("ui"); play_pressed.emit(index))
	_icon("pencil", row).pressed.connect(func(): Sfx.play("ui"); edit_pressed.emit(index))
	_icon("trash", row).pressed.connect(_ask_delete.bind(index))
	return card


func _icon(id: String, row: Control) -> IconButton:
	var button := IconButton.new(id)
	button.custom_minimum_size = Vector2(76, 76)
	button.size_flags_vertical = SIZE_SHRINK_CENTER
	button.mouse_filter = MOUSE_FILTER_PASS
	row.add_child(button)
	return button


## A level is work: never thrown away on a single tap.
func _ask_delete(index: int) -> void:
	Sfx.play("ui")
	var ask := ConfirmPanel.new("Jeter « %s » ?" % Save.creations[index].title, "Jeter", "Garder")
	ask.confirmed.connect(_delete.bind(index))
	add_child(ask)


func _delete(index: int) -> void:
	Save.delete_creation(index)
	Sfx.play("crumble")
	_fill()


func _on_back() -> void:
	Sfx.play("ui")
	back_pressed.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if get_children().any(func(c): return c is ConfirmPanel):
			return  # the panel closes itself
		back_pressed.emit()


## A small drawing of the level.
class Preview:
	extends Control

	var _view := BoardView.new()

	func _init(level: Dictionary) -> void:
		custom_minimum_size = Vector2(132, 148)
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE
		_view.editing = true
		_view.calm = true
		_view.skin = Skins.get_skin(Save.skin)
		_view.board = Board.from_level(level)
		add_child(_view)

	func _ready() -> void:
		_view.fit(Rect2(Vector2.ZERO, custom_minimum_size))
