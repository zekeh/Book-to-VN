extends RefCounted

# Higher-priority metadata outweighs every lower-priority flag combined.
const HAS_SAVES := 8
const HAS_CONFIG := 4
const HAS_IMAGES := 2
const HAS_SOURCE := 1

## Builds the deduplicated library list from imported books and their metadata.
static func _book_entries() -> Dictionary:
	var entries := {}
	var order := PackedStringArray()
	for file in DirAccess.get_files_at("user://"):
		var ext := file.get_extension()
		if ext not in Constants.BOOK_TYPES:
			continue
		var id := file.get_basename()
		var info := ConfigFile.new()
		if info.load("user://" + id + ".cfg") != OK:
			continue
		var signature := _entry_signature(id, ext, info)
		var key := ext + ":" + signature
		var entry := {"id": id, "ext": ext, "info": info, "signature": signature}
		if entries.has(key):
			entries[key] = _preferred_book(entries[key], entry)
		else:
			entries[key] = entry
			order.append(key)
	return {"order": order, "entries": entries}

## Returns the saved content signature, rebuilding it for older metadata.
static func _entry_signature(id: String, ext: String, info: ConfigFile) -> String:
	var signature: String = info.get_value("book", "signature", "")
	if signature.is_empty():
		signature = _content_signature("user://" + id + "." + ext, ext)
		if not signature.is_empty():
			info.set_value("book", "signature", signature)
			info.save("user://" + id + ".cfg")
	return signature if not signature.is_empty() else id

## Hashes book content while excluding EPUB reader metadata from identity.
static func _content_signature(path: String, ext: String) -> String:
	if ext == "srt":
		return FileAccess.get_sha256(path)
	var archive := ZIPReader.new()
	if archive.open(path) != OK:
		return FileAccess.get_sha256(path)
	var files := archive.get_files()
	files.sort()
	var hash_ctx := HashingContext.new()
	hash_ctx.start(HashingContext.HASH_SHA256)
	for file in files:
		# Reader metadata such as calibre_bookmarks.txt changes without changing
		# the book's contents.
		if file.to_upper().begins_with("META-INF/"):
			continue
		var data := archive.read_file(file)
		hash_ctx.update(file.to_utf8_buffer())
		hash_ctx.update(str(data.size()).to_utf8_buffer())
		if not data.is_empty():
			hash_ctx.update(data)
	archive.close()
	return hash_ctx.finish().hex_encode()

## Ranks duplicate entries by which has the most useful saves, config, images, or source.
static func _book_score(entry: Dictionary) -> int:
	var info: ConfigFile = entry.info
	var score := 0
	if info.has_section("saves") and info.get_section_keys("saves").size() > 0:
		score += HAS_SAVES
	if info.has_section("images") and info.get_section_keys("images").size() > 0:
		score += HAS_IMAGES
	if FileAccess.file_exists(BookConfig.Paths.storage_path(entry.id)):
		score += HAS_CONFIG
	if info.has_section_key("book", "source"):
		score += HAS_SOURCE
	return score

## Chooses between duplicate entries by completeness, age, then stable ID order.
static func _preferred_book(current: Dictionary, candidate: Dictionary) -> Dictionary:
	var current_score := _book_score(current)
	var candidate_score := _book_score(candidate)
	if candidate_score != current_score:
		return candidate if candidate_score > current_score else current
	var current_time := int(FileAccess.get_modified_time("user://" + current.id + "." + current.ext))
	var candidate_time := int(FileAccess.get_modified_time("user://" + candidate.id + "." + candidate.ext))
	if candidate_time != current_time:
		return candidate if candidate_time < current_time else current
	return candidate if candidate.id < current.id else current

## Finds the best existing copy of a book other than the supplied import ID.
static func _find_duplicate(id: String, ext: String, signature: String) -> String:
	if signature.is_empty():
		return ""
	var best := {}
	for file in DirAccess.get_files_at("user://"):
		var entry := _matching_entry(file, id, ext, signature)
		if not entry.is_empty() and (best.is_empty() or _preferred_book(best, entry) == entry):
			best = entry
	return best.id if not best.is_empty() else ""

## Reads candidate metadata when an ID and content signature could match.
static func _matching_entry(file: String, id: String, ext: String, signature: String) -> Dictionary:
	if file.get_extension() != ext:
		return {}
	var other := file.get_basename()
	if other == id:
		return {}
	var info := ConfigFile.new()
	if info.load("user://" + other + ".cfg") != OK:
		return {}
	if _entry_signature(other, ext, info) != signature:
		return {}
	return {"id": other, "ext": ext, "info": info}
