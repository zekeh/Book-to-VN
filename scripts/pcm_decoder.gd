extends RefCounted

signal decoded(job: Dictionary, file: String)
signal failed

const SHUTDOWN_POLL_MS := 20
const RATE := 24000
const WINDOW_MS := 600000
const PCM_DIR := "user://pcm_cache/"

var worker := Thread.new()
var source := ""
var cache_prefix := ""
var decode_queue: Array[Dictionary] = []
var active_job := {}
var decoding := false

## Reports whether a decode is active or queued.
func busy() -> bool:
	return decoding or not decode_queue.is_empty()

## Selects an M4B and derives a cache prefix from path, size, and modification time.
func set_source(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return false
	# Identify the recording without reading the entire M4B on each page turn.
	var signature := "%s:%d:%d" % [path, file.get_length(), FileAccess.get_modified_time(path)]
	var prefix := PCM_DIR + signature.sha256_text() + "_"
	if cache_prefix != prefix:
		source = path
		cache_prefix = prefix
		decode_queue.clear()
	return true

## Rounds a timestamp down to its ten-minute PCM window start.
static func window_start(milliseconds: int) -> int:
	return milliseconds - posmod(milliseconds, WINDOW_MS)

## Returns the cached PCM path for one window start.
func pcm_file(start_ms: int) -> String:
	return cache_prefix + str(start_ms) + ".pcm"

## Queues or upgrades a window decode while deduplicating active requests.
func request(window_start_ms: int, file: String, needed: bool) -> void:
	for job in decode_queue:
		if job.file == file:
			if needed:
				job.needed = true
			return
	if active_job.get("file", "") == file:
		if needed:
			active_job.needed = true
		return
	decode_queue.append({"source": source, "start": window_start_ms,
		"end": window_start_ms + WINDOW_MS, "file": file, "needed": needed})
	_pump_decode()

## Starts the next queued FFmpeg worker when no decode is active.
func _pump_decode() -> void:
	if decoding or decode_queue.is_empty():
		return
	active_job = decode_queue.pop_front()
	decoding = true
	worker.start(_decode_window.bind(active_job.source, active_job.start, active_job.end, active_job.file))

## Collects a finished worker and emits only results for the current source.
func poll() -> void:
	if not worker.is_started() or worker.is_alive():
		return
	var job := active_job
	var result: Variant = worker.wait_to_finish()
	decoding = false
	active_job = {}
	var ok: bool = result is String and result != "" and FileAccess.file_exists(result)
	if job.file == pcm_file(job.start):
		if ok:
			decoded.emit(job, result)
		elif job.needed:
			failed.emit()
	_pump_decode()

## Decodes one M4B time range to mono PCM and atomically renames the result.
static func _decode_window(path: String, start_ms: int, end_ms: int, out_path: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PCM_DIR))
	# A rapid page turn must never load a partially decoded window.
	var target := ProjectSettings.globalize_path(out_path)
	var temp := target + ".part"
	var args := PackedStringArray(["-y", "-nostdin", "-v", "error",
		"-ss", "%.3f" % (start_ms / float(Constants.MSEC_PER_SEC)),
		"-protocol_whitelist", "file", "-f", "mov", "-i", path,
		"-t", "%.3f" % ((end_ms - start_ms) / float(Constants.MSEC_PER_SEC)),
		"-map", "0:a:0", "-ac", "1", "-ar", str(RATE), "-f", "s16le", temp])
	if OS.execute("ffmpeg", args, [], true) != 0 or DirAccess.rename_absolute(temp, target) != OK:
		return ""
	return out_path

## Waits briefly for the worker and joins it only if decoding has finished.
func shutdown() -> void:
	var deadline := Time.get_ticks_msec() + Constants.MSEC_PER_SEC
	while worker.is_alive() and Time.get_ticks_msec() < deadline:
		OS.delay_msec(SHUTDOWN_POLL_MS)
	if worker.is_started() and not worker.is_alive():
		worker.wait_to_finish()
	# An in-flight ffmpeg decode cannot be cancelled; an abandoned worker's
	# result is simply ignored as the process exits.
