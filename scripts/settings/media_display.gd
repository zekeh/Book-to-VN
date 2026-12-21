extends Constants

const SLIDER_HEIGHT := 40

## Builds background image, solid color, and window-size controls.
static func build_display(options: Settings, list: VBoxContainer) -> void:
	Helpers._label(list, "Background")
	var picker := Helpers._picker(list)
	picker.add_item("None")
	for file in options.backgrounds:
		picker.add_item(file)
	picker.select(options.backgrounds.find(options.background) + 1)
	var swatch := _background_color_row(options, list)
	var color_row := swatch.get_parent()
	picker.item_selected.connect(func(index: int):
		options.background = "" if index == 0 else options.backgrounds[index - 1]
		color_row.visible = index == 0
		options._save_preferences()
	)
	swatch.color_changed.connect(func(color: Color):
		options.background_color = color
		options.background_color_changed.emit(color)
	)
	swatch.popup_closed.connect(options._save_preferences)
	if Settings._can_resize_window():
		_window_options(options, list)

## Creates the color swatch shown only when no background image is selected.
static func _background_color_row(options: Settings, list: VBoxContainer) -> ColorPickerButton:
	var row := Helpers._row(list)
	Helpers._label(row, "Background color")
	var swatch := ColorPickerButton.new()
	swatch.edit_alpha = false
	swatch.color = options.background_color
	swatch.custom_minimum_size = Vector2(Constants.MIN_X_SIZE, Constants.MIN_Y_SIZE)
	row.add_child(swatch)
	Helpers._button(row, "Reset", func():
		swatch.color = options.defaults.background_color
		options.background_color = options.defaults.background_color
		options.background_color_changed.emit(options.background_color)
		options._save_preferences()
	)
	row.visible = options.background.is_empty()
	return swatch

## Builds text-to-speech, voice volume, music selection, and music volume controls.
static func build_audio(options: Settings, list: VBoxContainer) -> void:
	_speech_options(options, list)
	_volume_slider(list, "Voice volume", options.voice_volume, func(percent: int):
		options.voice_volume = percent
		options._save_preferences()
	)
	Helpers._label(list, "Background music")
	if options.tracks.is_empty():
		Helpers._label(list, "Add WAV, MP3 or OGG files to the music folder.", HINT_FONT_SIZE)
		return
	var picker := Helpers._picker(list)
	picker.add_item("Off")
	for track in options.tracks:
		picker.add_item(track.get_basename().replace("_", " "))
	picker.select(options.tracks.find(options.music_track) + 1)
	picker.item_selected.connect(func(index: int):
		options._play_music("" if index == 0 else options.tracks[index - 1])
		if index > 0 and options.music_track.is_empty():
			picker.select(0)
			Helpers._message("Could not play this track.")
		options._save_preferences()
	)

	_volume_slider(list, "Music volume", options.music_volume, func(percent: int):
		options._set_music_volume(percent)
		options._save_preferences()
	)

## Builds the speech toggle, voice picker, and furigana-speech option.
static func _speech_options(options: Settings, list: VBoxContainer) -> void:
	var voices := Settings.speech_voices()
	var toggle := Helpers._check_row(list, "Text-to-speech", options.tts_enabled,
			func(_enabled: bool): pass)
	toggle.disabled = voices.is_empty() and not OS.has_feature("windows")
	if toggle.disabled:
		Helpers._label(list, "No speech voices available on this device.", HINT_FONT_SIZE)
		return
	Helpers._label(list, "Read passages that have no recorded audio.", HINT_FONT_SIZE)
	var device_picker := _speech_picker(options, list)
	device_picker.add_item("Automatic")
	_add_voices(device_picker, voices, options.tts_voice)
	var furigana := _furigana_check(options, list)
	if OS.has_feature("windows"):
		_sapi_voices(options, device_picker)
	_wire_speech(options, toggle, device_picker, furigana)

## Connects speech enablement and voice selection to saved preferences.
static func _wire_speech(options: Settings, toggle: CheckButton,
		device_picker: OptionButton, furigana: CheckBox) -> void:
	toggle.toggled.connect(func(enabled: bool):
		options.tts_enabled = enabled
		device_picker.disabled = not enabled
		furigana.disabled = not enabled
		options._save_preferences()
	)
	device_picker.item_selected.connect(func(_index: int):
		options.tts_voice = device_picker.get_selected_metadata()
		options._save_preferences()
	)
	device_picker.set_item_metadata(0, "")

## Creates the option to speak readings instead of annotated base text.
static func _furigana_check(options: Settings, list: VBoxContainer) -> CheckBox:
	var furigana := CheckBox.new()
	furigana.text = "Read furigana instead of kanji"
	furigana.button_pressed = options.tts_furigana
	furigana.disabled = not options.tts_enabled
	list.add_child(furigana)
	furigana.toggled.connect(func(enabled: bool):
		options.tts_furigana = enabled
		options._save_preferences()
	)
	return furigana

## Adds Windows SAPI voices asynchronously without retaining a freed picker.
static func _sapi_voices(options: Settings, device_picker: OptionButton) -> void:
	var target: WeakRef = weakref(device_picker)
	var add_sapi := func():
		var picker: OptionButton = target.get_ref()
		if picker:
			_add_voices(picker, options.windows_speech.voices, options.tts_voice, ", SAPI 5")
	if options.windows_speech.voices.is_empty():
		options.windows_speech.voices_ready.connect(add_sapi, CONNECT_ONE_SHOT)
		options.windows_speech.start()
	else:
		add_sapi.call()

## Creates a voice picker enabled only when speech is enabled.
static func _speech_picker(options: Settings, list: VBoxContainer) -> OptionButton:
	var picker := Helpers._picker(list)
	picker.disabled = not options.tts_enabled
	return picker

## Adds platform voices and selects the saved voice when present.
static func _add_voices(picker: OptionButton, voices: Array, selected: String, suffix := "") -> void:
	for voice in voices:
		picker.add_item("%s (%s%s)" % [voice.name, voice.language, suffix])
		picker.set_item_metadata(picker.item_count - 1, voice.id)
		if voice.id == selected:
			picker.select(picker.item_count - 1)

## Creates a percentage slider with a live caption.
static func _volume_slider(list: VBoxContainer, title: String, initial: int, changed: Callable) -> void:
	var caption := Helpers._label(list, "%s: %d%%" % [title, initial])
	var volume := HSlider.new()
	volume.max_value = VOLUME_MAX
	volume.step = 1
	volume.value = initial
	volume.scrollable = false
	volume.custom_minimum_size.y = SLIDER_HEIGHT
	volume.value_changed.connect(func(value: float):
		changed.call(int(value))
		caption.text = "%s: %d%%" % [title, int(value)]
	)
	list.add_child(volume)

## Builds desktop window presets, including maximized mode.
static func _window_options(options: Settings, list: VBoxContainer) -> void:
	Helpers._label(list, "Window size")
	var sizes := Helpers._picker(list)
	for preset in WINDOW_SIZES:
		var caption := "Maximized" if preset == Vector2i.ZERO else "%d x %d" % [preset.x, preset.y]
		if preset == options.defaults.window_size:
			caption += " (default)"
		sizes.add_item(caption)
	sizes.select(WINDOW_SIZES.find(options.window_size))
	sizes.allow_reselect = true
	sizes.item_selected.connect(func(index: int):
		options.window_size = WINDOW_SIZES[index]
		options._apply_window_size()
		options._save_preferences()
	)
