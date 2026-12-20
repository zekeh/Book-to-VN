extends Node

const LIGHT_BACKGROUND := 0.25
const HOVER_CONTRAST := 0.12
const PRESSED_CONTRAST := 0.2
const DISABLED_ALPHA := 0.55

const INK := Constants.INK

var font_path := ""
var default_font: Font
var font_size: int
var font_color: Color
var reader_font: Font
var defaults: Dictionary
var window_size: Vector2i
var textbox_style: StyleBoxFlat
var button_theme := Theme.new()
var hover_style: StyleBoxFlat
var pressed_style: StyleBoxFlat

func _setup_theme() -> void:
	textbox_style = Helpers._style(INK)
	hover_style = Helpers._style(INK)
	pressed_style = Helpers._style(INK)
	for type in ["Button", "OptionButton"]:
		button_theme.set_stylebox("normal", type, textbox_style)
		button_theme.set_stylebox("hover", type, hover_style)
		button_theme.set_stylebox("pressed", type, pressed_style)
		button_theme.set_stylebox("hover_pressed", type, pressed_style)

static func _can_resize_window() -> bool:
	return not OS.has_feature("web") and not OS.has_feature("mobile") and DisplayServer.get_name() != "headless"

func _apply_window_size() -> void:
	if not _can_resize_window():
		return
	var window := get_window()
	if window_size == Vector2i.ZERO:
		window.mode = Window.MODE_MAXIMIZED
		return
	var screen := DisplayServer.screen_get_usable_rect(window.current_screen)
	window.mode = Window.MODE_WINDOWED
	# Leave room for the title bar and borders, even on a smaller monitor.
	var available := screen.size - (window.get_size_with_decorations() - window.size)
	window.size = window_size.min(available)
	window.move_to_center()

func _set_textbox_color(color: Color) -> void:
	textbox_style.bg_color = color
	var light := color.get_luminance() > LIGHT_BACKGROUND
	hover_style.bg_color = color.darkened(HOVER_CONTRAST) if light else color.lightened(HOVER_CONTRAST)
	pressed_style.bg_color = color.darkened(PRESSED_CONTRAST) if light else color.lightened(PRESSED_CONTRAST)

func _set_font_color(color: Color) -> void:
	font_color = color
	for type in ["Button", "OptionButton"]:
		for state in ["font_color", "font_hover_color", "font_pressed_color",
			"font_hover_pressed_color", "font_focus_color"]:
			button_theme.set_color(state, type, font_color)
		button_theme.set_color("font_disabled_color", type, Color(font_color, DISABLED_ALPHA))

func _select_font(path: String) -> void:
	reader_font = load_reader_font(path)
	font_path = path if reader_font else defaults.font
	if not reader_font:
		reader_font = default_font

static func load_font_file(path: String) -> Font:
	if path.is_empty():
		return ThemeDB.fallback_font
	var font: FontFile
	if path.begins_with("res://") and ResourceLoader.exists(path):
		font = load(path) as FontFile
	else:
		font = FontFile.new()
		if font.load_dynamic_font(path) != OK:
			return null
	return font if font and font.get_face_count() > 0 else null

func load_reader_font(path: String) -> Font:
	if path == defaults.font:
		return default_font
	var font := load_font_file(path)
	if not font or font == default_font:
		return font
	# Use the configured default for glyphs missing from the selected font.
	var variation := FontVariation.new()
	variation.base_font = font
	variation.fallbacks = [default_font]
	return variation

func apply_font(label: Label) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", font_color)
	label.add_theme_font_override("font", reader_font)
