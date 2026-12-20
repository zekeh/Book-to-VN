class_name VerticalPage
extends Control

const RubyOverlay = preload("ruby_overlay.gd")
const COLUMN_SCALE := 1.6
const RUBY_OFFSET := 0.35

const BREAKS := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
const ROTATE_IF_UNCHANGED := "─━┄┅┈┉╌╍═╴╶╸╺╼╾-‐‑‒–—―−－﹣ーｰ〜～~…‥⋯:：=＝→←↔⇒⇐⇔()[]{}（）［］｛｝「」『』〈〉《》【】〔〕〖〗〘〙〚〛｢｣"

var texts := PackedStringArray()
var columns: Array[TextLine] = []
var column_sources := []
var rubies := []
var scroll: ScrollContainer
var column_width := 0
var previous_width := 0
var first_new := 0
var text_height := 0.0
var reader_font: Font
var font_size: int
var text_color: Color
var outline_color: Color
var outline_size: int

func apply_style(style: Dictionary) -> void:
	reader_font = style.get("font", settings.reader_font)
	font_size = style.get("font_size", settings.font_size)
	text_color = style.get("text_color", settings.font_color)
	outline_color = style.get("outline_color", Color.BLACK)
	outline_size = style.get("outline_size", 0)
	column_width = ceili(font_size * COLUMN_SCALE)

func _ready() -> void:
	scroll = get_parent()
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	apply_style({})
	resized.connect(_resize_columns)
	scroll.get_h_scroll_bar().changed.connect(_reveal_current, CONNECT_DEFERRED)

func show_passages(passages: PackedStringArray, first_new_index: int, annotations := []) -> void:
	first_new = first_new_index
	texts = passages
	rubies = annotations
	_layout_columns()

func _vertical_line(text: String) -> TextLine:
	var line := TextLine.new()
	line.orientation = TextServer.ORIENTATION_VERTICAL
	line.add_string(text, reader_font, font_size, "ja")
	return line

func _display_column(text: String) -> TextLine:
	var shaped := _vertical_line(text)
	var server := TextServerManager.get_primary_interface()
	var column: TextLine
	var start := 0
	# Keep the font's vertical alternates. Only turn unchanged glyphs, and
	# preserve their shaped advances so wrapping matches column_breaks().
	for glyph in server.shaped_text_get_glyphs(shaped.get_rid()):
		var index: int = glyph.start
		if index < start or not _turn_glyph(server, glyph, text, index):
			continue
		if not column:
			column = TextLine.new()
			column.orientation = TextServer.ORIENTATION_VERTICAL
		if index > start:
			column.add_string(text.substr(start, index - start), reader_font, font_size, "ja")
		var mark := TextLine.new()
		mark.add_string(text[index], reader_font, font_size, "ja")
		column.add_object(mark, Vector2(font_size, glyph.advance))
		start = index + 1
	if not column:
		return shaped
	if start < text.length():
		column.add_string(text.substr(start), reader_font, font_size, "ja")
	return column

static func _turn_glyph(server: TextServer, glyph: Dictionary, text: String, index: int) -> bool:
	if index >= text.length() or glyph.advance <= 0 or glyph.end != index + 1:
		return false
	if not ROTATE_IF_UNCHANGED.contains(text[index]) or not glyph.font_rid.is_valid():
		return false
	return glyph.index == server.font_get_glyph_index(glyph.font_rid, glyph.font_size,
		text.unicode_at(index), 0)

func column_breaks(text: String, height: float) -> PackedInt32Array:
	var line := _vertical_line(text)
	var server := TextServerManager.get_primary_interface()
	return server.shaped_text_get_line_breaks(line.get_rid(), height, 0, BREAKS)

func _resize_columns() -> void:
	if size.y != text_height:
		_layout_columns()

func _layout_columns() -> void:
	text_height = size.y
	if text_height <= 0 or texts.is_empty():
		return
	columns.clear()
	column_sources.clear()
	for i in texts.size():
		if i == first_new:
			previous_width = columns.size() * column_width
		var breaks := column_breaks(texts[i], text_height)
		# Shape columns independently: Godot wrapped substrings lose the
		# first glyph's negative horizontal offset and add it to the advance.
		for j in range(0, breaks.size(), 2):
			var text := texts[i].substr(breaks[j], breaks[j + 1] - breaks[j])
			columns.append(_display_column(text))
			column_sources.append({
				"passage": i,
				"start": breaks[j],
				"end": breaks[j + 1],
				"measure": _vertical_line(text),
			})
	custom_minimum_size.x = columns.size() * column_width
	queue_redraw()
	_reveal_current.call_deferred()

func _reveal_current() -> void:
	if is_inside_tree():
		# Align the first newly revealed column to the right on overflow.
		var target := maxi(0, int(size.x - scroll.size.x) - previous_width)
		if scroll.scroll_horizontal != target:
			scroll.scroll_horizontal = target

func _draw() -> void:
	var x := size.x
	var server := TextServerManager.get_primary_interface()
	for index in columns.size():
		var column := columns[index]
		x -= column_width
		# Vertical glyphs sit on the baseline, not the center of the line box.
		var axis := roundf(x + column_width / 2.0)
		var origin := Vector2(axis - column.get_line_ascent(), 0)
		_draw_line(column, origin)
		for mark: TextLine in column.get_objects():
			var center := Vector2(axis, column.get_object_rect(mark).get_center().y)
			draw_set_transform(center, PI / 2.0)
			_draw_line(mark, -mark.get_size() / 2.0)
			draw_set_transform(Vector2.ZERO)
		_draw_ruby(server, column_sources[index], axis)

func _draw_ruby(server: TextServer, source: Dictionary, axis: float) -> void:
	var passage: int = source.passage
	if passage >= rubies.size():
		return
	var ruby_size := RubyOverlay.font_size(font_size)
	for annotation in rubies[passage]:
		if annotation.start < source.start or annotation.end > source.end:
			continue
		var local_start: int = annotation.start - source.start
		var local_end: int = annotation.end - source.start
		var first := server.shaped_text_get_grapheme_bounds(source.measure.get_rid(), local_start + 1)
		var last := server.shaped_text_get_grapheme_bounds(source.measure.get_rid(), local_end)
		if first == Vector2.ZERO or last == Vector2.ZERO:
			continue
		_draw_vertical_reading(annotation.reading, axis + column_width * RUBY_OFFSET,
			Vector2(first.x, last.y), ruby_size)

func _draw_vertical_reading(reading: String, x: float, bounds: Vector2, ruby_size: int) -> void:
	var line_height := reader_font.get_height(ruby_size)
	var total := line_height * reading.length()
	var y := (bounds.x + bounds.y - total) / 2.0
	var ascent := reader_font.get_ascent(ruby_size)
	for character in reading:
		var width := reader_font.get_string_size(character, HORIZONTAL_ALIGNMENT_LEFT, -1, ruby_size).x
		var position := Vector2(x - width / 2.0, y + ascent)
		if outline_size > 0:
			draw_string_outline(reader_font, position, character, HORIZONTAL_ALIGNMENT_LEFT, -1,
				ruby_size, maxi(1, outline_size / 2), outline_color)
		draw_string(reader_font, position, character, HORIZONTAL_ALIGNMENT_LEFT, -1,
			ruby_size, text_color)
		y += line_height

func _draw_line(line: TextLine, origin: Vector2) -> void:
	if outline_size > 0:
		line.draw_outline(get_canvas_item(), origin, outline_size, outline_color)
	line.draw(get_canvas_item(), origin, text_color)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var direction := 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			scroll.scroll_horizontal += direction * column_width * 2
			accept_event()
