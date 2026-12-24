class_name Main
extends Control

const PAGE_MARGIN := 16
const PAGE_GAP := 12
const MIN_UI_SIZE := Vector2(360, 320)
const MOBILE_SHORT_EDGE := 400.0

const FONT_SIZE := Constants.FONT_SIZE
const DEFAULT_DIRS := Constants.DEFAULT_DIRS
const IMPORT_HISTORY := Constants.IMPORT_HISTORY

static var page: VBoxContainer
static var library: Library
static var reader: Reader
static var instance: Main

## Creates the library, reader, theme, import pickers, and initial page.
func _ready() -> void:
	instance = self
	_controller_ui_actions()
	page = VBoxContainer.new()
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
		margin.add_theme_constant_override("margin_" + side, PAGE_MARGIN)

	page.add_theme_constant_override("separation", PAGE_GAP)
	margin.add_child(page)
	library.setup_import(_import_path, _web_selected)
	if not OS.has_feature("pc") or not settings.home_dir.is_empty():
		_auto_import_books()
	library._library()

## Uses the current submenu's return action for controller/keyboard cancel input.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or not page.has_meta("return_action"):
		return
	var action: Callable = page.get_meta("return_action")
	if action.is_valid():
		get_viewport().set_input_as_handled()
		action.call()

## Gives every connected controller standard menu accept and cancel buttons.
static func _controller_ui_actions() -> void:
	for action in ["ui_accept", "ui_select"]:
		_add_controller_button(action, JOY_BUTTON_A)
	_add_controller_button("ui_cancel", JOY_BUTTON_B)
	_add_controller_button("ui_close_dialog", JOY_BUTTON_B)

## Adds an all-devices controller button to a built-in UI action once.
static func _add_controller_button(action: StringName, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.device = -1
	event.button_index = button
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)

## Imports new EPUB and SRT files from configured and portable books folders.
static func _auto_import_books() -> void:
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

## Validates and imports one candidate file, recording successful automatic imports.
static func _import_file(folder: String, filename: String, history: ConfigFile) -> bool:
	var ext := filename.get_extension().to_lower()
	if ext not in Constants.BOOK_TYPES:
		return false
	var path := folder.path_join(filename)
	var id := FileAccess.get_sha256(path)
	if id.is_empty():
		push_warning("Could not read %s" % path)
		return false
	if ext == "srt" and not SRT.matching_audio(path).is_empty():
		Library.subtitle_sources[id] = path
	# Remember successful imports even after the user deletes the library copy.
	if history.has_section_key("books", id):
		return false
	if FileAccess.file_exists("user://" + id + "." + ext) or _import_path(path, true):
		history.set_value("books", id, true)
		return true
	return false

## Removes a duplicate import and optionally opens the preferred existing copy.
static func _drop_duplicate(path: String, id: String, signature: String, automatic: bool) -> bool:
	var ext := path.get_extension()
	var duplicate := Library.Index._find_duplicate(id, ext, signature)
	if duplicate.is_empty():
		return false
	DirAccess.remove_absolute(path)
	if not automatic:
		reader.open_book(duplicate)
	return true

## Checks file identity and confirms an EPUB or SRT yields readable passages.
static func _verify_book(path: String, id: String, ext: String) -> String:
	if FileAccess.get_sha256(path) == id and (SRT.read_book(path) if ext == "srt" else EPUB.new().read_book(path)):
		return ""
	if ext == "srt":
		return "No timed subtitles found. Choose a UTF-8 SRT file."
	return "No readable text found. Choose a DRM-free EPUB with XHTML chapters."

## Adjusts UI scaling for the current window and mobile screen size.
func _scale_ui() -> void:
	var window := get_window()
	var factor := minf(window.size.x / MIN_UI_SIZE.x, window.size.y / MIN_UI_SIZE.y)
	var target := 1.0
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		target = minf(window.size.x, window.size.y) / MOBILE_SHORT_EDGE
	window.content_scale_factor = clampf(factor, 0.5, maxf(target, 1.0))

## Receives uploaded book bytes from the browser picker.
static func _web_selected(args: Array) -> void:
	if args[1] == null:
		Helpers._message("Could not read this file.")
		return
	_import_bytes(JavaScriptBridge.js_buffer_to_packed_byte_array(args[1]), args[0])

## Reads a desktop file into the common byte-based import pipeline.
static func _import_path(path: String, automatic := false) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return _import_error(path.get_file(), "Could not open this file.", automatic)
	return _import_bytes(file.get_buffer(file.get_length()), path.get_file(), automatic, path)

## Reports an import failure interactively or logs an automatic-import skip.
static func _import_error(filename: String, reason: String, automatic: bool) -> bool:
	if automatic:
		push_warning("Skipped %s: %s" % [filename, reason])
	else:
		Helpers._message(reason)
	return false

## Hashes uploaded bytes and stores or reuses the corresponding library book.
static func _import_bytes(data: PackedByteArray, filename: String, automatic := false, source := "") -> bool:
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

## Reuses valid metadata or repairs an orphaned import through registration.
static func _existing_import(id: String, ext: String, filename: String, automatic: bool,
		source: String) -> bool:
	var info := ConfigFile.new()
	var path := "user://" + id + ".cfg"
	# ConfigFile accepts some malformed files as empty configurations, so a
	# missing title means the metadata is unusable rather than merely old.
	if info.load(path) != OK or str(info.get_value("book", "title", "")).is_empty():
		return _register_import("user://" + id + "." + ext, id, ext, filename, automatic, source)
	if ext == "srt" and not source.is_empty():
		Library.subtitle_sources[id] = source
		info.set_value("book", "source", source)
		if info.save("user://" + id + ".cfg") != OK:
			return _import_error(filename, "Could not save subtitle location.", automatic)
	if not automatic:
		reader.open_book(id)
	return true

## Writes a new library book and delegates validation and metadata registration.
static func _store_import(data: PackedByteArray, id: String, ext: String, filename: String,
		automatic: bool, source: String) -> bool:
	var path := "user://" + id + "." + ext
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return _import_error(filename, "No space to store this book.", automatic)
	file.store_buffer(data)
	file.close()
	return _register_import(path, id, ext, filename, automatic, source)

## Validates, deduplicates, and saves metadata for a new or repaired import.
static func _register_import(path: String, id: String, ext: String, filename: String,
		automatic: bool, source: String) -> bool:
	var error := _verify_book(path, id, ext)
	if not error.is_empty():
		DirAccess.remove_absolute(path)
		return _import_error(filename, error, automatic)
	var signature := Library.Index._content_signature(path, ext)
	if _drop_duplicate(path, id, signature, automatic):
		return true
	var meta := {"title": _import_title(ext, filename), "signature": signature}
	if ext == "srt":
		meta.source = source
	if not _save_details(id, path, meta):
		return _import_error(filename, "Could not save book details.", automatic)
	if not automatic:
		library._library()
	return true

## Uses parsed EPUB metadata when available and otherwise the source filename.
static func _import_title(ext: String, filename: String) -> String:
	if ext == "epub" and EPUB.title:
		return EPUB.title
	return filename.get_basename()

## Writes book metadata and remembers the external subtitle source when present.
static func _save_details(id: String, path: String, meta: Dictionary) -> bool:
	var info := ConfigFile.new()
	for key in meta:
		info.set_value("book", key, meta[key])
	if meta.get("source"):
		Library.subtitle_sources[id] = meta.source
	if info.save("user://" + id + ".cfg") != OK:
		DirAccess.remove_absolute(path)
		return false
	return true
