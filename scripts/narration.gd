extends AudioStreamPlayer

signal decode_failed
signal passage_finished

const RATE := 24000
const MSEC_PER_SEC := 1000
const BYTES_PER_MS := RATE * 2 / MSEC_PER_SEC
const SAMPLES_PER_MS := RATE / float(MSEC_PER_SEC)
const WINDOW_MS := 600000
const BUFFER_SECONDS := 0.4
const PREFETCH_AHEAD_MS := 90000
const SEEK_PREROLL_MS := 8000
const PCM_DIR := "user://pcm_cache/"

var worker := Thread.new()
var source := ""
var cache_prefix := ""
var end := 0
var generation := 0
var completed := false
var speaking := false
var speech_backend: Node

var clip_mode := false
var want_active := false
var want_start := 0
var continuing := false
var advance := 0
var advance_fired := false

# One decoded window held in memory; files persist in user://pcm_cache/.
var pcm_data := PackedByteArray()
var pcm_path := ""
var pcm_file_start := 0
var pcm_file_end := 0
var prefetch_requested := false
var pcm_pos := 0
var stream_pos := 0.0
var armed := false

var decode_queue: Array[Dictionary] = []
var active_job := {}
var decoding := false

var capacity := 0
var playback: AudioStreamGeneratorPlayback

func _ready() -> void:
	set_process(false)
	finished.connect(_clip_finished)
	settings.windows_speech.finished.connect(_speech_finished)
	settings.windows_speech.failed.connect(_speech_failed)
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		DisplayServer.tts_set_utterance_callback(DisplayServer.TTS_UTTERANCE_ENDED, _speech_finished)

func speak(text: String, voice: String, volume: int) -> void:
	speaking = true
	if voice.begins_with("sapi:"):
		speech_backend = settings.windows_speech
		speech_backend.speak(text, voice, volume, generation)
	else:
		speech_backend = null
		DisplayServer.tts_speak(text, voice, volume, 1.0, 1.0, generation)
	if process_mode == Node.PROCESS_MODE_DISABLED:
		pause_voice(true)

func _speech_failed(id: int) -> void:
	if speaking and id == generation:
		speaking = false
		decode_failed.emit()

func _speech_finished(id: int) -> void:
	# A stopped page can finish asynchronously after a turn or Replay.
	if speaking and id == generation:
		speaking = false
		completed = true
		passage_finished.emit()

func pause_voice(paused: bool) -> void:
	process_mode = Node.PROCESS_MODE_DISABLED if paused else Node.PROCESS_MODE_INHERIT
	if speaking:
		if speech_backend:
			settings.windows_speech.pause_voice(paused)
		elif paused:
			DisplayServer.tts_pause()
		else:
			DisplayServer.tts_resume()

func _clip_finished() -> void:
	if clip_mode:
		completed = true
		passage_finished.emit()

func cancel() -> void:
	generation += 1
	if speaking:
		speaking = false
		if speech_backend:
			settings.windows_speech.stop()
		else:
			DisplayServer.tts_stop()
	want_active = false
	continuing = false
	advance = 0
	advance_fired = false
	completed = false
	armed = false
	clip_mode = false
	stop()
	stream = null
	playback = null
	capacity = 0
	pcm_pos = 0
	stream_pos = 0.0
	end = 0
	# Keep the decoded window and decode queue so the next narrate() resumes
	# without paying the ffmpeg cost again.
	set_process(decoding or not decode_queue.is_empty())

func update_range(end_ms: int, advance_ms: int) -> void:
	end = end_ms
	advance = advance_ms
	advance_fired = false
	completed = false
	if playback and not continuing:
		armed = stream_pos < end
	set_process(true)

func narrate(path: String, start_ms: int, end_ms: int, advance_ms: int) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		decode_failed.emit()
		return
	# Identify the recording without reading the entire M4B on each page turn.
	var signature := "%s:%d:%d" % [path, file.get_length(), FileAccess.get_modified_time(path)]
	var prefix := PCM_DIR + signature.sha256_text() + "_"
	if cache_prefix != prefix:
		source = path
		cache_prefix = prefix
		pcm_data = PackedByteArray()
		pcm_path = ""
		decode_queue.clear()
	update_range(end_ms, advance_ms)
	want_start = start_ms
	want_active = true
	clip_mode = false
	armed = true
	_ensure_window(start_ms)

func play_clip(clip: AudioStream) -> void:
	cancel()
	# Imported audio may be set to loop as music. Never loop a spoken line.
	if clip is AudioStreamWAV and clip.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		clip = clip.duplicate()
		clip.loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif (clip is AudioStreamMP3 or clip is AudioStreamOggVorbis) and clip.loop:
		clip = clip.duplicate()
		clip.loop = false
	clip_mode = true
	stream = clip
	play()

func playback_ms() -> int:
	if clip_mode or end == 0 or playback == null:
		return -1
	var queued := capacity - playback.get_frames_available()
	return int(stream_pos - queued / SAMPLES_PER_MS)

func _process(_delta: float) -> void:
	_collect_decode()
	_feed()
	_check_finished()
	_maybe_prefetch()
	if not armed and not continuing and not decoding and decode_queue.is_empty() \
			and (playback == null or playback.get_frames_available() == capacity):
		set_process(false)

static func _window_start(ms: int) -> int:
	return ms - posmod(ms, WINDOW_MS)

func _pcm_file(window_start: int) -> String:
	return cache_prefix + str(window_start) + ".pcm"

func _ensure_window(start_ms: int) -> void:
	var ws := _window_start(start_ms)
	var file := _pcm_file(ws)
	if pcm_path == file and not pcm_data.is_empty():
		_seek_to(start_ms)
		return
	if FileAccess.file_exists(file):
		_load_pcm(file, ws)
		if pcm_path == file:
			_seek_to(start_ms)
			return
	_request_decode(ws, file, true)

func _request_decode(ws: int, file: String, needed: bool) -> void:
	for job in decode_queue:
		if job.file == file:
			if needed:
				job.needed = true
			return
	if active_job.get("file", "") == file:
		if needed:
			active_job.needed = true
		return
	decode_queue.append({"source": source, "start": ws, "end": ws + WINDOW_MS, "file": file, "needed": needed})
	_pump_decode()

func _pump_decode() -> void:
	if decoding or decode_queue.is_empty():
		return
	active_job = decode_queue.pop_front()
	decoding = true
	worker.start(_decode_window.bind(active_job.source, active_job.start, active_job.end, active_job.file))

func _collect_decode() -> void:
	if not worker.is_started() or worker.is_alive():
		return
	var job := active_job
	var result: Variant = worker.wait_to_finish()
	decoding = false
	active_job = {}
	var ok: bool = result is String and result != "" and FileAccess.file_exists(result)
	if job.get("source", "") != source:
		pass
	elif ok:
		_apply_decode(job, result)
	elif job.get("needed", false) and want_active:
		decode_failed.emit()
	_pump_decode()

func _apply_decode(job: Dictionary, result: String) -> void:
	var wanted: bool = job.get("needed", false) and want_active \
		and job.file == _pcm_file(_window_start(want_start))
	var next_file := _pcm_file(_window_start(pcm_file_end))
	var continuation: bool = continuing and job.file == next_file
	if continuation and playback == null:
		continuing = false
		_seek_to(want_start)
	elif (wanted or continuation) and _load_pcm(result, int(job.start)):
		continuing = false
		if wanted:
			_seek_to(want_start)
		else:
			pcm_pos = int((stream_pos - pcm_file_start) * BYTES_PER_MS)
			armed = true

func _load_pcm(file: String, ws: int) -> bool:
	var data := FileAccess.get_file_as_bytes(file)
	if data.is_empty():
		return false
	# Older ffmpeg windows can contain a partial AAC packet past the cut.
	if data.size() > WINDOW_MS * BYTES_PER_MS:
		data.resize(WINDOW_MS * BYTES_PER_MS)
	pcm_data = data
	pcm_path = file
	pcm_file_start = ws
	pcm_file_end = ws + int(data.size() / BYTES_PER_MS)
	prefetch_requested = false
	return true

func _seek_to(start_ms: int) -> void:
	if pcm_data.is_empty():
		return
	# A jump just before a cold boundary gives prefetch no time to finish.
	# Buffer the next window before starting, rather than pausing mid-line.
	if end > pcm_file_end and pcm_file_end == pcm_file_start + WINDOW_MS \
			and pcm_file_end - start_ms < SEEK_PREROLL_MS:
		var next := _pcm_file(pcm_file_end)
		if not FileAccess.file_exists(next):
			continuing = true
			armed = false
			_request_decode(pcm_file_end, next, true)
			return
	pcm_pos = clampi(int((start_ms - pcm_file_start) * BYTES_PER_MS), 0, pcm_data.size())
	stream_pos = start_ms
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = BUFFER_SECONDS
	stream = gen
	armed = true
	play()
	playback = get_stream_playback() as AudioStreamGeneratorPlayback
	# Godot rounds the ring buffer size up from the requested duration.
	capacity = playback.get_frames_available()
	_feed()

func _feed() -> void:
	if not _can_feed():
		return
	if stream_pos >= end:
		armed = false
		return
	# Wait for the decode covering stream_pos; never push a stale window.
	if _window_stale():
		if stream_pos >= pcm_file_start and pcm_file_end > pcm_file_start:
			_continue_window()
		if _window_stale():
			return
	var space := playback.get_frames_available()
	if space <= 0:
		return
	_push_frames(space)

func _window_stale() -> bool:
	return stream_pos < pcm_file_start or stream_pos >= pcm_file_end or pcm_pos >= pcm_data.size()

func _push_frames(space: int) -> void:
	var frames := mini(space, mini(4096, (pcm_data.size() - pcm_pos) / 2))
	var left := int(ceil((end - stream_pos) * SAMPLES_PER_MS))
	frames = mini(frames, maxi(left, 1))
	var samples := PackedVector2Array()
	samples.resize(frames)
	for i in frames:
		var sample := pcm_data.decode_s16(pcm_pos + i * 2) / 32768.0
		samples[i] = Vector2(sample, sample)
	playback.push_buffer(samples)
	pcm_pos += frames * 2
	stream_pos = pcm_file_start + pcm_pos / float(BYTES_PER_MS)

func _can_feed() -> bool:
	return armed and playback != null and not clip_mode and not pcm_data.is_empty()

func _continue_window() -> void:
	var nws := _window_start(pcm_file_end)
	if nws <= pcm_file_start:
		armed = false
		return
	var file := _pcm_file(nws)
	if FileAccess.file_exists(file):
		_load_pcm(file, nws)
		if pcm_path != file:
			armed = false
			return
		pcm_pos = int((stream_pos - nws) * BYTES_PER_MS)
		if pcm_pos >= pcm_data.size():
			armed = false
		return
	_request_decode(nws, file, true)
	continuing = true
	armed = false

func _maybe_prefetch() -> void:
	if not armed or prefetch_requested or pcm_data.is_empty() or pcm_file_end <= pcm_file_start:
		return
	var nws := _window_start(pcm_file_end)
	if nws <= pcm_file_start:
		return
	if stream_pos >= pcm_file_end - PREFETCH_AHEAD_MS:
		prefetch_requested = true
		var file := _pcm_file(nws)
		if not FileAccess.file_exists(file):
			_request_decode(nws, file, false)

func _check_finished() -> void:
	if clip_mode or playback == null:
		return
	var pos := playback_ms()
	if pos < 0:
		return
	if not armed and pos >= end and playback.get_frames_available() == capacity:
		completed = true
	if not advance_fired and advance > 0 and pos >= advance:
		advance_fired = true
		passage_finished.emit()

static func _decode_window(path: String, start_ms: int, end_ms: int, out_path: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PCM_DIR))
	# A rapid page turn must never load a partially decoded window.
	var target := ProjectSettings.globalize_path(out_path)
	var temp := target + ".part"
	var args := PackedStringArray(["-y", "-nostdin", "-v", "error", "-ss", "%.3f" % (start_ms / float(MSEC_PER_SEC)),
		"-protocol_whitelist", "file", "-f", "mov", "-i", path,
		"-t", "%.3f" % ((end_ms - start_ms) / float(MSEC_PER_SEC)),
		"-map", "0:a:0", "-ac", "1", "-ar", str(RATE), "-f", "s16le", temp])
	if OS.execute("ffmpeg", args, [], true) != 0 or DirAccess.rename_absolute(temp, target) != OK:
		return ""
	return out_path

func _exit_tree() -> void:
	cancel()
	var deadline := Time.get_ticks_msec() + MSEC_PER_SEC
	while worker.is_alive() and Time.get_ticks_msec() < deadline:
		OS.delay_msec(20)
	if worker.is_started() and not worker.is_alive():
		worker.wait_to_finish()
	# An in-flight ffmpeg decode cannot be cancelled; an abandoned worker's
	# result is simply ignored as the process exits.
