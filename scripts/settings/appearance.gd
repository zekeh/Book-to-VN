extends Constants

static var _font_names: Dictionary[String, String] = {}

static func _font_name(path: String) -> String:
	if _font_names.has(path):
		return _font_names[path]
	var font := Settings.load_font_file(path)
	var label := font.get_font_name().strip_edges() if font else ""
	if label.is_empty():
		label = " ".join(path.get_file().get_basename().replace("-", " ").replace("_", " ").split(" ", false))
	else:
		var style := font.get_font_style_name().strip_edges()
		if style.to_lower() not in ["", "regular", "normal"] and not label.to_lower().ends_with(" " + style.to_lower()):
			label += " " + style
	_font_names[path] = label
	return label

static func build(options: Settings, list: VBoxContainer, helpers: Helpers) -> void:
	Helpers._label(list, "Reader font")
	var picker := Helpers._picker(list)
	picker.add_item("%s (engine default)" % ThemeDB.fallback_font.get_font_name())
	var paths := Array(options.fonts)
	var folder := String(options.directories.fonts).trim_suffix("/")
	paths.sort_custom(func(a: String, b: String) -> bool:
		var local := a.get_base_dir() == folder
		var other_local := b.get_base_dir() == folder
		if local != other_local:
			return local
		return _font_name(a).naturalnocasecmp_to(_font_name(b)) < 0
	)
	for path in paths:
		picker.add_item(_font_name(path))
		picker.get_popup().set_item_tooltip(picker.item_count - 1, path.get_file())
	picker.select(paths.find(options.font_path) + 1)

	var row := Helpers._row(list)
	var size_label := Helpers._label(row, "Font size: %d px" % options.font_size)

	var colors := Helpers._row(list)
	Helpers._label(colors, "Font color")
	var swatch := ColorPickerButton.new()
	swatch.edit_alpha = false
	swatch.color = options.font_color
	swatch.custom_minimum_size = Vector2(76, 46)
	colors.add_child(swatch)

	var textbox_row := Helpers._row(list)
	Helpers._label(textbox_row, "Textbox color")
	var textbox_picker := ColorPickerButton.new()
	textbox_picker.edit_alpha = true
	textbox_picker.color = options.textbox_style.bg_color
	textbox_picker.custom_minimum_size = Vector2(76, 46)
	textbox_picker.color_changed.connect(options._set_textbox_color)
	textbox_picker.popup_closed.connect(options._save_preferences.bind(helpers))
	textbox_row.add_child(textbox_picker)
	Helpers._button(textbox_row, "Reset", func():
		textbox_picker.color = options.defaults.textbox_color
		options._set_textbox_color(options.defaults.textbox_color)
		options._save_preferences(helpers)
	)

	Helpers._label(list, "Preview")
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", options.textbox_style)
	list.add_child(panel)
	var preview := Helpers._label(panel, FONT_PREVIEW)
	options.apply_font(preview)

	picker.item_selected.connect(func(index: int):
		options._select_font("" if index == 0 else paths[index - 1])
		picker.select(paths.find(options.font_path) + 1)
		options.apply_font(preview)
		options._save_preferences(helpers)
	)
	for delta in [-2, 2]:
		var button := Helpers._button(row, "A-" if delta < 0 else "A+", func():
			options.font_size = clampi(options.font_size + delta, MIN_SIZE, MAX_SIZE)
			size_label.text = "Font size: %d px" % options.font_size
			options.apply_font(preview)
			options._save_preferences(helpers)
		)
		button.custom_minimum_size.x = 52
	swatch.color_changed.connect(func(color: Color):
		options._set_font_color(color)
		options.apply_font(preview)
	)
	swatch.popup_closed.connect(options._save_preferences.bind(helpers))
	Helpers._button(colors, "Reset", func():
		options._set_font_color(options.defaults.color)
		swatch.color = options.font_color
		options.apply_font(preview)
		options._save_preferences(helpers)
	)
