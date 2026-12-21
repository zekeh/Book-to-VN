extends "res://tests/test_case.gd"

## Exercises book opening, config precedence, navigation, and save slots together.
func run(tree: SceneTree) -> void:
	var fixture: Dictionary = await _open_fixture(tree)
	var id: String = fixture.id
	_check_opened_config()
	_check_webp()
	await _check_navigation(tree)
	await _check_config_toggle(tree, id)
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
	Main.reader._turn(1)
	ReaderHelper.show_slots(Main.reader)
	Main.reader._store_slot("1")
	Main.reader._load_slot(0)
	check(globals.position_index == 0, "Read-from-start did not reset the position")
	Main.reader._load_slot(1, "1")
	check(globals.reading and globals.position_index == 1, "Save slot did not restore the reading position")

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
