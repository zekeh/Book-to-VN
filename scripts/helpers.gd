class_name Helpers
extends Node

const INK := Constants.INK
const CREAM := Constants.CREAM
const MIN_Y_SIZE := 46
const MIN_X_SIZE := 76

var page: VBoxContainer
var library: Library
var reader: Reader

func _init(container: VBoxContainer) -> void:
	page = container
	library = Library.new(self)
	reader = Reader.new(self)
	add_child(reader)

static var _dialogs := 0

static func _dialog_open() -> bool:
	return _dialogs > 0

static func _dialog_closed(notice: AcceptDialog) -> void:
	_dialogs -= 1
	notice.queue_free()

static func _message(text: String) -> void:
	var notice := AcceptDialog.new()
	notice.dialog_text = text
	(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(notice)
	_dialogs += 1
	notice.confirmed.connect(_dialog_closed.bind(notice))
	notice.canceled.connect(_dialog_closed.bind(notice))
	notice.popup_centered.call_deferred()

func _clear() -> void:
	reader.leave_page()
	for child in page.get_children():
		page.remove_child(child)
		child.queue_free()

static func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	return row

static func _check_row(parent: Control, text: String, pressed: bool, changed: Callable) -> CheckButton:
	var row := _row(parent)
	_label(row, text)
	var toggle := CheckButton.new()
	toggle.custom_minimum_size.y = MIN_Y_SIZE
	toggle.button_pressed = pressed
	toggle.toggled.connect(changed)
	row.add_child(toggle)
	return toggle

static func _picker(parent: Control, width := 0) -> OptionButton:
	var picker := OptionButton.new()
	picker.theme = settings.button_theme
	picker.custom_minimum_size.y = MIN_Y_SIZE
	picker.fit_to_longest_item = false
	picker.clip_text = true
	if width:
		picker.custom_minimum_size.x = width
	parent.add_child(picker)
	return picker

static func _button(parent: Control, text: String, action: Callable, accent := false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = MIN_Y_SIZE
	button.theme = settings.button_theme
	if accent:
		button.add_theme_stylebox_override("normal", _style(INK))
		button.add_theme_constant_override("outline_size", 4)
		button.add_theme_color_override("font_outline_color", INK)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

static func _style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(12)
	style.set_content_margin_all(10)
	return style

static func _label(parent: Control, text: String, pixels := 20) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", CREAM)
	label.add_theme_font_size_override("font_size", pixels)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

static func _list(parent: Control) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	return list
