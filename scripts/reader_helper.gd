class_name ReaderHelper
extends Constants

static func _animated_view() -> AnimatedView:
	var view := AnimatedView.new()
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return view

static func _style_label(label: Label, style: Dictionary) -> void:
	label.add_theme_font_override("font", style.get("font", settings.reader_font))
	label.add_theme_font_size_override("font_size", style.get("font_size", settings.font_size))
	label.add_theme_color_override("font_color", style.get("text_color", settings.font_color))
	label.add_theme_color_override("font_outline_color", style.get("outline_color", Color.BLACK))
	label.add_theme_constant_override("outline_size", style.get("outline_size", 0))

static func _sentence_end(text: String) -> bool:
	text = text.strip_edges()
	return not text.is_empty() and \
		text.right(1) in "。！？!?…」』）》〉」\".!?'"

static func _floor_boundary(marks, index: int) -> int:
	var hit: int = marks.bsearch(index, false)
	return marks[hit - 1] if hit > 0 else 0

static func _size_footer(bottom: HBoxContainer) -> void:
	_size_row(bottom, bottom.get_viewport_rect().size.x < 400, 18)

static func _size_header(top: HBoxContainer) -> void:
	_size_row(top, Main.page.size.x < 420, 18 if Main.page.size.x < 540 else FONT_SIZE)

static func _size_row(row: HBoxContainer, compact: bool, pixels: int) -> void:
	row.add_theme_constant_override("separation", 3 if compact else 8)
	for child in row.get_children():
		child.add_theme_font_size_override("font_size", 14 if compact else pixels)

static func _load_epub(book: EPUB) -> void:
	globals.image_pages = book.image_pages
	globals.ruby_pages = book.ruby_pages
	globals.chapter_starts = book.chapter_starts
	globals.chapter_titles = book.chapter_titles
	globals.contents_starts = book.contents_starts
	globals.contents_ends = book.contents_ends
	globals.chapter_end = book.chapter_end

static func _apply_book_config(id: String) -> void:
	globals.config = BookConfig.new()
	if globals.state.get_value("book", "config_enabled", true):
		var error := globals.config.read_config(id, globals.passages.size())
		if not error.is_empty():
			globals.config = BookConfig.new()
			Helpers._message("Book config not applied: " + error)
		elif not globals.config.problems.is_empty():
			for p in globals.config.problems:
				push_warning("Book config: " + p)
			Helpers._message("Book config applied; skipped %d invalid item%s." % [
				globals.config.problems.size(), "" if globals.config.problems.size() == 1 else "s"])
	for index in globals.config.lines:
		if globals.config.lines[index].has("image"):
			if not globals.image_pages.has(index):
				globals.image_pages[index] = []
			globals.image_pages[index].append("config://" + str(index))
