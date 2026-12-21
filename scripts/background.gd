extends Control

var backdrop := AnimatedView.new()
var solid := ColorRect.new()

## Creates solid-color and animated background layers and connects preference signals.
func _ready() -> void:
	solid.mouse_filter = MOUSE_FILTER_IGNORE
	solid.color = settings.background_color
	solid.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(solid)
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	settings.background_changed.connect(_set_background)
	settings.background_color_changed.connect(func(color: Color): solid.color = color)
	_set_background(settings.background)

## Updates the animated layer from the configured backgrounds folder.
func _set_background(filename: String) -> void:
	backdrop.set_media("" if filename.is_empty() else settings.directories.backgrounds.path_join(filename))
