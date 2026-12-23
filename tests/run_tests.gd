extends Node

const SUITES := [
	preload("unit/test_srt.gd"),
	preload("unit/test_epub.gd"),
	preload("unit/test_book_config.gd"),
	preload("unit/test_animated.gd"),
	preload("unit/test_settings.gd"),
	preload("integration/test_import.gd"),
	preload("integration/test_reader.gd"),
	preload("integration/test_furigana_reveal.gd"),
]

## Runs every suite and exits nonzero when any expectation fails.
func _ready() -> void:
	var checks := 0
	var failures := PackedStringArray()
	for suite in SUITES:
		var test = suite.new()
		print("RUN ", test.get_script().resource_path)
		await test.run(get_tree())
		checks += test.checks
		for failure in test.failures:
			failures.append(test.get_script().resource_path.get_file() + ": " + failure)
	if failures.is_empty():
		print("TESTS OK: %d checks" % checks)
		get_tree().quit()
		return
	for failure in failures:
		printerr(failure)
	print("TESTS FAILED: %d of %d checks failed" % [failures.size(), checks])
	get_tree().quit(1)
