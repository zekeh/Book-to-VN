extends Constants

const FIELD_DIRS := {"background": "backgrounds", "music": "music", "font": "fonts"}

## Returns the settings autoload when available, including in parser-only contexts.
static func _settings() -> Node:
	# The settings autoload is unavailable in --script contexts.
	var loop := Engine.get_main_loop() as SceneTree
	return loop.root.get_node_or_null("settings") if loop else null

## Resolves relative config media beside the JSON, in configured folders, or bundled assets.
static func _resolve(value: String, folder: String, field: String) -> String:
	var relative := _relative(value)
	if relative.is_empty():
		return ""
	if not folder.is_empty() and not value.begins_with("res://"):
		var local := folder.path_join(relative)
		if FileAccess.file_exists(local):
			return local
	var bundled := _bundled(value, relative, field)
	return bundled if _exists(bundled) else ""

## Builds a fallback resource path for a config media reference.
static func _bundled(value: String, relative: String, field: String) -> String:
	var bundled := "res://" + relative
	if value.begins_with("res://") or relative != relative.get_file():
		return bundled
	var key: String = FIELD_DIRS.get(field, "")
	if key.is_empty():
		return bundled
	var found := _named_dir(key, relative)
	return found if not found.is_empty() else DEFAULT_DIRS[key].path_join(relative)

## Normalizes a safe relative media path and rejects absolute or parent traversal.
static func _relative(value: String) -> String:
	var relative := value.trim_prefix("res://").replace("\\", "/")
	if relative.is_absolute_path() or ":" in relative or ".." in relative.split("/"):
		return ""
	return relative

## Checks both imported Godot resources and ordinary filesystem assets.
static func _exists(path: String) -> bool:
	return ResourceLoader.exists(path) or FileAccess.file_exists(path)

## Looks for a plain filename in the currently configured asset folder.
static func _named_dir(key: String, relative: String) -> String:
	var options := _settings()
	var dir: String = options.directories[key] if options else DEFAULT_DIRS[key]
	var path := dir.path_join(relative)
	if path.begins_with("res://"):
		# GIFs and other runtime-decoded files have no import entry.
		if _exists(path):
			return path
	elif FileAccess.file_exists(path):
		return path
	return ""

## Loads a static image from bundled resources or an external image file.
static func static_texture(path: String) -> Texture2D:
	if path.begins_with("res://"):
		return load(path) as Texture2D
	var image := Image.load_from_file(path)
	return ImageTexture.create_from_image(image) if image and not image.is_empty() else null

## Loads an audio stream from bundled resources or a supported external file.
static func audio(path: String) -> AudioStream:
	if path.begins_with("res://"):
		return load(path) as AudioStream
	match path.get_extension().to_lower():
		"mp3":
			return AudioStreamMP3.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"wav":
			return AudioStreamWAV.load_from_file(path)
	return null
