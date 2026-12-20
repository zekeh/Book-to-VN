class_name EPUB
extends RefCounted

const BLOCKS = ["p", "div", "li", "br", "h1", "h2", "h3", "h4", "h5", "h6",
	"blockquote", "section", "article", "hr", "tr", "figure", "pre"]
const RUBY_OPEN := "\uE000"
const RUBY_MID := "\uE001"
const RUBY_CLOSE := "\uE002"
const JA_CHUNK := 72
const JA_SENTENCE := 70
const EN_CHUNK := 220
const EN_SENTENCE := 218
const EN_MIN_CUT := 80
const GAIJI_ALT_MAX := 8
const BACK_MATTER = ["あとがき", "後書き", "afterword", "奥付", "colophon"]

static var title := ""
static var passages := PackedStringArray()
static var chapter_starts := PackedInt32Array()
static var chapter_titles := PackedStringArray()
static var contents_starts := PackedInt32Array()
static var contents_ends := PackedInt32Array()
static var chapter_end := 0
static var image_pages: Dictionary[int, Array] = {}
static var ruby_pages: Dictionary[int, Array] = {}
var _zip := ZIPReader.new()
static var _nav_path := ""
static var _ncx_path := ""
static var _anchors := {}
static var _links := {}
static var _toc_blocks := {}
static var _gaiji := {}
static var _contents := RegEx.create_from_string("(?i)^(?:table of contents|contents|目[\\s　]*次)$")
static var _numbered := RegEx.create_from_string("(?i)^(?:第[\\s　]*[0-9０-９一二三四五六七八九十百千〇零]+[\\s　]*章" \
	+ "|chapter\\s+[0-9ivxlcdm]+\\b)")
static var _space := RegEx.create_from_string("\\s+")

func read_book(path: String) -> bool:
	if _zip.open(path) != OK:
		return false
	_load_gaiji()
	var package := _package_path()
	if not package.is_empty():
		var spine := _reading_order(package)
		var toc := _toc_entries()
		_collect_titles(spine, toc)
	_zip.close()
	return not passages.is_empty() and not chapter_starts.is_empty()

func _collect_titles(spine: PackedStringArray, toc: Dictionary) -> void:
	var sections := {}
	var named := {}
	for chapter in spine:
		_process_chapter(chapter, toc, sections, named)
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

func _process_chapter(chapter: String, toc: Dictionary, sections: Dictionary,
		named: Dictionary) -> void:
	var start := passages.size()
	_anchors.clear()
	_links.clear()
	_toc_blocks.clear()
	_read_chapter(chapter)
	if passages.size() == start:
		return
	var targets := _anchor_targets(chapter, toc, start)
	_find_contents(start, targets)
	var visible := start
	while _hidden(visible):
		visible = contents_ends[contents_starts.bsearch(visible, false) - 1]
	if visible >= passages.size():
		return
	sections[visible] = "Chapter %d" % (sections.size() + 1)
	if _number_targets(targets, named):
		chapter_end = passages.size()
	elif chapter_end == start and chapter_end > 0:
		# A chapter can continue in unlinked files. Stop at back matter,
		# including afterwords omitted from the navigation document.
		var heading := passages[start].strip_edges().to_lower()
		if not toc.has(chapter) and heading not in BACK_MATTER:
			chapter_end = passages.size()

static func _number_targets(targets: Dictionary, named: Dictionary) -> bool:
	var numbered := false
	for index in targets:
		var label: String = targets[index]
		if _contents.search(label) or _hidden(index):
			continue
		named[index] = label
		if _numbered.search(label):
			numbered = true
	return numbered

static func _anchor_targets(chapter: String, toc: Dictionary, start: int) -> Dictionary:
	var targets := {}
	for fragment in toc.get(chapter, {}):
		var index: int = _anchors.get(fragment, start)
		if index < passages.size():
			targets[index] = toc[chapter][fragment]
	return targets

static func _hidden(index: int) -> bool:
	var pos := contents_starts.bsearch(index, false)
	return pos > 0 and index < contents_ends[pos - 1]

static func _find_contents(start: int, targets: Dictionary) -> void:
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
		var end := _contents_end(index, targets)
		if end > index + 1 or listed:
			contents_starts.append(index)
			contents_ends.append(end)
		index = end

static func _contents_end(index: int, targets: Dictionary) -> int:
	var end := index + 1
	while end < passages.size() and not targets.has(end):
		if not _links.has(end) and not _numbered.search(passages[end]):
			break
		end += 1
	return end

func _package_path() -> String:
	var xml := XMLParser.new()
	if xml.open_buffer(_zip.read_file("META-INF/container.xml")) != OK:
		return ""
	while xml.read() == OK:
		if xml.get_node_type() == XMLParser.NODE_ELEMENT and _tag(xml) == "rootfile":
			return xml.get_named_attribute_value_safe("full-path")
	return ""

static func _tag(xml: XMLParser) -> String:
	return xml.get_node_name().get_slice(":", xml.get_node_name().count(":")).to_lower()

func _reading_order(package: String) -> PackedStringArray:
	var xml := XMLParser.new()
	var manifest := {}
	var spine := PackedStringArray()
	var in_title := false
	if xml.open_buffer(_zip.read_file(package)) != OK:
		return spine
	while xml.read() == OK:
		var kind := xml.get_node_type()
		if kind == XMLParser.NODE_ELEMENT:
			var flag: Variant = _opf_element(xml, package, manifest, spine)
			if flag != null:
				in_title = flag
		elif kind == XMLParser.NODE_TEXT:
			if in_title:
				title += xml.get_node_data().strip_edges()
		elif kind == XMLParser.NODE_ELEMENT_END:
			if _tag(xml) == "title":
				in_title = false
	return spine

static func _opf_element(xml: XMLParser, package: String, manifest: Dictionary,
		spine: PackedStringArray) -> Variant:
	match _tag(xml):
		"title":
			return title.is_empty()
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
	return null

func _toc_entries() -> Dictionary:
	var source := _ncx_path if _nav_path.is_empty() else _nav_path
	if source.is_empty():
		return {}
	var xml := XMLParser.new()
	if xml.open_buffer(_zip.read_file(source)) != OK:
		return {}
	if _nav_path.is_empty():
		return _ncx_entries(xml, source)
	return _nav_entries(xml, source)

func _ncx_entries(xml: XMLParser, source: String) -> Dictionary:
	var state := {"entries": {}, "source": source, "in_toc": false,
		"in_label": false, "href": "", "label": ""}
	while xml.read() == OK:
		if _ncx_event(xml, state):
			break
	return state.entries

static func _ncx_event(xml: XMLParser, state: Dictionary) -> bool:
	var kind := xml.get_node_type()
	if kind == XMLParser.NODE_ELEMENT:
		_ncx_element(xml, state)
	elif kind == XMLParser.NODE_TEXT:
		if state.in_label or not state.href.is_empty():
			state.label += xml.get_node_data()
	elif kind == XMLParser.NODE_ELEMENT_END:
		var tag := _tag(xml)
		if tag == "navmap" and state.in_toc:
			return true
		if tag == "navlabel":
			state.in_label = false
	if not state.href.is_empty():
		_toc_link(state.entries, state.source, state.href, state.label)
		state.href = ""
	return false

static func _ncx_element(xml: XMLParser, state: Dictionary) -> void:
	var tag := _tag(xml)
	if tag == "navmap":
		state.in_toc = true
	elif state.in_toc and tag == "navlabel":
		state.in_label = true
		state.label = ""
	elif state.in_toc and tag == "content":
		state.href = xml.get_named_attribute_value_safe("src")

func _nav_entries(xml: XMLParser, source: String) -> Dictionary:
	var state := {"entries": {}, "source": source,
		"in_toc": false, "href": "", "label": ""}
	while xml.read() == OK:
		if _nav_event(xml, state):
			break
	return state.entries

func _nav_event(xml: XMLParser, state: Dictionary) -> bool:
	var kind := xml.get_node_type()
	if kind == XMLParser.NODE_ELEMENT:
		_nav_element(xml, state)
	elif kind == XMLParser.NODE_TEXT:
		if not state.href.is_empty():
			state.label += xml.get_node_data()
	elif kind == XMLParser.NODE_ELEMENT_END:
		if _tag(xml) == "nav" and state.in_toc:
			return true
		if not state.href.is_empty() and _tag(xml) == "a":
			_toc_link(state.entries, state.source, state.href, state.label)
			state.href = ""
	return false

static func _nav_element(xml: XMLParser, state: Dictionary) -> void:
	if _tag(xml) == "nav":
		state.in_toc = "toc" in xml.get_named_attribute_value_safe("epub:type").split(" ")
	elif state.in_toc and _tag(xml) == "a":
		state.href = xml.get_named_attribute_value_safe("href")
		state.label = ""

static func _toc_link(entries: Dictionary, source: String, href: String, label: String) -> void:
	var file := href.get_slice("#", 0).uri_decode()
	var path := source if file.is_empty() else source.get_base_dir().path_join(file).simplify_path()
	if not entries.has(path):
		entries[path] = {}
	entries[path][href.get_slice("#", 1).uri_decode()] = _space.sub(label, " ", true).strip_edges()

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
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		_gaiji = parsed

static func _img_src(xml: XMLParser, tag: String) -> String:
	var src := xml.get_named_attribute_value_safe("src" if tag == "img" else "xlink:href")
	if src.is_empty():
		src = xml.get_named_attribute_value_safe("href")
	return src.get_slice("#", 0).uri_decode()

func _gaiji_char(zip_path: String, src: String, alt: String) -> String:
	if not alt.is_empty() and alt.length() <= GAIJI_ALT_MAX:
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
	var state := {"body": false, "skip": "", "text": "", "ruby_depth": 0,
		"ruby_role": "base", "ruby_events": [], "toc_start": -1, "toc_depth": 0}
	while xml.read() == OK:
		var kind := xml.get_node_type()
		if kind == XMLParser.NODE_TEXT:
			_chapter_text(xml, state)
			continue
		if kind != XMLParser.NODE_ELEMENT and kind != XMLParser.NODE_ELEMENT_END:
			continue
		var tag := _tag(xml)
		if tag == "body":
			state.body = kind == XMLParser.NODE_ELEMENT
		if not state.body:
			continue
		if _ruby_tag(tag, kind, path, xml, state):
			continue
		_chapter_tag(tag, kind, path, xml, state)
	_add_text(state.text)

static func _chapter_text(xml: XMLParser, state: Dictionary) -> void:
	if not state.body or not state.skip.is_empty():
		return
	var data := xml.get_node_data()
	if state.ruby_depth == 0:
		state.text += data
	elif not data.strip_edges().is_empty():
		state.ruby_events.append({"type": state.ruby_role, "text": data.strip_edges()})

func _ruby_tag(tag: String, kind: int, path: String, xml: XMLParser,
		state: Dictionary) -> bool:
	if tag == "ruby":
		_ruby_depth(kind, state)
		return true
	if state.ruby_depth == 0:
		return false
	if kind == XMLParser.NODE_ELEMENT:
		_ruby_element(tag, path, xml, state)
	elif tag in ["rb", "rt", "rp"]:
		state.ruby_role = "base"
	return true

static func _ruby_depth(kind: int, state: Dictionary) -> void:
	if kind == XMLParser.NODE_ELEMENT:
		state.ruby_depth += 1
		if state.ruby_depth == 1:
			state.ruby_events.clear()
			state.ruby_role = "base"
	else:
		state.ruby_depth = maxi(0, state.ruby_depth - 1)
		if state.ruby_depth == 0:
			state.text += _encode_ruby(state.ruby_events)

func _ruby_element(tag: String, path: String, xml: XMLParser, state: Dictionary) -> void:
	if tag == "rt":
		state.ruby_role = "reading"
	elif tag == "rp":
		state.ruby_role = "ignore"
	elif tag == "rb":
		state.ruby_role = "base"
	elif tag in ["img", "image"]:
		var gsrc := _img_src(xml, tag)
		var gpath := path.get_base_dir().path_join(gsrc).simplify_path()
		state.ruby_events.append({"type": "base", "text": _gaiji_char(
			gpath, gsrc, xml.get_named_attribute_value_safe("alt"))})

func _chapter_tag(tag: String, kind: int, path: String, xml: XMLParser,
		state: Dictionary) -> void:
	if kind == XMLParser.NODE_ELEMENT:
		_chapter_element(tag, path, xml, state)
	elif kind == XMLParser.NODE_ELEMENT_END:
		_chapter_element_end(tag, state)

static func _toc_enter(xml: XMLParser, state: Dictionary) -> void:
	if state.toc_depth > 0:
		state.toc_depth += 1
		return
	var nav := "toc" in xml.get_named_attribute_value_safe("epub:type").split(" ")
	if nav or xml.get_named_attribute_value_safe("role") == "doc-toc":
		state.toc_start = passages.size()
		state.toc_depth = 1

func _chapter_element(tag: String, path: String, xml: XMLParser, state: Dictionary) -> void:
	if not xml.is_empty():
		_toc_enter(xml, state)
	_anchor(tag, xml, state)
	if (tag == "img" and state.skip.is_empty()) or (tag == "image" and state.skip == "svg"):
		_chapter_image(tag, path, xml, state)
	elif not state.skip.is_empty():
		pass
	elif tag in ["style", "script", "svg"] and not xml.is_empty():
		state.skip = tag
	elif tag in BLOCKS:
		_add_text(state.text)
		state.text = ""

static func _anchor(tag: String, xml: XMLParser, state: Dictionary) -> void:
	var id := xml.get_named_attribute_value_safe("id")
	if not id.is_empty():
		_anchors[id] = passages.size() + (1 if tag in BLOCKS and not state.text.strip_edges().is_empty() else 0)
	if tag == "a" and xml.has_attribute("href"):
		_links[passages.size()] = true

static func _chapter_element_end(tag: String, state: Dictionary) -> void:
	if not state.skip.is_empty():
		if tag == state.skip:
			state.skip = ""
	elif tag in BLOCKS:
		_add_text(state.text)
		state.text = ""
	if state.toc_depth > 0:
		state.toc_depth -= 1
		if state.toc_depth == 0 and passages.size() > state.toc_start:
			_toc_blocks[state.toc_start] = passages.size()

func _chapter_image(tag: String, path: String, xml: XMLParser, state: Dictionary) -> void:
	var src := _img_src(xml, tag)
	var image_path := path.get_base_dir().path_join(src).simplify_path()
	if tag == "img" and not state.text.strip_edges().is_empty():
		# Inline image inside a text run (gaiji): keep the character in
		# the passage instead of splitting it into an illustration page.
		state.text += _gaiji_char(image_path, src,
			xml.get_named_attribute_value_safe("alt"))
	elif src.get_extension().to_lower() in ["png", "jpg", "jpeg", "gif"] 			and _zip.file_exists(image_path):
		# Anchor to the following passage without renumbering existing saves.
		var index := passages.size()
		if not image_pages.has(index):
			image_pages[index] = []
		image_pages[index].append(image_path)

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
				"reading": span.reading,
			})
	return visible

static func _add_text(raw: String) -> void:
	var normalized := _space.sub(raw.replace("&nbsp;", " "), " ", true).strip_edges()
	var parsed := _extract_ruby(normalized)
	var text: String = parsed.text
	var cursor := 0
	for chunk in _split_text(text):
		var offset: int = text.find(chunk, cursor)
		if offset < 0:
			offset = cursor
		cursor = offset + chunk.length()
		var index := passages.size()
		passages.append(chunk)
		var visible := _spans_in(parsed.spans, offset, offset + chunk.length())
		if not visible.is_empty():
			ruby_pages[index] = visible
