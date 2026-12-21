extends RefCounted

const IMAGE_SECONDS := 5.0

var reader: Reader
var audio_path := ""
var cue_starts := PackedInt64Array()
var cue_ends := PackedInt64Array()
var speech_voice := ""
var narration := preload("narration.gd").new()
var voice_toggle: Button
var replay: Button
var auto_button: Button
var auto_timer := Timer.new()

## Creates narration and autoplay nodes owned by the reader.
func _init(controller: Reader) -> void:
	reader = controller
	reader.add_child(narration)
	narration.decode_failed.connect(_voice_failed)
	narration.passage_finished.connect(_auto_advance)
	auto_timer.one_shot = true
	auto_timer.timeout.connect(_auto_advance)
	reader.add_child(auto_timer)

## Sets the external M4B and snapshots subtitle timings used by playback.
func set_recording(path: String) -> void:
	audio_path = path
	# Import and config validation can parse another SRT during playback.
	cue_starts = SRT.starts if reader.subtitles else PackedInt64Array()
	cue_ends = SRT.ends if reader.subtitles else PackedInt64Array()

## Saves the autoplay preference and reconciles any active narration range.
func _toggle_autoplay() -> void:
	settings.autoplay = auto_button.button_pressed
	auto_button.text = "Auto: On" if settings.autoplay else "Auto: Off"
	settings._save_preferences()
	_schedule_autoplay()
	if _line_voiced() and narration.want_active and not narration.completed:
		_update_voice_range()
	elif settings.autoplay and _line_voiced() and narration.completed:
		_play_voice()

## Starts the timer for unvoiced text or image pages when appropriate.
func _schedule_autoplay() -> void:
	auto_timer.stop()
	if not globals.reading or not settings.autoplay or _line_voiced() or reader._at_end():
		return
	if globals.image_index >= 0:
		auto_timer.start(IMAGE_SECONDS)
		return
	# Count only the new passages, not NVL history or layout separators.
	var characters := 0
	for i in range(reader.view.group_start, reader.view.group_end):
		characters += globals.passages[i].replace("\n", "").length()
	auto_timer.start(maxi(1, characters) * float(Constants.SECONDS_PER_HOUR) / settings.characters_per_hour)

## Advances after a timer or narration event only when reading can continue.
func _auto_advance() -> void:
	if not globals.reading or auto_timer.paused or not settings.autoplay:
		return
	if not reader._at_end() and not Helpers._dialog_open():
		reader._turn(1, true)

## Reports whether the current book has recording, clips, or a speech voice.
func has_voice() -> bool:
	return not audio_path.is_empty() or globals.config.has_voice or not speech_voice.is_empty()

## Reports whether the current text group should produce audible narration.
func _line_voiced() -> bool:
	if not globals.voiced or globals.image_index >= 0:
		return false
	var has_clip: bool = globals.config.lines.get(reader.view.group_start, {}).has("voice")
	return not audio_path.is_empty() or not speech_voice.is_empty() or has_clip

## Replaces annotated base text with readings for text-to-speech.
func _furigana_text(index: int) -> String:
	var spans := reader.ruby_for(index)
	if spans.is_empty():
		return globals.passages[index]
	var result := ""
	var cursor := 0
	for span in spans:
		result += globals.passages[index].substr(cursor, span.start - cursor) + span.reading
		cursor = span.end
	return result + globals.passages[index].substr(cursor)

## Updates narration and autoplay after a fitted page boundary changes.
func _reflow_voice(previous_end: int) -> void:
	if reader.view.group_end == previous_end:
		return
	_schedule_autoplay()
	if _line_voiced() and narration.want_active and not narration.completed:
		_update_voice_range()
	elif narration.speaking:
		_play_voice()

## Starts or updates the appropriate recording, voice clip, or speech synthesis.
func _play_voice(continuous := false) -> void:
	if not _line_voiced():
		narration.cancel()
		return
	var line := globals.config.style_for(reader.view.group_start)
	var percent: int = line.get("voice_volume", Constants.VOLUME_MAX)
	var volume: float = settings.voice_volume * percent / float(Constants.VOLUME_MAX)
	narration.volume_linear = volume / Constants.VOLUME_MAX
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
		await reader.get_tree().process_frame
		await reader.get_tree().process_frame
		if request != narration.generation:
			return
	if audio_path.is_empty():
		_speak_page(roundi(volume))
	else:
		_update_voice_range(true)

## Plays configured line audio and disables voice with a message on failure.
func _play_voice_clip(clip: String) -> void:
	var stream := BookConfig.Assets.audio(clip)
	if stream:
		narration.play_clip(stream)
	else:
		_toggle_voice()
		Helpers._message("Could not play the voice clip: " + clip.get_file())

## Speaks the current passage group, optionally substituting furigana readings.
func _speak_page(volume: int) -> void:
	var lines := globals.passages.slice(reader.view.group_start, reader.view.group_end)
	if settings.tts_furigana:
		for i in range(reader.view.group_start, reader.view.group_end):
			lines[i - reader.view.group_start] = _furigana_text(i)
	var text := "\n".join(lines)
	narration.speak(text, speech_voice, volume)

## Maps the current text group to recording start, end, and advance times.
func _update_voice_range(start_playback := false) -> void:
	# Refits and automatic turns move the cue marker, not the audio cursor.
	var advance := cue_ends[reader.view.group_end - 1]
	var audio_end := cue_ends[-1] if settings.autoplay else advance
	if start_playback:
		narration.narrate(audio_path, cue_starts[reader.view.group_start], audio_end, advance)
	else:
		narration.update_range(audio_end, advance)

## Saves and applies the per-book voice preference.
func _toggle_voice() -> void:
	globals.voiced = not globals.voiced
	voice_toggle.text = "Voice: On" if globals.voiced else "Voice: Off"
	replay.disabled = not _line_voiced()
	globals.state.set_value("book", "voice", globals.voiced)
	reader._save("resume")
	_schedule_autoplay()
	if globals.voiced:
		_play_voice()
	else:
		narration.cancel()

## Disables failed narration and explains the recording or speech problem.
func _voice_failed() -> void:
	_toggle_voice()
	if audio_path.is_empty():
		Helpers._message("Could not play the selected speech voice. Choose another voice in Settings > Playback.")
		return
	Helpers._message("Could not play the M4B. Check that FFmpeg is on PATH " \
		+ "and the audio is readable. You can still read the SRT.")
