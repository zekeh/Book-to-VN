extends "voice_player.gd"

const Decoder = preload("pcm_decoder.gd")
const RATE := Decoder.RATE
const WINDOW_MS := Decoder.WINDOW_MS
const MAX_PUSH_FRAMES := 4096
const PCM16_SCALE := 32768.0
const BYTES_PER_MS := RATE * 2 / Constants.MSEC_PER_SEC
const SAMPLES_PER_MS := RATE / float(Constants.MSEC_PER_SEC)
const BUFFER_SECONDS := 0.4
const PREFETCH_AHEAD_MS := 90000
const SEEK_PREROLL_MS := 8000

var decoder := Decoder.new()
var end := 0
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

var capacity := 0
var playback: AudioStreamGeneratorPlayback

## Connects decoded-window completion and failure signals.
func _ready() -> void:
	super()
	decoder.decoded.connect(_apply_decode)
	decoder.failed.connect(_decode_failed)

## Stops playback while retaining cached PCM and queued decoding for quick resume.
func cancel() -> void:
	super()
	want_active = false
	continuing = false
	advance = 0
	advance_fired = false
	armed = false
	playback = null
	capacity = 0
	pcm_pos = 0
	stream_pos = 0.0
	end = 0
	# Keep the decoded window and decode queue so the next narrate() resumes
	# without paying the ffmpeg cost again.
	set_process(decoder.busy())

## Changes the narration end and autoplay-advance timestamps without seeking.
func update_range(end_ms: int, advance_ms: int) -> void:
	end = end_ms
	advance = advance_ms
	advance_fired = false
	completed = false
	if playback and not continuing:
		armed = stream_pos < end
	set_process(true)

## Reports a required decode failure only while narration is active.
func _decode_failed() -> void:
	if want_active:
		decode_failed.emit()

## Starts or resumes M4B playback for a subtitle time range.
func narrate(path: String, start_ms: int, end_ms: int, advance_ms: int) -> void:
	if not decoder.set_source(path):
		decode_failed.emit()
		return
	if not pcm_path.begins_with(decoder.cache_prefix):
		pcm_data = PackedByteArray()
		pcm_path = ""
	update_range(end_ms, advance_ms)
	want_start = start_ms
	want_active = true
	clip_mode = false
	armed = true
	_ensure_window(start_ms)

## Estimates the audible recording position after subtracting buffered frames.
func playback_ms() -> int:
	if clip_mode or end == 0 or playback == null:
		return -1
	var queued := capacity - playback.get_frames_available()
	return int(stream_pos - queued / SAMPLES_PER_MS)

## Polls decoding, feeds the audio ring buffer, checks completion, and prefetches.
func _process(_delta: float) -> void:
	decoder.poll()
	_feed()
	_check_finished()
	_maybe_prefetch()
	if not armed and not continuing and not decoder.busy() \
			and (playback == null or playback.get_frames_available() == capacity):
		set_process(false)

## Loads or requests the PCM window containing the requested start time.
func _ensure_window(start_ms: int) -> void:
	var window_start_ms := Decoder.window_start(start_ms)
	var file := decoder.pcm_file(window_start_ms)
	if pcm_path == file and not pcm_data.is_empty():
		_seek_to(start_ms)
		return
	if FileAccess.file_exists(file):
		_load_pcm(file, window_start_ms)
		if pcm_path == file:
			_seek_to(start_ms)
			return
	decoder.request(window_start_ms, file, true)

## Applies a finished required or continuation window if it still matches playback.
func _apply_decode(job: Dictionary, result: String) -> void:
	var wanted: bool = job.get("needed", false) and want_active \
		and job.file == decoder.pcm_file(Decoder.window_start(want_start))
	var next_file := decoder.pcm_file(Decoder.window_start(pcm_file_end))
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

## Loads and bounds one decoded PCM window and records its time coverage.
func _load_pcm(file: String, window_start_ms: int) -> bool:
	var data := FileAccess.get_file_as_bytes(file)
	if data.is_empty():
		return false
	# Older ffmpeg windows can contain a partial AAC packet past the cut.
	if data.size() > WINDOW_MS * BYTES_PER_MS:
		data.resize(WINDOW_MS * BYTES_PER_MS)
	pcm_data = data
	pcm_path = file
	pcm_file_start = window_start_ms
	pcm_file_end = window_start_ms + int(data.size() / BYTES_PER_MS)
	prefetch_requested = false
	return true

## Creates the generator stream and starts playback at a recording timestamp.
func _seek_to(start_ms: int) -> void:
	if pcm_data.is_empty():
		return
	# A jump just before a cold boundary gives prefetch no time to finish.
	# Buffer the next window before starting, rather than pausing mid-line.
	if end > pcm_file_end and pcm_file_end == pcm_file_start + WINDOW_MS \
			and pcm_file_end - start_ms < SEEK_PREROLL_MS:
		var next := decoder.pcm_file(pcm_file_end)
		if not FileAccess.file_exists(next):
			continuing = true
			armed = false
			decoder.request(pcm_file_end, next, true)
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

## Pushes PCM only while the active window and requested range remain current.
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

## Reports whether playback has moved beyond the loaded PCM window.
func _window_stale() -> bool:
	return stream_pos < pcm_file_start or stream_pos >= pcm_file_end or pcm_pos >= pcm_data.size()

## Converts a bounded chunk of signed 16-bit PCM into stereo generator frames.
func _push_frames(space: int) -> void:
	var frames := mini(space, mini(MAX_PUSH_FRAMES, (pcm_data.size() - pcm_pos) / 2))
	var left := int(ceil((end - stream_pos) * SAMPLES_PER_MS))
	frames = mini(frames, maxi(left, 1))
	var samples := PackedVector2Array()
	samples.resize(frames)
	for i in frames:
		var sample := pcm_data.decode_s16(pcm_pos + i * 2) / PCM16_SCALE
		samples[i] = Vector2(sample, sample)
	playback.push_buffer(samples)
	pcm_pos += frames * 2
	stream_pos = pcm_file_start + pcm_pos / float(BYTES_PER_MS)

## Reports whether the generator and PCM window are ready for playback.
func _can_feed() -> bool:
	return armed and playback != null and not clip_mode and not pcm_data.is_empty()

## Loads or requests the next window when playback reaches a boundary.
func _continue_window() -> void:
	var next_window_start := Decoder.window_start(pcm_file_end)
	if next_window_start <= pcm_file_start:
		armed = false
		return
	var file := decoder.pcm_file(next_window_start)
	if FileAccess.file_exists(file):
		_load_pcm(file, next_window_start)
		if pcm_path != file:
			armed = false
			return
		pcm_pos = int((stream_pos - next_window_start) * BYTES_PER_MS)
		if pcm_pos >= pcm_data.size():
			armed = false
		return
	decoder.request(next_window_start, file, true)
	continuing = true
	armed = false

## Requests the next window before the audible position reaches its boundary.
func _maybe_prefetch() -> void:
	if not armed or prefetch_requested or pcm_data.is_empty() or pcm_file_end <= pcm_file_start:
		return
	var next_window_start := Decoder.window_start(pcm_file_end)
	if next_window_start <= pcm_file_start:
		return
	if stream_pos >= pcm_file_end - PREFETCH_AHEAD_MS:
		prefetch_requested = true
		var file := decoder.pcm_file(next_window_start)
		if not FileAccess.file_exists(file):
			decoder.request(next_window_start, file, false)

## Emits completion and autoplay-advance signals after audio drains.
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

## Stops playback and gives the decoder a bounded shutdown opportunity.
func _exit_tree() -> void:
	cancel()
	decoder.shutdown()
