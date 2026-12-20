class_name Settings
extends Node

signal background_changed(filename: String)
signal speech_changed

const Menu = preload("settings/menu.gd")
const Preferences = preload("settings/preferences.gd")
const DEFAULT_DIRS := Constants.DEFAULT_DIRS
const DEFAULT_WINDOW := Constants.DEFAULT_WINDOW
const CONFIG_PATH := Constants.CONFIG_PATH
const INK := Constants.INK
const DEFAULT_KEYS := {
	"left": KEY_LEFT, "right": KEY_RIGHT, "next": KEY_SPACE, "next_alt": KEY_ENTER,
	"back": KEY_BACKSPACE, "hide": KEY_H, "auto": KEY_A, "voice": KEY_V,
	"replay": KEY_R, "chapters": KEY_C, "saves": KEY_S, "settings": KEY_O,
	"library": KEY_ESCAPE,
}
const TAP_MODES := ["Reading direction", "Back on left", "Back on right", "Always advance"]
enum TapMode { DIRECTION, LEFT, RIGHT, ADVANCE }

var shortcuts := DEFAULT_KEYS.duplicate()
var tap_mode := TapMode.DIRECTION
var backgrounds := PackedStringArray()
var background := "":
	set(value):
		if background != value:
			background = value
			background_changed.emit(value)

var fonts := PackedStringArray()
var tracks := PackedStringArray()
var music := AudioStreamPlayer.new()
var music_track := ""
var music_volume: int
var voice_volume: int
var tts_enabled: bool:
	set(value):
		if tts_enabled != value:
			tts_enabled = value
			speech_changed.emit()
var tts_voice: String:
	set(value):
		if tts_voice != value:
			tts_voice = value
			speech_changed.emit()
var tts_furigana: bool
var show_furigana: bool
var windows_speech := preload("windows_speech.gd").new()
var font_path := ""
var default_font: Font
var font_size: int
var font_color: Color
var auto_copy: bool
var autoplay: bool
var characters_per_hour: int
var show_progress: bool
var separate_images: bool
var blur_images: bool
var nvl_mode: bool
var adv_fill: bool
var passage_spacing: String
var nvl_fill: bool
var nvl_step: int
var vertical_text: bool
var force_vertical: bool
var reader_font: Font
var preferences := ConfigFile.new()
var defaults: Dictionary
var directories := DEFAULT_DIRS.duplicate()
var window_size: Vector2i
var textbox_style: StyleBoxFlat
var button_theme := Theme.new()
var hover_style: StyleBoxFlat
var pressed_style: StyleBoxFlat

func _ready() -> void:
	add_child(windows_speech)
	# Keep playback independent of the page controls rebuilt on navigation.
	add_child(music)
	music.finished.connect(music.play)
	textbox_style = Helpers._style(INK)
	hover_style = Helpers._style(INK)
	pressed_style = Helpers._style(INK)
	for type in ["Button", "OptionButton"]:
		button_theme.set_stylebox("normal", type, textbox_style)
		button_theme.set_stylebox("hover", type, hover_style)
		button_theme.set_stylebox("pressed", type, pressed_style)
		button_theme.set_stylebox("hover_pressed", type, pressed_style)
	Preferences.load_defaults(self, true)
	var values := defaults.duplicate()
	if preferences.load(CONFIG_PATH) == OK:
		Preferences.merge(self, values, preferences)
		Preferences.load_controls(self)
	_apply_preferences(values)
	if preferences.has_section_key("display", "window_size") or window_size != DEFAULT_WINDOW:
		_apply_window_size()

func _apply_preferences(values: Dictionary) -> void:
	_apply_display(values)
	_apply_reading(values)
	_set_music_volume(values.music_volume)
	_play_music(values.music_track)

func _apply_display(values: Dictionary) -> void:
	background = values.background
	window_size = values.window_size
	default_font = load_font_file(defaults.font)
	if not default_font:
		default_font = ThemeDB.fallback_font
		defaults.font = ""
	_select_font(values.font)
	font_size = values.size
	_set_font_color(values.color)
	_set_textbox_color(values.textbox_color)

func _apply_reading(values: Dictionary) -> void:
	auto_copy = values.auto_copy
	autoplay = values.autoplay
	characters_per_hour = values.characters_per_hour
	show_progress = values.show_progress
	separate_images = values.separate_images
	blur_images = values.blur_images
	nvl_mode = values.nvl_mode
	adv_fill = values.adv_fill
	passage_spacing = values.passage_spacing
	nvl_fill = values.nvl_fill
	nvl_step = values.nvl_step
	vertical_text = values.vertical_text
	force_vertical = values.force_vertical
	voice_volume = values.voice_volume
	tts_enabled = values.tts_enabled
	tts_voice = values.tts_voice
	tts_furigana = values.tts_furigana
	show_furigana = values.show_furigana

func _set_music_volume(percent: int) -> void:
	music_volume = percent
	music.volume_linear = percent / 100.0

func _play_music(track: String) -> void:
	if track == music_track:
		return
	music.stop()
	music.stream = null
	music_track = ""
	if track.is_empty():
		return
	music.stream = BookConfig.audio(directories.music.path_join(track))
	if music.stream:
		music_track = track
		music.play()

func _restore_defaults() -> void:
	reset_controls()
	Preferences.load_defaults(self)
	_apply_preferences(defaults)
	_apply_window_size()
	_save_preferences()

func reset_controls() -> void:
	shortcuts = DEFAULT_KEYS.duplicate()
	tap_mode = TapMode.DIRECTION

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
	var light := color.get_luminance() > 0.25
	hover_style.bg_color = color.darkened(0.12) if light else color.lightened(0.12)
	pressed_style.bg_color = color.darkened(0.2) if light else color.lightened(0.2)

func _set_font_color(color: Color) -> void:
	font_color = color
	for type in ["Button", "OptionButton"]:
		for state in ["font_color", "font_hover_color", "font_pressed_color", 
			"font_hover_pressed_color", "font_focus_color"]:
			button_theme.set_color(state, type, font_color)
		button_theme.set_color("font_disabled_color", type, Color(font_color, 0.55))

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

static func speech_voices() -> Array:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		return []
	return DisplayServer.tts_get_voices()

static func _detect_language(sample: String) -> String:
	if RegEx.create_from_string("[\\x{3040}-\\x{30FF}]").search(sample):
		return "ja"
	if RegEx.create_from_string("[\\x{AC00}-\\x{D7AF}]").search(sample):
		return "ko"
	if RegEx.create_from_string("[\\x{4E00}-\\x{9FFF}]").search(sample):
		return "zh"
	return "en"

func speech_voice(passages: PackedStringArray) -> String:
	if not tts_enabled:
		return ""
	if OS.has_feature("windows") and tts_voice.begins_with("sapi:"):
		return tts_voice
	var voices := speech_voices()
	if voices.is_empty():
		return ""
	for voice in voices:
		if voice.id == tts_voice:
			return voice.id
	var language := _detect_language("\n".join(passages.slice(0, 50)))
	for voice in voices:
		if voice.language.begins_with(language):
			return voice.id
	return voices[0].id

func fill_enabled() -> bool:
	return nvl_fill if nvl_mode else adv_fill

func apply_font(label: Label) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", font_color)
	label.add_theme_font_override("font", reader_font)

func _save_preferences() -> void:
	Preferences.save(self)

func _settings(helpers: Helpers, return_to: Callable) -> void:
	helpers._clear()
	var menu := Menu.new()
	helpers.page.add_child(menu)
	menu.build(self, helpers, return_to)
