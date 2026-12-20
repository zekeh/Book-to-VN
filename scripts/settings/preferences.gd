extends Constants

static func _read_directories(options: Settings, config: ConfigFile) -> void:
	for key in options.directories:
		var value: Variant = config.get_value("directories", key, "")
		if not value is String or value.strip_edges().is_empty():
			continue
		var path := _dir_path(value.strip_edges())
		if DirAccess.dir_exists_absolute(path):
			options.directories[key] = path.simplify_path()
		else:
			push_warning("Missing %s directory: %s. Using %s." % [key, path, options.directories[key]])

static func _dir_path(value: String) -> String:
	var path: String = value.replace("\\", "/")
	if path.is_absolute_path():
		return path
	var base := "res://"
	if OS.has_feature("pc"):
		base = ProjectSettings.globalize_path("res://") if OS.has_feature("editor") \
			else OS.get_executable_path().get_base_dir()
	return base.path_join(path)

static func _assets(folder: String, extensions: Array) -> PackedStringArray:
	var result := PackedStringArray()
	var dirs := [folder]
	if folder.begins_with("res://"):
		# ResourceLoader only lists imported resources; GIFs and other
		# runtime-decoded files never get .import files, so scan the
		# real directory as well.
		dirs.append(ProjectSettings.globalize_path(folder))
	for dir in dirs:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		var imported: bool = dir == folder and dir.begins_with("res://")
		var files := ResourceLoader.list_directory(dir) if imported else DirAccess.get_files_at(dir)
		for file in files:
			if file.get_extension().to_lower() in extensions and file not in result:
				result.append(file)
	result.sort()
	return result

static func _system_fonts() -> PackedStringArray:
	var roots := PackedStringArray()
	var home := OS.get_environment("HOME")
	if OS.has_feature("windows"):
		roots.append("C:/Windows/Fonts")
		var local := OS.get_environment("LOCALAPPDATA")
		if not local.is_empty():
			roots.append(local.replace("\\", "/").path_join("Microsoft/Windows/Fonts"))
	elif OS.has_feature("macos"):
		roots.append_array(["/System/Library/Fonts", "/Library/Fonts"])
		if not home.is_empty():
			roots.append(home.path_join("Library/Fonts"))
	else:
		roots.append_array(["/usr/share/fonts", "/usr/local/share/fonts"])
		if not home.is_empty():
			roots.append_array([home.path_join(".local/share/fonts"), home.path_join(".fonts")])
	var result := PackedStringArray()
	for root in roots:
		_scan_fonts(root, result, 0)
	var sorted := Array(result)
	sorted.sort_custom(func(a: String, b: String) -> bool:
		return a.get_file().get_basename().to_lower() < b.get_file().get_basename().to_lower())
	return PackedStringArray(sorted)

static func _scan_fonts(dir_path: String, result: PackedStringArray, depth: int) -> void:
	if depth > 4 or result.size() > 2000 or not DirAccess.dir_exists_absolute(dir_path):
		return
	for file in DirAccess.get_files_at(dir_path):
		if file.get_extension().to_lower() in ["ttf", "otf", "ttc", "otc", "woff", "woff2"]:
			result.append(dir_path.path_join(file))
	for sub in DirAccess.get_directories_at(dir_path):
		_scan_fonts(dir_path.path_join(sub), result, depth + 1)

static func _discover_assets(options: Settings) -> void:
	options.backgrounds = _assets(options.directories.backgrounds, BookConfig.IMAGE_TYPES)
	options.tracks = _assets(options.directories.music, BookConfig.AUDIO_TYPES)
	for file in _assets(options.directories.fonts, FONT_TYPES):
		options.fonts.append(options.directories.fonts.path_join(file))
	for path in _system_fonts():
		if path not in options.fonts:
			options.fonts.append(path)

static func _default_values() -> Dictionary:
	# Built-in fallback values also define the expected types for both config files.
	return {
		"window_size": DEFAULT_WINDOW, "font": "",
		"size": FONT_SIZE, "color": CREAM, "textbox_color": INK,
		"auto_copy": false, "show_progress": true, "separate_images": false,
		"autoplay": false, "characters_per_hour": DEFAULT_READING_SPEED,
		"blur_images": false,
		"nvl_mode": false, "adv_fill": false, "nvl_fill": true, "nvl_step": 3, "vertical_text": false,
		"force_vertical": false,
		"passage_spacing": "space",
		"music_track": "", "music_volume": 40, "voice_volume": 100, "background": "day.png",
		"tts_enabled": false, "tts_voice": "", "tts_furigana": false,
		"show_furigana": true,
	}

static func load_defaults(options: Settings, startup := false) -> void:
	options.defaults = _default_values()
	var paths := ["res://defaults.ini"]
	if OS.has_feature("pc") and not OS.has_feature("editor"):
		paths.append(OS.get_executable_path().get_base_dir().path_join("defaults.ini"))
	var configs: Array[ConfigFile] = []
	for path in paths:
		if not FileAccess.file_exists(path):
			continue
		var config := ConfigFile.new()
		if config.load(path) == OK:
			configs.append(config)
			if startup:
				_read_directories(options, config)
		else:
			push_warning("Could not read %s; using fallback settings." % path)
	if startup:
		_discover_assets(options)
	for config in configs:
		merge(options, options.defaults, config)

static func merge(options: Settings, values: Dictionary, config: ConfigFile) -> void:
	for key in values:
		var section := "display" if key == "window_size" else "reader"
		if not config.has_section_key(section, key):
			continue
		var value: Variant = config.get_value(section, key)
		if value is String and values[key] is Color:
			value = Color.from_string(value, values[key])
		if typeof(value) != typeof(values[key]):
			continue
		value = _clean_value(options, key, value)
		if value != null:
			values[key] = value

static func _clean_value(options: Settings, key: String, value: Variant) -> Variant:
	match key:
		"passage_spacing":
			if value not in ["space", "newline"]:
				return null
		"characters_per_hour":
			return clampi(value, 1, MAX_READING_SPEED)
		"background":
			if value != "" and value not in options.backgrounds:
				return null
		"music_track":
			if value != "" and value not in options.tracks:
				return null
		"music_volume", "voice_volume":
			return clampi(value, 0, 100)
		"font":
			return _clean_font(options, value)
		"window_size":
			if value not in WINDOW_SIZES:
				return null
		"nvl_step":
			if value not in NVL_STEPS:
				return null
		"size":
			return clampi(value, MIN_SIZE, MAX_SIZE)
	return value

static func _clean_font(options: Settings, value: Variant) -> Variant:
	if value == "":
		return value
	if value not in options.fonts:
		value = options.directories.fonts.path_join(value.get_file())
	if value not in options.fonts:
		# Also accept a system font by file or base name.
		for candidate in options.fonts:
			if candidate.get_file().get_basename().to_lower() == value.get_file().get_basename().to_lower():
				return candidate
	if value not in options.fonts:
		return null
	return value

static func load_controls(options: Settings) -> void:
	var mode: Variant = options.preferences.get_value("controls", "tap_mode", 0)
	if mode is int and mode >= 0 and mode < Settings.TAP_MODES.size():
		options.tap_mode = mode
	var keys := Settings.DEFAULT_KEYS.duplicate()
	var used := {}
	for action in keys:
		var code: Variant = options.preferences.get_value("controls", action, keys[action])
		if not code is int or code <= 0 or used.has(code):
			return
		keys[action] = code
		used[code] = true
	options.shortcuts = keys

static func save(options: Settings) -> void:
	options.preferences.set_value("controls", "tap_mode", options.tap_mode)
	for action in options.shortcuts:
		options.preferences.set_value("controls", action, options.shortcuts[action])
	if options._can_resize_window():
		options.preferences.set_value("display", "window_size", options.window_size)
	for key in _reader_values(options):
		options.preferences.set_value("reader", key, _reader_values(options)[key])
	if options.preferences.save(CONFIG_PATH) != OK:
		Helpers._message("Could not save reader settings.")

static func _reader_values(options: Settings) -> Dictionary:
	return {
		"font": options.font_path,
		"size": options.font_size,
		"color": options.font_color,
		"textbox_color": options.textbox_style.bg_color,
		"auto_copy": options.auto_copy,
		"autoplay": options.autoplay,
		"characters_per_hour": options.characters_per_hour,
		"show_progress": options.show_progress,
		"separate_images": options.separate_images,
		"blur_images": options.blur_images,
		"nvl_mode": options.nvl_mode,
		"adv_fill": options.adv_fill,
		"passage_spacing": options.passage_spacing,
		"nvl_fill": options.nvl_fill,
		"nvl_step": options.nvl_step,
		"vertical_text": options.vertical_text,
		"force_vertical": options.force_vertical,
		"music_track": options.music_track,
		"music_volume": options.music_volume,
		"voice_volume": options.voice_volume,
		"tts_enabled": options.tts_enabled,
		"tts_voice": options.tts_voice,
		"tts_furigana": options.tts_furigana,
		"show_furigana": options.show_furigana,
		"background": options.background,
	}
