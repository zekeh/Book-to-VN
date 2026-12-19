extends Constants

static func build_display(options: Settings, list: VBoxContainer, helpers: Helpers) -> void:
	Helpers._label(list, "Background")
	var picker := Helpers._picker(list)
	picker.add_item("None")
	for file in options.backgrounds:
		picker.add_item(file)
	picker.select(options.backgrounds.find(options.background) + 1)
	picker.item_selected.connect(func(index: int):
		options.background = "" if index == 0 else options.backgrounds[index - 1]
		options._save_preferences(helpers)
	)

	if options._can_resize_window():
		_window_options(options, list, helpers)

static func build_audio(options: Settings, list: VBoxContainer, helpers: Helpers) -> void:
	_speech_options(options, list, helpers)
	_volume_slider(list, "Voice volume", options.voice_volume, func(percent: int):
		options.voice_volume = percent
		options._save_preferences(helpers)
	)
	Helpers._label(list, "Background music")
	if options.tracks.is_empty():
		Helpers._label(list, "Add WAV, MP3 or OGG files to the music folder.", 16)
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
			helpers._message("Could not play this track.")
		options._save_preferences(helpers)
	)

	_volume_slider(list, "Music volume", options.music_volume, func(percent: int):
		options._set_music_volume(percent)
		options._save_preferences(helpers)
	)

static func _speech_options(options: Settings, list: VBoxContainer, helpers: Helpers) -> void:
	var voices := options.speech_voices()
	var kokoro := Settings.Kokoro.voices()
	var row := Helpers._row(list)
	Helpers._label(row, "Text-to-speech")
	var toggle := CheckButton.new()
	toggle.custom_minimum_size.y = 46
	toggle.button_pressed = options.tts_enabled
	toggle.disabled = voices.is_empty() and kokoro.is_empty() and not OS.has_feature("windows")
	row.add_child(toggle)
	if toggle.disabled:
		Helpers._label(list, "No speech voices available on this device.", 16)
		return
	Helpers._label(list, "Read passages that have no recorded audio.", 16)
	var engine := _speech_picker(options, list)
	engine.add_item("Device voices")
	engine.visible = not kokoro.is_empty()
	if engine.visible:
		engine.add_item("Kokoro (offline)")
		if options.tts_voice.begins_with("kokoro:"):
			engine.select(1)
	var device_picker := _speech_picker(options, list)
	device_picker.add_item("Automatic")
	_add_voices(device_picker, voices, options.tts_voice)
	var kokoro_picker := _speech_picker(options, list)
	_add_voices(kokoro_picker, kokoro, options.tts_voice)
	device_picker.visible = engine.selected == 0
	kokoro_picker.visible = engine.selected == 1
	if OS.has_feature("windows"):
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
	toggle.toggled.connect(func(enabled: bool):
		options.tts_enabled = enabled
		for picker in [engine, device_picker, kokoro_picker]:
			picker.disabled = not enabled
		options._save_preferences(helpers)
	)
	var select_voice := func(_index: int):
		device_picker.visible = engine.selected == 0
		kokoro_picker.visible = engine.selected == 1
		var picker := device_picker if engine.selected == 0 else kokoro_picker
		options.tts_voice = picker.get_selected_metadata()
		options._save_preferences(helpers)
	device_picker.set_item_metadata(0, "")
	for picker in [engine, device_picker, kokoro_picker]:
		picker.item_selected.connect(select_voice)

static func _speech_picker(options: Settings, list: VBoxContainer) -> OptionButton:
	var picker := Helpers._picker(list)
	picker.disabled = not options.tts_enabled
	return picker

static func _add_voices(picker: OptionButton, voices: Array, selected: String, suffix := "") -> void:
	for voice in voices:
		picker.add_item("%s (%s%s)" % [voice.name, voice.language, suffix])
		picker.set_item_metadata(picker.item_count - 1, voice.id)
		if voice.id == selected:
			picker.select(picker.item_count - 1)

static func _volume_slider(list: VBoxContainer, title: String, initial: int, changed: Callable) -> void:
	var caption := Helpers._label(list, "%s: %d%%" % [title, initial])
	var volume := HSlider.new()
	volume.max_value = 100
	volume.step = 1
	volume.value = initial
	volume.scrollable = false
	volume.custom_minimum_size.y = 40
	volume.value_changed.connect(func(value: float):
		changed.call(int(value))
		caption.text = "%s: %d%%" % [title, int(value)]
	)
	list.add_child(volume)

static func _window_options(options: Settings, list: VBoxContainer, helpers: Helpers) -> void:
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
		options._save_preferences(helpers)
	)
