extends AnimatedView

const REVEAL_FONT_SIZE := 15

const PREVIEW_SIZE := 10.0
const NVL_RATIO := 0.65
const ADV_RATIO := 1.5

var reader: Reader
var image_button: TextureButton
var overlay: ColorRect
var enlarged: TextureRect
var image_path := ""

## Configures the illustration widget and connects tap and resize handling.
func _init(controller: Reader) -> void:
	reader = controller
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_stretch_ratio = NVL_RATIO if settings.nvl_mode else ADV_RATIO
	visible = not settings.nvl_mode
	gui_input.connect(reader.controls._tap.bind(self))
	resized.connect(_fit_image_button)

## Advances animation and mirrors the current frame into an enlarged view.
func _process(delta: float) -> void:
	super(delta)
	# Reuse the current GIF frame rather than starting a second animation.
	if enlarged and enlarged.texture != texture:
		enlarged.texture = texture

## Finds the latest applicable inline image for a text group.
func show_range(start: int, index: int) -> void:
	if settings.separate_images:
		return
	# Use the same XHTML and SVG image anchors as standalone navigation.
	var path := ""
	for i in range(index, start - 1, -1):
		if globals.image_pages.has(i):
			path = globals.image_pages[i].back()
			break
	set_image(path)

## Loads or clears an illustration and rebuilds its reveal/enlarge button.
func set_image(path: String) -> void:
	if path == image_path:
		return
	image_path = path
	close_image()
	if image_button:
		image_button.hide()
		image_button.queue_free()
		image_button = null
	set_animation(null)
	texture = null
	visible = not settings.nvl_mode
	if path.is_empty():
		return
	var media := _config_media(path) if path.begins_with("config://") else _epub_media(path)
	if media.is_empty():
		return
	var image := media.image as Image
	var anim := media.animation as Animated
	image_button = TextureButton.new()
	image_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_child(image_button)
	if settings.blur_images:
		_hide_spoiler(image, anim)
	else:
		_display_image(image, anim)
	_fit_image_button()
	show()

## Loads image or animation data referenced by a book config.
static func _config_media(path: String) -> Dictionary:
	var index := int(path.trim_prefix("config://"))
	var media_path: String = globals.config.lines[index].image
	var anim := Animated.load(media_path)
	if anim and anim.frames.is_empty():
		return {}
	var preview := anim.frames[0] if anim else BookConfig.Assets.static_texture(media_path)
	if not preview:
		return {}
	return {"image": preview.get_image(), "animation": anim}

## Reads and decodes an illustration from the current EPUB archive.
func _epub_media(path: String) -> Dictionary:
	var archive := ZIPReader.new()
	if archive.open("user://" + reader.book_id + ".epub") != OK:
		return {}
	var data := archive.read_file(path)
	archive.close()
	if path.get_extension().to_lower() == "gif":
		var anim := Animated.from_data(data)
		if not anim or anim.frames.is_empty():
			return {}
		return {"image": anim.frames[0].get_image(), "animation": anim}
	var image := Image.new()
	var error := ERR_FILE_UNRECOGNIZED
	match path.get_extension().to_lower():
		"png":
			error = image.load_png_from_buffer(data)
		"jpg", "jpeg":
			error = image.load_jpg_from_buffer(data)
		"webp":
			error = image.load_webp_from_buffer(data)
	if error != OK:
		return {}
	return {"image": image, "animation": null}

## Shows the full image and enables enlargement.
func _display_image(image: Image, anim: Animated) -> void:
	if anim:
		set_animation(anim)
	else:
		texture = ImageTexture.create_from_image(image)
	image_button.accessibility_name = "Enlarge illustration"
	image_button.pressed.connect(_enlarge_image)

## Shows a downsampled blur until the reader explicitly reveals the image.
func _hide_spoiler(image: Image, anim: Animated) -> void:
	# Only upload a heavily downsampled preview until the reader opts in.
	var preview := image.duplicate() as Image
	var dimensions := image.get_size()
	var preview_scale := PREVIEW_SIZE / maxi(dimensions.x, dimensions.y)
	var small := Vector2i(Vector2(dimensions) * preview_scale).max(Vector2i.ONE)
	preview.resize(small.x, small.y, Image.INTERPOLATE_TRILINEAR)
	preview.resize(dimensions.x, dimensions.y, Image.INTERPOLATE_BILINEAR)
	texture = ImageTexture.create_from_image(preview)
	image_button.accessibility_name = "Reveal illustration"
	var hint := Helpers._label(image_button, "Tap to reveal", REVEAL_FONT_SIZE)
	hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_theme_stylebox_override("normal", Helpers._style(Constants.INK))
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	image_button.pressed.connect(func():
		hint.queue_free()
		_display_image(image, anim)
	, CONNECT_ONE_SHOT)

## Centers the clickable image bounds while preserving page-turn margins.
func _fit_image_button() -> void:
	# Keep the margins available for normal page turns.
	if not image_button or not texture:
		return
	var ratio := size / texture.get_size()
	image_button.size = texture.get_size() * minf(ratio.x, ratio.y)
	image_button.position = (size - image_button.size) / 2.0

## Opens a full-window illustration and pauses autoplay and narration.
func _enlarge_image() -> void:
	if overlay or not texture:
		return
	reader.playback.auto_timer.paused = true
	reader.playback.narration.pause_voice(true)
	overlay = ColorRect.new()
	overlay.color = Color.BLACK
	overlay.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	Main.instance.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	enlarged = TextureRect.new()
	enlarged.texture = texture
	enlarged.expand_mode = expand_mode
	enlarged.stretch_mode = stretch_mode
	enlarged.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(enlarged)
	enlarged.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## Closes the enlarged view and resumes autoplay and narration.
func close_image() -> void:
	if not overlay:
		return
	overlay.hide()
	overlay.queue_free()
	overlay = null
	enlarged = null
	reader.playback.auto_timer.paused = false
	reader.playback.narration.pause_voice(false)
