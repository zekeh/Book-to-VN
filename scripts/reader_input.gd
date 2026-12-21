extends RefCounted

const TAP_SLOP := 10
const BACK_TAP_FRACTION := Constants.BACK_TAP_FRACTION

var reader: Reader
var tap_start := Vector2.ZERO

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

## Consumes keys while an enlarged illustration is open, including Escape.
func _preview_key(event: InputEventKey) -> void:
	reader.get_viewport().set_input_as_handled()
	if event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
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
	# Consume shortcuts before focused buttons can also handle them.
	reader.get_viewport().set_input_as_handled()
	if _gate_action(event, action):
		return
	_shortcut(action)

## Consumes key repeat and shortcuts used to leave temporary reader modes.
func _gate_action(event: InputEventKey, action: Variant) -> bool:
	if event.echo:
		return true
	if reader.background_only:
		reader.toggle_background()
		return true
	if reader.chapter_intro and action != "library":
		reader._finish_intro()
		return true
	return false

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
