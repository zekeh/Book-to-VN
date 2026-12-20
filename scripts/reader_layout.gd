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

func _init(controller: Reader) -> void:
	reader = controller

static func vertical_active() -> bool:
	return settings.nvl_mode and settings.vertical_text \
		and (Reader.vertical_supported or settings.force_vertical)

static func _section_start(index: int) -> int:
	var start := ReaderHelper._floor_boundary(globals.chapter_starts, index)
	if index >= globals.chapter_end:
		start = globals.chapter_end
	start = maxi(start, ReaderHelper._floor_boundary(globals.contents_ends, index))
	return maxi(start, ReaderHelper._floor_boundary(globals.config.scene_starts, index))

static func _scene_boundary(index: int) -> bool:
	var scenes := globals.config.scene_starts
	var scene := scenes.bsearch(index)
	return scene < scenes.size() and scenes[scene] == index

static func _group_start(index: int) -> int:
	if not settings.nvl_mode:
		return index
	var start: int = index - (index - _section_start(index)) % settings.nvl_step
	for i in range(index, start, -1):
		if globals.image_pages.has(i):
			return i
	return start

func previous_position() -> int:
	var last := ReaderHelper.skip_contents(group_start - 1, true)
	if settings.fill_enabled():
		back_limit = last + 1
		if page_size == Main.page.size and previous_pages.has(group_start):
			return previous_pages[group_start]
		return _fit_limit(last, _section_start(last) - 1, -1) + 1
	return _group_start(last)

func next_position() -> int:
	var next := ReaderHelper.skip_contents(group_end)
	if settings.fill_enabled():
		if page_size != Main.page.size:
			previous_pages.clear()
			page_size = Main.page.size
		previous_pages[next] = group_start
		back_limit = -1
	return next

func _refit(view: ScrollContainer) -> void:
	if globals.reading and view == reader.scroll and globals.image_index < 0:
		reader._show_text(true)

func _fit_limit(first: int, limit: int, direction: int) -> int:
	# Back can measure a different passage before it becomes visible.
	var style := globals.config.style_for(first)
	var area := _fit_area(style)
	if area.x <= 0 or area.y <= 0:
		return first + direction

	var fit := {"columns": 0, "text": "", "ruby": false,
		"area": area, "style": style, "direction": direction}
	for i in range(first, limit, direction):
		# Never skip over an image or combine its page with the preceding text.
		if i != first and _hard_boundary(i, direction):
			return i
		# A single oversized passage remains scrollable even on a small screen.
		if not _fits(i, fit):
			return i if i != first else first + direction
	return limit

static func _hard_boundary(i: int, direction: int) -> bool:
	var boundary := i if direction > 0 else i + 1
	return globals.image_pages.has(boundary) or _scene_boundary(boundary)

func _fits(i: int, fit: Dictionary) -> bool:
	fit.ruby = fit.ruby or (settings.show_furigana and not reader.ruby_for(i).is_empty())
	var passage: String = globals.passages[i]
	if vertical_page:
		var breaks := vertical_page.column_breaks(passage, fit.area.y)
		# The text server returns a start/end pair for each column.
		fit.columns += breaks.size() >> 1
		return fit.columns * vertical_page.width_per_column(fit.ruby) <= fit.area.x
	fit.text = _joined_text(fit.text, passage, fit.direction)
	return _text_fits(fit.text, fit.area, fit.style, fit.ruby)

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

func _joined_text(text: String, passage: String, direction: int) -> String:
	if text.is_empty():
		return passage
	return text + passage_separator + passage if direction > 0 else passage + passage_separator + text

func _text_fits(text: String, area: Vector2, style: Dictionary, has_ruby: bool) -> bool:
	measure.text = text
	var reserve := 0
	if has_ruby:
		reserve = RubyOverlay.reserve_height(style.get("font_size", settings.font_size))
	measure.add_theme_constant_override("line_spacing", reserve)
	return measure.get_minimum_size().y <= area.y - reserve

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
