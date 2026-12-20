extends VBoxContainer

const INTRO := "BookToVN needs a home folder for editable defaults and media."
const DETAILS := "The folder will contain defaults.ini and books, fonts, music and backgrounds folders. " \
	+ "The sky backgrounds are copied there; the other media folders start empty."
const DEFAULT_FOLDER := "BookToVN"

var picker := FileDialog.new()
var path := LineEdit.new()
var error := Label.new()

static func build(options: Settings, parent: Control) -> void:
	var field := new()
	parent.add_child(field)
	field._setup(options)

func _setup(options: Settings) -> void:
	add_theme_constant_override("separation", Helpers.LIST_GAP)
	var heading := Helpers._label(self, "Choose a home folder", Constants.TITLE_FONT_SIZE)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Helpers._label(self, INTRO)
	var details := Helpers._label(self, DETAILS, Constants.HINT_FONT_SIZE)
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var row := Helpers._row(self)
	path.text = _default_home()
	path.size_flags_horizontal = SIZE_EXPAND_FILL
	path.text_submitted.connect(func(_value: String): _choose(options))
	row.add_child(path)
	picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	picker.title = "Choose BookToVN home folder"
	picker.dir_selected.connect(func(dir: String): path.text = dir)
	add_child(picker)
	Helpers._button(row, "Browse", picker.popup_centered_ratio)
	Helpers._button(self, "Use this folder", func(): _choose(options), true)
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error.add_theme_color_override("font_color", Color("ff9b8e"))
	add_child(error)

static func _default_home() -> String:
	var documents := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if documents.is_empty():
		documents = ProjectSettings.globalize_path("user://").trim_suffix("/")
	return documents.path_join(DEFAULT_FOLDER)

func _choose(options: Settings) -> void:
	var home := path.text.strip_edges()
	if home.is_empty():
		home = _default_home()
	if home.contains('"'):
		error.text = "Choose a folder without quotation marks."
		return
	if not home.is_absolute_path():
		error.text = "Choose an absolute folder path."
		return
	if not DirAccess.dir_exists_absolute(home) and DirAccess.make_dir_recursive_absolute(home) != OK:
		error.text = "Could not create this folder."
		return
	home = home.replace("\\", "/").simplify_path()
	if not _prepare_home(home):
		error.text = "Could not create the BookToVN files in this folder."
		return
	options.home_dir = home
	options.preferences.set_value("setup", "home", home)
	Settings.Preferences.refresh_folders(options)
	options._save_preferences()
	Main.library._library()

static func _prepare_home(home: String) -> bool:
	for key in Constants.DEFAULT_DIRS:
		if DirAccess.make_dir_recursive_absolute(home.path_join(key)) != OK:
			return false
	return _copy_backgrounds(home) and _write_defaults(home)

static func _copy_backgrounds(home: String) -> bool:
	var target_dir := home.path_join("backgrounds")
	for file in DirAccess.get_files_at("res://backgrounds"):
		if file.get_extension().to_lower() not in Constants.IMAGE_TYPES:
			continue
		var target := target_dir.path_join(file)
		if FileAccess.file_exists(target):
			continue
		var source := "res://backgrounds".path_join(file)
		if DirAccess.copy_absolute(source, target) == OK:
			continue
		var texture := load(source) as Texture2D
		if not texture or texture.get_image().save_png(target) != OK:
			return false
	return true

static func _write_defaults(home: String) -> bool:
	var target := home.path_join("defaults.ini")
	if FileAccess.file_exists(target):
		return true
	var text := FileAccess.get_file_as_string("res://defaults.ini")
	for key in Constants.DEFAULT_DIRS:
		text = text.replace(key + '="res://' + key + '/"', key + '="' + home.path_join(key) + '"')
	var file := FileAccess.open(target, FileAccess.WRITE)
	if not file:
		return false
	file.store_string(text)
	return true
