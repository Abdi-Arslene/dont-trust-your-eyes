class_name ConfirmPanel
extends Control
## A question over the screen, with a safe answer in gold. Tapping outside is the safe answer.

signal confirmed

var _question: String
var _yes: String
var _no: String


func _init(question: String, yes: String, no: String) -> void:
	_question = question
	_yes = yes
	_no = no


func _ready() -> void:
	top_level = true  # covers the whole screen, not only the menu's column
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.1, 0.05, 0.25, 0.45)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	dim.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close(false))
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	center.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 560
	panel.add_theme_stylebox_override("panel", Look.box(Look.CARD, 36, true, 36))
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 28)
	panel.add_child(box)
	var label := Label.new()
	label.text = _question
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Look.INK)
	box.add_child(label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	for entry in [[_yes, true], [_no, false]]:
		var button := Button.new()
		button.text = entry[0]
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.pressed.connect(_close.bind(entry[1]))
		if not entry[1]:
			button.add_theme_stylebox_override("normal", Look.box(Look.GOLD, 26))
		row.add_child(button)


func _close(yes: bool) -> void:
	Sfx.play("ui")
	if yes:
		confirmed.emit()
	queue_free()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_close(false)
