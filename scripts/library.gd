class_name Library
extends RefCounted

var helpers: Helpers
var picker := FileDialog.new()
var confirm := ConfirmationDialog.new()
var delete_target := ""
var delete_signature := ""
var delete_ext := ""
var web_callback: JavaScriptObject
var subtitle_sources: Dictionary[String, String] = {}
var config_picker := FileDialog.new()
var config_target := ""
var merge_config := false
var web_config_callback: JavaScriptObject

func _init(controller: Helpers) -> void:
	helpers = controller
	config_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	config_picker.access = FileDialog.ACCESS_FILESYSTEM
	config_picker.use_native_dialog = true
	config_picker.add_filter("*.json", "Book configuration")
	config_picker.file_selected.connect(_config_selected)
	helpers.add_child(config_picker)

func setup_import(on_file: Callable, on_web_file: Callable) -> void:
	helpers.add_child(confirm)
	confirm.confirmed.connect(_remove_book)
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	picker.add_filter("*.epub,*.srt", "EPUB books and SRT subtitles")
	picker.file_selected.connect(on_file)
	helpers.add_child(picker)
	if not OS.has_feature("web"):
		var folder := ProjectSettings.globalize_path(settings.directories.books)
		if DirAccess.dir_exists_absolute(folder):
			picker.current_dir = folder
	else:
		web_callback = JavaScriptBridge.create_callback(on_web_file)

func _library() -> void:
	helpers._clear()
	helpers.reader.passages.clear()
	var header := Helpers._row(helpers.page)
	Helpers._label(header, "Library", 32)
	Helpers._button(header, "Settings", settings._settings.bind(helpers, _library))
	Helpers._button(helpers.page, "+ Import EPUB / SRT", _pick, true)
	var list := Helpers._list(helpers.page)
	var books := _book_entries()
	for key in books.order:
		_add_book_row(list, books.entries[key])
	if not list.get_child_count():
		Helpers._label(list, "Import an EPUB or SRT to begin reading.")

static func _book_entries() -> Dictionary:
	var entries := {}
	var order := PackedStringArray()
	for file in DirAccess.get_files_at("user://"):
		var ext := file.get_extension()
		if ext not in Constants.BOOK_TYPES:
			continue
		var id := file.get_basename()
		var info := ConfigFile.new()
		if info.load("user://" + id + ".cfg") != OK:
			continue
		var signature := _entry_signature(id, ext, info)
		var key := ext + ":" + signature
		var entry := {"id": id, "ext": ext, "info": info, "signature": signature}
		if entries.has(key):
			entries[key] = _preferred_book(entries[key], entry)
		else:
			entries[key] = entry
			order.append(key)
	return {"order": order, "entries": entries}

static func _entry_signature(id: String, ext: String, info: ConfigFile) -> String:
	var signature: String = info.get_value("book", "signature", "")
	if signature.is_empty():
		signature = _content_signature("user://" + id + "." + ext, ext)
		if not signature.is_empty():
			info.set_value("book", "signature", signature)
			info.save("user://" + id + ".cfg")
	return signature if not signature.is_empty() else id

static func _content_signature(path: String, ext: String) -> String:
	if ext == "srt":
		return FileAccess.get_sha256(path)
	var archive := ZIPReader.new()
	if archive.open(path) != OK:
		return FileAccess.get_sha256(path)
	var files := archive.get_files()
	files.sort()
	var hash_ctx := HashingContext.new()
	hash_ctx.start(HashingContext.HASH_SHA256)
	for file in files:
		# Reader metadata such as calibre_bookmarks.txt changes without changing
		# the book's contents.
		if file.to_upper().begins_with("META-INF/"):
			continue
		var data := archive.read_file(file)
		hash_ctx.update(file.to_utf8_buffer())
		hash_ctx.update(str(data.size()).to_utf8_buffer())
		if not data.is_empty():
			hash_ctx.update(data)
	archive.close()
	return hash_ctx.finish().hex_encode()

static func _book_score(entry: Dictionary) -> int:
	var info: ConfigFile = entry.info
	var score := 0
	if info.has_section("saves") and info.get_section_keys("saves").size() > 0:
		score += 8
	if info.has_section("images") and info.get_section_keys("images").size() > 0:
		score += 2
	if FileAccess.file_exists(BookConfig.storage_path(entry.id)):
		score += 4
	if info.has_section_key("book", "source"):
		score += 1
	return score

static func _preferred_book(current: Dictionary, candidate: Dictionary) -> Dictionary:
	var current_score := _book_score(current)
	var candidate_score := _book_score(candidate)
	if candidate_score != current_score:
		return candidate if candidate_score > current_score else current
	var current_time := int(FileAccess.get_modified_time("user://" + current.id + "." + current.ext))
	var candidate_time := int(FileAccess.get_modified_time("user://" + candidate.id + "." + candidate.ext))
	if candidate_time != current_time:
		return candidate if candidate_time < current_time else current
	return candidate if candidate.id < current.id else current

func _add_book_row(list: VBoxContainer, entry: Dictionary) -> void:
	var id: String = entry.id
	var ext: String = entry.ext
	var info: ConfigFile = entry.info
	var row := Helpers._row(list)
	var title: String = info.get_value("book", "title", id)
	if ext == "srt":
		title = ("[SRT] " if audio_for(id, info).is_empty() else "[SRT + M4B] ") + title
	var open := Helpers._button(row, title, helpers.reader.open_book.bind(id))
	open.clip_text = true
	open.alignment = HORIZONTAL_ALIGNMENT_LEFT
	open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var attached := FileAccess.file_exists(BookConfig.storage_path(id))
	var config := Helpers._button(row, "Config" if attached else "Add config", _config_menu.bind(id, attached))
	config.add_theme_font_size_override("font_size", 17)
	if attached:
		var toggle := CheckButton.new()
		toggle.tooltip_text = "Use custom config for " + title
		toggle.accessibility_name = toggle.tooltip_text
		toggle.button_pressed = info.get_value("book", "config_enabled", true)
		toggle.toggled.connect(_toggle_config.bind(id, toggle))
		row.add_child(toggle)
	Helpers._button(row, "Delete", _ask_delete.bind(id, title, ext, entry.signature))

static func _toggle_config(enabled: bool, id: String, toggle: CheckButton) -> void:
	var path := "user://" + id + ".cfg"
	var info := ConfigFile.new()
	if info.load(path) == OK:
		info.set_value("book", "config_enabled", enabled)
		if info.save(path) == OK:
			return
	toggle.set_pressed_no_signal(not enabled)
	Helpers._message("Could not save the custom config preference.")

func _config_menu(id: String, attached: bool) -> void:
	config_target = id
	merge_config = false
	if not attached:
		_pick_config()
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "Book config"
	dialog.dialog_text = "Merge adds another JSON file.\nOnly nonempty fields override existing values."
	dialog.ok_button_text = "Replace"
	dialog.add_button("Remove", true, "remove")
	dialog.add_button("Merge", false, "merge")
	dialog.confirmed.connect(_pick_config)
	dialog.custom_action.connect(_config_action.bind(dialog))
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free()
	)
	helpers.add_child(dialog)
	dialog.popup_centered()

func _config_action(action: StringName, dialog: ConfirmationDialog) -> void:
	dialog.hide()
	if action == "merge":
		merge_config = true
		_pick_config()
	elif action == "remove":
		if DirAccess.remove_absolute(BookConfig.storage_path(config_target)) != OK:
			Helpers._message("Could not remove book config.")
			return
		_library()

func _pick_config() -> void:
	if not OS.has_feature("web"):
		var folder := ProjectSettings.globalize_path(settings.directories.books)
		if DirAccess.dir_exists_absolute(folder):
			config_picker.current_dir = folder
		config_picker.popup_centered_ratio(0.85)
		return
	web_config_callback = JavaScriptBridge.create_callback(_web_config)
	var window := JavaScriptBridge.get_interface("window")
	window.bookConfigSelected = web_config_callback
	JavaScriptBridge.eval("""
		(() => {
			const PICKER = document.createElement('input');
			PICKER.type = 'file';
			PICKER.accept = '.json';
			PICKER.onchange = async () => {
				if (PICKER.files.length) window.bookConfigSelected(await PICKER.files[0].text());
			};
			PICKER.click();
		})();
	""")

func _web_config(args: Array) -> void:
	_attach_config(args[0], "")

func _config_selected(path: String) -> void:
	_attach_config(FileAccess.get_file_as_string(path), path.get_base_dir())

func _attach_config(text: String, folder: String) -> void:
	var path := "user://" + config_target
	var srt := FileAccess.file_exists(path + ".srt")
	var book: Variant = SRT.new() if srt else EPUB.new()
	if not book.read_book(path + (".srt" if srt else ".epub")):
		Helpers._message("Could not read this book.")
		return
	var storage := BookConfig.storage_path(config_target)
	var info := ConfigFile.new()
	if merge_config and info.load(storage) != OK:
		Helpers._message("Could not load the existing book config.")
		return
	var section := "line_config_%d" % info.get_sections().size()
	info.set_value(section, "json", text)
	info.set_value(section, "folder", folder)
	var checker := BookConfig.new()
	var error := checker.parse_layers(info, book.passages.size())
	if not error.is_empty():
		Helpers._message(error)
		return
	if info.save(storage) != OK:
		Helpers._message("Could not save book config.")
		return
	_report_problems(checker)
	_library()

static func _report_problems(checker: BookConfig) -> void:
	if checker.problems.is_empty():
		return
	for p in checker.problems:
		push_warning("Book config: " + p)
	Helpers._message("Config saved; skipped %d invalid item%s." % [
		checker.problems.size(), "" if checker.problems.size() == 1 else "s"])

func _pick() -> void:
	if not OS.has_feature("web"):
		picker.popup_centered_ratio(0.85)
		return
	var window := JavaScriptBridge.get_interface("window")
	window.bookSelected = web_callback
	JavaScriptBridge.eval("""
		const INPUT = document.createElement('input');
		INPUT.type = 'file';
		INPUT.accept = '.epub,.srt,application/epub+zip,application/x-subrip';
		INPUT.onchange = async () => {
			const FILE = INPUT.files[0];
			if (!FILE) return;
			if (FILE.size > 33554432) return window.bookSelected(FILE.name, null);
			try { window.bookSelected(FILE.name, await FILE.arrayBuffer()); }
			catch { window.bookSelected(FILE.name, null); }
		};
		INPUT.click();
	""")

func audio_for(id: String, info: ConfigFile) -> String:
	return SRT.matching_audio(subtitle_sources.get(id, info.get_value("book", "source", "")))

static func _find_duplicate(id: String, ext: String, signature: String) -> String:
	if signature.is_empty():
		return ""
	var best := {}
	for file in DirAccess.get_files_at("user://"):
		var entry := _matching_entry(file, id, ext, signature)
		if not entry.is_empty() and (best.is_empty() or _preferred_book(best, entry) == entry):
			best = entry
	return best.id if not best.is_empty() else ""

static func _matching_entry(file: String, id: String, ext: String, signature: String) -> Dictionary:
	if file.get_extension() != ext:
		return {}
	var other := file.get_basename()
	if other == id:
		return {}
	var info := ConfigFile.new()
	if info.load("user://" + other + ".cfg") != OK:
		return {}
	if _entry_signature(other, ext, info) != signature:
		return {}
	return {"id": other, "ext": ext, "info": info}

func _ask_delete(id: String, title: String, ext: String, signature: String) -> void:
	delete_target = id
	delete_ext = ext
	delete_signature = signature
	confirm.dialog_text = "Delete %s and all its copies and saves?\nThe original files stay untouched." % title
	confirm.ok_button_text = "Delete"
	confirm.popup_centered()

func _remove_book() -> void:
	for file in DirAccess.get_files_at("user://"):
		if file.get_extension() != delete_ext:
			continue
		var id := file.get_basename()
		var info := ConfigFile.new()
		if info.load("user://" + id + ".cfg") != OK:
			continue
		if id != delete_target and _entry_signature(id, delete_ext, info) != delete_signature:
			continue
		_remove_files(id)
	_library()

func _remove_files(id: String) -> void:
	var path := "user://" + id
	if DirAccess.remove_absolute(path + "." + delete_ext) != OK:
		Helpers._message("Could not delete the book.")
		return
	for metadata in [path + ".cfg", BookConfig.storage_path(id)]:
		if FileAccess.file_exists(metadata) and DirAccess.remove_absolute(metadata) != OK:
			Helpers._message("Book removed, but could not delete " + metadata.get_file())
