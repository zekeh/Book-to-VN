extends "res://tests/test_case.gd"

## Verifies master defaults, individual overrides, layer order, and relative media.
func run(_tree: SceneTree) -> void:
	var fixture := _write_fixture()
	_check_merged(fixture.books)
	_check_master_only()
	_check_individual_only(fixture.id)
	_check_invalid_master()
	DirAccess.remove_absolute(BookConfig.Paths.storage_path(fixture.id))
	settings.directories.books = fixture.previous_books

## Writes master and two individual configuration layers in an isolated books folder.
func _write_fixture() -> Dictionary:
	var folder := temp_folder("config")
	var books := folder.path_join("books")
	var previous_books: String = settings.directories.books
	settings.directories.books = books
	var id := "unit-config-book"
	write_text(books.path_join("shared.png"), "fixture")
	write_json(books.path_join("config.json"), {
		"text_color": "#112233", "textbox_color": "#01020304", "font_size": 22, "outline_size": 2,
		"furigana": {"私": "わたし", "猫": "ねこ"},
		"lines": {
			"1": {"speaker": "Master", "speaker_color": "#AABBCC", "background": "shared.png"},
			"2": {"speaker": "Master Two", "font_size": 26},
		},
	})
	var info := ConfigFile.new()
	info.set_value("line_config_0", "json", JSON.stringify({
		"text_color": "#445566", "furigana": {"私": "わたくし"},
		"lines": [{"line": 1, "speaker": "Individual", "font_size": 30}, {"line": 2, "speaker_color": "#DDEEFF"}],
	}))
	info.set_value("line_config_0", "folder", "")
	info.set_value("line_config_1", "json", JSON.stringify({"font_size": 28, "lines": {"1": {"speaker": "Second"}}}))
	info.set_value("line_config_1", "folder", "")
	check(info.save(BookConfig.Paths.storage_path(id)) == OK, "Could not save individual test config")
	return {"id": id, "books": books, "previous_books": previous_books}

## Verifies merge order and inheritance across master plus two individual layers.
func _check_merged(books: String) -> void:
	var merged := BookConfig.new()
	check(merged.read_config("unit-config-book", 2).is_empty(), "Merged config returned an error")
	check(merged.problems.is_empty(), "Merged config produced validation warnings")
	check(merged.book_style.get("text_color") == Color("#445566"), "Individual book color did not override master")
	check(merged.book_style.get("font_size") == 28, "Later book layer did not override master font size")
	check(merged.book_style.get("textbox_color") == Color("#01020304"), "Master textbox color was lost")
	check(merged.lines.get(0, {}).get("speaker") == "Second", "Later passage layer did not win")
	check(merged.lines.get(0, {}).get("speaker_color") == Color("#aabbcc"), "Master passage color was lost")
	check(merged.lines.get(0, {}).get("background") == books.path_join("shared.png"),
		"Master media did not resolve beside config.json")
	check(merged.lines.get(1, {}).get("speaker") == "Master Two", "Unconflicting master passage was lost")
	check(merged.lines.get(1, {}).get("speaker_color") == Color("#ddeeff"), "Individual second-passage color was lost")
	check(merged.furigana_for(0).get("私") == "わたくし", "Individual furigana did not override master")
	check(merged.furigana_for(0).get("猫") == "ねこ", "Unconflicting master furigana was lost")

## Verifies that the master applies even with no individual configuration.
func _check_master_only() -> void:
	var master_only := BookConfig.new()
	check(master_only.read_config("master-only", 2).is_empty(), "Master-only config failed")
	check(master_only.lines.get(0, {}).get("speaker") == "Master", "Master did not apply without an individual config")

## Verifies that individual layers still apply after the master file disappears.
func _check_individual_only(id: String) -> void:
	check(DirAccess.remove_absolute(BookConfig.Paths.master_path()) == OK, "Could not remove master fixture")
	var individual_only := BookConfig.new()
	check(individual_only.read_config(id, 2).is_empty(), "Individual-only config failed")
	check(individual_only.book_style.get("text_color") == Color("#445566"), "Individual config broke without master")
	check(not individual_only.book_style.has("textbox_color"), "Master style leaked after its file was removed")

## Verifies that invalid master JSON is identified separately from book JSON.
func _check_invalid_master() -> void:
	write_text(BookConfig.Paths.master_path(), "{bad json")
	var invalid := BookConfig.new()
	check(invalid.read_config("missing", 2).begins_with("Master config: "), "Master errors were not identified")
