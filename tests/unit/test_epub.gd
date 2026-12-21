extends "res://tests/test_case.gd"

## Verifies EPUB text, chapter navigation, illustrations, and reset between archives.
func run(_tree: SceneTree) -> void:
	var folder := temp_folder("epub")
	var path := folder.path_join("book.epub")
	make_epub(path)
	check(EPUB.new().read_book(path), "Generated EPUB was rejected")
	check(EPUB.title == "Test Book", "EPUB title was not read from the OPF")
	check(EPUB.passages.size() == 6, "Unexpected generated EPUB passage count")
	check(EPUB.chapter_starts == PackedInt32Array([0, 3]), "Chapter starts were not aligned to passages")
	check(EPUB.chapter_titles == PackedStringArray(["Chapter 1", "Chapter 2"]), "Navigation titles were not collected")
	check(EPUB.chapter_end == 6, "Story chapter end was not detected")

	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	var webp := image.save_webp_to_buffer()
	check(not webp.is_empty(), "Godot could not create the WebP test fixture")
	make_epub(path, {
		"OPS/chapter1.xhtml": "<?xml version=\"1.0\"?><html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Chapter 1</h1><p>First passage.</p><div><img src=\"image.webp\"/></div></body></html>",
		"OPS/image.webp": webp,
	})
	check(EPUB.new().read_book(path), "EPUB containing WebP was rejected")
	check(EPUB.image_pages.has(2) and EPUB.image_pages[2].has("OPS/image.webp"),
		"WebP illustration was not retained from the EPUB")

	make_epub(path)
	check(EPUB.new().read_book(path), "Second EPUB parse was rejected")
	check(EPUB.image_pages.is_empty(), "Illustrations leaked from the previous EPUB")
