class_name Animated
extends RefCounted

# Animated images are decoded to PNG frames once and cached in user://.
var frames: Array[Texture2D] = []
var durations := PackedInt32Array()

static var _cache := {}

static func load(path: String) -> Animated:
	if path.is_empty() or path.get_extension().to_lower() != "gif":
		return null
	if _cache.has(path):
		return _cache[path]
	var anim := _gif(path)
	_cache[path] = anim
	return anim

# Decode GIF bytes that only exist inside an archive (e.g. EPUB images).
static func from_data(data: PackedByteArray, key: String) -> Animated:
	if data.is_empty():
		return null
	var cache_key := "res://epub/" + key
	if _cache.has(cache_key):
		return _cache[cache_key]
	var dir := "user://gif_cache/epub_" + data.hex_encode().md5_text()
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

static func _gif(path: String) -> Animated:
	if not OS.has_feature("pc"):
		return null
	var source := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(source):
		return null
	var size := 0
	var handle := FileAccess.open(source, FileAccess.READ)
	if handle:
		size = handle.get_length()
		handle.close()
	var signature := "%s|%d|%d" % [source, FileAccess.get_modified_time(source), size]
	var dir := "user://gif_cache/" + FileAccess.get_md5(source)
	var meta := dir + ".cfg"
	var durations := PackedInt32Array()
	var count := 0
	var cached := FileAccess.file_exists(meta)
	if cached:
		var info := ConfigFile.new()
		if info.load(meta) == OK and info.get_value("src", "sig", "") == signature:
			count = info.get_value("src", "count", 0)
			for value in str(info.get_value("src", "durations", "")).split(",", false):
				durations.append(int(value))
			cached = durations.size() == count and count > 0
	if not cached:
		var absolute := ProjectSettings.globalize_path(dir)
		DirAccess.make_dir_recursive_absolute(absolute)
		for file in DirAccess.get_files_at(absolute):
			DirAccess.remove_absolute(absolute.path_join(file))
		var args := PackedStringArray(["-y", "-v", "error", "-i", source, "-frames:v", "600",
			"-vsync", "passthrough", absolute.path_join("frame_%04d.png")])
		if OS.execute("ffmpeg", args, [], true) != 0:
			return null
		var probe_output: Array = []
		OS.execute("ffprobe", ["-v", "error", "-select_streams", "v:0",
			"-show_entries", "packet=duration_time", "-of", "csv=p=0", source], probe_output, true)
		for line in str(probe_output[0] if probe_output.size() else "").split("\n"):
			var seconds: float = line.strip_edges().to_float()
			if seconds > 0:
				durations.append(roundi(seconds * 1000.0))
		count = 0
		for file in DirAccess.get_files_at(absolute):
			if file.begins_with("frame_") and file.get_extension() == "png":
				count += 1
		if count == 0:
			return null
		if durations.size() != count:
			# ffprobe counts packets differently on some builds; keep timing usable.
			durations.clear()
			for i in count:
				durations.append(100)
		var info := ConfigFile.new()
		info.set_value("src", "sig", signature)
		info.set_value("src", "count", count)
		var joined := PackedStringArray()
		for ms in durations:
			joined.append(str(ms))
		info.set_value("src", "durations", ",".join(joined))
		info.save(meta)
	var anim := Animated.new()
	for i in count:
		var image := Image.load_from_file(dir.path_join("frame_%04d.png" % (i + 1)))
		if not image or image.is_empty():
			return null
		anim.frames.append(ImageTexture.create_from_image(image))
		anim.durations.append(durations[i] if i < durations.size() else 100)
	return anim
