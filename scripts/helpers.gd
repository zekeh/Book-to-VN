class_name Helpers
extends RefCounted

const BUTTON_OUTLINE := 4
const CORNER_RADIUS := 12
const PANEL_PADDING := 10
const LIST_GAP := 10

const INK := Constants.INK
const CREAM := Constants.CREAM

static var _dialogs := 0

## Reports whether an application message dialog currently blocks reader input.
static func _dialog_open() -> bool:
	return _dialogs > 0

## Updates the modal counter and frees a closed message dialog.
static func _dialog_closed(notice: AcceptDialog) -> void:
	_dialogs -= 1
	notice.queue_free()

## Displays a modal application message and tracks it for input gating.
static func _message(text: String) -> void:
	var notice := AcceptDialog.new()
	notice.dialog_text = text
	(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(notice)
	_dialogs += 1
	notice.confirmed.connect(_dialog_closed.bind(notice))
	notice.canceled.connect(_dialog_closed.bind(notice))
	notice.popup_centered.call_deferred()

## Adds a consistently spaced horizontal row to a container.
static func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Constants.ROW_GAP)
	parent.add_child(row)
	return row

## Adds a labeled check button and connects its toggle callback.
static func _check_row(parent: Control, text: String, pressed: bool, changed: Callable) -> CheckButton:
	var row := _row(parent)
	_label(row, text)
	var toggle := CheckButton.new()
	toggle.custom_minimum_size.y = Constants.MIN_Y_SIZE
	toggle.button_pressed = pressed
	toggle.toggled.connect(changed)
	row.add_child(toggle)
	return toggle

## Adds a compact themed option picker.
static func _picker(parent: Control, width := 0) -> OptionButton:
	var picker := OptionButton.new()
	picker.theme = settings.button_theme
	picker.custom_minimum_size.y = Constants.MIN_Y_SIZE
	picker.fit_to_longest_item = false
	picker.clip_text = true
	if width:
		picker.custom_minimum_size.x = width
	parent.add_child(picker)
	return picker

## Adds a themed button, optionally with accent styling.
static func _button(parent: Control, text: String, action: Callable, accent := false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = Constants.MIN_Y_SIZE
	button.theme = settings.button_theme
	if accent:
		button.add_theme_stylebox_override("normal", _style(INK))
		button.add_theme_constant_override("outline_size", BUTTON_OUTLINE)
		button.add_theme_color_override("font_outline_color", INK)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

## Creates the shared rounded, padded panel style.
static func _style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(CORNER_RADIUS)
	style.set_content_margin_all(PANEL_PADDING)
	return style

## Adds a themed wrapping label with expand-fill sizing.
static func _label(parent: Control, text: String, pixels := Constants.LABEL_FONT_SIZE) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", CREAM)
	label.add_theme_font_size_override("font_size", pixels)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

## Adds a vertical scrollable list and returns its content container.
static func _list(parent: Control) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", LIST_GAP)
	scroll.add_child(list)
	return list
