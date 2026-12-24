class_name ReaderHelper
extends Constants

const MENU_TITLE_SIZE := 30
const SAVE_SLOTS := 3
const COMPACT_FOOTER := 400
const COMPACT_HEADER := 420
const FULL_HEADER := 540
const COMPACT_GAP := 3
const COMPACT_FONT_SIZE := 14
const CHAPTER_BUTTON_SIZE := 19
const INTRO_INSET := 0.08
const INTRO_COLUMNS := 24
const FADE_IN := 0.2
const FADE_OUT := 0.3
const MIN_COUNTER_SIZE := 10

## Creates an aspect-preserving animated image widget.
static func _animated_view() -> AnimatedView:
	var view := AnimatedView.new()
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return view

## Applies merged book style with reader preferences as fallbacks.
static func _style_label(label: Label, style: Dictionary) -> void:
	label.add_theme_font_override("font", style.get("font", settings.reader_font))
	label.add_theme_font_size_override("font_size", style.get("font_size", settings.font_size))
	label.add_theme_color_override("font_color", style.get("text_color", settings.font_color))
	label.add_theme_color_override("font_outline_color", style.get("outline_color", Color.BLACK))
	label.add_theme_constant_override("outline_size", style.get("outline_size", 0))

## Reports whether text ends at punctuation suitable for a page boundary.
static func _sentence_end(text: String) -> bool:
	text = text.strip_edges()
	return not text.is_empty() and \
		text.right(1) in "。！？!?…」』）》〉」\".!?'"

## Returns the greatest sorted boundary at or before an index.
static func _floor_boundary(marks, index: int) -> int:
	var hit: int = marks.bsearch(index, false)
	return marks[hit - 1] if hit > 0 else 0

## Adjusts footer spacing and font size for narrow windows.
static func _size_footer(bottom: HBoxContainer) -> void:
	_size_row(bottom, bottom.get_viewport_rect().size.x < COMPACT_FOOTER, BUTTON_FONT_SIZE)

## Adjusts header spacing and font size for narrow windows.
static func _size_header(top: HBoxContainer) -> void:
	var width := Main.page.size.x
	_size_row(top, width < COMPACT_HEADER, BUTTON_FONT_SIZE if width < FULL_HEADER else FONT_SIZE)

## Applies compact or normal typography to every control in a row.
static func _size_row(row: HBoxContainer, compact: bool, pixels: int) -> void:
	row.add_theme_constant_override("separation", COMPACT_GAP if compact else ROW_GAP)
	for child in row.get_children():
		child.add_theme_font_size_override("font_size", COMPACT_FONT_SIZE if compact else pixels)

## Publishes the most recent EPUB parse into shared reader state.
static func _load_epub() -> void:
	globals.image_pages = EPUB.image_pages
	globals.ruby_pages = EPUB.ruby_pages
	globals.chapter_starts = EPUB.chapter_starts
	globals.chapter_titles = EPUB.chapter_titles
	globals.contents_starts = EPUB.contents_starts
	globals.contents_ends = EPUB.contents_ends
	globals.chapter_end = EPUB.chapter_end

## Loads enabled JSON configuration and registers its illustrations.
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

## Returns how many standalone turns an image anchor requires.
static func image_count(index: int) -> int:
	if not globals.image_pages.has(index):
		return 0
	# Only the last image at an anchor can share the following text page.
	# Earlier images and those after the final passage need their own turns.
	var inline_count := 1 if not settings.separate_images and index < globals.passages.size() else 0
	return globals.image_pages[index].size() - inline_count

## Moves forward or backward over generated ranges of printed contents.
static func skip_contents(index: int, backward := false) -> int:
	var pos := globals.contents_starts.bsearch(index, false) - 1
	while pos >= 0 and index >= globals.contents_starts[pos] and index < globals.contents_ends[pos]:
		if backward:
			index = globals.contents_starts[pos] - 1
			pos -= 1
		else:
			index = globals.contents_ends[pos]
			pos += 1
			if pos == globals.contents_starts.size():
				break
	return index

## Publishes subtitle state and maps audiobook chapters into shared reader state.
static func _load_srt(audio_path: String) -> void:
	globals.image_pages.clear()
	globals.ruby_pages.clear()
	globals.contents_starts.clear()
	globals.contents_ends.clear()
	globals.chapter_end = globals.passages.size()
	SRT.read_audio_chapters(audio_path)
	globals.chapter_titles = SRT.chapter_titles
	globals.chapter_starts = PackedInt32Array([0]) if globals.chapter_titles.is_empty() else SRT.chapter_starts

## Builds the chapter menu and highlights the current chapter.
static func show_chapters(reader: Reader) -> void:
	reader._clear()
	Main.page.set_meta("return_action", reader.view.build)
	var header := Helpers._row(Main.page)
	Helpers._label(header, "Chapters", MENU_TITLE_SIZE)
	Helpers._button(header, "Return", reader.view.build)
	var list := Helpers._list(Main.page)
	var current := globals.chapter_starts.bsearch(globals.position_index, false) - 1
	var current_button: Button
	for i in globals.chapter_starts.size():
		var active := i == current and globals.position_index < globals.chapter_end
		var label := globals.chapter_titles[i] if not globals.chapter_titles[i].is_empty() else "Chapter %d" % (i + 1)
		var button := Helpers._button(list, label, reader._load_slot.bind(globals.chapter_starts[i]), active)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.add_theme_font_size_override("font_size", CHAPTER_BUTTON_SIZE)
		if active:
			current_button = button
			(list.get_parent() as ScrollContainer).ensure_control_visible.call_deferred(button)
	if current_button:
		current_button.grab_focus()
	else:
		Helpers._focus_first(list)

## Builds numbered save slots and the read-from-start action.
static func show_slots(reader: Reader) -> void:
	reader._clear()
	Main.page.set_meta("return_action", reader.view.build)
	var header := Helpers._row(Main.page)
	Helpers._label(header, "Saves", MENU_TITLE_SIZE)
	Helpers._button(header, "Return", reader.view.build)
	var list := Helpers._list(Main.page)
	for i in range(1, SAVE_SLOTS + 1):
		var slot := str(i)
		var saved: int = globals.state.get_value("saves", slot, -1)
		var row := Helpers._row(list)
		var caption := "Empty" if saved < 0 else str(saved + 1)
		if globals.state.get_value("images", slot, -1) >= 0:
			caption = "Image"
		Helpers._button(row, "Slot %s : %s" % [slot, caption], reader._load_slot.bind(saved, slot)).disabled = saved < 0
		Helpers._button(row, "Save" if saved < 0 else "Overwrite", reader._store_slot.bind(slot), true)
	Helpers._button(list, "Read from start", reader._load_slot.bind(0))
	Helpers._focus_first(list)

## Creates a tappable full-window chapter title with a timed fade.
static func show_chapter_intro(chapter: int, finish: Callable) -> Control:
	var cover := Button.new()
	cover.focus_mode = Control.FOCUS_NONE
	cover.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var veil := StyleBoxFlat.new()
	veil.bg_color = Color("10192ccd")
	for state in ["normal", "hover", "pressed"]:
		cover.add_theme_stylebox_override(state, veil)
	Main.instance.add_child(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var caption := globals.chapter_titles[chapter]
	if caption.is_empty():
		caption = "Chapter %d" % (chapter + 1)
	cover.accessibility_name = caption
	_intro_label(cover, caption)
	cover.pressed.connect(finish)
	_intro_fade(cover, finish)
	return cover

## Styles and scales the chapter-intro caption.
static func _intro_label(cover: Button, caption: String) -> void:
	var label := Helpers._label(cover, caption)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", globals.config.style_for(globals.position_index)
		.get("font", settings.reader_font))
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.anchor_left = INTRO_INSET
	label.anchor_right = 1.0 - INTRO_INSET
	var resize := func():
		label.add_theme_font_size_override("font_size", clampi(int(cover.size.x / INTRO_COLUMNS), FONT_SIZE, MAX_SIZE))
	cover.resized.connect(resize)
	resize.call()

## Animates the chapter-intro fade and schedules its completion.
static func _intro_fade(cover: Button, finish: Callable) -> void:
	var fade := cover.create_tween()
	cover.modulate.a = 0
	fade.tween_property(cover, "modulate:a", 1.0, FADE_IN)
	fade.tween_interval(CHAPTER_INTRO_SECONDS - FADE_IN - FADE_OUT)
	fade.tween_property(cover, "modulate:a", 0.0, FADE_OUT)
	fade.tween_callback(finish)

## Labels front matter, numbered chapters, or back matter for EPUB books.
static func _update_chapter_label(reader: Reader, chapter: int) -> void:
	if reader.subtitles:
		return
	if chapter == 0:
		reader.chapter_label.text = "Front matter"
	elif globals.position_index >= globals.chapter_end:
		reader.chapter_label.text = "Back matter"
	else:
		reader.chapter_label.text = "Chapter %d / %d" % [chapter, globals.chapter_starts.size()]

## Copies newly revealed text after waiting for fitted-page layout when necessary.
static func _copy_page(reader: Reader, new_text: String) -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return
	if settings.fill_enabled():
		# Let the containers settle before copying the fitted page.
		var current_view := reader.scroll
		await reader.get_tree().process_frame
		if not globals.reading or current_view != reader.scroll or globals.image_index >= 0:
			return
		new_text = reader.view.passage_separator.join(globals.passages.slice(
			reader.view.group_start, reader.view.group_end))
	if DisplayServer.clipboard_get() != new_text:
		DisplayServer.clipboard_set(new_text)

## Sizes the progress counter to its widest possible text.
static func _layout_counter(counter: Control, label: Label) -> void:
	# Reserve the widest position once per layout, keeping the slash stationary.
	var font := label.get_theme_font("font")
	var total := str(globals.passages.size())
	var probe := "8".repeat(total.length()) + " / " + total
	var pixels := SMALL_FONT_SIZE
	var width := font.get_string_size(probe, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	while pixels > MIN_COUNTER_SIZE and width > counter.size.x:
		pixels -= 1
		width = font.get_string_size(probe, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	label.add_theme_font_size_override("font_size", pixels)
	label.size = Vector2(ceilf(width), counter.size.y)
	label.position = Vector2(floorf((counter.size.x - width) / 2), 0)
