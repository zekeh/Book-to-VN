extends Constants

static func build(options: Settings, list: VBoxContainer, helpers: Helpers) -> void:
	Helpers._label(list, "Reading style")
	var style := Helpers._picker(list)
	style.add_item("ADV - Dialogue box")
	style.add_item("NVL - Full page")
	style.select(1 if options.nvl_mode else 0)
	var adv_toggle := Helpers._check_row(list, "Add to fit", options.adv_fill, func(enabled: bool):
		options.adv_fill = enabled
		options._save_preferences(helpers)
	)
	var adv_row := adv_toggle.get_parent() as HBoxContainer
	adv_row.visible = not options.nvl_mode
	var nvl_options := VBoxContainer.new()
	list.add_child(nvl_options)
	nvl_options.visible = options.nvl_mode
	var step_row := Helpers._row(nvl_options)
	Helpers._label(step_row, "Passages per click")
	var steps := Helpers._picker(step_row, 170)
	steps.add_item("Fill page")
	for count in NVL_STEPS:
		steps.add_item(str(count))
	steps.select(0 if options.nvl_fill else NVL_STEPS.find(options.nvl_step) + 1)
	steps.item_selected.connect(func(index: int):
		options.nvl_fill = index == 0
		if not options.nvl_fill:
			options.nvl_step = NVL_STEPS[index - 1]
		options._save_preferences(helpers)
	)
	var vertical_allowed := func() -> bool:
		return options.force_vertical or helpers.reader.vertical_supported or not helpers.reader.reading
	var vertical_ok := func() -> bool:
		return options.vertical_text and vertical_allowed.call()
	var vertical_row := Helpers._row(nvl_options)
	Helpers._label(vertical_row, "Vertical text (right to left)")
	var vertical_toggle := CheckButton.new()
	vertical_toggle.custom_minimum_size.y = 46
	vertical_toggle.button_pressed = options.vertical_text
	vertical_toggle.disabled = not vertical_allowed.call()
	vertical_row.add_child(vertical_toggle)
	var force_row := Helpers._row(nvl_options)
	Helpers._label(force_row, "Force vertical")
	var force_toggle := CheckButton.new()
	force_toggle.custom_minimum_size.y = 46
	force_toggle.button_pressed = options.force_vertical
	force_row.add_child(force_toggle)
	var spacing_row := Helpers._row(list)
	var update_spacing := func():
		spacing_row.visible = not (options.nvl_mode and vertical_ok.call())
	update_spacing.call()
	vertical_toggle.toggled.connect(func(enabled: bool):
		options.vertical_text = enabled
		update_spacing.call()
		options._save_preferences(helpers)
	)
	force_toggle.toggled.connect(func(enabled: bool):
		options.force_vertical = enabled
		vertical_toggle.disabled = not vertical_allowed.call()
		update_spacing.call()
		options._save_preferences(helpers)
	)
	style.item_selected.connect(func(index: int):
		options.nvl_mode = index == 1
		adv_row.visible = not options.nvl_mode
		nvl_options.visible = options.nvl_mode
		update_spacing.call()
		options._save_preferences(helpers)
	)

	Helpers._label(spacing_row, "Passage spacing")
	var spacing := Helpers._picker(spacing_row, 130)
	spacing.add_item("Space")
	spacing.add_item("New line")
	spacing.select(1 if options.passage_spacing == "newline" else 0)
	spacing.item_selected.connect(func(index: int):
		options.passage_spacing = "newline" if index == 1 else "space"
		options._save_preferences(helpers)
	)
	_reader_toggles(options, list, helpers)

static func build_autoplay(options: Settings, list: VBoxContainer, helpers: Helpers) -> void:
	Helpers._check_row(list, "Autoplay", options.autoplay, func(enabled: bool):
		options.autoplay = enabled
		options._save_preferences(helpers)
	)
	Helpers._label(list, "Characters per hour")
	var speed := SpinBox.new()
	speed.min_value = 1
	speed.max_value = MAX_READING_SPEED
	speed.custom_arrow_step = 1000
	speed.value = options.characters_per_hour
	speed.custom_minimum_size.y = 46
	speed.value_changed.connect(func(value: float):
		options.characters_per_hour = int(value)
		options._save_preferences(helpers)
	)
	list.add_child(speed)

static func build_images(options: Settings, list: VBoxContainer, helpers: Helpers) -> void:
	Helpers._check_row(list, "Show images on separate pages", options.separate_images, func(enabled: bool):
		options.separate_images = enabled
		options._save_preferences(helpers)
	)
	Helpers._check_row(list, "Blur images until clicked", options.blur_images, func(enabled: bool):
		options.blur_images = enabled
		options._save_preferences(helpers)
	)

static func _reader_toggles(options: Settings, list: VBoxContainer, helpers: Helpers) -> void:
	Helpers._check_row(list, "Show book progress", options.show_progress, func(enabled: bool):
		options.show_progress = enabled
		options._save_preferences(helpers)
	)
	Helpers._check_row(list, "Furigana", options.show_furigana, func(enabled: bool):
		options.show_furigana = enabled
		options._save_preferences(helpers)
		if helpers.reader.reading:
			helpers.reader._show_text(true)
	)
	Helpers._check_row(list, "Copy text to clipboard", options.auto_copy, func(enabled: bool):
		options.auto_copy = enabled
		options._save_preferences(helpers)
	)
