class_name Main
extends Control

const FONT_SIZE := Constants.FONT_SIZE
const DEFAULT_DIRS := Constants.DEFAULT_DIRS
const IMPORT_HISTORY := Constants.IMPORT_HISTORY

static var page := VBoxContainer.new()
static var library: Library
static var reader: Reader
static var instance: Main

func _ready() -> void:
	instance = self
	library = Library.new()
	reader = Reader.new()
	add_child(reader)
	reader.attach_background(self)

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
	library.setup_import(_import_path, _web_selected)
	_auto_import_books()
	library._library()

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
			if _import_file(folder, filename, history):
				changed = true
	if changed and history.save(IMPORT_HISTORY) != OK:
		push_warning("Could not save automatic import history.")

func _import_file(folder: String, filename: String, history: ConfigFile) -> bool:
	var ext := filename.get_extension().to_lower()
	if ext not in Constants.BOOK_TYPES:
		return false
	var path := folder.path_join(filename)
	var id := FileAccess.get_sha256(path)
	if id.is_empty():
		push_warning("Could not read %s" % path)
		return false
	if ext == "srt" and not SRT.matching_audio(path).is_empty():
		library.subtitle_sources[id] = path
	# Remember successful imports even after the user deletes the library copy.
	if history.has_section_key("books", id):
		return false
	if FileAccess.file_exists("user://" + id + "." + ext) or _import_path(path, true):
		history.set_value("books", id, true)
		return true
	return false

func _drop_duplicate(path: String, id: String, ext: String, automatic: bool) -> bool:
	var signature := Library._content_signature(path, ext)
	var duplicate := Library._find_duplicate(id, ext, signature)
	if duplicate.is_empty():
		return false
	DirAccess.remove_absolute(path)
	if not automatic:
		reader.open_book(duplicate)
	return true

static func _verify_book(path: String, id: String, book: Variant, ext: String) -> String:
	if FileAccess.get_sha256(path) == id and (SRT.read_book(path) if ext == "srt" else book.read_book(path)):
		return ""
	if ext == "srt":
		return "No timed subtitles found. Choose a UTF-8 SRT file."
	return "No readable text found. Choose a DRM-free EPUB with XHTML chapters."

func _scale_ui() -> void:
	var window := get_window()
	var factor := minf(window.size.x / 360.0, window.size.y / 320.0)
	var target := 1.0
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		target = minf(window.size.x, window.size.y) / 400.0
	window.content_scale_factor = clampf(factor, 0.5, maxf(target, 1.0))

func _web_selected(args: Array) -> void:
	if args[1] == null:
		Helpers._message("Could not read this file.")
		return
	_import_bytes(JavaScriptBridge.js_buffer_to_packed_byte_array(args[1]), args[0])

func _import_path(path: String, automatic := false) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return _import_error(path.get_file(), "Could not open this file.", automatic)
	return _import_bytes(file.get_buffer(file.get_length()), path.get_file(), automatic, path)

static func _import_error(filename: String, reason: String, automatic: bool) -> bool:
	if automatic:
		push_warning("Skipped %s: %s" % [filename, reason])
	else:
		Helpers._message(reason)
	return false

func _import_bytes(data: PackedByteArray, filename: String, automatic := false, source := "") -> bool:
	var ext := filename.get_extension().to_lower()
	if ext not in Constants.BOOK_TYPES or data.is_empty():
		return _import_error(filename, "Choose a nonempty EPUB or SRT file.", automatic)
	var hash_ctx := HashingContext.new()
	hash_ctx.start(HashingContext.HASH_SHA256)
	hash_ctx.update(data)
	var id := hash_ctx.finish().hex_encode()
	var path := "user://" + id + "." + ext
	if FileAccess.file_exists(path):
		return _existing_import(id, ext, filename, automatic, source)
	return _store_import(data, id, ext, filename, automatic, source)

func _existing_import(id: String, ext: String, filename: String, automatic: bool,
		source: String) -> bool:
	var info := ConfigFile.new()
	if ext == "srt" and not source.is_empty() and info.load("user://" + id + ".cfg") == OK:
		library.subtitle_sources[id] = source
		info.set_value("book", "source", source)
		if info.save("user://" + id + ".cfg") != OK:
			return _import_error(filename, "Could not save subtitle location.", automatic)
	if not automatic:
		reader.open_book(id)
	return true

func _store_import(data: PackedByteArray, id: String, ext: String, filename: String,
		automatic: bool, source: String) -> bool:
	var path := "user://" + id + "." + ext
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return _import_error(filename, "No space to store this book.", automatic)
	file.store_buffer(data)
	file.close()
	var book: Variant = EPUB.new()
	var error := _verify_book(path, id, book, ext)
	if not error.is_empty():
		DirAccess.remove_absolute(path)
		return _import_error(filename, error, automatic)
	var signature := Library._content_signature(path, ext)
	if _drop_duplicate(path, id, ext, automatic):
		return true
	var meta := {"title": _import_title(book, ext, filename), "signature": signature}
	if ext == "srt":
		meta.source = source
	if not _save_details(id, path, meta):
		return _import_error(filename, "Could not save book details.", automatic)
	if not automatic:
		library._library()
	return true

static func _import_title(book: Variant, ext: String, filename: String) -> String:
	if ext == "epub" and book.title:
		return book.title
	return filename.get_basename()

func _save_details(id: String, path: String, meta: Dictionary) -> bool:
	var info := ConfigFile.new()
	for key in meta:
		info.set_value("book", key, meta[key])
	if meta.get("source"):
		library.subtitle_sources[id] = meta.source
	if info.save("user://" + id + ".cfg") != OK:
		DirAccess.remove_absolute(path)
		return false
	return true
