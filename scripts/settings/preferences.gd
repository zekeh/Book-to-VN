extends Constants

const Assets = preload("assets.gd")

## Defines built-in fallback values and expected preference types.
static func _default_values() -> Dictionary:
	# Built-in fallback values also define the expected types for both config files.
	return {
		"window_size": DEFAULT_WINDOW, "font": "",
		"size": FONT_SIZE, "color": CREAM, "textbox_color": INK,
		"auto_copy": false, "show_progress": true, "separate_images": false,
		"autoplay": false, "characters_per_hour": DEFAULT_READING_SPEED,
		"blur_images": false,
		"nvl_mode": false, "adv_fill": false, "nvl_fill": true, "nvl_step": DEFAULT_NVL_STEP, "vertical_text": false,
		"passage_spacing": "space",
		"music_track": "", "music_volume": DEFAULT_MUSIC_VOLUME, "voice_volume": VOLUME_MAX,
		"background": "day.png", "background_color": RenderingServer.get_default_clear_color(),
		"tts_enabled": false, "tts_voice": "", "tts_furigana": false,
		"furigana_mode": "always",
	}

## Returns defaults.ini locations in increasing precedence order.
static func _default_files(home: String) -> Array:
	var paths := ["res://defaults.ini"]
	if OS.has_feature("pc") and not OS.has_feature("editor"):
		paths.append(OS.get_executable_path().get_base_dir().path_join("defaults.ini"))
	if not home.is_empty():
		paths.append(home.path_join("defaults.ini"))
	return paths

## Loads default files, folder choices, and discovered assets with fallbacks.
static func load_defaults(options: Settings) -> void:
	options.defaults = _default_values()
	options.directories = DEFAULT_DIRS.duplicate()
	if not options.home_dir.is_empty():
		for key in options.directories:
			var folder := options.home_dir.path_join(key)
			if DirAccess.dir_exists_absolute(folder):
				options.directories[key] = folder
	var configs: Array[ConfigFile] = []
	for path in _default_files(options.home_dir):
		if not FileAccess.file_exists(path):
			continue
		var config := ConfigFile.new()
		if config.load(path) == OK:
			configs.append(config)
			Assets.read_directories(options, config, path.get_base_dir())
		else:
			push_warning("Could not read %s; using fallback settings." % path)
	Assets.read_directories(options, options.preferences)
	_seed_home_backgrounds(options)
	Assets.discover(options)
	if options.defaults.background not in options.backgrounds:
		options.defaults.background = ""
	for config in configs:
		merge(options, options.defaults, config)

## Restores bundled skies only when the default home background folder is empty.
static func _seed_home_backgrounds(options: Settings) -> void:
	var folder := options.home_dir.path_join("backgrounds")
	if options.home_dir.is_empty() or options.directories.backgrounds != folder:
		return
	if DirAccess.get_files_at(folder).is_empty():
		Assets.seed_backgrounds(folder)

## Reloads folder defaults and refreshes imports, backgrounds, music, and fonts.
static func refresh_folders(options: Settings) -> void:
	var previous := options.directories
	load_defaults(options)
	if previous.books != options.directories.books:
		Main.library.update_book_folder()
		Main._auto_import_books()
	if previous.backgrounds != options.directories.backgrounds:
		var name := options.background
		options.background = ""
		if name in options.backgrounds:
			options.background = name
	if previous.music != options.directories.music:
		var track := options.music_track
		options._play_music("")
		if track in options.tracks:
			options._play_music(track)
	if previous.fonts != options.directories.fonts:
		options.default_font = Settings.load_font_file(options.defaults.font)
		if not options.default_font:
			options.default_font = ThemeDB.fallback_font
			options.defaults.font = ""
		Main.instance.theme.default_font = options.default_font
		options._select_font(options.font_path if options.font_path in options.fonts else options.defaults.font)

## Merges valid matching values from one defaults or preferences file.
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
	_migrate_furigana_mode(values, config)

## Converts the former independent furigana booleans to one exclusive mode.
static func _migrate_furigana_mode(values: Dictionary, config: ConfigFile) -> void:
	if config.has_section_key("reader", "furigana_mode") \
			or not config.has_section_key("reader", "show_furigana"):
		return
	var shown: Variant = config.get_value("reader", "show_furigana")
	if not shown is bool:
		return
	var mode := "always" if shown else "never"
	if shown:
		var hover: Variant = config.get_value("reader", "show_furigana_on_hover", false)
		var click: Variant = config.get_value("reader", "show_furigana_on_click", false)
		if click is bool and click:
			mode = "click"
		elif hover is bool and hover:
			mode = "hover"
	values.furigana_mode = mode

## Validates and clamps one preference value.
static func _clean_value(options: Settings, key: String, value: Variant) -> Variant:
	match key:
		"passage_spacing":
			if value not in ["space", "newline"]:
				return null
		"furigana_mode":
			if value not in Settings.FURIGANA_MODES:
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
			return clampi(value, 0, VOLUME_MAX)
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

## Resolves configured or system font names to a discovered font path.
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

## Loads tap and keyboard controls, rejecting invalid or duplicate assignments.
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
	var buttons := Settings.DEFAULT_PAD_BUTTONS.duplicate()
	used.clear()
	for action in buttons:
		var button: Variant = options.preferences.get_value("controller", action, buttons[action])
		if not button is int or button < JOY_BUTTON_INVALID or button >= JOY_BUTTON_MAX:
			return
		if button != JOY_BUTTON_INVALID:
			if used.has(button):
				return
			used[button] = true
		buttons[action] = button
	options.pad_shortcuts = buttons

## Persists controls, window size, and current reader preferences.
static func save(options: Settings) -> void:
	options.preferences.set_value("controls", "tap_mode", options.tap_mode)
	for action in options.shortcuts:
		options.preferences.set_value("controls", action, options.shortcuts[action])
	for action in options.pad_shortcuts:
		options.preferences.set_value("controller", action, options.pad_shortcuts[action])
	if Settings._can_resize_window():
		options.preferences.set_value("display", "window_size", options.window_size)
	var values := _reader_values(options)
	for key in values:
		options.preferences.set_value("reader", key, values[key])
	if options.preferences.save(CONFIG_PATH) != OK:
		Helpers._message("Could not save reader settings.")

## Collects live reader settings into the saved preference schema.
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
		"music_track": options.music_track,
		"music_volume": options.music_volume,
		"voice_volume": options.voice_volume,
		"tts_enabled": options.tts_enabled,
		"tts_voice": options.tts_voice,
		"tts_furigana": options.tts_furigana,
		"furigana_mode": options.furigana_mode,
		"background": options.background,
		"background_color": options.background_color,
	}
