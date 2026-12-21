extends Constants

const MAX_FONT_DEPTH := 4
const MAX_SYSTEM_FONTS := 2000

## Applies directory entries from one config file using its location for relative paths.
static func read_directories(options: Settings, config: ConfigFile, base := "") -> void:
	for key in options.directories:
		if config.has_section_key("directories", key):
			_read_directory(options, key, config.get_value("directories", key, ""), base)

## Validates and applies one configured directory with bundled fallback behavior.
static func _read_directory(options: Settings, key: String, value: Variant, base := "") -> void:
	if not value is String or value.strip_edges().is_empty():
		return
	var path := _dir_path(value.strip_edges(), base).simplify_path()
	var bundled := String(DEFAULT_DIRS[key]).trim_suffix("/")
	if path.trim_suffix("/") == bundled or DirAccess.dir_exists_absolute(path):
		options.directories[key] = path
	else:
		push_warning("Missing %s directory: %s. Using %s." % [key, path, options.directories[key]])

## Resolves absolute, resource, user-data, and relative directory paths.
static func _dir_path(value: String, base := "") -> String:
	var path: String = value.replace("\\", "/")
	if path.is_absolute_path() or path.begins_with("res://") or path.begins_with("user://"):
		return path
	if not base.is_empty():
		return base.path_join(path)
	base = "res://"
	if OS.has_feature("pc"):
		if OS.has_feature("editor"):
			base = ProjectSettings.globalize_path("res://")
		else:
			base = OS.get_executable_path().get_base_dir()
	return base.path_join(path)

## Lists supported files from resource packs and external directories without duplicates.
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

## Finds installed fonts on Windows, macOS, and Linux with bounded recursion.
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

## Recursively collects supported font files up to depth and count limits.
static func _scan_fonts(dir_path: String, result: PackedStringArray, depth: int) -> void:
	if depth > MAX_FONT_DEPTH or result.size() > MAX_SYSTEM_FONTS or not DirAccess.dir_exists_absolute(dir_path):
		return
	for file in DirAccess.get_files_at(dir_path):
		if file.get_extension().to_lower() in ["ttf", "otf", "ttc", "otc", "woff", "woff2"]:
			result.append(dir_path.path_join(file))
	for sub in DirAccess.get_directories_at(dir_path):
		_scan_fonts(dir_path.path_join(sub), result, depth + 1)

## Copies bundled skies, decoding imported texture resources in exported builds.
static func seed_backgrounds(target_dir: String) -> bool:
	for file in DirAccess.get_files_at("res://backgrounds"):
		var extension := file.get_extension().to_lower()
		var image_file := file.get_basename() if extension == "import" else file
		if image_file.get_extension().to_lower() not in Constants.IMAGE_TYPES:
			continue
		var target := target_dir.path_join(image_file)
		if FileAccess.file_exists(target):
			continue
		var source := "res://backgrounds".path_join(image_file)
		if FileAccess.file_exists(source) and DirAccess.copy_absolute(source, target) == OK:
			continue
		var texture := load(source) as Texture2D
		if not texture or not _save_image(texture.get_image(), target):
			return false
	return true

## Saves image data using the format indicated by the target extension.
static func _save_image(image: Image, target: String) -> bool:
	if not image or image.is_empty():
		return false
	match target.get_extension().to_lower():
		"png":
			return image.save_png(target) == OK
		"jpg", "jpeg":
			return image.save_jpg(target) == OK
		"webp":
			return image.save_webp(target) == OK
	return false

## Refreshes background, music, and font choices from all configured locations.
static func discover(options: Settings) -> void:
	options.backgrounds = _assets(options.directories.backgrounds, Constants.IMAGE_TYPES)
	options.tracks = _assets(options.directories.music, Constants.AUDIO_TYPES)
	options.fonts.clear()
	for file in _assets(options.directories.fonts, FONT_TYPES):
		options.fonts.append(options.directories.fonts.path_join(file))
	for path in _system_fonts():
		if path not in options.fonts:
			options.fonts.append(path)
