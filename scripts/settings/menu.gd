extends PanelContainer

const CREAM := Constants.CREAM
const INK := Constants.INK
const Reading = preload("reading.gd")
const Appearance = preload("appearance.gd")
const Media = preload("media_display.gd")
const Controls = preload("controls.gd")
const CATEGORIES := ["Reading", "Appearance", "Display", "Playback", "Controls"]

var options: Settings
var helpers: Helpers
var sidebar := VBoxContainer.new()
var compact_menu: OptionButton
var content := VBoxContainer.new()
var heading: Label
var title: Label
var reset: Button

func build(owner_settings: Settings, controller: Helpers, return_to: Callable) -> void:
	options = owner_settings
	helpers = controller
	size_flags_vertical = SIZE_EXPAND_FILL
	var surface := Helpers._style(Color("101c32ee"))
	surface.set_content_margin_all(14)
	add_theme_stylebox_override("panel", surface)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 14)
	add_child(stack)
	_build_header(stack, return_to)
	_build_tabs(stack)
	resized.connect(_layout)
	_layout()
	_select(0)

func _build_header(stack: VBoxContainer, return_to: Callable) -> void:
	var header := Helpers._row(stack)
	heading = Helpers._label(header, "Settings", 32)
	var confirm := ConfirmationDialog.new()
	confirm.title = "Restore defaults"
	confirm.dialog_text = "Reset all settings and controls?\nBooks and saves will stay unchanged."
	confirm.ok_button_text = "Restore"
	add_child(confirm)
	confirm.confirmed.connect(func():
		options._restore_defaults()
		_select(compact_menu.selected)
	, CONNECT_DEFERRED)
	reset = Helpers._button(header, "Restore defaults", confirm.popup_centered)
	reset.add_theme_font_size_override("font_size", 16)
	var back := Helpers._button(header, "Return", return_to)
	back.add_theme_font_size_override("font_size", 18)

func _build_tabs(stack: VBoxContainer) -> void:
	compact_menu = Helpers._picker(stack)
	compact_menu.item_selected.connect(_select)
	var body := Helpers._row(stack)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	body.add_child(sidebar)
	sidebar.custom_minimum_size.x = 174
	sidebar.add_theme_constant_override("separation", 6)
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_child(content)
	var active := Helpers._style(CREAM)
	for i in CATEGORIES.size():
		compact_menu.add_item(CATEGORIES[i])
		var tab := Helpers._button(sidebar, CATEGORIES[i], _select.bind(i))
		tab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tab.add_theme_font_size_override("font_size", 20)
		tab.add_theme_stylebox_override("disabled", active)
		tab.add_theme_color_override("font_disabled_color", INK)

func _layout() -> void:
	var small := size.x < 620 or size.y < 400
	sidebar.visible = not small
	if is_instance_valid(title):
		title.visible = not small
	compact_menu.visible = small
	reset.text = "Reset all" if small else "Restore defaults"
	heading.add_theme_font_size_override("font_size", 22 if small else 32)

func _select(index: int) -> void:
	for tab in sidebar.get_children():
		tab.disabled = tab.get_index() == index
	compact_menu.select(index)
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	var list := Helpers._list(content)
	title = Helpers._label(list, CATEGORIES[index], 26)
	title.visible = sidebar.visible
	match CATEGORIES[index]:
		"Reading":
			Reading.build(options, list, helpers)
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
