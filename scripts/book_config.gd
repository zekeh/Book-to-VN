class_name BookConfig
extends Constants

const Assets = preload("book_assets.gd")
const Paths = preload("book_config_paths.gd")
const COLORS := ["text_color", "font_color", "textbox_color", "speaker_color", "chapter_color", "outline_color"]
const NUMBER_RANGES := {
	"font_size": [MIN_SIZE, MAX_SIZE],
	"outline_size": [0, OUTLINE_MAX],
	"voice_volume": [0, VOLUME_MAX],
}
const OUTLINE_MAX := 12
const COLOR_LENGTHS := [7, 9]
const BLOCK_FIELDS = ["speaker", "portrait", "image", "background", "music", "voice"]
const MASTER_SECTION := "master_config"

var lines: Dictionary[int, Dictionary] = {}
var scene_starts := PackedInt32Array()
var problems: PackedStringArray = []
var has_voice := false
var book_style := {}
var furigana_book := {}
var furigana_lines: Dictionary[int, Dictionary] = {}
var fonts: Dictionary[String, Font] = {}

## Resolves a configured font relative to its JSON file and caches the loaded Font.
func _font(value: Variant, folder: String) -> Font:
	if not value is String or value.get_extension().to_lower() not in FONT_TYPES:
		return null
	var path := Assets._resolve(value, folder, "font")
	if path.is_empty():
		return null
	if not fonts.has(path):
		var options := Assets._settings()
		fonts[path] = options.load_reader_font(path) if options else null
	return fonts[path]

## Returns book and passage styles merged, with invalid font overrides removed.
func style_for(index: int) -> Dictionary:
	var style := book_style.merged(lines.get(index, {}), true)
	# An invalid override clears an inherited font without freezing the reader preference.
	if style.get("font") == null:
		style.erase("font")
	return style

## Returns book-wide and passage-specific reading overrides merged.
func furigana_for(index: int) -> Dictionary:
	if furigana_book.is_empty():
		return furigana_lines.get(index, {})
	return furigana_book.merged(furigana_lines.get(index, {}), true)

## Adds configured readings only where the book does not already provide ruby.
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

## Reports whether a character range overlaps an existing ruby span.
static func _covered(spans: Array, start: int, end: int) -> bool:
	for span in spans:
		if start < span.end and end > span.start:
			return true
	return false

## Validates an object of source-text to reading pairs.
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

## Validates and applies supported font, color, and numeric style fields.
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

## Converts a color field to Color and reports malformed values.
func _read_color(field: String, value: Variant, patch: Dictionary, where: String) -> void:
	var valid_color: bool = value is String and value.begins_with("#") \
		and value.length() in COLOR_LENGTHS and Color.html_is_valid(value)
	if not valid_color:
		problems.append("%s: %s must be #RRGGBB or #RRGGBBAA." % [where, field])
		return
	patch["text_color" if field == "font_color" else field] = Color.html(value)

## Validates an integer style field against its allowed range.
func _read_number(field: String, value: Variant, patch: Dictionary, where: String) -> void:
	var bounds: Array = NUMBER_RANGES[field]
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value != floorf(value) \
			or value < bounds[0] or value > bounds[1]:
		problems.append("%s: %s must be an integer from %d to %d." % [where, field, bounds[0], bounds[1]])
		return
	patch[field] = int(value)

## Loads master defaults first, then individual layers in their saved order.
func read_config(id: String, count: int) -> String:
	var info := ConfigFile.new()
	var master := Paths.master_path()
	if FileAccess.file_exists(master):
		info.set_value(MASTER_SECTION, "json", FileAccess.get_file_as_string(master))
		info.set_value(MASTER_SECTION, "folder", master.get_base_dir())
	var path := Paths.storage_path(id)
	if FileAccess.file_exists(path):
		var saved := ConfigFile.new()
		if saved.load(path) != OK:
			return "Unable to read saved configuration."
		for section in saved.get_sections():
			info.set_value(section, "json", saved.get_value(section, "json", ""))
			info.set_value(section, "folder", saved.get_value(section, "folder", ""))
	if info.get_sections().is_empty():
		return ""
	return parse_layers(info, count)

## Parses JSON layers in order and computes scene boundaries from the merged result.
func parse_layers(info: ConfigFile, count: int) -> String:
	# Each import keeps its own base folder for relative media paths.
	problems.clear()
	for section in info.get_sections():
		var error := parse(info.get_value(section, "json", ""), info.get_value(section, "folder", ""), count)
		if not error.is_empty():
			return ("Master config: " if section == MASTER_SECTION else "") + error
	# Compare the final merged settings, not the individual JSON blocks.
	scene_starts.clear()
	var previous := {}
	for index in count:
		var current := style_for(index)
		if current != previous or current.has("voice") or current.has("image"):
			scene_starts.append(index)
		previous = current
	return ""

## Reports values that intentionally leave an inherited setting unchanged.
static func _blank(value: Variant) -> bool:
	return value == null or (value is String and value.strip_edges().is_empty())

## Parses one UTF-8 JSON document and applies it to the accumulated configuration.
func parse(text: String, folder: String, count: int) -> String:
	var json := JSON.new()
	if json.parse(text.trim_prefix("\ufeff")) != OK:
		return "JSON line %d: %s" % [json.get_error_line(), json.get_error_message()]
	if not json.data is Dictionary:
		return "Expected a JSON object."
	return _apply_json(json.data, folder, count)

## Applies book-wide style and furigana before applying passage blocks.
func _apply_json(data: Dictionary, folder: String, count: int) -> String:
	var style := {}
	_read_style(data, style, folder, "Book")
	book_style.merge(style, true)
	if data.has("furigana"):
		furigana_book.merge(_read_furigana(data.furigana, "Book"), true)
	return _apply_lines(data, style, folder, count)

## Validates the lines container while allowing style-only configurations.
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

## Applies either object-form ranges or ordered list-form blocks.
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

## Validates and merges one passage or inclusive range into the configuration.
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

## Converts a "line" key ("5" or "3-8") into validated one-based inclusive bounds.
func _parse_line_range(key: String, count: int) -> Array:
	var bounds := key.split("-")
	var first := bounds[0].strip_edges()
	var last := bounds[-1].strip_edges()
	if bounds.size() > 2 or not first.is_valid_int() or not last.is_valid_int() \
			or int(first) < 1 or int(last) < int(first) or int(last) > count:
		problems.append("Invalid line or range '%s'. Use ascending numbers from 1 to %d." % [key, count])
		return []
	return [int(first), int(last)]

## Reports fields handled by the shared style parser rather than media parsing.
static func _styled_field(field: String) -> bool:
	return field == "font" or field in COLORS or field in NUMBER_RANGES

## Merges one reading map into every passage in a range.
func _apply_furigana_block(key: String, value: Variant, first: int, last: int) -> void:
	var furigana_patch := _read_furigana(value, "Line %s" % key)
	if furigana_patch.is_empty():
		return
	for index in range(first - 1, last):
		if not furigana_lines.has(index):
			furigana_lines[index] = {}
		furigana_lines[index].merge(furigana_patch, true)

## Validates and resolves a speaker, portrait, image, background, music, or voice field.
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
	var path := Assets._resolve(value, folder, field)
	if path.is_empty() or path.get_extension().to_lower() not in types:
		problems.append("Line %s: missing or unsupported %s: %s" % [key, field, value])
	else:
		patch[field] = path
