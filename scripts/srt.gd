class_name SRT
extends RefCounted

static var passages := PackedStringArray()
static var starts := PackedInt64Array()
static var ends := PackedInt64Array()

static var chapter_starts := PackedInt32Array()
static var chapter_titles := PackedStringArray()

static var _chapter_time := RegEx.create_from_string("\\s+-\\s+\\d{1,2}:\\d{2}:\\d{2}\\s*$")

# Audiobook chapter markers live in the M4B, not the SRT. Map each marker's
# timestamp onto the first cue at or after it so saves and configs keep
# using passage numbers.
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
		var start_ms := int(float(str(chapter.get("start_time", "0"))) * 1000.0)
		var index := starts.bsearch(start_ms)
		if index >= starts.size() or (not chapter_starts.is_empty() and chapter_starts[-1] == index):
			continue
		var title := str(chapter.get("tags", {}).get("title", "")).strip_edges()
		chapter_starts.append(index)
		chapter_titles.append(_chapter_time.sub(title, "", true).strip_edges())

static func read_book(path: String) -> bool:
	passages = PackedStringArray()
	starts = PackedInt64Array()
	ends = PackedInt64Array()
	var source := FileAccess.get_file_as_string(path).replace("\r\n", "\n").replace("\r", "\n")
	var stamp := "(\\d+):([0-5]\\d):([0-5]\\d)[,.](\\d{1,3})"
	var timing := RegEx.create_from_string("^" + stamp + "\\s*-->\\s*" + stamp + "(?:\\s.*)?$")
	var tags := RegEx.create_from_string("(?i)</?(?:b|i|u|font)(?:\\s[^>]*)?>")
	var lines := source.trim_prefix("\ufeff").split("\n")
	var i := 0
	while i < lines.size():
		var cue := timing.search(lines[i].strip_edges())
		i += 1
		if not cue:
			continue
		var start := _milliseconds(cue, 1)
		var end := _milliseconds(cue, 5)
		var body := PackedStringArray()
		while i < lines.size() and not lines[i].strip_edges().is_empty():
			body.append(lines[i].strip_edges())
			i += 1
		var text := tags.sub("\n".join(body), "", true).xml_unescape().strip_edges()
		if text.is_empty() or end <= start:
			continue
		passages.append(text)
		starts.append(start)
		ends.append(end)
	return not passages.is_empty()

static func _milliseconds(cue: RegExMatch, offset: int) -> int:
	var seconds := int(cue.get_string(offset)) * 3600 + int(cue.get_string(offset + 1)) * 60
	return (seconds + int(cue.get_string(offset + 2))) * 1000 + int(cue.get_string(offset + 3).rpad(3, "0"))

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
