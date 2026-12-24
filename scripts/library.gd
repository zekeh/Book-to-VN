class_name Library
extends RefCounted

const Index = preload("book_index.gd")
const Home = preload("settings/home.gd")
const PICKER_RATIO := 0.85
const BOOK_COLUMNS := 4 # Title, config, toggle, delete.

static var subtitle_sources: Dictionary[String, String] = {}

var picker := FileDialog.new()
var confirm := ConfirmationDialog.new()
var delete_target := ""
var delete_signature := ""
var delete_ext := ""
var web_callback: JavaScriptObject
var config_picker := FileDialog.new()
var config_target := ""
var merge_config := false
var web_config_callback: JavaScriptObject

## Creates reusable config, deletion, and web-picker state for the library.
func _init() -> void:
	config_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	config_picker.access = FileDialog.ACCESS_FILESYSTEM
	config_picker.use_native_dialog = true
	config_picker.add_filter("*.json", "Book configuration")
	config_picker.file_selected.connect(_config_selected)
	Main.instance.add_child(config_picker)
	Helpers._focus_popup(config_picker)

## Connects book pickers and prepares the initial books-folder location.
func setup_import(on_file: Callable, on_web_file: Callable) -> void:
	Main.instance.add_child(confirm)
	confirm.confirmed.connect(_remove_book)
	Helpers._focus_popup(confirm, confirm.get_cancel_button())
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	picker.add_filter("*.epub,*.srt", "EPUB books and SRT subtitles")
	picker.file_selected.connect(on_file)
	Main.instance.add_child(picker)
	Helpers._focus_popup(picker)
	if not OS.has_feature("web"):
		update_book_folder()
	else:
		web_callback = JavaScriptBridge.create_callback(on_web_file)

## Points the import picker at the configured books folder when it exists.
func update_book_folder() -> void:
	var folder := ProjectSettings.globalize_path(settings.directories.books)
	if DirAccess.dir_exists_absolute(folder):
		picker.current_dir = folder

## Rebuilds the library or first-run home setup page.
func _library() -> void:
	Main.reader._clear()
	globals.passages.clear()
	if OS.has_feature("pc") and settings.home_dir.is_empty():
		Home.build(settings, Main.page)
		return
	var header := Helpers._row(Main.page)
	Helpers._label(header, "Library", Constants.TITLE_FONT_SIZE)
	Helpers._button(header, "Settings", settings._settings.bind(_library))
	var import := Helpers._button(Main.page, "+ Import EPUB / SRT", _pick, true)
	var list := Helpers._list(Main.page)
	var books := Index._book_entries()
	if books.order.is_empty():
		Helpers._label(list, "Import an EPUB or SRT to begin reading.")
		import.grab_focus()
		return
	var grid := GridContainer.new()
	grid.columns = BOOK_COLUMNS
	grid.add_theme_constant_override("h_separation", Constants.ROW_GAP)
	grid.add_theme_constant_override("v_separation", Helpers.LIST_GAP)
	list.add_child(grid)
	for key in books.order:
		_add_book_row(grid, books.entries[key])
	Helpers._focus_first(list)

## Adds one aligned title, config, toggle, and delete row to the library grid.
func _add_book_row(grid: GridContainer, entry: Dictionary) -> void:
	var id: String = entry.id
	var ext: String = entry.ext
	var info: ConfigFile = entry.info
	var title: String = info.get_value("book", "title", id)
	if ext == "srt":
		title = ("[SRT] " if audio_for(id, info).is_empty() else "[SRT + M4B] ") + title
	var open := Helpers._button(grid, title, Main.reader.open_book.bind(id))
	open.clip_text = true
	open.alignment = HORIZONTAL_ALIGNMENT_LEFT
	open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var attached := FileAccess.file_exists(BookConfig.Paths.storage_path(id))
	var config := Helpers._button(grid, "Config" if attached else "Add config", _config_menu.bind(id, attached))
	config.add_theme_font_size_override("font_size", Constants.SMALL_FONT_SIZE)
	if attached:
		var toggle := CheckButton.new()
		toggle.tooltip_text = "Use custom config for " + title
		toggle.accessibility_name = toggle.tooltip_text
		toggle.button_pressed = info.get_value("book", "config_enabled", true)
		toggle.toggled.connect(_toggle_config.bind(id, toggle))
		grid.add_child(toggle)
	else:
		var spacer := Control.new()
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(spacer)
	Helpers._button(grid, "Delete", _ask_delete.bind(id, title, ext, entry.signature))

## Saves whether master and individual JSON are enabled for a book.
static func _toggle_config(enabled: bool, id: String, toggle: CheckButton) -> void:
	var path := "user://" + id + ".cfg"
	var info := ConfigFile.new()
	if info.load(path) == OK:
		info.set_value("book", "config_enabled", enabled)
		if info.save(path) == OK:
			return
	toggle.set_pressed_no_signal(not enabled)
	Helpers._message("Could not save the custom config preference.")

## Offers replace, merge, or remove actions for an attached book config.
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
	Main.instance.add_child(dialog)
	Helpers._focus_popup(dialog, dialog.get_cancel_button())
	dialog.popup_centered()

## Handles the selected merge or remove action and refreshes the library.
func _config_action(action: StringName, dialog: ConfirmationDialog) -> void:
	dialog.hide()
	if action == "merge":
		merge_config = true
		_pick_config()
	elif action == "remove":
		if DirAccess.remove_absolute(BookConfig.Paths.storage_path(config_target)) != OK:
			Helpers._message("Could not remove book config.")
			return
		_library()

## Opens the native JSON picker or installs the browser upload callback.
func _pick_config() -> void:
	if not OS.has_feature("web"):
		var folder := ProjectSettings.globalize_path(settings.directories.books)
		if DirAccess.dir_exists_absolute(folder):
			config_picker.current_dir = folder
		config_picker.popup_centered_ratio(PICKER_RATIO)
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

## Receives an uploaded JSON config with no local media folder.
func _web_config(args: Array) -> void:
	_attach_config(args[0], "")

## Reads a selected JSON file and preserves its folder for relative media.
func _config_selected(path: String) -> void:
	_attach_config(FileAccess.get_file_as_string(path), path.get_base_dir())

## Validates and stores a new or merged individual config layer.
func _attach_config(text: String, folder: String) -> void:
	var path := "user://" + config_target
	var is_srt := FileAccess.file_exists(path + ".srt")
	var parsed := SRT.read_book(path + ".srt") if is_srt else EPUB.new().read_book(path + ".epub")
	if not parsed:
		Helpers._message("Could not read this book.")
		return
	var storage := BookConfig.Paths.storage_path(config_target)
	var info := ConfigFile.new()
	if merge_config and info.load(storage) != OK:
		Helpers._message("Could not load the existing book config.")
		return
	var section := "line_config_%d" % info.get_sections().size()
	info.set_value(section, "json", text)
	info.set_value(section, "folder", folder)
	var checker := BookConfig.new()
	var error := checker.parse_layers(info, (SRT.passages if is_srt else EPUB.passages).size())
	if not error.is_empty():
		Helpers._message(error)
		return
	if info.save(storage) != OK:
		Helpers._message("Could not save book config.")
		return
	_report_problems(checker)
	_library()

## Warns about skipped config items while keeping the valid saved portion.
static func _report_problems(checker: BookConfig) -> void:
	if checker.problems.is_empty():
		return
	for p in checker.problems:
		push_warning("Book config: " + p)
	Helpers._message("Config saved; skipped %d invalid item%s." % [
		checker.problems.size(), "" if checker.problems.size() == 1 else "s"])

## Opens the native or browser EPUB/SRT picker.
func _pick() -> void:
	if not OS.has_feature("web"):
		picker.popup_centered_ratio(PICKER_RATIO)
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
			const MAX_BOOK_BYTES = 32 * 1024 * 1024;
			if (FILE.size > MAX_BOOK_BYTES) return window.bookSelected(FILE.name, null);
			try { window.bookSelected(FILE.name, await FILE.arrayBuffer()); }
			catch { window.bookSelected(FILE.name, null); }
		};
		INPUT.click();
	""")

## Finds the external M4B associated with an imported subtitle book.
static func audio_for(id: String, info: ConfigFile) -> String:
	return SRT.matching_audio(subtitle_sources.get(id, info.get_value("book", "source", "")))

## Confirms deletion of imported copies and saves without touching source files.
func _ask_delete(id: String, title: String, ext: String, signature: String) -> void:
	delete_target = id
	delete_ext = ext
	delete_signature = signature
	confirm.dialog_text = "Delete %s and all its copies and saves?\nThe original files stay untouched." % title
	confirm.ok_button_text = "Delete"
	confirm.popup_centered()

## Removes every imported copy sharing the selected book identity.
func _remove_book() -> void:
	for file in DirAccess.get_files_at("user://"):
		if file.get_extension() != delete_ext:
			continue
		var id := file.get_basename()
		var info := ConfigFile.new()
		if info.load("user://" + id + ".cfg") != OK:
			continue
		if id != delete_target and Index._entry_signature(id, delete_ext, info) != delete_signature:
			continue
		_remove_files(id, delete_ext)
	_library()

## Deletes one imported book and its metadata, config, and cached source reference.
static func _remove_files(id: String, ext: String) -> void:
	var path := "user://" + id
	if DirAccess.remove_absolute(path + "." + ext) != OK:
		Helpers._message("Could not delete the book.")
		return
	subtitle_sources.erase(id)
	for metadata in [path + ".cfg", BookConfig.Paths.storage_path(id)]:
		if FileAccess.file_exists(metadata) and DirAccess.remove_absolute(metadata) != OK:
			Helpers._message("Book removed, but could not delete " + metadata.get_file())
