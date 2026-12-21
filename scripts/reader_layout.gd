extends Constants

const RubyOverlay = preload("ruby_overlay.gd")

var reader: Reader
var vertical_page: VerticalPage
var group_start := 0
var group_end := 0 # Exclusive, also the next reading position.
var previous_pages: Dictionary[int, int] = {}
var page_size := Vector2.ZERO
var back_limit := -1
var measure: Label
var passage_separator := "\n"

## Stores the reader whose layout is being measured.
func _init(controller: Reader) -> void:
	reader = controller

## Reports whether the current settings and book support vertical NVL.
static func vertical_active() -> bool:
	return settings.nvl_mode and settings.vertical_text \
		and (Reader.vertical_supported or settings.force_vertical)

## Returns the nearest chapter, contents, or scene boundary before an index.
static func _section_start(index: int) -> int:
	var start := ReaderHelper._floor_boundary(globals.chapter_starts, index)
	if index >= globals.chapter_end:
		start = globals.chapter_end
	start = maxi(start, ReaderHelper._floor_boundary(globals.contents_ends, index))
	return maxi(start, ReaderHelper._floor_boundary(globals.config.scene_starts, index))

## Reports whether an index begins a configured scene.
static func _scene_boundary(index: int) -> bool:
	var scenes := globals.config.scene_starts
	var scene := scenes.bsearch(index)
	return scene < scenes.size() and scenes[scene] == index

## Finds the first passage in an NVL group, respecting image boundaries.
static func _group_start(index: int) -> int:
	if not settings.nvl_mode:
		return index
	var start: int = index - (index - _section_start(index)) % settings.nvl_step
	for i in range(index, start, -1):
		if globals.image_pages.has(i):
			return i
	return start

## Computes and caches the previous fitted or stepped reading position.
func previous_position() -> int:
	var last := ReaderHelper.skip_contents(group_start - 1, true)
	if settings.fill_enabled():
		back_limit = last + 1
		if page_size == Main.page.size and previous_pages.has(group_start):
			return previous_pages[group_start]
		return _fit_limit(last, _section_start(last) - 1, -1) + 1
	return _group_start(last)

## Computes the next position and records it for backward fitted navigation.
func next_position() -> int:
	var next := ReaderHelper.skip_contents(group_end)
	if settings.fill_enabled():
		if page_size != Main.page.size:
			previous_pages.clear()
			page_size = Main.page.size
		previous_pages[next] = group_start
		back_limit = -1
	return next

## Recalculates the current page after its viewport changes size.
func _refit(view: ScrollContainer) -> void:
	if globals.reading and view == reader.scroll and globals.image_index < 0:
		reader._show_text(true)

## Measures passages in one direction until the next one no longer fits.
func _fit_limit(first: int, limit: int, direction: int) -> int:
	# Back can measure a different passage before it becomes visible.
	var style := globals.config.style_for(first)
	var area := _fit_area(style)
	if area.x <= 0 or area.y <= 0:
		return first + direction

	var measurement := {"columns": 0, "text": "", "ruby": false,
		"area": area, "style": style, "direction": direction}
	for index in range(first, limit, direction):
		# Never skip over an image or combine its page with the preceding text.
		if index != first and _hard_boundary(index, direction):
			return index
		# A single oversized passage remains scrollable even on a small screen.
		if not _fits(index, measurement):
			return index if index != first else first + direction
	return limit

## Reports an image or scene boundary that fitted text cannot cross.
static func _hard_boundary(index: int, direction: int) -> bool:
	var boundary := index if direction > 0 else index + 1
	return globals.image_pages.has(boundary) or _scene_boundary(boundary)

## Adds one candidate passage to the measurement and checks the available area.
func _fits(index: int, measurement: Dictionary) -> bool:
	var has_ruby := settings.show_furigana and not reader.ruby_for(index).is_empty()
	measurement.ruby = measurement.ruby or has_ruby
	var passage: String = globals.passages[index]
	if vertical_page:
		var breaks := vertical_page.column_breaks(passage, measurement.area.y)
		# The text server returns a start/end pair for each column.
		measurement.columns += breaks.size() / 2
		return measurement.columns * vertical_page.width_per_column(measurement.ruby) <= measurement.area.x
	measurement.text = _joined_text(measurement.text, passage, measurement.direction)
	return _text_fits(measurement.text, measurement.area, measurement.style, measurement.ruby)

## Returns usable text dimensions after accounting for scrollbars and style.
func _fit_area(style: Dictionary) -> Vector2:
	var view := reader.scroll
	var area := view.size
	if vertical_page:
		vertical_page.apply_style(style)
		area.y -= view.get_h_scroll_bar().get_combined_minimum_size().y
	else:
		ReaderHelper._style_label(measure, style)
		area.x -= view.get_v_scroll_bar().get_combined_minimum_size().x
		measure.size = Vector2(maxf(1, area.x), 0)
	return area

## Adds a passage on the correct side of the fitted text.
func _joined_text(text: String, passage: String, direction: int) -> String:
	if text.is_empty():
		return passage
	return text + passage_separator + passage if direction > 0 else passage + passage_separator + text

## Measures horizontal text with the furigana line reserve.
func _text_fits(text: String, area: Vector2, style: Dictionary, has_ruby: bool) -> bool:
	measure.text = text
	var reserve := 0
	if has_ruby:
		reserve = RubyOverlay.reserve_height(style.get("font_size", settings.font_size))
	measure.add_theme_constant_override("line_spacing", reserve)
	return measure.get_minimum_size().y <= area.y - reserve

## Returns the exclusive end of the current chapter or contents section.
static func _section_end(index: int, chapter: int) -> int:
	var end := globals.passages.size()
	if chapter < globals.chapter_starts.size():
		end = globals.chapter_starts[chapter]
	elif index < globals.chapter_end:
		end = globals.chapter_end
	var contents := globals.contents_starts.bsearch(index)
	if contents < globals.contents_starts.size():
		end = mini(end, globals.contents_starts[contents])
	return end
