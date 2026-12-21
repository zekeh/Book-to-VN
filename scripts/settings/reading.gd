extends Constants

const STEP_PICKER_WIDTH := 170
const SPACING_PICKER_WIDTH := 130
const SPEED_STEP := 1000

## Builds reading style, NVL grouping, vertical text, spacing, and reader toggles.
static func build(options: Settings, list: VBoxContainer) -> void:
	var parts := _reading_style(options, list)
	var style: OptionButton = parts[0]
	var adv_row: HBoxContainer = parts[1]
	var nvl_options := VBoxContainer.new()
	list.add_child(nvl_options)
	nvl_options.visible = options.nvl_mode
	_steps_row(options, nvl_options)
	var spacing_row := _passage_spacing(options, list)
	var update_spacing := _vertical_rows(options, nvl_options, spacing_row)
	style.item_selected.connect(func(index: int):
		options.nvl_mode = index == 1
		adv_row.visible = not options.nvl_mode
		nvl_options.visible = options.nvl_mode
		update_spacing.call()
		options._save_preferences()
	)
	_reader_toggles(options, list)

## Creates ADV/NVL selection and the ADV add-to-fit control.
static func _reading_style(options: Settings, list: VBoxContainer) -> Array:
	Helpers._label(list, "Reading style")
	var style := Helpers._picker(list)
	style.add_item("ADV - Dialogue box")
	style.add_item("NVL - Full page")
	style.select(1 if options.nvl_mode else 0)
	var adv_toggle := Helpers._check_row(list, "Add to fit", options.adv_fill, func(enabled: bool):
		options.adv_fill = enabled
		options._save_preferences()
	)
	var adv_row := adv_toggle.get_parent() as HBoxContainer
	adv_row.visible = not options.nvl_mode
	return [style, adv_row]

## Creates fill-page or fixed passages-per-click selection.
static func _steps_row(options: Settings, parent: Control) -> void:
	var step_row := Helpers._row(parent)
	Helpers._label(step_row, "Passages per click")
	var steps := Helpers._picker(step_row, STEP_PICKER_WIDTH)
	steps.add_item("Fill page")
	for count in NVL_STEPS:
		steps.add_item(str(count))
	steps.select(0 if options.nvl_fill else NVL_STEPS.find(options.nvl_step) + 1)
	steps.item_selected.connect(func(index: int):
		options.nvl_fill = index == 0
		if not options.nvl_fill:
			options.nvl_step = NVL_STEPS[index - 1]
		options._save_preferences()
	)

## Creates vertical and force-vertical controls and returns their spacing updater.
static func _vertical_rows(options: Settings, parent: Control, spacing_row: HBoxContainer,
		) -> Callable:
	var vertical_allowed := func() -> bool:
		return options.force_vertical or Reader.vertical_supported or not globals.reading
	var vertical_ok := func() -> bool:
		return options.vertical_text and vertical_allowed.call()
	var vertical_toggle := Helpers._check_row(parent, "Vertical text (right to left)",
			options.vertical_text, func(_enabled: bool): pass)
	vertical_toggle.disabled = not vertical_allowed.call()
	var force_toggle := Helpers._check_row(parent, "Force vertical",
			options.force_vertical, func(_enabled: bool): pass)
	var update_spacing := func():
		spacing_row.visible = not (options.nvl_mode and vertical_ok.call())
	update_spacing.call()
	vertical_toggle.toggled.connect(func(enabled: bool):
		options.vertical_text = enabled
		update_spacing.call()
		options._save_preferences()
	)
	force_toggle.toggled.connect(func(enabled: bool):
		options.force_vertical = enabled
		vertical_toggle.disabled = not vertical_allowed.call()
		update_spacing.call()
		options._save_preferences()
	)
	return update_spacing

## Creates horizontal passage-separator selection.
static func _passage_spacing(options: Settings, list: VBoxContainer) -> HBoxContainer:
	var spacing_row := Helpers._row(list)
	Helpers._label(spacing_row, "Passage spacing")
	var spacing := Helpers._picker(spacing_row, SPACING_PICKER_WIDTH)
	spacing.add_item("Space")
	spacing.add_item("New line")
	spacing.select(1 if options.passage_spacing == "newline" else 0)
	spacing.item_selected.connect(func(index: int):
		options.passage_spacing = "newline" if index == 1 else "space"
		options._save_preferences()
	)
	return spacing_row

## Builds autoplay enablement and characters-per-hour controls.
static func build_autoplay(options: Settings, list: VBoxContainer) -> void:
	Helpers._check_row(list, "Autoplay", options.autoplay, func(enabled: bool):
		options.autoplay = enabled
		options._save_preferences()
	)
	Helpers._label(list, "Characters per hour")
	var speed := SpinBox.new()
	speed.min_value = 1
	speed.max_value = MAX_READING_SPEED
	speed.custom_arrow_step = SPEED_STEP
	speed.value = options.characters_per_hour
	speed.custom_minimum_size.y = Constants.MIN_Y_SIZE
	speed.value_changed.connect(func(value: float):
		options.characters_per_hour = int(value)
		options._save_preferences()
	)
	list.add_child(speed)

## Builds separate-page and spoiler-blur image preferences.
static func build_images(options: Settings, list: VBoxContainer) -> void:
	Helpers._check_row(list, "Show images on separate pages", options.separate_images, func(enabled: bool):
		options.separate_images = enabled
		options._save_preferences()
	)
	Helpers._check_row(list, "Blur images until clicked", options.blur_images, func(enabled: bool):
		options.blur_images = enabled
		options._save_preferences()
	)

## Builds progress, furigana, and clipboard toggles.
static func _reader_toggles(options: Settings, list: VBoxContainer) -> void:
	Helpers._check_row(list, "Show book progress", options.show_progress, func(enabled: bool):
		options.show_progress = enabled
		options._save_preferences()
	)
	Helpers._check_row(list, "Show Furigana", options.show_furigana, func(enabled: bool):
		options.show_furigana = enabled
		options._save_preferences()
		if globals.reading:
			Main.reader._show_text(true)
	)
	Helpers._check_row(list, "Copy text to clipboard", options.auto_copy, func(enabled: bool):
		options.auto_copy = enabled
		options._save_preferences()
	)
