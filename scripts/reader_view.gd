extends Constants

const RubyOverlay = preload("ruby_overlay.gd")

var reader: Reader
var helpers: Helpers
var first_new_character := 0
var vertical_page: VerticalPage
var illustration: AnimatedView
var reveal_button: TextureButton
var ruby_spacer: Control
var ruby_overlay: Control
var panel: PanelContainer
var textbox_style: StyleBoxFlat
var portrait: AnimatedView
var title: Label
var dialogue: Label
var portrait_path := ""
var image_path := ""
var group_start := 0
var group_end := 0 # Exclusive, also the next reading position.
var previous_pages: Dictionary[int, int] = {}
var page_size := Vector2.ZERO
var back_limit := -1
var measure: Label
var passage_separator := "\n"

func _init(controller: Reader) -> void:
	reader = controller
	helpers = controller.helpers

func show_chapter_intro(chapter: int) -> Control:
	var cover := Button.new()
	cover.focus_mode = Control.FOCUS_NONE
	cover.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var veil := StyleBoxFlat.new()
	veil.bg_color = Color("10192ccd")
	for state in ["normal", "hover", "pressed"]:
		cover.add_theme_stylebox_override(state, veil)
	helpers.get_parent().add_child(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var caption := reader.chapter_titles[chapter]
	if caption.is_empty():
		caption = "Chapter %d" % (chapter + 1)
	cover.accessibility_name = caption
	_intro_label(cover, caption)
	cover.pressed.connect(reader._finish_intro)
	_intro_fade(cover)
	return cover

func _intro_label(cover: Button, caption: String) -> void:
	var label := Helpers._label(cover, caption)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", reader.config.style_for(reader.position_index)
		.get("font", settings.reader_font))
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.anchor_left = 0.08
	label.anchor_right = 0.92
	var resize := func():
		label.add_theme_font_size_override("font_size", clampi(int(cover.size.x / 24), 24, 48))
	cover.resized.connect(resize)
	resize.call()

func _intro_fade(cover: Button) -> void:
	var fade := cover.create_tween()
	cover.modulate.a = 0
	fade.tween_property(cover, "modulate:a", 1.0, 0.2)
	fade.tween_interval(CHAPTER_INTRO_SECONDS - 0.5)
	fade.tween_property(cover, "modulate:a", 0.0, 0.3)
	fade.tween_callback(reader._finish_intro)

func vertical_active() -> bool:
	return settings.nvl_mode and settings.vertical_text \
		and (reader.vertical_supported or settings.force_vertical)

func build(allow_intro := false) -> void:
	helpers._clear()
	previous_pages.clear()
	passage_separator = "\n" if settings.passage_spacing == "newline" else " "
	if vertical_active():
		passage_separator = "\n\n"
	back_limit = -1
	if reader.image_index >= reader.image_count(reader.position_index):
		reader.image_index = -1
	if reader.image_index < 0:
		reader.position_index = mini(reader.position_index, reader.passages.size() - 1)
	reader.reading = true
	var page := helpers.page
	_build_header(page)
	var content: BoxContainer = page
	if settings.nvl_mode:
		content = Helpers._row(page)
		content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_textbox(content)
	_build_footer(page)
	reader._present_page(allow_intro)

func _build_header(page: BoxContainer) -> void:
	var top := Helpers._row(page)
	Helpers._button(top, "Library", helpers.library._library)
	var counter := Control.new()
	counter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(counter)
	reader.progress = Helpers._label(counter, "", 17)
	reader.progress.visible = settings.show_progress
	reader.progress.autowrap_mode = TextServer.AUTOWRAP_OFF
	reader.progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	reader.progress.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	reader.progress.clip_text = true
	counter.resized.connect(_layout_counter.bind(counter, reader.progress))
	if not reader.chapter_titles.is_empty():
		Helpers._button(top, "Chapters", reader._chapters)
	Helpers._button(top, "Saves", reader._slots)
	Helpers._button(top, "Settings", settings._settings.bind(helpers, reader._resume_book))
	if not reader.chapter_titles.is_empty():
		top.resized.connect(_size_header.bind(top))
		_size_header(top)

func _build_textbox(content: BoxContainer) -> void:
	_illustration_area(content)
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

func _illustration_area(content: BoxContainer) -> void:
	illustration = AnimatedView.new()
	illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	illustration.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	illustration.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	illustration.size_flags_vertical = Control.SIZE_EXPAND_FILL
	illustration.size_flags_stretch_ratio = 0.65 if settings.nvl_mode else 1.5
	illustration.visible = not settings.nvl_mode
	illustration.gui_input.connect(reader._tap.bind(illustration))
	content.add_child(illustration)
	reveal_button = null
	illustration.resized.connect(_fit_reveal_button)
	image_path = ""

func _heading_row(heading: HBoxContainer) -> void:
	portrait_path = ""
	portrait = AnimatedView.new()
	portrait.custom_minimum_size = Vector2(64, 64)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.hide()
	heading.add_child(portrait)
	title = Helpers._label(heading, "", 17)
	title.max_lines_visible = 1
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_color_override("font_color", settings.font_color)
	reader.chapter_label = Helpers._label(heading, "", 17)
	reader.chapter_label.visible = settings.show_progress and not reader.subtitles
	reader.chapter_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	reader.chapter_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	reader.chapter_label.add_theme_color_override("font_color", settings.font_color)
	if reader.has_voice():
		reader.voice_toggle = Helpers._button(heading, "Voice: On" if reader.voiced else "Voice: Off", reader._toggle_voice)

func _text_area(box: VBoxContainer) -> void:
	if vertical_active():
		reader.scroll = ScrollContainer.new()
		reader.scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		reader.scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		reader.scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
		box.add_child(reader.scroll)
		vertical_page = VerticalPage.new()
		reader.scroll.add_child(vertical_page)
		vertical_page.gui_input.connect(reader._tap.bind(vertical_page))
	else:
		vertical_page = null
		_horizontal_text(box)

func _build_footer(page: BoxContainer) -> void:
	var bottom := Helpers._row(page)
	Helpers._button(bottom, "Back", reader._turn.bind(-1))
	var auto_button := Helpers._button(bottom, "Auto", reader._toggle_autoplay)
	auto_button.toggle_mode = true
	auto_button.button_pressed = settings.autoplay
	auto_button.tooltip_text = "Toggle autoplay"
	auto_button.add_theme_font_size_override("font_size", 18)
	auto_button.text = "Auto: On" if settings.autoplay else "Auto: Off"
	reader.auto_button = auto_button
	var hide_button := Helpers._button(bottom, "Hide", reader.toggle_background)
	var hide_key := OS.get_keycode_string(settings.shortcuts.hide)
	hide_button.tooltip_text = "Show only the background (%s). Tap anywhere to return." % hide_key
	hide_button.add_theme_font_size_override("font_size", 18)
	if reader.has_voice():
		reader.replay = Helpers._button(bottom, "Replay", reader._play_voice)
		reader.replay.add_theme_font_size_override("font_size", 18)
		reader.replay.disabled = not reader.voiced
	reader.next = Helpers._button(bottom, "Next", reader._turn.bind(1), true)
	reader.next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.resized.connect(_size_footer.bind(bottom))
	_size_footer(bottom)

func _horizontal_text(box: VBoxContainer) -> void:
	var list := Helpers._list(box)
	ruby_spacer = Control.new()
	ruby_spacer.hide()
	list.add_child(ruby_spacer)
	reader.scroll = list.get_parent() as ScrollContainer
	reader.scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.gui_input.connect(reader._tap.bind(list, not settings.nvl_mode))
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

func _ruby_items(start: int, end: int) -> Array:
	var items := []
	if not settings.show_furigana:
		return items
	var offset := 0
	for index in range(start, end):
		for annotation in reader.ruby_for(index):
			items.append({
				"start": annotation.start + offset,
				"end": annotation.end + offset,
				"reading": annotation.reading,
			})
		offset += reader.passages[index].length()
		if index < end - 1:
			offset += passage_separator.length()
	return items

func _section_start(index: int) -> int:
	var chapter := reader.chapter_starts.bsearch(index, false)
	var start := reader.chapter_starts[chapter - 1] if chapter > 0 else 0
	if index >= reader.chapter_end:
		start = reader.chapter_end
	var contents := reader.contents_ends.bsearch(index, false)
	if contents > 0:
		start = maxi(start, reader.contents_ends[contents - 1])
	var scenes := reader.config.scene_starts
	var scene := scenes.bsearch(index, false)
	return maxi(start, scenes[scene - 1]) if scene > 0 else start

func _scene_boundary(index: int) -> bool:
	var scenes := reader.config.scene_starts
	var scene := scenes.bsearch(index)
	return scene < scenes.size() and scenes[scene] == index

func _group_start(index: int) -> int:
	if not settings.nvl_mode:
		return index
	var start: int = index - (index - _section_start(index)) % settings.nvl_step
	for i in range(index, start, -1):
		if reader.image_pages.has(i):
			return i
	return start

func previous_position() -> int:
	var last := reader.skip_contents(group_start - 1, true)
	if settings.fill_enabled():
		back_limit = last + 1
		if page_size == helpers.page.size and previous_pages.has(group_start):
			return previous_pages[group_start]
		return _fit_limit(last, _section_start(last) - 1, -1) + 1
	return _group_start(last)

func next_position() -> int:
	var next := reader.skip_contents(group_end)
	if settings.fill_enabled():
		if page_size != helpers.page.size:
			previous_pages.clear()
			page_size = helpers.page.size
		previous_pages[next] = group_start
		back_limit = -1
	return next

func _refit(view: ScrollContainer) -> void:
	if reader.reading and view == reader.scroll and reader.image_index < 0:
		reader._show_text(true)

static func _style_label(label: Label, style: Dictionary) -> void:
	label.add_theme_font_override("font", style.get("font", settings.reader_font))
	label.add_theme_font_size_override("font_size", style.get("font_size", settings.font_size))
	label.add_theme_color_override("font_color", style.get("text_color", settings.font_color))
	label.add_theme_color_override("font_outline_color", style.get("outline_color", Color.BLACK))
	label.add_theme_constant_override("outline_size", style.get("outline_size", 0))

func _fit_limit(first: int, limit: int, direction: int) -> int:
	# Back can measure a different passage before it becomes visible.
	var style := reader.config.style_for(first)
	var area := _fit_area(style)
	if area.x <= 0 or area.y <= 0:
		return first + direction

	var fit := {"width": 0, "text": "", "ruby": false,
		"area": area, "style": style, "direction": direction}
	for i in range(first, limit, direction):
		# Never skip over an image or combine its page with the preceding text.
		if i != first and _hard_boundary(i, direction):
			return i
		# A single oversized passage remains scrollable even on a small screen.
		if not _fits(i, fit):
			return i if i != first else first + direction
	return limit

func _hard_boundary(i: int, direction: int) -> bool:
	var boundary := i if direction > 0 else i + 1
	return reader.image_pages.has(boundary) or _scene_boundary(boundary)

func _fits(i: int, fit: Dictionary) -> bool:
	fit.ruby = fit.ruby or (settings.show_furigana and not reader.ruby_for(i).is_empty())
	var passage: String = reader.passages[i]
	if vertical_page:
		var breaks := vertical_page.column_breaks(passage, fit.area.y)
		# The text server returns a start/end pair for each column.
		fit.width += (breaks.size() >> 1) * vertical_page.column_width
		return fit.width <= fit.area.x
	fit.text = _joined_text(fit.text, passage, fit.direction)
	return _text_fits(fit.text, fit.area, fit.style, fit.ruby)

func _fit_area(style: Dictionary) -> Vector2:
	var view := reader.scroll
	var area := view.size
	if vertical_page:
		vertical_page.apply_style(style)
		area.y -= view.get_h_scroll_bar().get_combined_minimum_size().y
	else:
		_style_label(measure, style)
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

static func _sentence_end(text: String) -> bool:
	text = text.strip_edges()
	return not text.is_empty() and \
		text.right(1) in "。！？!?…」』）》〉」\".!?'"

func show_image(index: int, path: String) -> void:
	back_limit = -1
	group_start = index
	group_end = index
	panel.hide()
	_set_image(path)
	illustration.show()

func show_passage(chapter: int) -> String:
	panel.show()
	if settings.separate_images:
		_set_image("")
	var index := reader.position_index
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
		_show_illustration(index, index)
		# Join a mid-sentence passage with its continuation.
		while group_end < end and not _sentence_end(reader.passages[group_end - 1]):
			group_end += 1
	var text := passage_separator.join(reader.passages.slice(group_start, group_end))
	if vertical_page:
		_show_vertical(page_start, line)
	else:
		_render_text(page_start, line, text)
	return text

func _apply_passage_style(index: int) -> Dictionary:
	var line := reader.config.style_for(index)
	var text_color: Color = line.get("text_color", settings.font_color)
	textbox_style.bg_color = line.get("textbox_color", settings.textbox_style.bg_color)
	title.add_theme_color_override("font_color", line.get("speaker_color", text_color))
	reader.chapter_label.add_theme_color_override("font_color", line.get("chapter_color", text_color))
	title.text = line.get("speaker", reader.state.get_value("book", "title"))
	var path: String = line.get("portrait", "")
	if path != portrait_path:
		portrait_path = path
		portrait.set_media(path)
		portrait.visible = portrait.texture != null
	return line

func _section_end(index: int, chapter: int) -> int:
	var end := reader.passages.size()
	if chapter < reader.chapter_starts.size():
		end = reader.chapter_starts[chapter]
	elif index < reader.chapter_end:
		end = reader.chapter_end
	var contents := reader.contents_starts.bsearch(index)
	if contents < reader.contents_starts.size():
		end = mini(end, reader.contents_starts[contents])
	return end

func _fill_page(index: int, end: int) -> void:
	_show_illustration(index, index)
	if back_limit > index:
		end = mini(end, back_limit)
	group_end = _fit_limit(index, end, 1)
	# Pull the page end back to a sentence boundary so the text never
	# stops mid-sentence; the fragment resumes on the next page.
	var aligned := group_end
	while aligned > group_start and not _sentence_end(reader.passages[aligned - 1]):
		aligned -= 1
	if aligned > group_start:
		group_end = aligned

func _nvl_page(index: int, start: int, end: int) -> int:
	group_start = _group_start(index)
	group_end = mini(index + settings.nvl_step - (index - start) % settings.nvl_step, end)
	for i in range(index + 1, group_end):
		if reader.image_pages.has(i) or _scene_boundary(i):
			group_end = i
			break
	var page_start := index - (index - start) % NVL_PAGE_SIZE
	_show_illustration(page_start, group_end - 1)
	return page_start

func _show_vertical(page_start: int, line: Dictionary) -> void:
	vertical_page.apply_style(line)
	var annotations := []
	for i in range(page_start, group_end):
		annotations.append(reader.ruby_for(i) if settings.show_furigana else [])
	vertical_page.show_passages(reader.passages.slice(page_start, group_end),
		group_start - page_start, annotations)

func _render_text(page_start: int, line: Dictionary, text: String) -> void:
	_style_label(dialogue, line)
	var prefix := ""
	if page_start < group_start:
		prefix = passage_separator.join(reader.passages.slice(page_start, group_start)) + passage_separator
	first_new_character = prefix.length()
	dialogue.text = prefix + text
	var ruby_items := _ruby_items(page_start, group_end)
	var ruby_reserve := RubyOverlay.reserve_height(line.get("font_size", settings.font_size))
	ruby_spacer.custom_minimum_size.y = ruby_reserve
	ruby_spacer.visible = not ruby_items.is_empty()
	dialogue.add_theme_constant_override("line_spacing", ruby_reserve if ruby_items else 0)
	ruby_overlay.configure(dialogue, ruby_items)
	if not settings.nvl_mode:
		reader.scroll.scroll_vertical = 0
		return
	# Wait for wrapped text to settle before scrolling to the new passage.
	_scroll_to_passage.call_deferred(dialogue, reader.scroll)

func _show_illustration(start: int, index: int) -> void:
	if settings.separate_images:
		return
	# Use the same XHTML and SVG image anchors as standalone navigation.
	var path := ""
	for i in range(index, start - 1, -1):
		if reader.image_pages.has(i):
			path = reader.image_pages[i].back()
			break
	_set_image(path)

func _set_image(path: String) -> void:
	if path == image_path:
		return
	image_path = path
	_clear_reveal_button()
	illustration.set_animation(null)
	illustration.texture = null
	illustration.visible = not settings.nvl_mode
	if path.is_empty():
		return
	var media := _config_media(path) if path.begins_with("config://") else _epub_media(path)
	if media.is_empty():
		return
	var image := media.image as Image
	var anim := media.animation as Animated
	if settings.blur_images:
		_hide_spoiler(image, anim)
	else:
		_display_image(image, anim)
		illustration.show()

func _config_media(path: String) -> Dictionary:
	var index := int(path.trim_prefix("config://"))
	var media_path: String = reader.config.lines[index].image
	var anim := Animated.load(media_path)
	if anim and anim.frames.is_empty():
		return {}
	var texture := anim.frames[0] if anim else BookConfig.static_texture(media_path)
	if not texture:
		return {}
	return {"image": texture.get_image(), "animation": anim}

func _epub_media(path: String) -> Dictionary:
	var archive := ZIPReader.new()
	if archive.open("user://" + reader.book_id + ".epub") != OK:
		return {}
	var data := archive.read_file(path)
	archive.close()
	if path.get_extension().to_lower() == "gif":
		var anim := Animated.from_data(data, path)
		if not anim or anim.frames.is_empty():
			return {}
		return {"image": anim.frames[0].get_image(), "animation": anim}
	var image := Image.new()
	var error := image.load_png_from_buffer(data) if path.get_extension().to_lower() == "png" \
		else image.load_jpg_from_buffer(data)
	if error != OK:
		return {}
	return {"image": image, "animation": null}

func _display_image(image: Image, anim: Animated) -> void:
	if anim:
		illustration.set_animation(anim)
	else:
		illustration.texture = ImageTexture.create_from_image(image)

func _hide_spoiler(image: Image, anim: Animated) -> void:
	# Only upload a heavily downsampled preview until the reader opts in.
	var preview := image.duplicate() as Image
	var dimensions := image.get_size()
	var scale := 10.0 / maxi(dimensions.x, dimensions.y)
	var small := Vector2i(Vector2(dimensions) * scale).max(Vector2i.ONE)
	preview.resize(small.x, small.y, Image.INTERPOLATE_TRILINEAR)
	preview.resize(dimensions.x, dimensions.y, Image.INTERPOLATE_BILINEAR)
	illustration.texture = ImageTexture.create_from_image(preview)
	# Consume the reveal click instead of passing it to page navigation.
	reveal_button = TextureButton.new()
	reveal_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	illustration.add_child(reveal_button)
	var hint := Helpers._label(reveal_button, "Tap to reveal", 15)
	hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_theme_stylebox_override("normal", Helpers._style(INK))
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	reveal_button.pressed.connect(func():
		_display_image(image, anim)
		_clear_reveal_button()
	)
	_fit_reveal_button()

func _clear_reveal_button() -> void:
	if is_instance_valid(reveal_button):
		reveal_button.hide()
		reveal_button.queue_free()
		reveal_button = null

func _fit_reveal_button() -> void:
	if not is_instance_valid(reveal_button) or not illustration.texture:
		return
	var ratio := illustration.size / illustration.texture.get_size()
	reveal_button.size = illustration.texture.get_size() * minf(ratio.x, ratio.y)
	reveal_button.position = (illustration.size - reveal_button.size) / 2.0

func _scroll_to_passage(current, viewport) -> void:
	# A deferred callback can outlive its page after a quick turn or menu change.
	if is_instance_valid(current) and current.is_inside_tree() and is_instance_valid(viewport):
		var bar: VScrollBar = viewport.get_v_scroll_bar()
		var offset := 0
		if first_new_character > 0:
			offset = int(current.position.y + current.get_character_bounds(first_new_character).position.y)
		var target := clampi(offset, 0, int(bar.max_value - bar.page))
		if viewport.scroll_vertical != target:
			viewport.scroll_vertical = target

static func _size_footer(bottom: HBoxContainer) -> void:
	var compact := bottom.get_viewport_rect().size.x < 400
	bottom.add_theme_constant_override("separation", 3 if compact else 8)
	for child in bottom.get_children():
		child.add_theme_font_size_override("font_size", 14 if compact else 18)

func _size_header(top: HBoxContainer) -> void:
	var pixels := 13 if helpers.page.size.x < 420 else (18 if helpers.page.size.x < 540 else FONT_SIZE)
	top.add_theme_constant_override("separation", 3 if pixels == 13 else 8)
	for child in top.get_children():
		if child is Button:
			child.add_theme_font_size_override("font_size", pixels)

func _layout_counter(counter: Control, label: Label) -> void:
	# Reserve the widest position once per layout, keeping the slash stationary.
	var font := label.get_theme_font("font")
	var total := str(reader.passages.size())
	var pixels := 17
	var width := 0.0
	while pixels >= 10:
		var digit_width := 0.0
		for digit in "0123456789":
			digit_width = maxf(digit_width, font.get_string_size(digit, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x)
		var suffix_width := font.get_string_size(" / " + total, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		width = ceilf(digit_width * total.length() + suffix_width)
		if width <= counter.size.x or pixels == 10:
			break
		pixels -= 1
	label.add_theme_font_size_override("font_size", pixels)
	label.size = Vector2(width, counter.size.y)
	label.position = Vector2(floorf((counter.size.x - width) / 2), 0)
