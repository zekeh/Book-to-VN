class_name Animated
extends RefCounted

const DEFAULT_FRAME_MS := 100

# Animated images are decoded to PNG frames once and cached in user://.
var frames: Array[Texture2D] = []
var durations := PackedInt32Array()

static var _cache := {}

## Loads and caches an animated GIF from a resource or filesystem path.
static func load(path: String) -> Animated:
	if path.is_empty() or path.get_extension().to_lower() != "gif":
		return null
	if _cache.has(path):
		return _cache[path]
	var anim := _gif(path)
	_cache[path] = anim
	return anim

## Decodes GIF bytes from an archive and caches them by content hash.
static func from_data(data: PackedByteArray) -> Animated:
	if data.is_empty():
		return null
	var digest := data.hex_encode().md5_text()
	var cache_key := "epub_" + digest
	if _cache.has(cache_key):
		return _cache[cache_key]
	var dir := "user://gif_cache/epub_" + digest
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://gif_cache"))
	var file := dir + ".gif"
	if not FileAccess.file_exists(file):
		var handle := FileAccess.open(file, FileAccess.WRITE)
		if not handle:
			_cache[cache_key] = null
			return null
		handle.store_buffer(data)
		handle.close()
	var anim := _gif(file)
	_cache[cache_key] = anim
	return anim

## Decodes a GIF once and loads its cached frames and durations into memory.
static func _gif(path: String) -> Animated:
	if not OS.has_feature("pc"):
		return null
	var source := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(source):
		return null
	var dir := "user://gif_cache/" + FileAccess.get_md5(source)
	var decoded := _gif_frames(source, dir)
	if decoded.is_empty():
		return null
	var anim := Animated.new()
	for i in decoded.count:
		var image := Image.load_from_file(dir.path_join("frame_%04d.png" % (i + 1)))
		if not image or image.is_empty():
			return null
		anim.frames.append(ImageTexture.create_from_image(image))
		anim.durations.append(decoded.durations[i] if i < decoded.durations.size() else DEFAULT_FRAME_MS)
	return anim

## Returns valid cached frame metadata or decodes a changed source GIF.
static func _gif_frames(source: String, dir: String) -> Dictionary:
	var size := 0
	var handle := FileAccess.open(source, FileAccess.READ)
	if handle:
		size = handle.get_length()
		handle.close()
	var signature := "%s|%d|%d" % [source, FileAccess.get_modified_time(source), size]
	var meta := dir + ".cfg"
	var cached := _gif_meta(meta, signature)
	if cached.is_empty():
		cached = _gif_decode(source, dir, meta, signature)
	return cached

## Reads cached frame count and durations when the source signature matches.
static func _gif_meta(meta: String, signature: String) -> Dictionary:
	if not FileAccess.file_exists(meta):
		return {}
	var info := ConfigFile.new()
	if info.load(meta) != OK or info.get_value("src", "sig", "") != signature:
		return {}
	var count: int = info.get_value("src", "count", 0)
	var delays := PackedInt32Array()
	for value in str(info.get_value("src", "durations", "")).split(",", false):
		delays.append(int(value))
	if delays.size() != count or count == 0:
		return {}
	return {"count": count, "durations": delays}

## Extracts PNG frames with FFmpeg and records usable frame timings.
static func _gif_decode(source: String, dir: String, meta: String, signature: String) -> Dictionary:
	var absolute := ProjectSettings.globalize_path(dir)
	DirAccess.make_dir_recursive_absolute(absolute)
	for file in DirAccess.get_files_at(absolute):
		DirAccess.remove_absolute(absolute.path_join(file))
	var args := PackedStringArray(["-y", "-v", "error", "-i", source, "-frames:v", "600",
		"-vsync", "passthrough", absolute.path_join("frame_%04d.png")])
	if OS.execute("ffmpeg", args, [], true) != 0:
		return {}
	var delays := _gif_durations(source)
	var count := 0
	for file in DirAccess.get_files_at(absolute):
		if file.begins_with("frame_") and file.get_extension() == "png":
			count += 1
	if count == 0:
		return {}
	if delays.size() != count:
		# ffprobe counts packets differently on some builds; keep timing usable.
		delays.clear()
		for i in count:
			delays.append(DEFAULT_FRAME_MS)
	_gif_save_meta(meta, signature, count, delays)
	return {"count": count, "durations": delays}

## Stores the source signature and decoded timing metadata.
static func _gif_save_meta(meta: String, signature: String, count: int,
		delays: PackedInt32Array) -> void:
	var info := ConfigFile.new()
	info.set_value("src", "sig", signature)
	info.set_value("src", "count", count)
	var joined := PackedStringArray()
	for ms in delays:
		joined.append(str(ms))
	info.set_value("src", "durations", ",".join(joined))
	info.save(meta)

## Reads packet durations from FFprobe for animated playback timing.
static func _gif_durations(source: String) -> PackedInt32Array:
	var delays := PackedInt32Array()
	var probe_output: Array = []
	OS.execute("ffprobe", ["-v", "error", "-select_streams", "v:0",
		"-show_entries", "packet=duration_time", "-of", "csv=p=0", source], probe_output, true)
	for line in str(probe_output[0] if probe_output.size() else "").split("\n"):
		var seconds: float = line.strip_edges().to_float()
		if seconds > 0:
			delays.append(roundi(seconds * Constants.MSEC_PER_SEC))
	return delays
