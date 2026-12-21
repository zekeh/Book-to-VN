extends Constants

const Assets = preload("book_assets.gd")

## Returns the user-data path holding all individual config layers for a book.
static func storage_path(id: String) -> String:
	return "user://" + id + ".lines.cfg"

## Returns config.json in the currently configured books folder.
static func master_path() -> String:
	var options := Assets._settings()
	var folder: String = options.directories.books if options else DEFAULT_DIRS.books
	return folder.path_join("config.json")
