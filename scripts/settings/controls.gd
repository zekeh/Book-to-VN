extends VBoxContainer

const KEY_WIDTH := 124

const NAMES := {
	"left": "Turn left", "right": "Turn right", "next": "Next passage",
	"next_alt": "Next (alternate)", "back": "Previous passage", "hide": "Hide interface",
	"auto": "Autoplay", "voice": "Voice", "replay": "Replay",
	"chapters": "Chapters", "saves": "Saves", "settings": "Settings", "library": "Library",
}

var options: Settings
var buttons: Dictionary[String, Button] = {}
var waiting := ""
var taps: OptionButton
var swap := ConfirmationDialog.new()
var conflict := ""
var tap_hint: Label

## Builds tap behavior and keyboard shortcut controls.
func build(owner_settings: Settings) -> void:
	options = owner_settings
	add_theme_constant_override("separation", Constants.ROW_GAP)
	set_process_input(false)
	_tap_controls()
	_key_rows()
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

## Builds one row per configurable reader shortcut and the key-conflict dialog.
func _key_rows() -> void:
	add_child(HSeparator.new())
	Helpers._label(self, "Keyboard", Constants.SECTION_FONT_SIZE)
	Helpers._label(self,
		"Select a key, then press its replacement. Left and right reverse in vertical NVL.", Constants.HINT_FONT_SIZE)
	for action in NAMES:
		var row := Helpers._row(self)
		Helpers._label(row, NAMES[action], Constants.BUTTON_FONT_SIZE)
		var button := Helpers._button(row, "", _listen.bind(action))
		button.custom_minimum_size.x = KEY_WIDTH
		button.clip_text = true
		button.add_theme_font_size_override("font_size", Constants.SMALL_FONT_SIZE)
		buttons[action] = button
	swap.title = "Key already assigned"
	swap.ok_button_text = "Swap"
	swap.confirmed.connect(_swap_keys)
	swap.canceled.connect(_stop)
	add_child(swap)

## Explains the currently selected tap mode.
func _update_hint() -> void:
	if options.tap_mode == Settings.TapMode.ADVANCE:
		tap_hint.text = "Tap anywhere to advance. Use the Back button to go back."
	else:
		var back_percent := roundi(Constants.BACK_TAP_FRACTION * Constants.PERCENT_SCALE)
		tap_hint.text = "The back zone covers %d%% of the page. ADV dialogue always advances." % back_percent

## Ends key capture and restores every shortcut button label.
func _stop() -> void:
	set_process_input(false)
	waiting = ""
	conflict = ""
	for action in buttons:
		var key := OS.get_keycode_string(options.shortcuts[action])
		buttons[action].text = key
		buttons[action].tooltip_text = key
		buttons[action].accessibility_name = NAMES[action] + ": " + key

## Starts or cancels capture for one shortcut action.
func _listen(action: String) -> void:
	var cancel := waiting == action
	_stop()
	if cancel:
		return
	waiting = action
	buttons[action].text = "Press key..."
	buttons[action].tooltip_text = "Press a key or click to cancel"
	set_process_input(true)

## Captures a replacement key or cancels when the user clicks elsewhere.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not buttons[waiting].get_global_rect().has_point(event.position):
			_stop()
		return
	if not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	var code := _key_code(event)
	if code == KEY_NONE:
		return
	var other: Variant = options.shortcuts.find_key(code)
	if other != null and other != waiting:
		set_process_input(false)
		conflict = other
		swap.dialog_text = "Swap keys for %s\nand %s?" % [NAMES[waiting], NAMES[conflict]]
		swap.popup_centered()
		return
	options.shortcuts[waiting] = code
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
func _swap_keys() -> void:
	var previous: int = options.shortcuts[waiting]
	options.shortcuts[waiting] = options.shortcuts[conflict]
	options.shortcuts[conflict] = previous
	options._save_preferences()
	_stop()

## Restores default tap and keyboard controls and refreshes every label.
func _reset() -> void:
	options.reset_controls()
	taps.select(options.tap_mode)
	_update_hint()
	options._save_preferences()
	_stop()
