extends Control

const FONT_SIZE := Constants.FONT_SIZE
const DEFAULT_DIRS := Constants.DEFAULT_DIRS
const IMPORT_HISTORY := Constants.IMPORT_HISTORY

var page := VBoxContainer.new()
var helpers := Helpers.new(page)

func _ready() -> void:
	add_child(helpers)
	helpers.reader.attach_background(self)

	get_window().size_changed.connect(_scale_ui)
	_scale_ui()
	theme = Theme.new()
	theme.default_font = settings.default_font
	theme.default_font_size = FONT_SIZE
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for side in ["top", "bottom", "left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 16)

	page.add_theme_constant_override("separation", 12)
	margin.add_child(page)
	helpers.library.setup_import(_import_path, _web_selected)
	_auto_import_books()
	helpers.library._library()

func _auto_import_books() -> void:
	var folders := PackedStringArray([settings.directories.books])
	var bundled := folders[0].trim_suffix("/") == DEFAULT_DIRS.books.trim_suffix("/")
	if bundled and OS.has_feature("pc") and not OS.has_feature("editor"):
		folders.append(OS.get_executable_path().get_base_dir().path_join("books"))
	var history := ConfigFile.new()
	history.load(IMPORT_HISTORY)
	var changed := false
	for folder in folders:
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for filename in DirAccess.get_files_at(folder):
			var ext := filename.get_extension().to_lower()
			if ext not in ["epub", "srt"]:
				continue
			var path := folder.path_join(filename)
			var id := FileAccess.get_sha256(path)
			if id.is_empty():
				push_warning("Could not read %s" % path)
				continue
			if ext == "srt" and not SRT.matching_audio(path).is_empty():
				helpers.library.subtitle_sources[id] = path
			# Remember successful imports even after the user deletes the library copy.
			if history.has_section_key("books", id):
				continue
			if FileAccess.file_exists("user://" + id + "." + ext) or _import_path(path, true):
				history.set_value("books", id, true)
				changed = true
	if changed and history.save(IMPORT_HISTORY) != OK:
		push_warning("Could not save automatic import history.")

func _scale_ui() -> void:
	var window := get_window()
	var factor := minf(window.size.x / 360.0, window.size.y / 320.0)
	var target := 1.0
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		target = minf(window.size.x, window.size.y) / 400.0
	window.content_scale_factor = clampf(factor, 0.5, maxf(target, 1.0))

func _web_selected(args: Array) -> void:
	if args[1] == null:
		helpers._message("Could not read this file.")
		return
	_import_bytes(JavaScriptBridge.js_buffer_to_packed_byte_array(args[1]), args[0])

func _import_path(path: String, automatic := false) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return _import_error(path.get_file(), "Could not open this file.", automatic)
	return _import_bytes(file.get_buffer(file.get_length()), path.get_file(), automatic, path)

func _import_error(filename: String, reason: String, automatic: bool) -> bool:
	if automatic:
		push_warning("Skipped %s: %s" % [filename, reason])
	else:
		helpers._message(reason)
	return false

func _import_bytes(data: PackedByteArray, filename: String, automatic := false, source := "") -> bool:
	var ext := filename.get_extension().to_lower()
	if ext not in ["epub", "srt"] or data.is_empty():
		return _import_error(filename, "Choose a nonempty EPUB or SRT file.", automatic)
	var hash_ctx := HashingContext.new()
	hash_ctx.start(HashingContext.HASH_SHA256)
	hash_ctx.update(data)
	var id := hash_ctx.finish().hex_encode()
	var path := "user://" + id + "." + ext
	var info := ConfigFile.new()
	if FileAccess.file_exists(path):
		if ext == "srt" and not source.is_empty() and info.load("user://" + id + ".cfg") == OK:
			helpers.library.subtitle_sources[id] = source
			info.set_value("book", "source", source)
			if info.save("user://" + id + ".cfg") != OK:
				return _import_error(filename, "Could not save subtitle location.", automatic)
		if not automatic:
			helpers.reader.open_book(id)
		return true
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return _import_error(filename, "No space to store this book.", automatic)
	file.store_buffer(data)
	file.close()
	var book = SRT.new() if ext == "srt" else EPUB.new()
	if FileAccess.get_sha256(path) != id or not book.read_book(path):
		DirAccess.remove_absolute(path)
		if ext == "srt":
			return _import_error(filename, "No timed subtitles found. Choose a UTF-8 SRT file.", automatic)
		return _import_error(filename, "No readable text found. Choose a DRM-free EPUB with XHTML chapters.", automatic)
	var signature := Library._content_signature(path, ext)
	var duplicate := helpers.library._find_duplicate(id, ext, signature)
	if not duplicate.is_empty():
		DirAccess.remove_absolute(path)
		if not automatic:
			helpers.reader.open_book(duplicate)
		return true
	info.set_value("book", "title", book.title if ext == "epub" and book.title else filename.get_basename())
	info.set_value("book", "signature", signature)
	if ext == "srt":
		helpers.library.subtitle_sources[id] = source
		info.set_value("book", "source", source)
	if info.save("user://" + id + ".cfg") != OK:
		DirAccess.remove_absolute(path)
		return _import_error(filename, "Could not save book details.", automatic)
	if not automatic:
		helpers.library._library()
	return true
