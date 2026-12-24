extends "reader_layout.gd"

const Illustration = preload("reader_illustration.gd")
const PORTRAIT_SIZE := 64

var illustration: Illustration
var first_new_character := 0
var ruby_spacer: Control
var ruby_overlay: RubyOverlay
var panel: PanelContainer
var textbox_style: StyleBoxFlat
var portrait: AnimatedView
var title: Label
var dialogue: Label
var portrait_path := ""

## Rebuilds the reader interface and presents the current text or image position.
func build(allow_intro := false) -> void:
	Main.reader._clear()
	previous_pages.clear()
	passage_separator = " " if settings.passage_spacing != "newline" else "\n\n" if vertical_active() else "\n"
	back_limit = -1
	if globals.image_index >= ReaderHelper.image_count(globals.position_index):
		globals.image_index = -1
	if globals.image_index < 0:
		globals.position_index = mini(globals.position_index, globals.passages.size() - 1)
	globals.reading = true
	var page := Main.page
	_build_header(page)
	var content: BoxContainer = page
	if settings.nvl_mode:
		content = Helpers._row(page)
		content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_textbox(content)
	_build_footer(page)
	page.get_viewport().gui_release_focus()
	reader._present_page(allow_intro)

## Creates navigation, progress, chapter, save, and settings controls.
func _build_header(page: BoxContainer) -> void:
	var top := Helpers._row(page)
	Helpers._button(top, "Library", Main.library._library)
	var counter := Control.new()
	counter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(counter)
	reader.progress = Helpers._label(counter, "", SMALL_FONT_SIZE)
	reader.progress.visible = settings.show_progress
	reader.progress.autowrap_mode = TextServer.AUTOWRAP_OFF
	reader.progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	reader.progress.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	reader.progress.clip_text = true
	counter.resized.connect(ReaderHelper._layout_counter.bind(counter, reader.progress))
	if not globals.chapter_titles.is_empty():
		Helpers._button(top, "Chapters", ReaderHelper.show_chapters.bind(reader))
	Helpers._button(top, "Saves", ReaderHelper.show_slots.bind(reader))
	Helpers._button(top, "Settings", settings._settings.bind(reader._resume_book))
	if not globals.chapter_titles.is_empty():
		top.resized.connect(ReaderHelper._size_header.bind(top))
		ReaderHelper._size_header(top)

## Creates the illustration and text panels and connects fitted-page resizing.
func _build_textbox(content: BoxContainer) -> void:
	illustration = Illustration.new(reader)
	content.add_child(illustration)
	panel = PanelContainer.new()
	# The global style is also shared by menu buttons.
	textbox_style = settings.textbox_style.duplicate()
	panel.add_theme_stylebox_override("panel", textbox_style)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	_heading_row(Helpers._row(box))
	_text_area(box)
	if settings.fill_enabled():
		reader.scroll.resized.connect(_refit.bind(reader.scroll), CONNECT_DEFERRED)

## Creates the portrait, speaker, chapter label, and voice toggle.
func _heading_row(heading: HBoxContainer) -> void:
	portrait_path = ""
	portrait = ReaderHelper._animated_view()
	portrait.custom_minimum_size = Vector2.ONE * PORTRAIT_SIZE
	portrait.hide()
	heading.add_child(portrait)
	title = Helpers._label(heading, "", SMALL_FONT_SIZE)
	title.max_lines_visible = 1
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_color_override("font_color", settings.font_color)
	reader.chapter_label = Helpers._label(heading, "", SMALL_FONT_SIZE)
	reader.chapter_label.visible = settings.show_progress and not reader.subtitles
	reader.chapter_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	reader.chapter_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	reader.chapter_label.add_theme_color_override("font_color", settings.font_color)
	if reader.playback.has_voice():
		var caption := "Voice: On" if globals.voiced else "Voice: Off"
		reader.playback.voice_toggle = Helpers._button(heading, caption, reader.playback._toggle_voice)

## Creates either the vertical column view or horizontal scrollable text view.
func _text_area(box: VBoxContainer) -> void:
	if vertical_active():
		reader.scroll = ScrollContainer.new()
		reader.scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		reader.scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		reader.scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
		box.add_child(reader.scroll)
		vertical_page = VerticalPage.new()
		reader.scroll.add_child(vertical_page)
		vertical_page.gui_input.connect(reader.controls._tap.bind(vertical_page))
	else:
		vertical_page = null
		_horizontal_text(box)

## Creates back, autoplay, hide, replay, and next controls.
func _build_footer(page: BoxContainer) -> void:
	var bottom := Helpers._row(page)
	Helpers._button(bottom, "Back", reader._turn.bind(-1))
	var auto_button := Helpers._button(bottom, "Auto", reader.playback._toggle_autoplay)
	auto_button.toggle_mode = true
	auto_button.button_pressed = settings.autoplay
	auto_button.tooltip_text = "Toggle autoplay"
	auto_button.text = "Auto: On" if settings.autoplay else "Auto: Off"
	reader.playback.auto_button = auto_button
	var hide_button := Helpers._button(bottom, "Hide", reader.toggle_background)
	var hide_key := OS.get_keycode_string(settings.shortcuts.hide)
	hide_button.tooltip_text = "Show only the background (%s). Tap anywhere to return." % hide_key
	if reader.playback.has_voice():
		reader.playback.replay = Helpers._button(bottom, "Replay", reader.playback._play_voice)
		reader.playback.replay.disabled = not globals.voiced
	reader.next = Helpers._button(bottom, "Next", reader._turn.bind(1), true)
	reader.next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.resized.connect(ReaderHelper._size_footer.bind(bottom))
	ReaderHelper._size_footer(bottom)

## Builds the horizontal passage label, ruby overlay, and measurement label.
func _horizontal_text(box: VBoxContainer) -> void:
	var list := Helpers._list(box)
	ruby_spacer = Control.new()
	ruby_spacer.hide()
	list.add_child(ruby_spacer)
	reader.scroll = list.get_parent() as ScrollContainer
	reader.scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.gui_input.connect(reader.controls._tap.bind(list, not settings.nvl_mode))
	if settings.fill_enabled():
		measure = Helpers._label(box, "")
		settings.apply_font(measure)
		measure.hide()
	dialogue = Helpers._label(list, "")
	settings.apply_font(dialogue)
	dialogue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ruby_overlay = RubyOverlay.new()
	dialogue.add_child(ruby_overlay)
	if settings.nvl_mode:
		# Wrapping can change the scroll range after the first layout pass.
		reader.scroll.get_v_scroll_bar().changed.connect(
			_scroll_to_passage.bind(dialogue, reader.scroll), CONNECT_DEFERRED)

## Routes mouse movement to the active horizontal or vertical ruby renderer.
func update_hover(viewport_point: Vector2) -> void:
	if is_instance_valid(vertical_page) and vertical_page.is_inside_tree():
		vertical_page.update_hover(viewport_point)
	elif is_instance_valid(ruby_overlay) and ruby_overlay.is_inside_tree():
		ruby_overlay.update_hover(viewport_point)

## Reports whether a press begins on an annotated word in the active renderer.
func click_hit(viewport_point: Vector2) -> bool:
	if is_instance_valid(vertical_page) and vertical_page.is_inside_tree():
		return vertical_page.click_hit(viewport_point)
	if is_instance_valid(ruby_overlay) and ruby_overlay.is_inside_tree():
		return ruby_overlay.click_hit(viewport_point)
	return false

## Toggles a reading in the active renderer.
func toggle_click(viewport_point: Vector2) -> bool:
	if is_instance_valid(vertical_page) and vertical_page.is_inside_tree():
		return vertical_page.toggle_click(viewport_point)
	if is_instance_valid(ruby_overlay) and ruby_overlay.is_inside_tree():
		return ruby_overlay.toggle_click(viewport_point)
	return false

## Offsets passage furigana spans into the combined page text.
func _ruby_items(start: int, end: int) -> Array:
	var items := []
	if not settings.furigana_enabled():
		return items
	var offset := 0
	for index in range(start, end):
		for annotation in reader.ruby_for(index):
			items.append({"start": annotation.start + offset,
				"end": annotation.end + offset, "reading": annotation.reading,
				"joined": annotation.get("joined", false)})
		offset += globals.passages[index].length() + (passage_separator.length() if index < end - 1 else 0)
	return items

## Shows a standalone illustration and hides the text panel.
func show_image(index: int, path: String) -> void:
	back_limit = -1
	group_start = index
	group_end = index
	panel.hide()
	illustration.set_image(path)
	illustration.show()

## Selects, styles, groups, and renders the current passage range.
func show_passage(chapter: int) -> String:
	panel.show()
	if settings.separate_images:
		illustration.set_image("")
	var index := globals.position_index
	var line := _apply_passage_style(index)
	group_start = index
	group_end = index + 1
	# Restart the count at each chapter or scene so Back and Load agree.
	var start := _section_start(index)
	var end := _section_end(index, chapter)
	var page_start := index
	if settings.fill_enabled():
		_fill_page(index, end)
	elif settings.nvl_mode:
		page_start = _nvl_page(index, start, end)
	else:
		illustration.show_range(index, index)
		# Join a mid-sentence passage with its continuation.
		while group_end < end and not ReaderHelper._sentence_end(globals.passages[group_end - 1]):
			group_end += 1
	var text := passage_separator.join(globals.passages.slice(group_start, group_end))
	if vertical_page:
		_show_vertical(page_start, line)
	else:
		_render_text(page_start, line, text)
	return text

## Applies passage colors, speaker, portrait, and textbox style.
func _apply_passage_style(index: int) -> Dictionary:
	var line := globals.config.style_for(index)
	var text_color: Color = line.get("text_color", settings.font_color)
	textbox_style.bg_color = line.get("textbox_color", settings.textbox_style.bg_color)
	title.add_theme_color_override("font_color", line.get("speaker_color", text_color))
	reader.chapter_label.add_theme_color_override("font_color", line.get("chapter_color", text_color))
	title.text = line.get("speaker", globals.state.get_value("book", "title"))
	var path: String = line.get("portrait", "")
	if path != portrait_path:
		portrait_path = path
		portrait.set_media(path)
		portrait.visible = portrait.texture != null
	return line

## Fits passages into the available page and prefers sentence boundaries.
func _fill_page(index: int, end: int) -> void:
	illustration.show_range(index, index)
	if back_limit > index:
		end = mini(end, back_limit)
	group_end = _fit_limit(index, end, 1)
	# Pull the page end back to a sentence boundary so the text never
	# stops mid-sentence; the fragment resumes on the next page.
	var aligned := group_end
	while aligned > group_start and not ReaderHelper._sentence_end(globals.passages[aligned - 1]):
		aligned -= 1
	if aligned > group_start:
		group_end = aligned

## Builds an NVL history group while respecting image and scene boundaries.
func _nvl_page(index: int, start: int, end: int) -> int:
	group_start = _group_start(index)
	group_end = mini(index + settings.nvl_step - (index - start) % settings.nvl_step, end)
	for i in range(index + 1, group_end):
		if _hard_boundary(i, 1):
			group_end = i
			break
	var page_start := index - (index - start) % NVL_PAGE_SIZE
	illustration.show_range(page_start, group_end - 1)
	return page_start

## Passes visible passages and their furigana to the vertical column renderer.
func _show_vertical(page_start: int, line: Dictionary) -> void:
	vertical_page.apply_style(line)
	var annotations := []
	for i in range(page_start, group_end):
		annotations.append(reader.ruby_for(i) if settings.furigana_enabled() else [])
	vertical_page.show_passages(globals.passages.slice(page_start, group_end),
		group_start - page_start, annotations)

## Renders horizontal text, furigana, and the first newly revealed position.
func _render_text(page_start: int, line: Dictionary, text: String) -> void:
	ReaderHelper._style_label(dialogue, line)
	var prefix := ""
	if page_start < group_start:
		prefix = passage_separator.join(globals.passages.slice(page_start, group_start)) + passage_separator
	first_new_character = prefix.length()
	dialogue.text = prefix + text
	var ruby_items := _ruby_items(page_start, group_end)
	var ruby_reserve := RubyOverlay.reserve_height(line.get("font_size", settings.font_size))
	ruby_spacer.custom_minimum_size.y = ruby_reserve
	ruby_spacer.visible = not ruby_items.is_empty()
	dialogue.add_theme_constant_override("line_spacing", ruby_reserve if ruby_items else 0)
	ruby_overlay.configure(dialogue, ruby_items,
		settings.furigana_hover(), settings.furigana_click())
	if not settings.nvl_mode:
		reader.scroll.scroll_vertical = 0
		return
	# Wait for wrapped text to settle before scrolling to the new passage.
	_scroll_to_passage.call_deferred(dialogue, reader.scroll)

## Scrolls wrapped NVL text so the new passage is visible after layout.
func _scroll_to_passage(label: Label, scroll_view: ScrollContainer) -> void:
	# A deferred callback can outlive its page after a quick turn or menu change.
	if is_instance_valid(label) and label.is_inside_tree() and is_instance_valid(scroll_view):
		var bar := scroll_view.get_v_scroll_bar()
		var offset := 0
		if first_new_character > 0:
			offset = int(label.position.y + label.get_character_bounds(first_new_character).position.y)
		var target := clampi(offset, 0, int(bar.max_value - bar.page))
		if scroll_view.scroll_vertical != target:
			scroll_view.scroll_vertical = target
