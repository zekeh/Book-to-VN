class_name EPUB
extends RefCounted

const Package = preload("epub_package.gd")
const Text = preload("epub_text.gd")
const BLOCKS = ["p", "div", "li", "br", "h1", "h2", "h3", "h4", "h5", "h6",
	"blockquote", "section", "article", "hr", "tr", "figure", "pre"]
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
static var _anchors := {}
static var _links := {}
static var _toc_blocks := {}
static var _contents := RegEx.create_from_string("(?i)^(?:table of contents|contents|目[\\s　]*次|もくじ)$")
static var _numbered := RegEx.create_from_string("(?i)^(?:(?:第[\\s　]*)?[0-9０-９一二三四五六七八九十百千〇零]+[\\s　]*章" \
	+ "|chapter\\s+[0-9ivxlcdm]+\\b)")
static var _story_section := RegEx.create_from_string("(?i)^(?:序章|終章|interlude\\b|prologue\\b|epilogue\\b)")

## Clears static parse results while leaving arrays held by the reader untouched.
static func _reset_book() -> void:
	# Replace rather than clear: the reader can still hold the last book's arrays.
	title = ""
	passages = PackedStringArray()
	chapter_starts = PackedInt32Array()
	chapter_titles = PackedStringArray()
	contents_starts = PackedInt32Array()
	contents_ends = PackedInt32Array()
	chapter_end = 0
	image_pages = {}
	ruby_pages = {}

## Parses an EPUB archive into passages, chapter metadata, images, and furigana.
func read_book(path: String) -> bool:
	_reset_book()
	if _zip.open(path) != OK:
		return false
	Text._load_gaiji()
	var metadata := Package.new(_zip)
	var package := metadata._package_path()
	if not package.is_empty():
		var spine := metadata._reading_order(package)
		title = metadata.title
		var toc := metadata._toc_entries()
		_collect_titles(spine, toc)
	_zip.close()
	return not passages.is_empty() and not chapter_starts.is_empty()

## Reads spine documents in order and reconciles their positions with navigation titles.
func _collect_titles(spine: PackedStringArray, toc: Dictionary) -> void:
	var sections := {}
	var named := {}
	var targets := {}
	for chapter in spine:
		var start := passages.size()
		_read_chapter(chapter)
		# Image-only title pages share the next text file's first passage.
		_anchor_targets(chapter, toc, start, targets)
		if passages.size() > start:
			_process_chapter(start, targets, sections, named)
			targets.clear()
	var titles := {}
	if named.values().any(func(label): return _numbered.search(label) != null):
		for index in named:
			if _numbered.search(named[index]) or _story_section.search(named[index]):
				titles[index] = named[index]
	else:
		titles = named if not named.is_empty() else sections
		chapter_end = passages.size()
	chapter_starts = PackedInt32Array(titles.keys())
	chapter_starts.sort()
	for index in chapter_starts:
		chapter_titles.append(titles[index])

## Classifies one spine document and records contents, chapter, and back-matter boundaries.
static func _process_chapter(start: int, targets: Dictionary, sections: Dictionary,
		named: Dictionary) -> void:
	_find_contents(start, targets)
	var visible := start
	while _hidden(visible):
		visible = contents_ends[contents_starts.bsearch(visible, false) - 1]
	if visible >= passages.size():
		return
	sections[visible] = "Chapter %d" % (sections.size() + 1)
	if _record_targets(targets, named):
		chapter_end = passages.size()
	elif chapter_end == start and chapter_end > 0:
		# A chapter can continue in unlinked files. Stop at back matter,
		# including afterwords omitted from the navigation document.
		var heading := passages[start].strip_edges().to_lower()
		if targets.is_empty() and heading not in BACK_MATTER:
			chapter_end = passages.size()

## Adds visible navigation targets and reports whether any denotes a story chapter.
static func _record_targets(targets: Dictionary, named: Dictionary) -> bool:
	var story := false
	for index in targets:
		var label: String = targets[index]
		if _contents.search(label) or _hidden(index):
			continue
		named[index] = label
		if _numbered.search(label) or _story_section.search(label):
			story = true
	return story

## Maps navigation fragments in one spine file to absolute passage or image anchors.
static func _anchor_targets(chapter: String, toc: Dictionary, start: int, targets: Dictionary) -> void:
	for fragment in toc.get(chapter, {}):
		var index: int = _anchors.get(fragment, start)
		if index < passages.size() or (start == passages.size() and image_pages.has(start)):
			targets[index] = toc[chapter][fragment]

## Reports whether a passage lies inside a printed table of contents.
static func _hidden(index: int) -> bool:
	var pos := contents_starts.bsearch(index, false)
	return pos > 0 and index < contents_ends[pos - 1]

## Records skippable contents ranges without renumbering the original passages.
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

## Finds the first passage after a linked table-of-contents block.
static func _contents_end(index: int, targets: Dictionary) -> int:
	var end := index + 1
	while end < passages.size() and not targets.has(end):
		if not _links.has(end) and not _numbered.search(passages[end]):
			break
		end += 1
	return end

## Tokenizes one XHTML spine document and feeds its body through the parser state.
func _read_chapter(path: String) -> void:
	_anchors.clear()
	_links.clear()
	_toc_blocks.clear()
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
		var tag := Package._tag(xml)
		if tag == "body":
			state.body = kind == XMLParser.NODE_ELEMENT
		if not state.body:
			continue
		if Text._ruby_tag(_zip, tag, kind, path, xml, state):
			continue
		_chapter_tag(tag, kind, path, xml, state)
	_add_text(state.text)

## Appends ordinary text or ruby events while respecting skipped XML elements.
static func _chapter_text(xml: XMLParser, state: Dictionary) -> void:
	if not state.body or not state.skip.is_empty():
		return
	var data := xml.get_node_data()
	if state.ruby_depth == 0:
		state.text += data
	elif not data.strip_edges().is_empty():
		state.ruby_events.append({"type": state.ruby_role, "text": data.strip_edges()})

## Dispatches XHTML start and end tags to body, image, anchor, and block handlers.
func _chapter_tag(tag: String, kind: int, path: String, xml: XMLParser,
		state: Dictionary) -> void:
	if kind == XMLParser.NODE_ELEMENT:
		_chapter_element(tag, path, xml, state)
	elif kind == XMLParser.NODE_ELEMENT_END:
		_chapter_element_end(tag, state)

## Detects the start and nesting depth of an in-book navigation section.
static func _toc_enter(xml: XMLParser, state: Dictionary) -> void:
	if state.toc_depth > 0:
		state.toc_depth += 1
		return
	var nav := "toc" in xml.get_named_attribute_value_safe("epub:type").split(" ")
	if nav or xml.get_named_attribute_value_safe("role") == "doc-toc":
		state.toc_start = passages.size()
		state.toc_depth = 1

## Processes an opening XHTML tag, including images, skipped elements, and text blocks.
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

## Records element IDs and hyperlink positions for navigation and contents detection.
static func _anchor(tag: String, xml: XMLParser, state: Dictionary) -> void:
	var id := xml.get_named_attribute_value_safe("id")
	if not id.is_empty():
		_anchors[id] = passages.size() + (1 if tag in BLOCKS and not state.text.strip_edges().is_empty() else 0)
	if tag == "a" and xml.has_attribute("href"):
		_links[passages.size()] = true

## Closes skipped elements and flushes completed text blocks.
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

## Stores a standalone illustration or converts an inline image to its gaiji character.
func _chapter_image(tag: String, path: String, xml: XMLParser, state: Dictionary) -> void:
	var src := Text._img_src(xml, tag)
	var image_path := path.get_base_dir().path_join(src).simplify_path()
	if tag == "img" and not state.text.strip_edges().is_empty():
		# Inline image inside a text run (gaiji): keep the character in
		# the passage instead of splitting it into an illustration page.
		state.text += Text._gaiji_char(_zip, image_path, src,
			xml.get_named_attribute_value_safe("alt"))
	elif src.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "gif"] and _zip.file_exists(image_path):
		# Anchor to the following passage without renumbering existing saves.
		var index := passages.size()
		if not image_pages.has(index):
			image_pages[index] = []
		image_pages[index].append(image_path)

## Normalizes a text block, splits it into passages, and attaches visible ruby spans.
static func _add_text(raw: String) -> void:
	var normalized := Text._space.sub(raw.replace("&nbsp;", " "), " ", true).strip_edges()
	var parsed := Text._extract_ruby(normalized)
	var text: String = parsed.text
	var cursor := 0
	for chunk in Text._split_text(text):
		var offset: int = text.find(chunk, cursor)
		if offset < 0:
			offset = cursor
		cursor = offset + chunk.length()
		var index := passages.size()
		passages.append(chunk)
		var visible := Text._spans_in(parsed.spans, offset, offset + chunk.length())
		if not visible.is_empty():
			ruby_pages[index] = visible
