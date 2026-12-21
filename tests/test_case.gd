extends RefCounted

var failures := PackedStringArray()
var checks := 0

## Records a failed expectation without stopping the remaining tests.
func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("FAIL: " + message)

## Creates a unique temporary directory for files produced by a test.
func temp_folder(label: String) -> String:
	var root := OS.get_environment("BOOKTOVN_TEST_ROOT")
	if root.is_empty():
		root = ProjectSettings.globalize_path("user://test_runs")
	var path := root.path_join("%s_%d_%d" % [label, OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(path)
	return path

## Writes UTF-8 text, creating parent directories as needed.
func write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	check(file != null, "Could not write " + path)
	if file:
		file.store_string(text)
		file.close()

## Writes a JSON value with stable formatting and no unnecessary escaping.
func write_json(path: String, value: Variant) -> void:
	write_text(path, JSON.stringify(value, "  "))

## Creates a small valid two-chapter EPUB, with optional replacement/additional files.
func make_epub(path: String, extra_files := {}) -> void:
	var files := {
		"mimetype": "application/epub+zip",
		"META-INF/container.xml": "<?xml version=\"1.0\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OPS/book.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>",
		"OPS/book.opf": "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>Test Book</dc:title></metadata><manifest><item id=\"c1\" href=\"chapter1.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"c2\" href=\"chapter2.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/></manifest><spine><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine></package>",
		"OPS/nav.xhtml": "<?xml version=\"1.0\"?><html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\"><body><nav epub:type=\"toc\"><ol><li><a href=\"chapter1.xhtml\">Chapter 1</a></li><li><a href=\"chapter2.xhtml\">Chapter 2</a></li></ol></nav></body></html>",
		"OPS/chapter1.xhtml": "<?xml version=\"1.0\"?><html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Chapter 1</h1><p>First passage.</p><p>Second passage.</p></body></html>",
		"OPS/chapter2.xhtml": "<?xml version=\"1.0\"?><html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Chapter 2</h1><p>Third passage.</p><p>Fourth passage.</p></body></html>",
	}
	files.merge(extra_files, true)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var archive := ZIPPacker.new()
	var error := archive.open(path)
	check(error == OK, "Could not create EPUB " + path)
	if error != OK:
		return
	for name in files:
		var data: Variant = files[name]
		var bytes: PackedByteArray = data if data is PackedByteArray else str(data).to_utf8_buffer()
		check(archive.start_file(name) == OK, "Could not start %s in test EPUB" % name)
		check(archive.write_file(bytes) == OK, "Could not add %s to test EPUB" % name)
		archive.close_file()
	archive.close()

## Creates the real main controller and waits for its initialization.
func open_main(tree: SceneTree) -> void:
	tree.root.add_child.call_deferred(preload("res://main.tscn").instantiate())
	await tree.process_frame
