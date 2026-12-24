extends "res://tests/test_case.gd"

const Controls = preload("res://scripts/settings/controls.gd")

## Exercises book opening, config precedence, navigation, and save slots together.
func run(tree: SceneTree) -> void:
	var fixture: Dictionary = await _open_fixture(tree)
	var id: String = fixture.id
	_check_opened_config()
	_check_webp()
	await _check_navigation(tree)
	await _check_input_capture(tree)
	await _check_config_toggle(tree, id)
	await _check_illustration_controller(tree)
	Main.library._library()
	Main.instance.queue_free()
	await tree.process_frame
	settings.directories.books = fixture.previous_books

## Creates the illustrated EPUB and master/individual configurations.
func _open_fixture(tree: SceneTree) -> Dictionary:
	var folder := temp_folder("reader")
	var previous_books: String = settings.directories.books
	settings.directories.books = folder.path_join("books")
	var source: String = settings.directories.books.path_join("reader.epub")
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLUE)
	make_epub(source, {
		"OPS/chapter1.xhtml": "<?xml version=\"1.0\"?><html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Chapter 1</h1><p>First passage.</p><p>Second passage.</p><div><img src=\"image.webp\"/></div></body></html>",
		"OPS/image.webp": image.save_webp_to_buffer(),
	})
	write_json(settings.directories.books.path_join("config.json"), {
		"text_color": "#112233", "speaker_color": "#AABBCC",
		"lines": {"1": {"speaker": "Master", "font_size": 26}},
	})
	await open_main(tree)
	check(Main._import_path(source, true), "Reader test EPUB import failed")
	var id := FileAccess.get_sha256(source)
	var info := ConfigFile.new()
	info.set_value("line_config_0", "json", JSON.stringify({
		"text_color": "#445566", "lines": {"1": {"speaker": "Individual"}},
	}))
	info.set_value("line_config_0", "folder", "")
	check(info.save(BookConfig.Paths.storage_path(id)) == OK, "Could not attach reader test config")
	Main.reader.open_book(id)
	await tree.process_frame
	check(globals.reading and globals.passages.size() == 6, "Reader did not open the generated EPUB")
	return {"id": id, "previous_books": previous_books}

## Verifies individual-over-master precedence in the opened reader.
func _check_opened_config() -> void:
	check(globals.config.book_style.get("text_color") == Color("#445566"), "Reader ignored individual override")
	check(globals.config.book_style.get("speaker_color") == Color("#aabbcc"), "Reader ignored master default")
	check(globals.config.lines.get(0, {}).get("speaker") == "Individual", "Reader ignored passage override")
	check(globals.config.lines.get(0, {}).get("font_size") == 26, "Reader lost master passage style")

## Verifies that the EPUB WebP illustration is extracted as image data.
func _check_webp() -> void:
	var media: Dictionary = Main.reader.view.illustration._epub_media("OPS/image.webp")
	check(not media.is_empty() and media.image is Image and not media.image.is_empty(),
		"Reader could not decode an EPUB WebP illustration")

## Exercises forward/back navigation and a numbered save slot.
func _check_navigation(tree: SceneTree) -> void:
	Main.reader._finish_intro()
	await tree.process_frame
	Main.reader._turn(1)
	check(globals.position_index == 1, "Forward turn did not advance one passage")
	Main.reader._turn(-1)
	check(globals.position_index == 0, "Backward turn did not return to the first passage")
	await _pad_button(tree, JOY_BUTTON_A)
	check(globals.position_index == 1, "Controller accept button did not advance the reader")
	await _pad_button(tree, JOY_BUTTON_B)
	check(globals.position_index == 0, "Controller cancel button did not turn back in the reader")
	await _pad_button(tree, JOY_BUTTON_DPAD_RIGHT)
	check(globals.position_index == 1, "Controller D-pad did not follow the reading direction")
	await _pad_axis(tree, JOY_AXIS_TRIGGER_RIGHT, 0.8)
	check(globals.position_index == 2, "Controller trigger did not advance the reader")
	await _pad_axis(tree, JOY_AXIS_TRIGGER_RIGHT, 0.9)
	check(globals.position_index == 2, "Held controller trigger repeated a page turn")
	await _pad_axis(tree, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _pad_button(tree, JOY_BUTTON_B)
	check(globals.position_index == 1, "Controller trigger navigation did not return for save setup")
	var default_next: int = settings.pad_shortcuts.next
	settings.pad_shortcuts.next = JOY_BUTTON_MISC1
	await _pad_button(tree, JOY_BUTTON_A)
	check(globals.position_index == 1, "Unmapped controller button still advanced the reader")
	await _pad_button(tree, JOY_BUTTON_MISC1)
	check(globals.position_index == 2, "Remapped controller button did not advance the reader")
	settings.pad_shortcuts.next = default_next
	await _pad_button(tree, JOY_BUTTON_B)
	check(globals.position_index == 1, "Controller remapping restoration did not return for save setup")
	ReaderHelper.show_slots(Main.reader)
	await tree.process_frame
	check(tree.root.gui_get_focus_owner() is Button, "Save menu did not focus a controller-navigable button")
	var initial_focus := tree.root.gui_get_focus_owner()
	await _pad_button(tree, JOY_BUTTON_DPAD_DOWN)
	check(tree.root.gui_get_focus_owner() != initial_focus,
		"Controller direction input did not move menu focus")
	if initial_focus is Button:
		initial_focus.grab_focus()
	await _pad_button(tree, JOY_BUTTON_A)
	await tree.process_frame
	check(globals.state.get_value("saves", "1", -1) == 1,
		"Controller accept did not activate the focused menu button")
	await _pad_button(tree, JOY_BUTTON_B)
	await tree.process_frame
	check(globals.reading, "Controller cancel did not return from the save menu")
	ReaderHelper.show_slots(Main.reader)
	Main.reader._store_slot("1")
	Main.reader._load_slot(0)
	check(globals.position_index == 0, "Read-from-start did not reset the position")
	Main.reader._load_slot(1, "1")
	check(globals.reading and globals.position_index == 1, "Save slot did not restore the reading position")



## Exercises controller enlargement, input capture, and closing for illustrations.
func _check_illustration_controller(tree: SceneTree) -> void:
	Main.reader._load_slot(3, "", false)
	for frame in 3:
		await tree.process_frame
	var illustration = Main.reader.view.illustration
	check(is_instance_valid(illustration.image_button), "Illustration test page did not display its image")
	if not is_instance_valid(illustration.image_button):
		return
	var position := globals.position_index
	await _pad_button(tree, JOY_BUTTON_RIGHT_STICK)
	check(illustration.overlay != null, "Right stick did not enlarge the illustration")
	await _pad_axis(tree, JOY_AXIS_TRIGGER_RIGHT, 0.8)
	check(globals.position_index == position, "Controller input turned the page behind an enlarged illustration")
	await _pad_button(tree, JOY_BUTTON_B)
	check(illustration.overlay == null, "Controller cancel did not close the enlarged illustration")

## Exercises keyboard and controller shortcut capture, conflicts, and swapping.
func _check_input_capture(tree: SceneTree) -> void:
	var original_keys: Dictionary = settings.shortcuts.duplicate()
	var original_buttons: Dictionary = settings.pad_shortcuts.duplicate()
	var panel := Controls.new()
	tree.root.add_child(panel)
	panel.build(settings)
	panel._listen("hide", false)
	await _key(tree, KEY_F12)
	check(settings.shortcuts.hide == KEY_F12, "Keyboard capture did not update a shortcut")
	panel._listen("next", true)
	await _pad_button(tree, JOY_BUTTON_MISC1)
	check(settings.pad_shortcuts.next == JOY_BUTTON_MISC1, "Controller capture did not update a shortcut")
	var conflict_button: int = settings.pad_shortcuts.next_alt
	panel._listen("next", true)
	await _pad_button(tree, conflict_button)
	check(panel.conflict == "next_alt", "Controller capture did not detect a conflicting button")
	check(panel.swap.get_cancel_button().has_focus(), "Conflict dialog did not focus its cancel button")
	await _pad_button(tree, JOY_BUTTON_B)
	await tree.process_frame
	check(not panel.swap.visible, "Controller cancel did not close the conflict dialog")
	panel._listen("next", true)
	await _pad_button(tree, conflict_button)
	panel.swap.get_ok_button().grab_focus()
	await _pad_button(tree, JOY_BUTTON_A)
	await tree.process_frame
	check(not panel.swap.visible and settings.pad_shortcuts.next == conflict_button
		and settings.pad_shortcuts.next_alt == JOY_BUTTON_MISC1,
		"Controller accept did not confirm the conflict swap")
	panel.queue_free()
	await tree.process_frame
	settings.shortcuts = original_keys
	settings.pad_shortcuts = original_buttons
	settings._save_preferences()

## Verifies the config toggle and master-only fallback after removing attachments.
func _check_config_toggle(tree: SceneTree, id: String) -> void:
	set_config_enabled(id, false)
	Main.reader.open_book(id)
	await tree.process_frame
	check(globals.config.book_style.is_empty() and globals.config.lines.is_empty(),
		"Config toggle did not disable both master and individual JSON")
	set_config_enabled(id, true)
	check(DirAccess.remove_absolute(BookConfig.Paths.storage_path(id)) == OK, "Could not remove individual config")
	Main.reader.open_book(id)
	await tree.process_frame
	check(globals.config.book_style.get("text_color") == Color("#112233"), "Master did not apply without an attachment")
	check(globals.config.lines.get(0, {}).get("speaker") == "Master", "Master passage did not apply without an attachment")

## Updates the real per-book configuration preference used by the library toggle.
func set_config_enabled(id: String, enabled: bool) -> void:
	var state := ConfigFile.new()
	check(state.load("user://" + id + ".cfg") == OK, "Could not load config-toggle state")
	state.set_value("book", "config_enabled", enabled)
	check(state.save("user://" + id + ".cfg") == OK, "Could not save config-toggle state")

## Sends one complete controller button press to the viewport.
func _pad_button(tree: SceneTree, button: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		tree.root.push_input(event, true)
		await tree.process_frame

## Sends one controller axis position to the viewport.
func _pad_axis(tree: SceneTree, axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	tree.root.push_input(event, true)
	await tree.process_frame

## Sends one complete key press to the viewport.
func _key(tree: SceneTree, keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.pressed = pressed
		tree.root.push_input(event, true)
		await tree.process_frame
