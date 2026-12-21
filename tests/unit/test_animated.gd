extends "res://tests/test_case.gd"

## Verifies that equal archive paths in different books cannot share GIF data.
func run(tree: SceneTree) -> void:
	var folder := temp_folder("animated")
	var paths := _write_gifs(folder)
	if paths.is_empty():
		return
	_check_cache(paths)
	await _check_empty_animation(tree)

## Writes one-frame red and blue GIF fixtures when FFmpeg is available.
func _write_gifs(folder: String) -> Dictionary:
	var red := folder.path_join("red.gif")
	var blue := folder.path_join("blue.gif")
	for fixture in [[red, "red"], [blue, "blue"]]:
		var result := OS.execute("ffmpeg", ["-y", "-v", "error", "-f", "lavfi", "-i",
			"color=c=%s:s=2x2" % fixture[1], "-frames:v", "1", fixture[0]], [], true)
		if result != 0:
			print("SKIP: FFmpeg is required for animated image tests")
			return {}
	return {"red": red, "blue": blue}

## Verifies distinct byte content produces distinct cache entries and pixels.
func _check_cache(paths: Dictionary) -> void:
	Animated._cache.clear()
	var first := Animated.from_data(FileAccess.get_file_as_bytes(paths.red))
	var second := Animated.from_data(FileAccess.get_file_as_bytes(paths.blue))
	check(first != null and not first.frames.is_empty(), "First GIF did not decode")
	check(second != null and not second.frames.is_empty(), "Second GIF did not decode")
	check(first != second, "Different GIF bytes shared a cache entry because their archive paths matched")
	if first and second and not first.frames.is_empty() and not second.frames.is_empty():
		var first_pixel := first.frames[0].get_image().get_pixel(0, 0)
		var second_pixel := second.frames[0].get_image().get_pixel(0, 0)
		check(first_pixel != second_pixel, "GIF cache returned the first book's pixels for the second book")
	Animated._cache.clear()

## Verifies an empty animation clears rather than retains a stale texture.
func _check_empty_animation(tree: SceneTree) -> void:
	var view := AnimatedView.new()
	tree.root.add_child.call_deferred(view)
	await tree.process_frame
	view.set_animation(Animated.new())
	view._process(0.016)
	check(view.texture == null, "Empty animation retained a stale texture")
	view.queue_free()
	await tree.process_frame
