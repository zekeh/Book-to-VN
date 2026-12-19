extends Control

var backdrop := AnimatedView.new()

func _ready() -> void:
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	settings.background_changed.connect(_set_background)
	_set_background(settings.background)

func _set_background(filename: String) -> void:
	backdrop.set_media("" if filename.is_empty() else settings.directories.backgrounds.path_join(filename))
