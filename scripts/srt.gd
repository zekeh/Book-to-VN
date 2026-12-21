class_name SRT
extends RefCounted

const END_TIME_GROUP := 5
const FRACTION_DIGITS := 3
const STAMP := "(\\d+):([0-5]\\d):([0-5]\\d)[,.](\\d{1,3})"
static var _timing := RegEx.create_from_string("^" + STAMP + "\\s*-->\\s*" + STAMP + "(?:\\s.*)?$")
static var _tags := RegEx.create_from_string("(?i)</?(?:b|i|u|font)(?:\\s[^>]*)?>")

static var passages := PackedStringArray()
static var starts := PackedInt64Array()
static var ends := PackedInt64Array()

static var chapter_starts := PackedInt32Array()
static var chapter_titles := PackedStringArray()

static var _chapter_time := RegEx.create_from_string("\\s+-\\s+\\d{1,2}:\\d{2}:\\d{2}\\s*$")

## Maps M4B chapter timestamps to the first subtitle cue at or after each marker.
## Markers live in the M4B rather than the SRT, so saves and configs keep passage numbers.
static func read_audio_chapters(audio_path: String) -> void:
	chapter_starts = PackedInt32Array()
	chapter_titles = PackedStringArray()
	if audio_path.is_empty() or not OS.has_feature("pc"):
		return
	var output: Array = []
	OS.execute("ffprobe", ["-v", "error", "-show_chapters", "-of", "json", audio_path], output, true)
	var parsed: Variant = JSON.parse_string(str(output[0] if output.size() else ""))
	if not parsed is Dictionary:
		return
	for chapter in parsed.get("chapters", []):
		var start_ms := int(float(str(chapter.get("start_time", "0"))) * Constants.MSEC_PER_SEC)
		var index := starts.bsearch(start_ms)
		if index >= starts.size() or (not chapter_starts.is_empty() and chapter_starts[-1] == index):
			continue
		var title := str(chapter.get("tags", {}).get("title", "")).strip_edges()
		chapter_starts.append(index)
		chapter_titles.append(_chapter_time.sub(title, "", true).strip_edges())

## Parses timed SRT cues, discarding invalid or empty entries and resetting prior state.
static func read_book(path: String) -> bool:
	chapter_starts = PackedInt32Array()
	chapter_titles = PackedStringArray()
	passages = PackedStringArray()
	starts = PackedInt64Array()
	ends = PackedInt64Array()
	var source := FileAccess.get_file_as_string(path).replace("\r\n", "\n").replace("\r", "\n")
	var lines := source.trim_prefix("\ufeff").split("\n")
	var i := 0
	while i < lines.size():
		var cue := _timing.search(lines[i].strip_edges())
		i += 1
		if not cue:
			continue
		var start := _milliseconds(cue, 1)
		var end := _milliseconds(cue, END_TIME_GROUP)
		var body := PackedStringArray()
		while i < lines.size() and not lines[i].strip_edges().is_empty():
			body.append(lines[i].strip_edges())
			i += 1
		var text := _tags.sub("\n".join(body), "", true).xml_unescape().strip_edges()
		if text.is_empty() or end <= start:
			continue
		passages.append(text)
		starts.append(start)
		ends.append(end)
	return not passages.is_empty()

## Converts one captured SRT timestamp into milliseconds.
static func _milliseconds(cue: RegExMatch, offset: int) -> int:
	var seconds := int(cue.get_string(offset)) * Constants.SECONDS_PER_HOUR
	seconds += int(cue.get_string(offset + 1)) * Constants.SECONDS_PER_MINUTE
	seconds += int(cue.get_string(offset + 2))
	var fraction := cue.get_string(offset + 3).rpad(FRACTION_DIGITS, "0")
	return seconds * Constants.MSEC_PER_SEC + int(fraction)

## Finds the M4B beside an SRT source when its base filename matches.
static func matching_audio(source: String) -> String:
	if source.is_empty() or not OS.has_feature("pc"):
		return ""
	var folder := source.get_base_dir()
	if not DirAccess.dir_exists_absolute(folder):
		return ""
	for file in DirAccess.get_files_at(folder):
		if file.get_extension().to_lower() == "m4b" and file.get_basename() == source.get_file().get_basename():
			var path := ProjectSettings.globalize_path(folder.path_join(file))
			if FileAccess.file_exists(path):
				return path
	return ""
