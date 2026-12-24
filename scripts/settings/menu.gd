extends PanelContainer

const MENU_PADDING := 14
const BODY_GAP := 18
const SIDEBAR_WIDTH := 174
const TAB_GAP := 6
const TAB_TITLE_SIZE := 26
const WIDE_LAYOUT := Vector2(620, 400)

const CREAM := Constants.CREAM
const INK := Constants.INK
const Reading = preload("reading.gd")
const Appearance = preload("appearance.gd")
const Media = preload("media_display.gd")
const Controls = preload("controls.gd")
const Folders = preload("folders.gd")
const CATEGORIES := ["Reading", "Appearance", "Display", "Playback", "Controls"]

var options: Settings
var categories := CATEGORIES.duplicate()
var sidebar := VBoxContainer.new()
var compact_menu: OptionButton
var content := VBoxContainer.new()
var heading: Label
var title: Label
var reset: Button

## Builds the settings surface, categories, reset confirmation, and initial tab.
func build(owner_settings: Settings, return_to: Callable) -> void:
	options = owner_settings
	Main.page.set_meta("return_action", return_to)
	if OS.has_feature("pc"):
		categories.append("Folders")
	size_flags_vertical = SIZE_EXPAND_FILL
	var surface := Helpers._style(Color("101c32ee"))
	surface.set_content_margin_all(MENU_PADDING)
	add_theme_stylebox_override("panel", surface)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", MENU_PADDING)
	add_child(stack)
	_build_header(stack, return_to)
	_build_tabs(stack)
	resized.connect(_layout)
	_layout()
	_select(0)

## Creates settings title, restore-defaults confirmation, and return button.
func _build_header(stack: VBoxContainer, return_to: Callable) -> void:
	var header := Helpers._row(stack)
	heading = Helpers._label(header, "Settings", Constants.TITLE_FONT_SIZE)
	var confirm := ConfirmationDialog.new()
	confirm.title = "Restore defaults"
	confirm.dialog_text = "Reset all settings and controls?\nBooks and saves will stay unchanged."
	confirm.ok_button_text = "Restore"
	add_child(confirm)
	Helpers._focus_popup(confirm, confirm.get_cancel_button())
	confirm.confirmed.connect(func():
		options._restore_defaults()
		_select(compact_menu.selected)
	, CONNECT_DEFERRED)
	reset = Helpers._button(header, "Restore defaults", confirm.popup_centered)
	reset.add_theme_font_size_override("font_size", Constants.HINT_FONT_SIZE)
	var back := Helpers._button(header, "Return", return_to)
	back.add_theme_font_size_override("font_size", Constants.BUTTON_FONT_SIZE)

## Creates sidebar and compact category pickers with their content area.
func _build_tabs(stack: VBoxContainer) -> void:
	compact_menu = Helpers._picker(stack)
	compact_menu.item_selected.connect(_select)
	var body := Helpers._row(stack)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", BODY_GAP)
	body.add_child(sidebar)
	sidebar.custom_minimum_size.x = SIDEBAR_WIDTH
	sidebar.add_theme_constant_override("separation", TAB_GAP)
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_child(content)
	var active := Helpers._style(CREAM)
	for i in categories.size():
		compact_menu.add_item(categories[i])
		var tab := Helpers._button(sidebar, categories[i], _select.bind(i))
		tab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tab.add_theme_font_size_override("font_size", Constants.LABEL_FONT_SIZE)
		tab.add_theme_stylebox_override("disabled", active)
		tab.add_theme_color_override("font_disabled_color", INK)

## Switches between sidebar and compact presentation based on available size.
func _layout() -> void:
	var small := size.x < WIDE_LAYOUT.x or size.y < WIDE_LAYOUT.y
	sidebar.visible = not small
	if is_instance_valid(title):
		title.visible = not small
	compact_menu.visible = small
	reset.text = "Reset all" if small else "Restore defaults"
	heading.add_theme_font_size_override("font_size",
		Constants.SECTION_FONT_SIZE if small else Constants.TITLE_FONT_SIZE)

## Rebuilds one settings category and marks its tab active.
func _select(index: int) -> void:
	for tab in sidebar.get_children():
		tab.disabled = tab.get_index() == index
	compact_menu.select(index)
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	var list := Helpers._list(content)
	title = Helpers._label(list, categories[index], TAB_TITLE_SIZE)
	title.visible = sidebar.visible
	match categories[index]:
		"Reading":
			Reading.build(options, list)
		"Appearance":
			Appearance.build(options, list)
		"Display":
			Media.build_display(options, list)
			Reading.build_images(options, list)
		"Playback":
			Reading.build_autoplay(options, list)
			Media.build_audio(options, list)
		"Controls":
			var controls := Controls.new()
			list.add_child(controls)
			controls.build(options)
		"Folders":
			Folders.build(options, list)
	Helpers._focus_first(list)
