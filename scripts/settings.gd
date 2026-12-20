class_name Settings
extends "settings/presentation.gd"

signal background_changed(filename: String)
signal speech_changed

const Menu = preload("settings/menu.gd")
const Preferences = preload("settings/preferences.gd")
const DEFAULT_DIRS := Constants.DEFAULT_DIRS
const DEFAULT_WINDOW := Constants.DEFAULT_WINDOW
const CONFIG_PATH := Constants.CONFIG_PATH
const LANGUAGE_SAMPLE_SIZE := 50
const DEFAULT_KEYS := {
	"left": KEY_LEFT, "right": KEY_RIGHT, "next": KEY_SPACE, "next_alt": KEY_ENTER,
	"back": KEY_BACKSPACE, "hide": KEY_H, "auto": KEY_A, "voice": KEY_V,
	"replay": KEY_R, "chapters": KEY_C, "saves": KEY_S, "settings": KEY_O,
	"library": KEY_ESCAPE,
}
const TAP_MODES := ["Reading direction", "Back on left", "Back on right", "Always advance"]
enum TapMode { DIRECTION, LEFT, RIGHT, ADVANCE }

static var _ja := RegEx.create_from_string("[\\x{3040}-\\x{30FF}]")
static var _ko := RegEx.create_from_string("[\\x{AC00}-\\x{D7AF}]")
static var _zh := RegEx.create_from_string("[\\x{4E00}-\\x{9FFF}]")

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
var preferences := ConfigFile.new()
var directories := DEFAULT_DIRS.duplicate()

func _ready() -> void:
	add_child(windows_speech)
	# Keep playback independent of the page controls rebuilt on navigation.
	add_child(music)
	music.finished.connect(music.play)
	_setup_theme()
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
	music.volume_linear = percent / float(Constants.VOLUME_MAX)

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

func _restore_defaults() -> void:
	reset_controls()
	Preferences.load_defaults(self)
	_apply_preferences(defaults)
	_apply_window_size()
	_save_preferences()

func reset_controls() -> void:
	shortcuts = DEFAULT_KEYS.duplicate()
	tap_mode = TapMode.DIRECTION

static func speech_voices() -> Array:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		return []
	return DisplayServer.tts_get_voices()

static func _detect_language(sample: String) -> String:
	if _ja.search(sample):
		return "ja"
	if _ko.search(sample):
		return "ko"
	if _zh.search(sample):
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
	var language := _detect_language("\n".join(passages.slice(0, LANGUAGE_SAMPLE_SIZE)))
	for voice in voices:
		if voice.language.begins_with(language):
			return voice.id
	return voices[0].id

func fill_enabled() -> bool:
	return nvl_fill if nvl_mode else adv_fill

func _save_preferences() -> void:
	Preferences.save(self)

func _settings(return_to: Callable) -> void:
	Main.reader._clear()
	var menu := Menu.new()
	Main.page.add_child(menu)
	menu.build(self, return_to)
