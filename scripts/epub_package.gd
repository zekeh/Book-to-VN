extends RefCounted

const Text = preload("epub_text.gd")

var _zip: ZIPReader
var title := ""
var _nav_path := ""
var _ncx_path := ""

## Stores the archive whose package and navigation documents will be read.
func _init(archive: ZIPReader) -> void:
	_zip = archive

## Finds the OPF package path from META-INF/container.xml.
func _package_path() -> String:
	var xml := XMLParser.new()
	if xml.open_buffer(_zip.read_file("META-INF/container.xml")) != OK:
		return ""
	while xml.read() == OK:
		if xml.get_node_type() == XMLParser.NODE_ELEMENT and _tag(xml) == "rootfile":
			return xml.get_named_attribute_value_safe("full-path")
	return ""

## Returns an XML element name without its namespace prefix.
static func _tag(xml: XMLParser) -> String:
	return xml.get_node_name().get_slice(":", xml.get_node_name().count(":")).to_lower()

## Reads OPF metadata and returns spine document paths in reading order.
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

## Collects one OPF title, manifest item, or spine item reference.
func _opf_element(xml: XMLParser, package: String, manifest: Dictionary,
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

## Parses the EPUB 3 navigation document or falls back to the EPUB 2 NCX.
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

## Reads NCX navigation labels and resolves their archive targets.
static func _ncx_entries(xml: XMLParser, source: String) -> Dictionary:
	var state := {"entries": {}, "source": source, "in_toc": false,
		"in_label": false, "href": "", "label": ""}
	while xml.read() == OK:
		if _ncx_event(xml, state):
			break
	return state.entries

## Accumulates one NCX parser event and stops after the navigation map.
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

## Handles an opening NCX navigation element.
static func _ncx_element(xml: XMLParser, state: Dictionary) -> void:
	var tag := _tag(xml)
	if tag == "navmap":
		state.in_toc = true
	elif state.in_toc and tag == "navlabel":
		state.in_label = true
		state.label = ""
	elif state.in_toc and tag == "content":
		state.href = xml.get_named_attribute_value_safe("src")

## Reads EPUB 3 navigation links and resolves their archive targets.
static func _nav_entries(xml: XMLParser, source: String) -> Dictionary:
	var state := {"entries": {}, "source": source,
		"in_toc": false, "href": "", "label": ""}
	while xml.read() == OK:
		if _nav_event(xml, state):
			break
	return state.entries

## Accumulates one navigation parser event and stops after the TOC section.
static func _nav_event(xml: XMLParser, state: Dictionary) -> bool:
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

## Handles an opening EPUB 3 navigation element.
static func _nav_element(xml: XMLParser, state: Dictionary) -> void:
	if _tag(xml) == "nav":
		state.in_toc = "toc" in xml.get_named_attribute_value_safe("epub:type").split(" ")
	elif state.in_toc and _tag(xml) == "a":
		state.href = xml.get_named_attribute_value_safe("href")
		state.label = ""

## Adds one navigation target, keyed by archive path and optional fragment.
static func _toc_link(entries: Dictionary, source: String, href: String, label: String) -> void:
	var file := href.get_slice("#", 0).uri_decode()
	var path := source if file.is_empty() else source.get_base_dir().path_join(file).simplify_path()
	if not entries.has(path):
		entries[path] = {}
	entries[path][href.get_slice("#", 1).uri_decode()] = Text._space.sub(label, " ", true).strip_edges()
