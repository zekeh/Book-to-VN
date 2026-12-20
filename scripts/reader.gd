class_name Reader
extends Node

const View = preload("reader_view.gd")
const BACK_TAP_FRACTION := Constants.BACK_TAP_FRACTION

var view: View
var book_id := ""
var state := ConfigFile.new()
var config := BookConfig.new()
var scene_background := AnimatedView.new()
var scene_music := AudioStreamPlayer.new()
var current_background := ""
var current_music := ""
var subtitles: SRT
var audio_path := ""
var speech_voice := ""
var narration := preload("narration.gd").new()
var voiced := false
var voice_toggle: Button
var replay: Button
var auto_button: Button
var auto_timer := Timer.new()
var passages := PackedStringArray()
var chapter_starts := PackedInt32Array()
var chapter_titles := PackedStringArray()
var contents_starts := PackedInt32Array()
var contents_ends := PackedInt32Array()
var chapter_end := 0
var chapter_label: Label
var vertical_supported := true
var _cjk := RegEx.create_from_string("[\\x{3000}-\\x{303F}\\x{3040}-\\x{30FF}\\x{3400}-\\x{4DBF}" \
	+ "\\x{4E00}-\\x{9FFF}\\x{F900}-\\x{FAFF}\\x{FF01}-\\x{FF5E}\\x{AC00}-\\x{D7AF}]")
var chapter_intro: Control
var position_index := 0
var image_pages: Dictionary[int, Array] = {}
var ruby_pages: Dictionary[int, Array] = {}
var _furigana_done := {}
var image_index := -1 # -1 means the text following any images at this position.
var reading := false
var background_only := false
var progress: Label
var next: Button
var scroll: ScrollContainer
var tap_start := Vector2.ZERO

func _init() -> void:
	view = View.new(self)
	add_child(scene_music)
	scene_music.finished.connect(scene_music.play)
	add_child(narration)
	narration.decode_failed.connect(_voice_failed)
	narration.passage_finished.connect(_auto_advance)
	auto_timer.one_shot = true
	auto_timer.timeout.connect(_auto_advance)
	add_child(auto_timer)

func attach_background(parent: Control) -> void:
	scene_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scene_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	scene_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(scene_background)
	scene_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _toggle_autoplay() -> void:
	settings.autoplay = auto_button.button_pressed
	auto_button.text = "Auto: On" if settings.autoplay else "Auto: Off"
	settings._save_preferences()
	_schedule_autoplay()
	if _line_voiced() and narration.want_active and not narration.completed:
		_update_voice_range()
	elif settings.autoplay and _line_voiced() and narration.completed:
		_play_voice()

func _schedule_autoplay() -> void:
	auto_timer.stop()
	if not reading or not settings.autoplay or _line_voiced() or _at_end():
		return
	if image_index >= 0:
		auto_timer.start(5.0)
		return
	# Count only the new passages, not NVL history or layout separators.
	var characters := 0
	for i in range(view.group_start, view.group_end):
		characters += passages[i].replace("\n", "").length()
	auto_timer.start(maxi(1, characters) * 3600.0 / settings.characters_per_hour)

func _auto_advance() -> void:
	if reading and not background_only and settings.autoplay and not _at_end() and not Helpers._dialog_open():
		_turn(1, true)

func toggle_background() -> void:
	if not reading or chapter_intro:
		return
	background_only = not background_only
	Main.page.visible = not background_only
	auto_timer.paused = background_only
	# Pause both active audio and the decoder's handoff to the next clip.
	narration.pause_voice(background_only)

func _turn_from_side(right: bool) -> void:
	var right_to_left: bool = view.vertical_active()
	_turn(-1 if right == right_to_left else 1)

func _input(event: InputEvent) -> void:
	if not reading or Helpers._dialog_open():
		return
	if background_only and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		if not event.pressed and not event.canceled:
			toggle_background()
		return
	if event is InputEventKey and event.pressed:
		_key_input(event)

func _key_input(event: InputEventKey) -> void:
	if event.is_command_or_control_pressed() or event.alt_pressed or event.meta_pressed:
		return
	var code: Key = KEY_ENTER if event.keycode == KEY_KP_ENTER else event.keycode
	var action: Variant = settings.shortcuts.find_key(code)
	if action == null:
		return
	# Consume shortcuts before focused buttons can also handle them.
	get_viewport().set_input_as_handled()
	if _gate_action(event, action):
		return
	_shortcut(action)

func _gate_action(event: InputEventKey, action: Variant) -> bool:
	if event.echo:
		return true
	if background_only:
		toggle_background()
		return true
	if chapter_intro and action != "library":
		_finish_intro()
		return true
	return false

func _shortcut(action: String) -> void:
	match action:
		"left", "right":
			_turn_from_side(action == "right")
		"next", "next_alt":
			_turn(1)
		"back":
			_turn(-1)
		"hide":
			toggle_background()
		"auto":
			auto_button.button_pressed = not auto_button.button_pressed
			_toggle_autoplay()
		"voice":
			if has_voice():
				_toggle_voice()
		"replay":
			if _line_voiced():
				_play_voice()
		"chapters":
			if not chapter_titles.is_empty():
				_chapters()
		"saves":
			_slots()
		"settings":
			settings._settings(_resume_book)
		"library":
			Main.library._library()

func image_count(index: int) -> int:
	if not image_pages.has(index):
		return 0
	# Only the last image at an anchor can share the following text page.
	# Earlier images and those after the final passage need their own turns.
	var inline_count := 1 if not settings.separate_images and index < passages.size() else 0
	return image_pages[index].size() - inline_count

func skip_contents(index: int, backward := false) -> int:
	var pos := contents_starts.bsearch(index, false) - 1
	while pos >= 0 and index >= contents_starts[pos] and index < contents_ends[pos]:
		if backward:
			index = contents_starts[pos] - 1
			pos -= 1
		else:
			index = contents_ends[pos]
			pos += 1
			if pos == contents_starts.size():
				break
	return index

func _at_end() -> bool:
	if image_index >= 0:
		return position_index == passages.size() and image_index + 1 == image_count(position_index)
	return skip_contents(view.group_end) == passages.size() and image_count(passages.size()) == 0

func _turn(delta: int, automatic := false) -> void:
	if chapter_intro:
		_finish_intro()
		return
	if delta > 0:
		if not _turn_forward():
			return
	elif not _turn_backward():
		return
	_present_page(delta > 0, automatic and position_index == view.group_end)

func _turn_forward() -> bool:
	if _at_end():
		# Prevent leave_page() from saving the final spoken line over the restart.
		reading = false
		if state.has_section_key("book", "spoken_line"):
			state.erase_section_key("book", "spoken_line")
		position_index = 0
		image_index = 0 if image_count(0) else -1
		_save("resume")
		Main.library._library()
		return false
	if image_index >= 0:
		image_index += 1
		if image_index >= image_count(position_index):
			image_index = -1
	else:
		position_index = view.next_position()
		image_index = 0 if image_count(position_index) else -1
	return true

func _turn_backward() -> bool:
	if image_index > 0:
		image_index -= 1
	elif image_index == -1 and image_count(view.group_start):
		position_index = view.group_start
		image_index = image_count(position_index) - 1
	elif skip_contents(view.group_start - 1, true) >= 0:
		position_index = view.previous_position()
		image_index = -1
	else:
		return false
	return true

func _present_page(allow_intro: bool, continuous := false) -> void:
	if allow_intro and image_index < 0 and not chapter_titles.is_empty():
		var chapter := chapter_starts.bsearch(position_index)
		if chapter < chapter_starts.size() and chapter_starts[chapter] == position_index:
			auto_timer.stop()
			narration.cancel()
			_apply_scene(config.lines.get(position_index, {}))
			_save("resume")
			Main.page.hide()
			chapter_intro = view.show_chapter_intro(chapter)
			return
	_show_text(false, continuous)

func _remove_intro() -> void:
	if chapter_intro:
		chapter_intro.hide()
		chapter_intro.queue_free()
		chapter_intro = null
		Main.page.show()

func _finish_intro() -> void:
	if chapter_intro:
		_remove_intro()
		_show_text()

func _tap(event: InputEvent, source: Control, forward_only := false) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var point: Vector2 = source.get_global_transform() * event.position
		if event.pressed:
			tap_start = point
		elif not event.canceled and tap_start.distance_to(point) < 10:
			if forward_only or settings.tap_mode == Settings.TapMode.ADVANCE:
				_turn(1)
				return
			_turn(_tap_direction())

func _tap_direction() -> int:
	# Use the whole reader, even when an illustration shares the text area.
	var bounds := Main.page.get_global_rect()
	var from_edge := tap_start.x - bounds.position.x
	var follow_direction: bool = settings.tap_mode == Settings.TapMode.DIRECTION
	if settings.tap_mode == Settings.TapMode.RIGHT or (follow_direction and view.vertical_active()):
		from_edge = bounds.end.x - tap_start.x
	return -1 if from_edge < bounds.size.x * BACK_TAP_FRACTION else 1

func _supports_vertical() -> bool:
	for text in passages:
		if _cjk.search(text):
			return true
	return false

func has_voice() -> bool:
	return not audio_path.is_empty() or config.has_voice or not speech_voice.is_empty()

func _line_voiced() -> bool:
	return voiced and image_index < 0 and (not audio_path.is_empty() or not speech_voice.is_empty() \
			or config.lines.get(view.group_start, {}).has("voice"))

func _apply_scene(line: Dictionary) -> void:
	var background: String = line.get("background", "")
	if background != current_background:
		current_background = background
		scene_background.set_media(background)
	var track: String = line.get("music", "")
	if track != current_music:
		current_music = track
		scene_music.stop()
		scene_music.stream = BookConfig.audio(track) if track else null
		settings.music.stream_paused = scene_music.stream != null
		if scene_music.stream:
			scene_music.volume_linear = settings.music_volume / 100.0
			scene_music.play()

func open_book(id: String) -> void:
	state = ConfigFile.new()
	var path := "user://" + id
	var is_srt := FileAccess.file_exists(path + ".srt")
	var book: Variant = SRT.new() if is_srt else EPUB.new()
	if state.load(path + ".cfg") != OK or not book.read_book(path + (".srt" if is_srt else ".epub")):
		Helpers._message("Could not read this book.")
		return
	book_id = id
	passages = book.passages
	vertical_supported = _supports_vertical()
	subtitles = book if is_srt else null
	audio_path = Main.library.audio_for(id, state) if is_srt else ""
	if is_srt:
		_load_srt()
	else:
		_load_epub(book)
	_furigana_done.clear()
	_apply_book_config(id)
	_resume_book(true)

func _load_srt() -> void:
	image_pages.clear()
	ruby_pages.clear()
	contents_starts.clear()
	contents_ends.clear()
	chapter_end = passages.size()
	subtitles.read_audio_chapters(audio_path)
	chapter_titles = subtitles.chapter_titles
	chapter_starts = PackedInt32Array([0]) if chapter_titles.is_empty() else subtitles.chapter_starts

func _load_epub(book: EPUB) -> void:
	image_pages = book.image_pages
	ruby_pages = book.ruby_pages
	chapter_starts = book.chapter_starts
	chapter_titles = book.chapter_titles
	contents_starts = book.contents_starts
	contents_ends = book.contents_ends
	chapter_end = book.chapter_end

func _apply_book_config(id: String) -> void:
	config = BookConfig.new()
	if state.get_value("book", "config_enabled", true):
		var error := config.read_config(id, passages.size())
		if not error.is_empty():
			config = BookConfig.new()
			Helpers._message("Book config not applied: " + error)
		elif not config.problems.is_empty():
			for p in config.problems:
				push_warning("Book config: " + p)
			Helpers._message("Book config applied; skipped %d invalid item%s." % [
				config.problems.size(), "" if config.problems.size() == 1 else "s"])
	for index in config.lines:
		if config.lines[index].has("image"):
			if not image_pages.has(index):
				image_pages[index] = []
			image_pages[index].append("config://" + str(index))

func _furigana_text(index: int) -> String:
	var spans := ruby_for(index)
	if spans.is_empty():
		return passages[index]
	var result := ""
	var cursor := 0
	for span in spans:
		result += passages[index].substr(cursor, span.start - cursor) + span.reading
		cursor = span.end
	return result + passages[index].substr(cursor)

func ruby_for(index: int) -> Array:
	if not _furigana_done.has(index):
		_furigana_done[index] = true
		if config:
			config.apply_furigana(index, passages, ruby_pages)
	return ruby_pages.get(index, [])

func _resume_book(allow_intro := false) -> void:
	speech_voice = settings.speech_voice(passages) if audio_path.is_empty() else ""
	voiced = has_voice() and state.get_value("book", "voice", true)
	var index: int = state.get_value("saves", "resume", 0)
	if voiced and not settings.nvl_mode:
		index = state.get_value("book", "spoken_line", index)
	_load_slot(index, "resume", allow_intro)

func _clear() -> void:
	leave_page()
	for child in Main.page.get_children():
		Main.page.remove_child(child)
		child.queue_free()

func leave_page() -> void:
	if background_only:
		toggle_background()
	_remove_intro()
	auto_timer.stop()
	_apply_scene({})
	if reading and voiced and subtitles and (settings.nvl_mode or settings.adv_fill):
		var timestamp := narration.playback_ms()
		if timestamp >= 0:
			# Preserve the group start for NVL and the most recent cue for ADV.
			var line := clampi(subtitles.starts.bsearch(timestamp, false) - 1, view.group_start, view.group_end - 1)
			state.set_value("book", "spoken_line", line)
			_save("resume")
	narration.cancel()
	reading = false

func _show_text(reflow := false, continuous := false) -> void:
	if chapter_intro:
		return
	if not reflow:
		_apply_scene(config.lines.get(position_index, {}))
	if image_index >= 0:
		_show_image_page()
		return
	# Count starts at or before this passage, including the first line of a chapter.
	var chapter := chapter_starts.bsearch(position_index, false)
	var previous_end := view.group_end
	var new_text := view.show_passage(chapter)
	if has_voice():
		replay.disabled = not _line_voiced()
	progress.text = "%d / %d" % [view.group_end, passages.size()]
	_update_chapter_label(chapter)
	next.text = "Finish" if _at_end() else "Next"
	if reflow:
		_reflow_voice(previous_end)
		return
	_after_show(new_text, continuous)

func _reflow_voice(previous_end: int) -> void:
	if view.group_end == previous_end:
		return
	_schedule_autoplay()
	if _line_voiced() and narration.want_active and not narration.completed:
		_update_voice_range()
	elif narration.speaking:
		_play_voice()

func _after_show(new_text: String, continuous: bool) -> void:
	_schedule_autoplay()
	if subtitles and state.has_section_key("book", "spoken_line"):
		state.erase_section_key("book", "spoken_line")
	_save("resume")
	if _line_voiced():
		_play_voice(continuous)
	else:
		narration.cancel()
	if settings.auto_copy:
		_copy_page(new_text)

func _show_image_page() -> void:
	narration.cancel()
	if has_voice():
		replay.disabled = true
	view.show_image(position_index, image_pages[position_index][image_index])
	progress.text = "Image"
	next.text = "Finish" if _at_end() else "Next"
	_save("resume")
	_schedule_autoplay()

func _update_chapter_label(chapter: int) -> void:
	if subtitles:
		return
	if chapter == 0:
		chapter_label.text = "Front matter"
	elif position_index >= chapter_end:
		chapter_label.text = "Back matter"
	else:
		chapter_label.text = "Chapter %d / %d" % [chapter, chapter_starts.size()]

func _copy_page(new_text: String) -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return
	if settings.fill_enabled():
		# Let the containers settle before copying the fitted page.
		var current_view := scroll
		await get_tree().process_frame
		if not reading or current_view != scroll or image_index >= 0:
			return
		new_text = view.passage_separator.join(passages.slice(view.group_start, view.group_end))
	if DisplayServer.clipboard_get() != new_text:
		DisplayServer.clipboard_set(new_text)

func _play_voice(continuous := false) -> void:
	if not _line_voiced():
		narration.cancel()
		return
	var line := config.style_for(view.group_start)
	var percent: int = line.get("voice_volume", 100)
	narration.volume_linear = (settings.voice_volume / 100.0) * (percent / 100.0)
	var clip: String = line.get("voice", "")
	if clip:
		_play_voice_clip(clip)
		return
	if continuous and narration.want_active and narration.end > narration.advance:
		_update_voice_range()
		return
	narration.cancel()
	if settings.fill_enabled():
		var request := narration.generation
		# Wait for the text viewport to determine the final page boundary.
		await get_tree().process_frame
		await get_tree().process_frame
		if request != narration.generation:
			return
	if audio_path.is_empty():
		_speak_page(percent)
	else:
		_update_voice_range(true)

func _play_voice_clip(clip: String) -> void:
	var stream := BookConfig.audio(clip)
	if stream:
		narration.play_clip(stream)
	else:
		_toggle_voice()
		Helpers._message("Could not play the voice clip: " + clip.get_file())

func _speak_page(percent: int) -> void:
	var lines := passages.slice(view.group_start, view.group_end)
	if settings.tts_furigana:
		for i in range(view.group_start, view.group_end):
			lines[i - view.group_start] = _furigana_text(i)
	var text := "\n".join(lines)
	narration.speak(text, speech_voice, roundi(settings.voice_volume * percent / 100.0))

func _update_voice_range(start_playback := false) -> void:
	# Refits and automatic turns move the cue marker, not the audio cursor.
	var advance := subtitles.ends[view.group_end - 1]
	var audio_end := subtitles.ends[-1] if settings.autoplay else advance
	if start_playback:
		narration.narrate(audio_path, subtitles.starts[view.group_start], audio_end, advance)
	else:
		narration.update_range(audio_end, advance)

func _toggle_voice() -> void:
	voiced = not voiced
	voice_toggle.text = "Voice: On" if voiced else "Voice: Off"
	replay.disabled = not _line_voiced()
	state.set_value("book", "voice", voiced)
	_save("resume")
	_schedule_autoplay()
	if voiced:
		_play_voice()
	else:
		narration.cancel()

func _voice_failed() -> void:
	_toggle_voice()
	if audio_path.is_empty():
		Helpers._message("Could not play the selected speech voice. Choose another voice in Settings > Playback.")
		return
	Helpers._message("Could not play the M4B. Check that FFmpeg is on PATH " \
		+ "and the audio is readable. You can still read the SRT.")

func _save(slot: String) -> void:
	state.set_value("saves", slot, position_index)
	state.set_value("images", slot, image_index)
	if state.save("user://" + book_id + ".cfg") != OK:
		Helpers._message("Could not save reading position.")

func _chapters() -> void:
	_clear()
	var header := Helpers._row(Main.page)
	Helpers._label(header, "Chapters", 30)
	Helpers._button(header, "Return", view.build)
	var list := Helpers._list(Main.page)
	var current := chapter_starts.bsearch(position_index, false) - 1
	for i in chapter_starts.size():
		var active := i == current and position_index < chapter_end
		var label := chapter_titles[i] if not chapter_titles[i].is_empty() else "Chapter %d" % (i + 1)
		var button := Helpers._button(list, label, _load_slot.bind(chapter_starts[i]), active)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.add_theme_font_size_override("font_size", 19)
		if active:
			(list.get_parent() as ScrollContainer).ensure_control_visible.call_deferred(button)

func _slots() -> void:
	_clear()
	var header := Helpers._row(Main.page)
	Helpers._label(header, "Saves", 30)
	Helpers._button(header, "Return", view.build)
	var list := Helpers._list(Main.page)
	for i in range(1, 4):
		var slot := str(i)
		var saved: int = state.get_value("saves", slot, -1)
		var row := Helpers._row(list)
		var caption := "Empty" if saved < 0 else str(saved+1)
		if state.get_value("images", slot, -1) >= 0:
			caption = "Image"
		Helpers._button(row, "Slot %s : %s" % [slot, caption], _load_slot.bind(saved, slot)).disabled = saved < 0
		Helpers._button(row, "Save" if saved < 0 else "Overwrite", _store_slot.bind(slot), true)
	Helpers._button(list, "Read from start", _load_slot.bind(0))

func _store_slot(slot: String) -> void:
	_save(slot)
	_slots()

func _load_slot(index: int, slot := "", allow_intro := true) -> void:
	position_index = skip_contents(clampi(index, 0, passages.size()))
	if position_index == passages.size() and not image_count(position_index):
		position_index = skip_contents(position_index - 1, true)
	image_index = state.get_value("images", slot, 0) if slot and index == position_index else 0
	view.build(allow_intro)
