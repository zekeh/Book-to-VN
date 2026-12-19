class_name EPUB
extends RefCounted

const BLOCKS = ["p", "div", "li", "br", "h1", "h2", "h3", "h4", "h5", "h6",
	"blockquote", "section", "article", "hr", "tr", "figure", "pre"]
const RUBY_OPEN := "\uE000"
const RUBY_MID := "\uE001"
const RUBY_CLOSE := "\uE002"

var title := ""
var passages := PackedStringArray()
var chapter_starts := PackedInt32Array()
var chapter_titles := PackedStringArray()
var contents_starts := PackedInt32Array()
var contents_ends := PackedInt32Array()
var chapter_end := 0
var image_pages: Dictionary[int, Array] = {}
var ruby_pages: Dictionary[int, Array] = {}
var _zip := ZIPReader.new()
var _nav_path := ""
var _ncx_path := ""
var _anchors := {}
var _links := {}
var _toc_blocks := {}
var _gaiji := {}
var _contents := RegEx.create_from_string("(?i)^(?:table of contents|contents|目[\\s　]*次)$")
var _numbered := RegEx.create_from_string("(?i)^(?:第[\\s　]*[0-9０-９一二三四五六七八九十百千〇零]+[\\s　]*章" \
	+ "|chapter\\s+[0-9ivxlcdm]+\\b)")
var _space := RegEx.create_from_string("\\s+")

func read_book(path: String) -> bool:
	if _zip.open(path) != OK:
		return false
	_load_gaiji()
	var package := _package_path()
	if not package.is_empty():
		var spine := _reading_order(package)
		var toc := _toc_entries()
		var sections := {}
		var named := {}
		for chapter in spine:
			var start := passages.size()
			_anchors.clear()
			_links.clear()
			_toc_blocks.clear()
			_read_chapter(chapter)
			if passages.size() == start:
				continue
			var targets := {}
			for fragment in toc.get(chapter, {}):
				var index: int = _anchors.get(fragment, start)
				if index < passages.size():
					targets[index] = toc[chapter][fragment]
			_find_contents(start, targets)
			var visible := start
			while _hidden(visible):
				visible = contents_ends[contents_starts.bsearch(visible, false) - 1]
			if visible >= passages.size():
				continue
			sections[visible] = "Chapter %d" % (sections.size() + 1)
			var numbered := false
			for index in targets:
				var label: String = targets[index]
				if _contents.search(label) or _hidden(index):
					continue
				named[index] = label
				if _numbered.search(label):
					numbered = true
			if numbered:
				chapter_end = passages.size()
			elif chapter_end == start and chapter_end > 0:
				# A chapter can continue in unlinked files. Stop at back matter,
				# including afterwords omitted from the navigation document.
				var heading := passages[start].strip_edges().to_lower()
				if not toc.has(chapter) and heading not in ["あとがき", "後書き", "afterword", "奥付", "colophon"]:
					chapter_end = passages.size()
		var titles := {}
		for index in named:
			if _numbered.search(named[index]):
				titles[index] = named[index]
		if titles.is_empty():
			titles = named if not named.is_empty() else sections
			chapter_end = passages.size()
		chapter_starts = PackedInt32Array(titles.keys())
		chapter_starts.sort()
		for index in chapter_starts:
			chapter_titles.append(titles[index])
	_zip.close()
	return not passages.is_empty() and not chapter_starts.is_empty()

func _hidden(index: int) -> bool:
	var pos := contents_starts.bsearch(index, false)
	return pos > 0 and index < contents_ends[pos - 1]

func _find_contents(start: int, targets: Dictionary) -> void:
	# Keep the original passage IDs for saves and JSON; skip only the printed list.
	var index := start
	while index < passages.size():
		if _toc_blocks.has(index):
			contents_starts.append(index)
			contents_ends.append(_toc_blocks[index])
			index = _toc_blocks[index]
			continue
		var heading := passages[index].strip_edges()
		var listed := targets.has(index) and _contents.search(targets[index]) != null
		if not listed and not _contents.search(heading):
			index += 1
			continue
		var end := index + 1
		while end < passages.size() and not targets.has(end):
			if not _links.has(end) and not _numbered.search(passages[end]):
				break
			end += 1
		if end > index + 1 or listed:
			contents_starts.append(index)
			contents_ends.append(end)
		index = end

func _package_path() -> String:
	var xml := XMLParser.new()
	if xml.open_buffer(_zip.read_file("META-INF/container.xml")) != OK:
		return ""
	while xml.read() == OK:
		if xml.get_node_type() == XMLParser.NODE_ELEMENT and _tag(xml) == "rootfile":
			return xml.get_named_attribute_value_safe("full-path")
	return ""

func _tag(xml: XMLParser) -> String:
	return xml.get_node_name().get_slice(":", xml.get_node_name().count(":")).to_lower()

func _reading_order(package: String) -> PackedStringArray:
	var xml := XMLParser.new()
	var manifest := {}
	var spine := PackedStringArray()
	var in_title := false
	if xml.open_buffer(_zip.read_file(package)) != OK:
		return spine
	while xml.read() == OK:
		match xml.get_node_type():
			XMLParser.NODE_ELEMENT:
				match _tag(xml):
					"title":
						in_title = title.is_empty()
					"item":
						var href := xml.get_named_attribute_value_safe("href").get_slice("#", 0)
						var id := xml.get_named_attribute_value_safe("id")
						manifest[id] = package.get_base_dir().path_join(href.uri_decode()).simplify_path()
						if "nav" in xml.get_named_attribute_value_safe("properties").split(" "):
							_nav_path = manifest[id]
						if xml.get_named_attribute_value_safe("media-type") == "application/x-dtbncx+xml":
							_ncx_path = manifest[id]
					"itemref":
						var id := xml.get_named_attribute_value_safe("idref")
						if manifest.has(id):
							spine.append(manifest[id])
			XMLParser.NODE_TEXT:
				if in_title:
					title += xml.get_node_data().strip_edges()
			XMLParser.NODE_ELEMENT_END:
				if _tag(xml) == "title":
					in_title = false
	return spine

func _toc_entries() -> Dictionary:
	var entries := {}
	var xml := XMLParser.new()
	var ncx := _nav_path.is_empty()
	var source := _ncx_path if ncx else _nav_path
	if source.is_empty() or xml.open_buffer(_zip.read_file(source)) != OK:
		return entries
	var in_toc := false
	var in_label := false
	var href := ""
	var label := ""
	while xml.read() == OK:
		match xml.get_node_type():
			XMLParser.NODE_ELEMENT:
				if ncx and _tag(xml) == "navmap":
					in_toc = true
				elif ncx and in_toc and _tag(xml) == "navlabel":
					in_label = true
					label = ""
				elif ncx and in_toc and _tag(xml) == "content":
					href = xml.get_named_attribute_value_safe("src")
				elif _tag(xml) == "nav":
					in_toc = "toc" in xml.get_named_attribute_value_safe("epub:type").split(" ")
				elif in_toc and _tag(xml) == "a":
					href = xml.get_named_attribute_value_safe("href")
					label = ""
			XMLParser.NODE_TEXT:
				if in_label or href:
					label += xml.get_node_data()
			XMLParser.NODE_ELEMENT_END:
				if _tag(xml) in ["nav", "navmap"] and in_toc:
					break
				if _tag(xml) == "navlabel":
					in_label = false
		if href and (ncx or (xml.get_node_type() == XMLParser.NODE_ELEMENT_END and _tag(xml) == "a")):
			var file := href.get_slice("#", 0).uri_decode()
			var path := source if file.is_empty() else source.get_base_dir().path_join(file).simplify_path()
			if not entries.has(path):
				entries[path] = {}
			entries[path][href.get_slice("#", 1).uri_decode()] = _space.sub(label, " ", true).strip_edges()
			href = ""
	return entries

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
			result += _ruby_segment(base, reading)
			base = ""
			reading = ""
			reading_done = false
		base += event.text
	return result + _ruby_segment(base, reading)

static func _ruby_segment(base: String, reading: String) -> String:
	if base.is_empty():
		return ""
	if reading.is_empty():
		return base
	return RUBY_OPEN + base + RUBY_MID + reading + RUBY_CLOSE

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
			spans.append({"start": start, "end": start + base.length(), "reading": reading})
		pos = close + 1
	return {"text": text, "spans": spans}

func _load_gaiji() -> void:
	# res://gaiji.json maps inline image (gaiji) filenames or sha256 hex to the
	# character they represent.
	_gaiji.clear()
	var path := "res://gaiji.json"
	if not FileAccess.file_exists(path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		_gaiji = parsed

static func _img_src(xml: XMLParser, tag: String) -> String:
	var src := xml.get_named_attribute_value_safe("src" if tag == "img" else "xlink:href")
	if src.is_empty():
		src = xml.get_named_attribute_value_safe("href")
	return src.get_slice("#", 0).uri_decode()

func _gaiji_char(zip_path: String, src: String, alt: String) -> String:
	if not alt.is_empty() and alt.length() <= 8:
		return alt
	for key in [src, src.get_file(), zip_path.get_file()]:
		var mapped: String = _gaiji.get(key, "")
		if not mapped.is_empty():
			return mapped
	var data := _zip.read_file(zip_path)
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

func _read_chapter(path: String) -> void:
	var xml := XMLParser.new()
	if xml.open_buffer(_zip.read_file(path)) != OK:
		return
	var body := false
	var skip := ""
	var text := ""
	var ruby_events := []
	var ruby_depth := 0
	var ruby_role := "base"
	var toc_start := -1
	var toc_depth := 0
	while xml.read() == OK:
		var kind := xml.get_node_type()
		if kind == XMLParser.NODE_TEXT and body and skip.is_empty():
			var data := xml.get_node_data()
			if ruby_depth == 0:
				text += data
			elif not data.strip_edges().is_empty():
				ruby_events.append({"type": ruby_role, "text": data.strip_edges()})
		elif kind == XMLParser.NODE_ELEMENT or kind == XMLParser.NODE_ELEMENT_END:
			var tag := _tag(xml)
			if tag == "body":
				body = kind == XMLParser.NODE_ELEMENT
			if not body:
				continue
			if tag == "ruby":
				if kind == XMLParser.NODE_ELEMENT:
					ruby_depth += 1
					if ruby_depth == 1:
						ruby_events.clear()
						ruby_role = "base"
				else:
					ruby_depth = maxi(0, ruby_depth - 1)
					if ruby_depth == 0:
						text += _encode_ruby(ruby_events)
				continue
			if ruby_depth > 0:
				if kind == XMLParser.NODE_ELEMENT:
					if tag == "rt":
						ruby_role = "reading"
					elif tag == "rp":
						ruby_role = "ignore"
					elif tag == "rb":
						ruby_role = "base"
					elif tag in ["img", "image"]:
						var gsrc := _img_src(xml, tag)
						var gpath := path.get_base_dir().path_join(gsrc).simplify_path()
						ruby_events.append({"type": "base", "text": _gaiji_char(
							gpath, gsrc, xml.get_named_attribute_value_safe("alt"))})
				elif tag in ["rb", "rt", "rp"]:
					ruby_role = "base"
				continue
			if kind == XMLParser.NODE_ELEMENT and not xml.is_empty():
				if toc_depth > 0:
					toc_depth += 1
				elif "toc" in xml.get_named_attribute_value_safe("epub:type").split(" ") \
						or xml.get_named_attribute_value_safe("role") == "doc-toc":
					toc_start = passages.size()
					toc_depth = 1
			if kind == XMLParser.NODE_ELEMENT:
				var id := xml.get_named_attribute_value_safe("id")
				if not id.is_empty():
					_anchors[id] = passages.size() + (1 if tag in BLOCKS and not text.strip_edges().is_empty() else 0)
				if tag == "a" and xml.has_attribute("href"):
					_links[passages.size()] = true
			if kind == XMLParser.NODE_ELEMENT and ((tag == "img" and skip.is_empty()) or (tag == "image" and skip == "svg")):
				var src := _img_src(xml, tag)
				var image_path := path.get_base_dir().path_join(src).simplify_path()
				if tag == "img" and not text.strip_edges().is_empty():
					# Inline image inside a text run (gaiji): keep the character in
					# the passage instead of splitting it into an illustration page.
					text += _gaiji_char(image_path, src,
						xml.get_named_attribute_value_safe("alt"))
				elif src.get_extension().to_lower() in ["png", "jpg", "jpeg", "gif"] and _zip.file_exists(image_path):
					# Anchor to the following passage without renumbering existing saves.
					var index := passages.size()
					if not image_pages.has(index):
						image_pages[index] = []
					image_pages[index].append(image_path)
			elif not skip.is_empty():
				if tag == skip and kind == XMLParser.NODE_ELEMENT_END:
					skip = ""
			elif tag in ["style", "script", "svg"] and kind == XMLParser.NODE_ELEMENT and not xml.is_empty():
				skip = tag
			elif tag in BLOCKS:
				_add_text(text)
				text = ""
			if kind == XMLParser.NODE_ELEMENT_END and toc_depth > 0:
				toc_depth -= 1
				if toc_depth == 0 and passages.size() > toc_start:
					_toc_blocks[toc_start] = passages.size()
	_add_text(text)

func _add_text(raw: String) -> void:
	var normalized := _space.sub(raw.replace("&nbsp;", " "), " ", true).strip_edges()
	var parsed := _extract_ruby(normalized)
	var text: String = parsed.text
	var spans: Array = parsed.spans
	var chunks := PackedStringArray()
	if text.contains("。"):
		while text.length() > 72:
			var end := text.rfind("。", 70) + 1
			if end == 0:
				end = 71
			if text[end] == "」":
				end += 1
			chunks.append(text.left(end))
			text = text.substr(end).strip_edges()
	while text.length() > 220:
		var cut := text.rfind(". ", 218) + 1
		if cut < 80:
			cut = text.rfind(" ", 220)
		if cut < 1:
			cut = 220
		chunks.append(text.left(cut))
		text = text.substr(cut).strip_edges()
	if not text.is_empty():
		chunks.append(text)

	var cursor := 0
	for chunk in chunks:
		var offset: int = parsed.text.find(chunk, cursor)
		if offset < 0:
			offset = cursor
		cursor = offset + chunk.length()
		var index := passages.size()
		passages.append(chunk)
		var end := offset + chunk.length()
		var visible := []
		for span in spans:
			if span.start >= offset and span.end <= end:
				visible.append({
					"start": span.start - offset,
					"end": span.end - offset,
					"reading": span.reading,
				})
		if not visible.is_empty():
			ruby_pages[index] = visible
