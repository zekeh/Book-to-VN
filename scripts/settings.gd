class_name Settings
extends "settings/presentation.gd"

signal background_changed(filename: String)
signal background_color_changed(color: Color)
signal speech_changed

const Menu = preload("settings/menu.gd")
const Preferences = preload("settings/preferences.gd")
const Speech = preload("settings/speech.gd")
const DEFAULT_DIRS := Constants.DEFAULT_DIRS
const DEFAULT_WINDOW := Constants.DEFAULT_WINDOW
const CONFIG_PATH := Constants.CONFIG_PATH
const DEFAULT_KEYS := {
	"left": KEY_LEFT, "right": KEY_RIGHT, "next": KEY_SPACE, "next_alt": KEY_ENTER,
	"back": KEY_BACKSPACE, "hide": KEY_H, "auto": KEY_A, "voice": KEY_V,
	"replay": KEY_R, "chapters": KEY_C, "saves": KEY_S, "settings": KEY_O,
	"library": KEY_ESCAPE,
}
const DEFAULT_PAD_BUTTONS := {
	"left": JOY_BUTTON_DPAD_LEFT, "right": JOY_BUTTON_DPAD_RIGHT,
	"next": JOY_BUTTON_A, "next_alt": JOY_BUTTON_DPAD_DOWN,
	"back": JOY_BUTTON_B, "hide": JOY_BUTTON_X, "auto": JOY_BUTTON_Y,
	"voice": JOY_BUTTON_RIGHT_SHOULDER, "replay": JOY_BUTTON_LEFT_SHOULDER,
	"chapters": JOY_BUTTON_DPAD_UP, "saves": JOY_BUTTON_LEFT_STICK,
	"settings": JOY_BUTTON_START, "library": JOY_BUTTON_BACK,
}
const TAP_MODES := ["Reading direction", "Back on left", "Back on right", "Always advance"]
const FURIGANA_MODES := ["never", "always", "hover", "click"]
enum TapMode { DIRECTION, LEFT, RIGHT, ADVANCE }

var shortcuts := DEFAULT_KEYS.duplicate()
var pad_shortcuts := DEFAULT_PAD_BUTTONS.duplicate()
var tap_mode := TapMode.DIRECTION
var backgrounds := PackedStringArray()
var background_color := RenderingServer.get_default_clear_color()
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
var furigana_mode: String
var windows_speech := preload("windows_speech.gd").new()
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
var preferences := ConfigFile.new()
var directories := DEFAULT_DIRS.duplicate()
var home_dir := ""

## Loads preferences, discovers assets, initializes speech/music, and applies the initial theme.
func _ready() -> void:
	add_child(windows_speech)
	# Keep playback independent of the page controls rebuilt on navigation.
	add_child(music)
	music.finished.connect(music.play)
	_setup_theme()
	preferences.load(CONFIG_PATH)
	home_dir = preferences.get_value("setup", "home", "")
	Preferences.load_defaults(self)
	var values := defaults.duplicate()
	Preferences.merge(self, values, preferences)
	Preferences.load_controls(self)
	_apply_preferences(values)
	if preferences.has_section_key("display", "window_size") or window_size != DEFAULT_WINDOW:
		_apply_window_size()

## Applies display, reading, and volume values after preferences are loaded.
func _apply_preferences(values: Dictionary) -> void:
	_apply_display(values)
	_apply_reading(values)
	_set_music_volume(values.music_volume)
	_play_music(values.music_track)

## Applies background, font, color, textbox, and window preferences.
func _apply_display(values: Dictionary) -> void:
	background = values.background
	background_color = values.background_color
	background_color_changed.emit(background_color)
	window_size = values.window_size
	default_font = load_font_file(defaults.font)
	if not default_font:
		default_font = ThemeDB.fallback_font
		defaults.font = ""
	_select_font(values.font)
	font_size = values.size
	_set_font_color(values.color)
	_set_textbox_color(values.textbox_color)

## Copies validated reading, narration, and furigana preferences into live settings.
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
	voice_volume = values.voice_volume
	tts_enabled = values.tts_enabled
	tts_voice = values.tts_voice
	tts_furigana = values.tts_furigana
	furigana_mode = values.furigana_mode

## Sets the global music level from a zero-to-100 percentage.
func _set_music_volume(percent: int) -> void:
	music_volume = percent
	music.volume_linear = percent / float(Constants.VOLUME_MAX)

## Starts a new global track or stops the current one without restarting unchanged music.
func _play_music(track: String) -> void:
	if track == music_track:
		return
	music.stop()
	music.stream = null
	music_track = ""
	if track.is_empty():
		return
	music.stream = BookConfig.Assets.audio(directories.music.path_join(track))
	if music.stream:
		music_track = track
		music.play()

## Resets controls and reader preferences while preserving books, saves, and home setup.
func _restore_defaults() -> void:
	reset_controls()
	if preferences.has_section("directories"):
		preferences.erase_section("directories")
	Preferences.refresh_folders(self)
	_apply_preferences(defaults)
	_apply_window_size()
	_save_preferences()

## Restores the default keyboard shortcuts, controller buttons, and tap behavior.
func reset_controls() -> void:
	shortcuts = DEFAULT_KEYS.duplicate()
	pad_shortcuts = DEFAULT_PAD_BUTTONS.duplicate()
	tap_mode = TapMode.DIRECTION

## Returns a concise, layout-independent name for one controller button.
static func pad_button_name(button: int) -> String:
	match button:
		JOY_BUTTON_INVALID:
			return "Unassigned"
		JOY_BUTTON_A:
			return "A / Cross"
		JOY_BUTTON_B:
			return "B / Circle"
		JOY_BUTTON_X:
			return "X / Square"
		JOY_BUTTON_Y:
			return "Y / Triangle"
		JOY_BUTTON_BACK:
			return "Back / Select"
		JOY_BUTTON_GUIDE:
			return "Guide"
		JOY_BUTTON_START:
			return "Start / Menu"
		JOY_BUTTON_LEFT_STICK:
			return "Left stick"
		JOY_BUTTON_RIGHT_STICK:
			return "Right stick"
		JOY_BUTTON_LEFT_SHOULDER:
			return "Left shoulder"
		JOY_BUTTON_RIGHT_SHOULDER:
			return "Right shoulder"
		JOY_BUTTON_DPAD_UP:
			return "D-pad up"
		JOY_BUTTON_DPAD_DOWN:
			return "D-pad down"
		JOY_BUTTON_DPAD_LEFT:
			return "D-pad left"
		JOY_BUTTON_DPAD_RIGHT:
			return "D-pad right"
		JOY_BUTTON_TOUCHPAD:
			return "Touchpad"
		_:
			return "Button %d" % button

## Returns voices exposed by the platform text-to-speech backend.
static func speech_voices() -> Array:
	return Speech.voices()

## Chooses the selected or best language-matched voice for a book.
func speech_voice(passages: PackedStringArray) -> String:
	return Speech.choose(tts_enabled, tts_voice, passages)

## Reports whether ruby annotations should be extracted and rendered.
func furigana_enabled() -> bool:
	return furigana_mode != "never"

## Reports whether furigana is hidden until its base text is hovered.
func furigana_hover() -> bool:
	return furigana_mode == "hover"

## Reports whether furigana is hidden until its base text is clicked or tapped.
func furigana_click() -> bool:
	return furigana_mode == "click"

## Reports whether furigana uses either interactive reveal mode.
func furigana_reveal() -> bool:
	return furigana_hover() or furigana_click()

## Returns whether the active ADV or NVL mode fills pages by measurement.
func fill_enabled() -> bool:
	return nvl_fill if nvl_mode else adv_fill

## Persists the current reader and control preferences.
func _save_preferences() -> void:
	Preferences.save(self)

## Opens the settings menu and supplies the callback used to return.
func _settings(return_to: Callable) -> void:
	Main.reader._clear()
	var menu := Menu.new()
	Main.page.add_child(menu)
	menu.build(self, return_to)
