extends VBoxContainer

const FOLDERS := ["books", "fonts", "music", "backgrounds"]

var key: String
var picker := FileDialog.new()
var path_label: Label
var reset: Button

## Builds the desktop folder preferences tab and home-folder summary.
static func build(options: Settings, list: VBoxContainer) -> void:
	if not options.home_dir.is_empty():
		Helpers._label(list, "Home: " + options.home_dir, Constants.HINT_FONT_SIZE)
	Helpers._label(list, "Changes apply immediately for this user. Reset uses the home folder defaults.",
		Constants.HINT_FONT_SIZE)
	for folder in FOLDERS:
		var field := new()
		list.add_child(field)
		field._setup(folder, options)
	Helpers._label(list, "New books are imported automatically. Changing folders keeps existing books and saves.",
		Constants.HINT_FONT_SIZE)

## Creates Browse, Reset, and current-path controls for one media folder.
func _setup(folder: String, options: Settings) -> void:
	key = folder
	var row := Helpers._row(self)
	Helpers._label(row, key.capitalize())
	picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	picker.title = "Choose " + key + " folder"
	add_child(picker)
	Helpers._focus_popup(picker)
	var browse := Helpers._button(row, "Browse", picker.popup_centered_ratio)
	browse.add_theme_font_size_override("font_size", Constants.BUTTON_FONT_SIZE)
	reset = Helpers._button(row, "Reset", _set_folder.bind("", options))
	reset.add_theme_font_size_override("font_size", Constants.BUTTON_FONT_SIZE)
	path_label = Helpers._label(self, "", Constants.HINT_FONT_SIZE)
	path_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	picker.dir_selected.connect(_set_folder.bind(options))
	_update_row(options)

## Persists or resets a folder choice, then refreshes assets and imports.
func _set_folder(path: String, options: Settings) -> void:
	if path.is_empty():
		options.preferences.erase_section_key("directories", key)
	elif DirAccess.dir_exists_absolute(path):
		options.preferences.set_value("directories", key, path)
	else:
		Helpers._message("Folder not found: " + path)
		return
	Settings.Preferences.refresh_folders(options)
	options._save_preferences()
	_update_row(options)

## Refreshes the displayed path, reset availability, and picker location.
func _update_row(options: Settings) -> void:
	var path := ProjectSettings.globalize_path(options.directories[key])
	path_label.text = path
	reset.disabled = not options.preferences.has_section_key("directories", key)
	if DirAccess.dir_exists_absolute(path):
		picker.current_dir = path
