class_name BookConfig
extends Constants

const COLORS := ["text_color", "font_color", "textbox_color", "speaker_color", "chapter_color", "outline_color"]
const NUMBER_RANGES := {
	"font_size": [MIN_SIZE, MAX_SIZE],
	"outline_size": [0, OUTLINE_MAX],
	"voice_volume": [0, VOLUME_MAX],
}
const OUTLINE_MAX := 12
const VOLUME_MAX := 100
const COLOR_LENGTHS := [7, 9]
const BLOCK_FIELDS = ["speaker", "portrait", "image", "background", "music", "voice"]
const FIELD_DIRS := {"background": "backgrounds", "music": "music", "font": "fonts"}

var lines: Dictionary[int, Dictionary] = {}
var scene_starts := PackedInt32Array()
var problems: PackedStringArray = []
var has_voice := false
var book_style := {}
var furigana_book := {}
var furigana_lines: Dictionary[int, Dictionary] = {}
var fonts: Dictionary[String, Font] = {}

static func _settings() -> Node:
	# The settings autoload is unavailable in --script contexts.
	var loop := Engine.get_main_loop() as SceneTree
	return loop.root.get_node_or_null("settings") if loop else null

func _font(value: Variant, folder: String) -> Font:
	if not value is String or value.get_extension().to_lower() not in FONT_TYPES:
		return null
	var path := _resolve(value, folder, "font")
	if path.is_empty():
		return null
	if not fonts.has(path):
		var s := _settings()
		fonts[path] = s.load_reader_font(path) if s else null
	return fonts[path]

func style_for(index: int) -> Dictionary:
	var style := book_style.merged(lines.get(index, {}), true)
	# An invalid override clears an inherited font without freezing the reader preference.
	if style.get("font") == null:
		style.erase("font")
	return style

func furigana_for(index: int) -> Dictionary:
	if furigana_book.is_empty():
		return furigana_lines.get(index, {})
	return furigana_book.merged(furigana_lines.get(index, {}), true)

func apply_furigana(index: int, passages: PackedStringArray, ruby_pages: Dictionary) -> Array:
	# Config readings fill gaps only; spans the book already annotated win.
	var spans: Array = ruby_pages.get(index, []).duplicate()
	var map := furigana_for(index)
	if map.is_empty():
		return spans
	var keys := map.keys()
	keys.sort_custom(func(a, b): return a.length() > b.length())
	var text := passages[index]
	for key in keys:
		var pos := 0
		while true:
			var found := text.find(key, pos)
			if found < 0:
				break
			pos = found + key.length()
			if not _covered(spans, found, found + key.length()):
				spans.append({"start": found, "end": found + key.length(), "reading": map[key]})
	if spans.size() != ruby_pages.get(index, []).size():
		spans.sort_custom(func(a, b): return a.start < b.start)
		ruby_pages[index] = spans
	return ruby_pages.get(index, [])

static func _covered(spans: Array, start: int, end: int) -> bool:
	for span in spans:
		if start < span.end and end > span.start:
			return true
	return false

func _read_furigana(value: Variant, where: String) -> Dictionary:
	if not value is Dictionary:
		problems.append("%s: furigana must be an object." % where)
		return {}
	var map := {}
	for base in value:
		var reading: Variant = value[base]
		if not base is String or _blank(base) or not reading is String or _blank(reading):
			problems.append("%s: furigana entries need text and a reading." % where)
			continue
		map[base] = reading
	return map

func _read_style(entry: Dictionary, patch: Dictionary, folder: String, where: String) -> void:
	for field in entry:
		var value: Variant = entry[field]
		if _blank(value):
			continue
		if field == "font":
			var font := _font(value, folder)
			if font == null:
				problems.append("%s: missing or unsupported font: %s" % [where, value])
			else:
				patch.font = font
		elif field in COLORS:
			_read_color(field, value, patch, where)
		elif field in NUMBER_RANGES:
			_read_number(field, value, patch, where)

func _read_color(field: String, value: Variant, patch: Dictionary, where: String) -> void:
	var valid_color: bool = value is String and value.begins_with("#") \
		and value.length() in COLOR_LENGTHS and Color.html_is_valid(value)
	if not valid_color:
		problems.append("%s: %s must be #RRGGBB or #RRGGBBAA." % [where, field])
		return
	patch["text_color" if field == "font_color" else field] = Color.html(value)

func _read_number(field: String, value: Variant, patch: Dictionary, where: String) -> void:
	var bounds: Array = NUMBER_RANGES[field]
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value != floorf(value) \
			or value < bounds[0] or value > bounds[1]:
		problems.append("%s: %s must be an integer from %d to %d." % [where, field, bounds[0], bounds[1]])
		return
	patch[field] = int(value)

static func storage_path(id: String) -> String:
	return "user://" + id + ".lines.cfg"

func read_config(id: String, count: int) -> String:
	var path := storage_path(id)
	if not FileAccess.file_exists(path):
		return ""
	var info := ConfigFile.new()
	if info.load(path) != OK:
		return "Unable to read saved configuration."
	return parse_layers(info, count)

func parse_layers(info: ConfigFile, count: int) -> String:
	# Each import keeps its own base folder for relative media paths.
	problems.clear()
	for section in info.get_sections():
		var error := parse(info.get_value(section, "json", ""), info.get_value(section, "folder", ""), count)
		if not error.is_empty():
			return error
	# Compare the final merged settings, not the individual JSON blocks.
	scene_starts.clear()
	var previous := {}
	for index in count:
		var current := style_for(index)
		if current != previous or current.has("voice") or current.has("image"):
			scene_starts.append(index)
		previous = current
	return ""

static func _blank(value: Variant) -> bool:
	return value == null or (value is String and value.strip_edges().is_empty())

func parse(text: String, folder: String, count: int) -> String:
	var json := JSON.new()
	if json.parse(text.trim_prefix("\ufeff")) != OK:
		return "JSON line %d: %s" % [json.get_error_line(), json.get_error_message()]
	if not json.data is Dictionary:
		return "Expected a JSON object."
	return _apply_json(json.data, folder, count)

func _apply_json(data: Dictionary, folder: String, count: int) -> String:
	var style := {}
	_read_style(data, style, folder, "Book")
	book_style.merge(style, true)
	if data.has("furigana"):
		furigana_book.merge(_read_furigana(data.furigana, "Book"), true)
	return _apply_lines(data, style, folder, count)

func _apply_lines(data: Dictionary, style: Dictionary, folder: String, count: int) -> String:
	var entries: Variant = data.get("lines", {})
	var bad_type := not (entries is Dictionary or entries is Array)
	var empty_book := style.is_empty() and furigana_book.is_empty()
	if bad_type:
		if empty_book:
			return '"lines" must be an object or an array of blocks.'
		problems.append('"lines" must be an object or an array of blocks.')
		return ""
	if empty_book and entries.is_empty():
		return 'Specify a book style or nonempty "lines".'
	_apply_entries(entries, folder, count)
	return ""

func _apply_entries(entries: Variant, folder: String, count: int) -> void:
	if entries is Dictionary:
		for key in entries:
			_apply_block(key, entries[key], folder, count)
		return
	for block in entries:
		if not block is Dictionary or not block.has("line"):
			problems.append('Every block in "lines" needs a "line" number or range.')
			continue
		var key: Variant = block.line
		block.erase("line")
		if key is float and key == floorf(key):
			key = int(key)
		_apply_block(str(key), block, folder, count)

func _apply_block(key: String, entry: Variant, folder: String, count: int) -> void:
	var bounds := _parse_line_range(key, count)
	if bounds.is_empty():
		return
	if not entry is Dictionary:
		problems.append("Line %s must be an object." % key)
		return
	var patch := {}
	_read_style(entry, patch, folder, "Line %s" % key)
	for field in entry:
		if _styled_field(field):
			continue
		if field == "furigana":
			_apply_furigana_block(key, entry[field], bounds[0], bounds[1])
			continue
		_apply_field(key, field, entry[field], patch, folder)
	if patch.is_empty():
		return
	has_voice = has_voice or patch.has("voice")
	for index in range(bounds[0] - 1, bounds[1]):
		if not lines.has(index):
			lines[index] = {}
		lines[index].merge(patch, true)

# Parses a "line" key ("5" or "3-8") into a validated 1-based [first, last] pair.
func _parse_line_range(key: String, count: int) -> Array:
	var bounds := key.split("-")
	var first := bounds[0].strip_edges()
	var last := bounds[-1].strip_edges()
	if bounds.size() > 2 or not first.is_valid_int() or not last.is_valid_int() \
			or int(first) < 1 or int(last) < int(first) or int(last) > count:
		problems.append("Invalid line or range '%s'. Use ascending numbers from 1 to %d." % [key, count])
		return []
	return [int(first), int(last)]

static func _styled_field(field: String) -> bool:
	return field == "font" or field in COLORS or field in NUMBER_RANGES

func _apply_furigana_block(key: String, value: Variant, first: int, last: int) -> void:
	var furigana_patch := _read_furigana(value, "Line %s" % key)
	if furigana_patch.is_empty():
		return
	for index in range(first - 1, last):
		if not furigana_lines.has(index):
			furigana_lines[index] = {}
		furigana_lines[index].merge(furigana_patch, true)

func _apply_field(key: String, field: String, value: Variant, patch: Dictionary,
		folder: String) -> void:
	if field not in BLOCK_FIELDS:
		problems.append("Line %s: unknown field '%s'." % [key, field])
		return
	if _blank(value):
		return
	if not value is String:
		problems.append("Line %s: %s must be a string." % [key, field])
		return
	if field == "speaker":
		patch[field] = value
		return
	var types := AUDIO_TYPES if field in ["music", "voice"] else IMAGE_TYPES
	var path := _resolve(value, folder, field)
	if path.is_empty() or path.get_extension().to_lower() not in types:
		problems.append("Line %s: missing or unsupported %s: %s" % [key, field, value])
	else:
		patch[field] = path

static func _resolve(value: String, folder: String, field: String) -> String:
	var relative := _relative(value)
	if relative.is_empty():
		return ""
	if not folder.is_empty() and not value.begins_with("res://"):
		var local := folder.path_join(relative)
		if FileAccess.file_exists(local):
			return local
	var bundled := _bundled(value, relative, field)
	return bundled if _exists(bundled) else ""

static func _bundled(value: String, relative: String, field: String) -> String:
	var bundled := "res://" + relative
	if value.begins_with("res://") or relative != relative.get_file():
		return bundled
	var key: String = FIELD_DIRS.get(field, "")
	if key.is_empty():
		return bundled
	var found := _named_dir(key, relative)
	return found if not found.is_empty() else DEFAULT_DIRS[key].path_join(relative)

static func _relative(value: String) -> String:
	var relative := value.trim_prefix("res://").replace("\\", "/")
	if relative.is_absolute_path() or ":" in relative or ".." in relative.split("/"):
		return ""
	return relative

static func _exists(path: String) -> bool:
	return ResourceLoader.exists(path) or FileAccess.file_exists(path)

static func _named_dir(key: String, relative: String) -> String:
	var s := _settings()
	var dir: String = s.directories[key] if s else DEFAULT_DIRS[key]
	var path := dir.path_join(relative)
	if path.begins_with("res://"):
		# GIFs and other runtime-decoded files have no import entry.
		if _exists(path):
			return path
	elif FileAccess.file_exists(path):
		return path
	return ""

static func static_texture(path: String) -> Texture2D:
	if path.begins_with("res://"):
		return load(path) as Texture2D
	var image := Image.load_from_file(path)
	return ImageTexture.create_from_image(image) if image and not image.is_empty() else null

static func audio(path: String) -> AudioStream:
	if path.begins_with("res://"):
		return load(path) as AudioStream
	match path.get_extension().to_lower():
		"mp3":
			return AudioStreamMP3.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"wav":
			return AudioStreamWAV.load_from_file(path)
	return null
