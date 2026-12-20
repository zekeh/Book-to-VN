class_name Reader
extends Node

const View = preload("reader_view.gd")
const Playback = preload("reader_playback.gd")
const ReaderInput = preload("reader_input.gd")

var playback: Playback
var controls: ReaderInput
var view: View
var book_id := ""
var scene_background := AnimatedView.new()
var scene_music := AudioStreamPlayer.new()
var current_background := ""
var current_music := ""
var subtitles := false
var chapter_label: Label
static var vertical_supported := true
static var _cjk := RegEx.create_from_string("[\\x{3000}-\\x{303F}\\x{3040}-\\x{30FF}\\x{3400}-\\x{4DBF}" \
	+ "\\x{4E00}-\\x{9FFF}\\x{F900}-\\x{FAFF}\\x{FF01}-\\x{FF5E}\\x{AC00}-\\x{D7AF}]")
var chapter_intro: Control
var _furigana_done := {}
var background_only := false
var progress: Label
var next: Button
var scroll: ScrollContainer

func _init() -> void:
	view = View.new(self)
	add_child(scene_music)
	scene_music.finished.connect(scene_music.play)
	playback = Playback.new(self)
	controls = ReaderInput.new(self)

func _input(event: InputEvent) -> void:
	controls.handle(event)

func attach_background(parent: Control) -> void:
	scene_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scene_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	scene_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(scene_background)
	scene_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func toggle_background() -> void:
	if not globals.reading or chapter_intro:
		return
	background_only = not background_only
	Main.page.visible = not background_only
	playback.auto_timer.paused = background_only
	# Pause both active audio and the decoder's handoff to the next clip.
	playback.narration.pause_voice(background_only)

func _at_end() -> bool:
	var total := globals.passages.size()
	if globals.image_index >= 0:
		return globals.position_index == total and globals.image_index + 1 == ReaderHelper.image_count(globals.position_index)
	return ReaderHelper.skip_contents(view.group_end) == total and ReaderHelper.image_count(total) == 0

func _turn(delta: int, automatic := false) -> void:
	if chapter_intro:
		_finish_intro()
		return
	if delta > 0:
		if not _turn_forward():
			return
	elif not _turn_backward():
		return
	_present_page(delta > 0, automatic and globals.position_index == view.group_end)

func _turn_forward() -> bool:
	if _at_end():
		# Prevent leave_page() from saving the final spoken line over the restart.
		globals.reading = false
		if globals.state.has_section_key("book", "spoken_line"):
			globals.state.erase_section_key("book", "spoken_line")
		globals.position_index = 0
		globals.image_index = 0 if ReaderHelper.image_count(0) else -1
		_save("resume")
		Main.library._library()
		return false
	if globals.image_index >= 0:
		globals.image_index += 1
		if globals.image_index >= ReaderHelper.image_count(globals.position_index):
			globals.image_index = -1
	else:
		globals.position_index = view.next_position()
		globals.image_index = 0 if ReaderHelper.image_count(globals.position_index) else -1
	return true

func _turn_backward() -> bool:
	if globals.image_index > 0:
		globals.image_index -= 1
	elif globals.image_index == -1 and ReaderHelper.image_count(view.group_start):
		globals.position_index = view.group_start
		globals.image_index = ReaderHelper.image_count(globals.position_index) - 1
	elif ReaderHelper.skip_contents(view.group_start - 1, true) >= 0:
		globals.position_index = view.previous_position()
		globals.image_index = -1
	else:
		return false
	return true

func _present_page(allow_intro: bool, continuous := false) -> void:
	if allow_intro and globals.image_index < 0 and not globals.chapter_titles.is_empty():
		var chapter := globals.chapter_starts.bsearch(globals.position_index)
		if chapter < globals.chapter_starts.size() and globals.chapter_starts[chapter] == globals.position_index:
			playback.auto_timer.stop()
			playback.narration.cancel()
			_apply_scene(globals.config.lines.get(globals.position_index, {}))
			_save("resume")
			Main.page.hide()
			chapter_intro = ReaderHelper.show_chapter_intro(chapter, _finish_intro)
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

static func _supports_vertical() -> bool:
	for text in globals.passages:
		if _cjk.search(text):
			return true
	return false

func _apply_scene(line: Dictionary) -> void:
	var background: String = line.get("background", "")
	if background != current_background:
		current_background = background
		scene_background.set_media(background)
	var track: String = line.get("music", "")
	if track != current_music:
		current_music = track
		scene_music.stop()
		scene_music.stream = BookConfig.Assets.audio(track) if track else null
		settings.music.stream_paused = scene_music.stream != null
		if scene_music.stream:
			scene_music.volume_linear = settings.music_volume / float(Constants.VOLUME_MAX)
			scene_music.play()

func open_book(id: String) -> void:
	var state := ConfigFile.new()
	var path := "user://" + id
	var is_srt := FileAccess.file_exists(path + ".srt")
	var parsed := false
	if state.load(path + ".cfg") == OK:
		parsed = SRT.read_book(path + ".srt") if is_srt else EPUB.new().read_book(path + ".epub")
	if not parsed:
		Helpers._message("Could not read this book.")
		return
	globals.state = state
	book_id = id
	globals.passages = SRT.passages if is_srt else EPUB.passages
	vertical_supported = _supports_vertical()
	subtitles = is_srt
	playback.set_recording(Library.audio_for(id, state) if is_srt else "")
	if is_srt:
		ReaderHelper._load_srt(playback.audio_path)
	else:
		ReaderHelper._load_epub()
	_furigana_done.clear()
	ReaderHelper._apply_book_config(id)
	_resume_book(true)

func ruby_for(index: int) -> Array:
	if not _furigana_done.has(index):
		_furigana_done[index] = true
		if globals.config:
			globals.config.apply_furigana(index, globals.passages, globals.ruby_pages)
	return globals.ruby_pages.get(index, [])

func _resume_book(allow_intro := false) -> void:
	playback.speech_voice = settings.speech_voice(globals.passages) if playback.audio_path.is_empty() else ""
	globals.voiced = playback.has_voice() and globals.state.get_value("book", "voice", true)
	var index: int = globals.state.get_value("saves", "resume", 0)
	if globals.voiced and not settings.nvl_mode:
		index = globals.state.get_value("book", "spoken_line", index)
	_load_slot(index, "resume", allow_intro)

func _clear() -> void:
	leave_page()
	for child in Main.page.get_children():
		Main.page.remove_child(child)
		child.queue_free()

func leave_page() -> void:
	if is_instance_valid(view.illustration):
		view.illustration.close_image()
	if background_only:
		toggle_background()
	_remove_intro()
	playback.auto_timer.stop()
	_apply_scene({})
	if globals.reading and globals.voiced and subtitles and (settings.nvl_mode or settings.adv_fill):
		var timestamp := playback.narration.playback_ms()
		if timestamp >= 0:
			# Preserve the group start for NVL and the most recent cue for ADV.
			var cue := playback.cue_starts.bsearch(timestamp, false) - 1
			var line := clampi(cue, view.group_start, view.group_end - 1)
			globals.state.set_value("book", "spoken_line", line)
			_save("resume")
	playback.narration.cancel()
	globals.reading = false

func _show_text(reflow := false, continuous := false) -> void:
	if chapter_intro:
		return
	if not reflow:
		_apply_scene(globals.config.lines.get(globals.position_index, {}))
	if globals.image_index >= 0:
		_show_image_page()
		return
	# Count starts at or before this passage, including the first line of a chapter.
	var chapter := globals.chapter_starts.bsearch(globals.position_index, false)
	var previous_end := view.group_end
	var new_text := view.show_passage(chapter)
	if playback.has_voice():
		playback.replay.disabled = not playback._line_voiced()
	progress.text = "%d / %d" % [view.group_end, globals.passages.size()]
	_update_chapter_label(chapter)
	next.text = "Finish" if _at_end() else "Next"
	if reflow:
		playback._reflow_voice(previous_end)
		return
	_after_show(new_text, continuous)

func _after_show(new_text: String, continuous: bool) -> void:
	playback._schedule_autoplay()
	if subtitles and globals.state.has_section_key("book", "spoken_line"):
		globals.state.erase_section_key("book", "spoken_line")
	_save("resume")
	if playback._line_voiced():
		playback._play_voice(continuous)
	else:
		playback.narration.cancel()
	if settings.auto_copy:
		_copy_page(new_text)

func _show_image_page() -> void:
	playback.narration.cancel()
	if playback.has_voice():
		playback.replay.disabled = true
	view.show_image(globals.position_index, globals.image_pages[globals.position_index][globals.image_index])
	progress.text = "Image"
	next.text = "Finish" if _at_end() else "Next"
	_save("resume")
	playback._schedule_autoplay()

func _update_chapter_label(chapter: int) -> void:
	if subtitles:
		return
	if chapter == 0:
		chapter_label.text = "Front matter"
	elif globals.position_index >= globals.chapter_end:
		chapter_label.text = "Back matter"
	else:
		chapter_label.text = "Chapter %d / %d" % [chapter, globals.chapter_starts.size()]

func _copy_page(new_text: String) -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return
	if settings.fill_enabled():
		# Let the containers settle before copying the fitted page.
		var current_view := scroll
		await get_tree().process_frame
		if not globals.reading or current_view != scroll or globals.image_index >= 0:
			return
		new_text = view.passage_separator.join(globals.passages.slice(view.group_start, view.group_end))
	if DisplayServer.clipboard_get() != new_text:
		DisplayServer.clipboard_set(new_text)

func _save(slot: String) -> void:
	globals.state.set_value("saves", slot, globals.position_index)
	globals.state.set_value("images", slot, globals.image_index)
	if globals.state.save("user://" + book_id + ".cfg") != OK:
		Helpers._message("Could not save reading position.")

func _store_slot(slot: String) -> void:
	_save(slot)
	ReaderHelper.show_slots(self)

func _load_slot(index: int, slot := "", allow_intro := true) -> void:
	globals.position_index = ReaderHelper.skip_contents(clampi(index, 0, globals.passages.size()))
	if globals.position_index == globals.passages.size() and not ReaderHelper.image_count(globals.position_index):
		globals.position_index = ReaderHelper.skip_contents(globals.position_index - 1, true)
	globals.image_index = globals.state.get_value("images", slot, 0) if slot and index == globals.position_index else 0
	view.build(allow_intro)
