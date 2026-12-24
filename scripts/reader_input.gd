extends RefCounted

const TAP_SLOP := 10
const BACK_TAP_FRACTION := Constants.BACK_TAP_FRACTION
const AXIS_ENTER := 0.65
const AXIS_RELEASE := 0.3
const SCROLL_DEADZONE := 0.25
const SCROLL_SPEED := 800.0

var reader: Reader
var tap_start := Vector2.ZERO
var axis_directions := {}

## Stores the reader controlled by this input handler.
func _init(controller: Reader) -> void:
	reader = controller

## Turns in the appropriate direction for horizontal or vertical reading.
func _turn_from_side(moved_right: bool) -> void:
	var vertical_reading := Reader.View.vertical_active()
	reader._turn(-1 if moved_right == vertical_reading else 1)

## Routes input while a book is active and no modal dialog is open.
func handle(event: InputEvent) -> void:
	if not globals.reading or Helpers._dialog_open():
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_preview_click(event)
	elif event is InputEventKey and reader.view.illustration.overlay:
		_preview_key(event)
	elif event is InputEventKey and event.pressed:
		_key_input(event)
	elif event is InputEventJoypadButton and reader.view.illustration.overlay:
		_preview_pad(event)
	elif event is InputEventJoypadButton and event.pressed:
		_pad_input(event)
	elif event is InputEventJoypadMotion:
		_axis_input(event)

## Consumes keys while an enlarged illustration is open, including Escape.
func _preview_key(event: InputEventKey) -> void:
	reader.get_viewport().set_input_as_handled()
	if event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		reader.view.illustration.close_image()

## Consumes controller input while an enlarged illustration is open.
func _preview_pad(event: InputEventJoypadButton) -> void:
	reader.get_viewport().set_input_as_handled()
	if event.pressed and event.button_index in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_RIGHT_STICK]:
		reader.view.illustration.close_image()

## Consumes clicks that close background-only or enlarged-image mode.
func _preview_click(event: InputEventMouseButton) -> void:
	if not reader.background_only and not reader.view.illustration.overlay:
		return
	reader.get_viewport().set_input_as_handled()
	if event.pressed or event.canceled:
		return
	if reader.background_only:
		reader.toggle_background()
	else:
		reader.view.illustration.close_image()

## Maps a keyboard event to a configured reader shortcut.
func _key_input(event: InputEventKey) -> void:
	if event.is_command_or_control_pressed() or event.alt_pressed or event.meta_pressed:
		return
	var code: Key = KEY_ENTER if event.keycode == KEY_KP_ENTER else event.keycode
	var action: Variant = settings.shortcuts.find_key(code)
	if action == null:
		return
	_perform_action(action, event.echo)

## Scrolls reader text continuously with the right stick when a page overflows.
func _poll_scroll(delta: float) -> void:
	if not globals.reading or Helpers._dialog_open() or reader.background_only or reader.chapter_intro \
			or reader.view.illustration.overlay or not is_instance_valid(reader.scroll):
		return
	var vertical := Reader.View.vertical_active()
	var axis: JoyAxis = JOY_AXIS_RIGHT_X if vertical else JOY_AXIS_RIGHT_Y
	var value := _strongest_axis(axis)
	if absf(value) < SCROLL_DEADZONE:
		return
	var amount := roundi(value * SCROLL_SPEED * delta)
	if vertical:
		reader.scroll.scroll_horizontal += amount
	else:
		reader.scroll.scroll_vertical += amount

## Returns the strongest position for one axis across connected controllers.
func _strongest_axis(axis: JoyAxis) -> float:
	var strongest := 0.0
	for device in Input.get_connected_joypads():
		var value := Input.get_joy_axis(device, axis)
		if absf(value) > absf(strongest):
			strongest = value
	return strongest

## Maps a controller button to a configurable reader shortcut or image interaction.
func _pad_input(event: InputEventJoypadButton) -> void:
	var action: Variant = settings.pad_shortcuts.find_key(event.button_index)
	if action != null:
		_perform_action(action)
	elif event.button_index == JOY_BUTTON_RIGHT_STICK and _illustration_action():
		reader.get_viewport().set_input_as_handled()

## Converts left-stick and trigger edges into page turns without repeated input.
func _axis_input(event: InputEventJoypadMotion) -> void:
	if event.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		return
	reader.get_viewport().set_input_as_handled()
	if reader.view.illustration.overlay:
		return
	var direction := _axis_edge(event)
	if direction == 0:
		return
	match event.axis:
		JOY_AXIS_LEFT_X:
			_perform_action("right" if direction > 0 else "left")
		JOY_AXIS_TRIGGER_LEFT:
			if direction > 0:
				_perform_action("back")
		JOY_AXIS_TRIGGER_RIGHT:
			if direction > 0:
				_perform_action("next")

## Returns a new axis direction once, requiring release before another activation.
func _axis_edge(event: InputEventJoypadMotion) -> int:
	var key := "%d:%d" % [event.device, event.axis]
	var previous: int = axis_directions.get(key, 0)
	var direction := previous
	if event.axis_value >= AXIS_ENTER:
		direction = 1
	elif event.axis_value <= -AXIS_ENTER:
		direction = -1
	elif absf(event.axis_value) <= AXIS_RELEASE:
		direction = 0
	axis_directions[key] = direction
	return direction if direction != previous else 0

## Executes a shortcut after consuming temporary modes and repeated input.
func _perform_action(action: String, repeated := false) -> void:
	# Consume shortcuts before focused buttons can also handle them.
	reader.get_viewport().set_input_as_handled()
	if repeated:
		return
	if reader.background_only:
		reader.toggle_background()
		return
	if reader.chapter_intro and action != "library":
		reader._finish_intro()
		return
	_shortcut(action)

## Reveals, enlarges, or closes the current illustration with the right stick.
func _illustration_action() -> bool:
	var illustration := reader.view.illustration
	if not is_instance_valid(illustration):
		return false
	if illustration.overlay:
		illustration.close_image()
		return true
	if not illustration.visible or not is_instance_valid(illustration.image_button):
		return false
	illustration.image_button.pressed.emit()
	return true

## Executes one configured navigation, playback, or menu action.
func _shortcut(action: String) -> void:
	match action:
		"left", "right":
			_turn_from_side(action == "right")
		"next", "next_alt":
			reader._turn(1)
		"back":
			reader._turn(-1)
		"hide":
			reader.toggle_background()
		"auto":
			reader.playback.auto_button.button_pressed = not reader.playback.auto_button.button_pressed
			reader.playback._toggle_autoplay()
		"voice":
			if reader.playback.has_voice():
				reader.playback._toggle_voice()
		"replay":
			if reader.playback._line_voiced():
				reader.playback._play_voice()
		"chapters":
			if not globals.chapter_titles.is_empty():
				ReaderHelper.show_chapters(reader)
		"saves":
			ReaderHelper.show_slots(reader)
		"settings":
			settings._settings(reader._resume_book)
		"library":
			Main.library._library()

## Tracks tap distance and turns pages without treating drags as taps.
func _tap(event: InputEvent, source: Control, forward_only := false) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var point: Vector2 = source.get_global_transform() * event.position
		if event.pressed:
			tap_start = point
		elif not event.canceled and tap_start.distance_to(point) < TAP_SLOP:
			if forward_only or settings.tap_mode == Settings.TapMode.ADVANCE:
				reader._turn(1)
				return
			reader._turn(_tap_direction())

## Chooses forward or backward from the tap position and reading direction.
func _tap_direction() -> int:
	# Use the whole reader, even when an illustration shares the text area.
	var bounds := Main.page.get_global_rect()
	var from_edge := tap_start.x - bounds.position.x
	var follow_direction: bool = settings.tap_mode == Settings.TapMode.DIRECTION
	if settings.tap_mode == Settings.TapMode.RIGHT or (follow_direction and Reader.View.vertical_active()):
		from_edge = bounds.end.x - tap_start.x
	return -1 if from_edge < bounds.size.x * BACK_TAP_FRACTION else 1
