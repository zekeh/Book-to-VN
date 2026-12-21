extends "res://tests/test_case.gd"

## Verifies that re-importing an orphaned book rebuilds its missing metadata.
func run(tree: SceneTree) -> void:
	var folder := temp_folder("import")
	var previous_books: String = settings.directories.books
	settings.directories.books = folder.path_join("books")
	var source: String = settings.directories.books.path_join("orphan.epub")
	make_epub(source)
	await open_main(tree)
	check(Main._import_path(source, true), "Initial EPUB import failed")
	var id := FileAccess.get_sha256(source)
	var metadata := "user://" + id + ".cfg"
	_check_metadata_recovery(source, metadata)
	await _check_recovered_book(tree, id)
	Main.library._library()
	Main.instance.queue_free()
	await tree.process_frame
	settings.directories.books = previous_books

## Removes and corrupts metadata, then verifies re-import recovery in both cases.
func _check_metadata_recovery(source: String, metadata: String) -> void:
	check(FileAccess.file_exists(metadata), "Import did not create book metadata")
	check(DirAccess.remove_absolute(metadata) == OK, "Could not remove metadata for orphan test")
	check(Main._import_path(source, true), "Orphaned EPUB could not be re-imported")
	_check_title(metadata, "Rebuilt metadata does not contain the EPUB title")
	write_text(metadata, "{{{{ invalid config")
	check(Main._import_path(source, true), "EPUB with corrupt metadata could not be re-imported")
	_check_title(metadata, "Re-import did not repair corrupt metadata")
	check(Library.Index._book_entries().order.size() == 1, "Metadata recovery created duplicate books")

## Checks the recovered metadata file and title.
func _check_title(metadata: String, message: String) -> void:
	var info := ConfigFile.new()
	check(FileAccess.file_exists(metadata), "Re-import did not rebuild missing metadata")
	check(info.load(metadata) == OK and info.get_value("book", "title", "") == "Test Book", message)

## Opens a recovered book through the real reader controller.
func _check_recovered_book(tree: SceneTree, id: String) -> void:
	Main.reader.open_book(id)
	await tree.process_frame
	check(globals.reading and globals.passages.size() == 6, "Recovered EPUB could not be opened")
