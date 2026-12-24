extends VBoxContainer

const INPUT_WIDTH := 104

const NAMES := {
	"left": "Turn left", "right": "Turn right", "next": "Next passage",
	"next_alt": "Next (alternate)", "back": "Previous passage", "hide": "Hide interface",
	"auto": "Autoplay", "voice": "Voice", "replay": "Replay",
	"chapters": "Chapters", "saves": "Saves", "settings": "Settings", "library": "Library",
}

var options: Settings
var buttons: Dictionary[String, Button] = {}
var pad_buttons: Dictionary[String, Button] = {}
var waiting := ""
var waiting_pad := false
var taps: OptionButton
var swap := ConfirmationDialog.new()
var conflict := ""
var tap_hint: Label

## Builds tap behavior and keyboard/controller shortcut controls.
func build(owner_settings: Settings) -> void:
	options = owner_settings
	add_theme_constant_override("separation", Constants.ROW_GAP)
	set_process_input(false)
	_tap_controls()
	_input_rows()
	_stop()

## Builds tap-mode selection, reset, and explanatory hint controls.
func _tap_controls() -> void:
	var header := Helpers._row(self)
	Helpers._label(header, "Click or tap")
	var reset := Helpers._button(header, "Reset controls", _reset)
	reset.add_theme_font_size_override("font_size", Constants.HINT_FONT_SIZE)
	taps = Helpers._picker(self)
	for mode in Settings.TAP_MODES:
		taps.add_item(mode)
	taps.select(options.tap_mode)
	taps.item_selected.connect(func(index: int):
		options.tap_mode = index
		_update_hint()
		options._save_preferences()
	)
	tap_hint = Helpers._label(self, "", Constants.HINT_FONT_SIZE)
	_update_hint()

## Builds one row per configurable reader shortcut and the input-conflict dialog.
func _input_rows() -> void:
	add_child(HSeparator.new())
	Helpers._label(self, "Keyboard and controller", Constants.SECTION_FONT_SIZE)
	Helpers._label(self,
		"Select a key or button, then press its replacement. Left and right reverse in vertical NVL.",
		Constants.HINT_FONT_SIZE)
	_input_headings()
	for action in NAMES:
		var row := Helpers._row(self)
		Helpers._label(row, NAMES[action], Constants.BUTTON_FONT_SIZE)
		var key_button := Helpers._button(row, "", _listen.bind(action, false))
		_format_input_button(key_button)
		buttons[action] = key_button
		var pad_button := Helpers._button(row, "", _listen.bind(action, true))
		_format_input_button(pad_button)
		pad_buttons[action] = pad_button
	swap.title = "Input already assigned"
	swap.ok_button_text = "Swap"
	swap.confirmed.connect(_swap_inputs)
	swap.canceled.connect(_stop)
	add_child(swap)
	Helpers._focus_popup(swap, swap.get_cancel_button())

## Labels the keyboard and controller columns without taking focus.
func _input_headings() -> void:
	var headings := Helpers._row(self)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	headings.add_child(spacer)
	for caption in ["Key", "Controller"]:
		var label := Label.new()
		label.text = caption
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.custom_minimum_size.x = INPUT_WIDTH
		label.add_theme_color_override("font_color", Constants.CREAM)
		label.add_theme_font_size_override("font_size", Constants.HINT_FONT_SIZE)
		headings.add_child(label)

## Constrains one shortcut button so both input columns remain compact.
func _format_input_button(button: Button) -> void:
	button.custom_minimum_size.x = INPUT_WIDTH
	button.clip_text = true
	button.add_theme_font_size_override("font_size", Constants.SMALL_FONT_SIZE)

## Explains the currently selected tap mode.
func _update_hint() -> void:
	if options.tap_mode == Settings.TapMode.ADVANCE:
		tap_hint.text = "Tap anywhere to advance. Use the Back button to go back."
	else:
		var back_percent := roundi(Constants.BACK_TAP_FRACTION * Constants.PERCENT_SCALE)
		tap_hint.text = "The back zone covers %d%% of the page. ADV dialogue always advances." % back_percent

## Ends input capture and restores every shortcut button label.
func _stop() -> void:
	set_process_input(false)
	waiting = ""
	waiting_pad = false
	conflict = ""
	for action in buttons:
		var key := OS.get_keycode_string(options.shortcuts[action])
		_label_input(buttons[action], key, action)
		var pad := Settings.pad_button_name(options.pad_shortcuts[action])
		_label_input(pad_buttons[action], pad, action)

## Applies one input caption to a shortcut button and its accessibility text.
func _label_input(button: Button, caption: String, action: String) -> void:
	button.text = caption
	button.tooltip_text = caption
	button.accessibility_name = NAMES[action] + ": " + caption

## Starts or cancels capture for one keyboard or controller shortcut action.
func _listen(action: String, pad: bool) -> void:
	var cancel := waiting == action and waiting_pad == pad
	_stop()
	if cancel:
		return
	waiting = action
	waiting_pad = pad
	var button := pad_buttons[action] if pad else buttons[action]
	button.text = "Press..." if pad else "Press key..."
	button.tooltip_text = "Press an input or click to cancel"
	set_process_input(true)

## Captures a replacement input or cancels when the user clicks elsewhere.
func _input(event: InputEvent) -> void:
	var button := pad_buttons[waiting] if waiting_pad else buttons[waiting]
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not button.get_global_rect().has_point(event.position):
			_stop()
		return
	if waiting_pad:
		if not event is InputEventJoypadButton:
			return
		get_viewport().set_input_as_handled()
		if event.pressed:
			_assign_input(event.button_index)
		return
	if not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	var code := _key_code(event)
	if code != KEY_NONE:
		_assign_input(code)

## Stores one input or asks before swapping a conflicting assignment.
func _assign_input(code: int) -> void:
	var mapping: Dictionary = options.pad_shortcuts if waiting_pad else options.shortcuts
	var other: Variant = mapping.find_key(code)
	if other != null and other != waiting:
		set_process_input(false)
		conflict = other
		var input_kind := "buttons" if waiting_pad else "keys"
		swap.dialog_text = "Swap %s for %s\nand %s?" % [input_kind, NAMES[waiting], NAMES[conflict]]
		swap.popup_centered()
		return
	mapping[waiting] = code
	options._save_preferences()
	_stop()

## Normalizes valid key events and rejects modifiers, repeats, and unsupported keys.
static func _key_code(event: InputEventKey) -> Key:
	if not event.pressed or event.echo or event.is_command_or_control_pressed() \
	 	or event.alt_pressed or event.meta_pressed:
		return KEY_NONE
	var code: Key = event.keycode
	if code in [KEY_NONE, KEY_UNKNOWN, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
		return KEY_NONE
	return KEY_ENTER if code == KEY_KP_ENTER else code

## Swaps two conflicting shortcuts and saves the result.
func _swap_inputs() -> void:
	if waiting_pad:
		var previous_pad: int = options.pad_shortcuts[waiting]
		options.pad_shortcuts[waiting] = options.pad_shortcuts[conflict]
		options.pad_shortcuts[conflict] = previous_pad
	else:
		var previous: int = options.shortcuts[waiting]
		options.shortcuts[waiting] = options.shortcuts[conflict]
		options.shortcuts[conflict] = previous
	options._save_preferences()
	_stop()

## Restores default tap, keyboard, and controller controls and refreshes every label.
func _reset() -> void:
	options.reset_controls()
	taps.select(options.tap_mode)
	_update_hint()
	options._save_preferences()
	_stop()
