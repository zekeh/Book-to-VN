extends RefCounted

const RUBY_OPEN := "\uE000"
const RUBY_MID := "\uE001"
const RUBY_CLOSE := "\uE002"
const RUBY_CONTINUE := "\uE003"
const JA_CHUNK := 72
const JA_SENTENCE := 70
const EN_CHUNK := 220
const EN_SENTENCE := 218
const EN_MIN_CUT := 80
const GAIJI_ALT_MAX := 8

static var _gaiji := {}
static var _space := RegEx.create_from_string("\\s+")

static func _encode_ruby(events: Array) -> String:
	var result := ""
	var base := ""
	var reading := ""
	var reading_done := false
	for event in events:
		if event.type == "ignore":
			continue
		if event.type == "reading":
			reading += event.text
			reading_done = true
			continue
		if reading_done:
			result += _ruby_segment(base, reading, result.ends_with(RUBY_CLOSE))
			base = ""
			reading = ""
			reading_done = false
		base += event.text
	return result + _ruby_segment(base, reading, result.ends_with(RUBY_CLOSE))

static func _ruby_segment(base: String, reading: String, joined: bool) -> String:
	if base.is_empty():
		return ""
	if reading.is_empty():
		return base
	# Keep each rb/rt pair for wrapping, but remember which belong to one ruby element.
	return RUBY_OPEN + base + RUBY_MID + (RUBY_CONTINUE if joined else "") + reading + RUBY_CLOSE

static func _extract_ruby(raw: String) -> Dictionary:
	var text := ""
	var spans := []
	var pos := 0
	while pos < raw.length():
		var open := raw.find(RUBY_OPEN, pos)
		if open < 0:
			text += raw.substr(pos)
			break
		var mid := raw.find(RUBY_MID, open + 1)
		var close := raw.find(RUBY_CLOSE, mid + 1) if mid >= 0 else -1
		if close < 0:
			# Drop malformed internal markup rather than showing private-use glyphs.
			text += raw.substr(pos, open - pos) + raw.substr(open + 1)
			break
		text += raw.substr(pos, open - pos)
		var base := raw.substr(open + 1, mid - open - 1)
		var reading := raw.substr(mid + 1, close - mid - 1)
		var start := text.length()
		text += base
		if not base.is_empty() and not reading.is_empty():
			spans.append({"start": start, "end": start + base.length(),
				"reading": reading.trim_prefix(RUBY_CONTINUE), "joined": reading.begins_with(RUBY_CONTINUE)})
		pos = close + 1
	return {"text": text, "spans": spans}

static func _load_gaiji() -> void:
	# res://gaiji.json maps inline image (gaiji) filenames or sha256 hex to the
	# character they represent.
	_gaiji.clear()
	var path := "res://gaiji.json"
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		_gaiji = parsed

static func _img_src(xml: XMLParser, tag: String) -> String:
	var src := xml.get_named_attribute_value_safe("src" if tag == "img" else "xlink:href")
	if src.is_empty():
		src = xml.get_named_attribute_value_safe("href")
	return src.get_slice("#", 0).uri_decode()

static func _gaiji_char(archive: ZIPReader, zip_path: String, src: String, alt: String) -> String:
	if not alt.is_empty() and alt.length() <= GAIJI_ALT_MAX:
		return alt
	for key in [src, src.get_file(), zip_path.get_file()]:
		var mapped: String = _gaiji.get(key, "")
		if not mapped.is_empty():
			return mapped
	var data := archive.read_file(zip_path)
	if not data.is_empty():
		var hash_ctx := HashingContext.new()
		hash_ctx.start(HashingContext.HASH_SHA256)
		hash_ctx.update(data)
		var sha := hash_ctx.finish().hex_encode()
		var mapped: String = _gaiji.get(sha, _gaiji.get("sha256:" + sha, ""))
		if not mapped.is_empty():
			return mapped
		push_warning("Unmapped inline image (gaiji): %s sha256:%s -- add it to gaiji.json" % [src, sha])
	else:
		push_warning("Missing inline image (gaiji): %s" % zip_path)
	return "〓"

static func _split_text(text: String) -> PackedStringArray:
	var chunks := PackedStringArray()
	if text.contains("。"):
		while text.length() > JA_CHUNK:
			var end := text.rfind("。", JA_SENTENCE) + 1
			if end == 0:
				end = JA_SENTENCE + 1
			if text[end] == "」":
				end += 1
			chunks.append(text.left(end))
			text = text.substr(end).strip_edges()
	while text.length() > EN_CHUNK:
		var cut := text.rfind(". ", EN_SENTENCE) + 1
		if cut < EN_MIN_CUT:
			cut = text.rfind(" ", EN_CHUNK)
		if cut < 1:
			cut = EN_CHUNK
		chunks.append(text.left(cut))
		text = text.substr(cut).strip_edges()
	if not text.is_empty():
		chunks.append(text)
	return chunks

static func _spans_in(spans: Array, start: int, end: int) -> Array:
	var visible := []
	for span in spans:
		if span.start >= start and span.end <= end:
			visible.append({
				"start": span.start - start,
				"end": span.end - start,
				"reading": span.reading, "joined": span.joined and span.start > start,
			})
	return visible
