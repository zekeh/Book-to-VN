extends AnimatedView

const REVEAL_FONT_SIZE := 15

const PREVIEW_SIZE := 10.0
const NVL_RATIO := 0.65
const ADV_RATIO := 1.5

var book_id: String
var reveal_button: TextureButton
var image_path := ""

func _init(reader: Reader) -> void:
	book_id = reader.book_id
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_stretch_ratio = NVL_RATIO if settings.nvl_mode else ADV_RATIO
	visible = not settings.nvl_mode
	gui_input.connect(reader.controls._tap.bind(self))
	resized.connect(_fit_reveal_button)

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

func set_image(path: String) -> void:
	if path == image_path:
		return
	image_path = path
	_clear_reveal_button()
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
	if settings.blur_images:
		_hide_spoiler(image, anim)
	else:
		_display_image(image, anim)
		show()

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

func _epub_media(path: String) -> Dictionary:
	var archive := ZIPReader.new()
	if archive.open("user://" + book_id + ".epub") != OK:
		return {}
	var data := archive.read_file(path)
	archive.close()
	if path.get_extension().to_lower() == "gif":
		var anim := Animated.from_data(data, path)
		if not anim or anim.frames.is_empty():
			return {}
		return {"image": anim.frames[0].get_image(), "animation": anim}
	var image := Image.new()
	var error := image.load_png_from_buffer(data) if path.get_extension().to_lower() == "png" \
		else image.load_jpg_from_buffer(data)
	if error != OK:
		return {}
	return {"image": image, "animation": null}

func _display_image(image: Image, anim: Animated) -> void:
	if anim:
		set_animation(anim)
	else:
		texture = ImageTexture.create_from_image(image)

func _hide_spoiler(image: Image, anim: Animated) -> void:
	# Only upload a heavily downsampled preview until the reader opts in.
	var preview := image.duplicate() as Image
	var dimensions := image.get_size()
	var preview_scale := PREVIEW_SIZE / maxi(dimensions.x, dimensions.y)
	var small := Vector2i(Vector2(dimensions) * preview_scale).max(Vector2i.ONE)
	preview.resize(small.x, small.y, Image.INTERPOLATE_TRILINEAR)
	preview.resize(dimensions.x, dimensions.y, Image.INTERPOLATE_BILINEAR)
	texture = ImageTexture.create_from_image(preview)
	# Consume the reveal click instead of passing it to page navigation.
	reveal_button = TextureButton.new()
	reveal_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_child(reveal_button)
	var hint := Helpers._label(reveal_button, "Tap to reveal", REVEAL_FONT_SIZE)
	hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_theme_stylebox_override("normal", Helpers._style(Constants.INK))
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	reveal_button.pressed.connect(func():
		_display_image(image, anim)
		_clear_reveal_button()
	)
	_fit_reveal_button()

func _clear_reveal_button() -> void:
	if is_instance_valid(reveal_button):
		reveal_button.hide()
		reveal_button.queue_free()
		reveal_button = null

func _fit_reveal_button() -> void:
	if not is_instance_valid(reveal_button) or not texture:
		return
	var ratio := size / texture.get_size()
	reveal_button.size = texture.get_size() * minf(ratio.x, ratio.y)
	reveal_button.position = (size - reveal_button.size) / 2.0
