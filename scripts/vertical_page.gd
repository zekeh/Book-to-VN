class_name VerticalPage
extends Control

const RubyOverlay = preload("ruby_overlay.gd")
const COLUMN_SCALE := 1.6
const RUBY_SCALE := 0.5
const RUBY_GAP := 0.14
const BREAKS := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
const ROTATE_IF_UNCHANGED := "─━┄┅┈┉╌╍═╴╶╸╺╼╾-‐‑‒–—―−－﹣ーｰ〜～~…‥⋯:：=＝→←↔⇒⇐⇔()[]{}（）［］｛｝「」『』〈〉《》【】〔〕〖〗〘〙〚〛｢｣"

var texts := PackedStringArray()
var columns: Array[TextLine] = []
var column_readings: Array[Array] = []
var rubies := []
var scroll: ScrollContainer
var column_width := 0
var ruby_size := 0
var ruby_gap := 0
var ruby_lane := 0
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
	ruby_size = ceili(font_size * RUBY_SCALE)
	ruby_gap = ceili(font_size * RUBY_GAP) + outline_size

func width_per_column(has_ruby: bool) -> int:
	# Leave a gap beside the kanji and a margin on both sides of the column.
	var lane := ruby_size + ruby_gap
	return font_size + lane + 2 * ruby_gap if has_ruby else ceili(font_size * COLUMN_SCALE)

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
	var has_ruby := annotations.any(func(items): return not items.is_empty())
	ruby_lane = ruby_size + ruby_gap if has_ruby else 0
	column_width = width_per_column(has_ruby)
	_layout_columns()

func _vertical_line(text: String, pixels := 0) -> TextLine:
	var line := TextLine.new()
	line.orientation = TextServer.ORIENTATION_VERTICAL
	line.add_string(text, reader_font, pixels if pixels else font_size, "ja")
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
	column_readings.clear()
	for i in texts.size():
		if i == first_new:
			previous_width = columns.size() * column_width
		var breaks := column_breaks(texts[i], text_height)
		# Shape columns independently: Godot wrapped substrings lose the
		# first glyph's negative horizontal offset and add it to the advance.
		for j in range(0, breaks.size(), 2):
			var text := texts[i].substr(breaks[j], breaks[j + 1] - breaks[j])
			columns.append(_display_column(text))
			column_readings.append(_column_readings(i, breaks[j], breaks[j + 1], text))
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
	for index in columns.size():
		var column := columns[index]
		x -= column_width
		# Vertical glyphs sit on the baseline, not the center of the line box.
		var axis := roundf(x + (column_width - ruby_lane) / 2.0)
		var origin := Vector2(axis - column.get_line_ascent(), 0)
		_draw_line(column, origin, outline_size)
		for mark: TextLine in column.get_objects():
			var center := Vector2(axis, column.get_object_rect(mark).get_center().y)
			draw_set_transform(center, PI / 2.0)
			_draw_line(mark, -mark.get_size() / 2.0, outline_size)
			draw_set_transform(Vector2.ZERO)
		_draw_ruby(column_readings[index], axis)

func _column_readings(passage: int, start: int, end: int, text: String) -> Array:
	if passage >= rubies.size() or rubies[passage].is_empty():
		return []
	var readings := []
	var server := TextServerManager.get_primary_interface()
	var measure := _vertical_line(text)
	for annotation in rubies[passage]:
		if annotation.start < start or annotation.end > end:
			continue
		var first := server.shaped_text_get_grapheme_bounds(measure.get_rid(), annotation.start - start + 1)
		var last := server.shaped_text_get_grapheme_bounds(measure.get_rid(), annotation.end - start)
		if first == Vector2.ZERO or last == Vector2.ZERO:
			continue
		RubyOverlay.append_reading(readings, annotation, Vector2(first.x, last.y))
	for item in readings:
		item.line = _vertical_line(item.reading, ruby_size)
	return readings

func _draw_ruby(readings: Array, axis: float) -> void:
	var x := roundf(axis + (font_size + ruby_size) / 2.0 + ruby_gap)
	var top := 0.0
	for i in readings.size():
		var item: Dictionary = readings[i]
		# Long readings can borrow unused space, but never cross into the next reading.
		var bottom := text_height
		if i + 1 < readings.size():
			bottom = (item.bounds.y + readings[i + 1].bounds.x) / 2.0
		var line: TextLine = item.line
		var height := line.get_size().y
		var draw_height := minf(height, bottom - top)
		if draw_height > 0:
			var y := clampf((item.bounds.x + item.bounds.y - draw_height) / 2.0, top, bottom - draw_height)
			draw_set_transform(Vector2(x, roundf(y)), 0, Vector2(1, draw_height / height))
			_draw_line(line, Vector2(-line.get_line_ascent(), 0), ceili(outline_size / 2.0))
			draw_set_transform(Vector2.ZERO)
		top = bottom

func _draw_line(line: TextLine, origin: Vector2, stroke: int) -> void:
	if stroke > 0:
		line.draw_outline(get_canvas_item(), origin, stroke, outline_color)
	line.draw(get_canvas_item(), origin, text_color)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var direction := 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			scroll.scroll_horizontal += direction * column_width * 2
			accept_event()
