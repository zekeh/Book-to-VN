extends Control

const MIN_RUBY_SIZE := 8
const RUBY_SCALE := 0.46
const LAYOUT_FRAMES := 3
const BASELINE_GAP := 0.12
const HOVER_PADDING := 2.0

var label: Label
var annotations := []
var hover_enabled := false
var click_enabled := false
var hover_group := Vector2i(-1, -1)
var clicked_group := Vector2i(-1, -1)
var _warmup := 0

## Calculates a readable furigana size from the main font size.
static func font_size(base_size: int) -> int:
	return maxi(MIN_RUBY_SIZE, roundi(base_size * RUBY_SCALE))

## Returns vertical space reserved above horizontal text for furigana.
static func reserve_height(base_size: int) -> int:
	return font_size(base_size) + 2

## Merges adjacent segments of one ruby group without joining separate groups.
static func append_reading(runs: Array, annotation: Dictionary, bounds: Vector2, y := 0.0) -> void:
	# Only join consecutive pairs on this row or column, never neighboring ruby elements.
	if annotation.get("joined", false) and not runs.is_empty() and runs[-1].end == annotation.start \
			and absf(runs[-1].y - y) <= 1.0:
		runs[-1].bounds.y = bounds.y
		runs[-1].reading += annotation.reading
	else:
		runs.append({"bounds": bounds, "y": y, "reading": annotation.reading})
	runs[-1].end = annotation.end

## Configures a noninteractive full-area drawing overlay.
func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	set_process(false)

## Targets a Label and replaces the annotations drawn above its text.
func configure(target: Label, items: Array, on_hover := false, on_click := false) -> void:
	label = target
	annotations = items
	hover_enabled = on_hover
	click_enabled = on_click
	hover_group = Vector2i(-1, -1)
	clicked_group = Vector2i(-1, -1)
	visible = not items.is_empty()
	_invalidate()
	if not label.resized.is_connected(_invalidate):
		label.resized.connect(_invalidate)

## Updates the joined ruby group whose base text contains the mouse.
func update_hover(viewport_point: Vector2) -> void:
	var next := Vector2i(-1, -1)
	if hover_enabled:
		var index := _annotation_at_viewport(viewport_point)
		if index >= 0:
			next = _joined_group(index)
	if next != hover_group:
		hover_group = next
		queue_redraw()

## Reports whether a click or tap starts on an annotated word.
func click_hit(viewport_point: Vector2) -> bool:
	return click_enabled and _annotation_at_viewport(viewport_point) >= 0

## Toggles the clicked reading and reports whether the input was consumed.
func toggle_click(viewport_point: Vector2) -> bool:
	if not click_enabled:
		return false
	var index := _annotation_at_viewport(viewport_point)
	if index < 0:
		return false
	var group := _joined_group(index)
	clicked_group = Vector2i(-1, -1) if clicked_group == group else group
	queue_redraw()
	return true

## Finds the annotation at a viewport position, respecting clipping and visibility.
func _annotation_at_viewport(viewport_point: Vector2) -> int:
	if not is_instance_valid(label) or not label.is_visible_in_tree() or not _inside_scroll(viewport_point):
		return -1
	var point: Vector2 = label.get_global_transform_with_canvas().affine_inverse() * viewport_point
	return _annotation_at(point)

## Reports whether the pointer is inside the clipped text scroll area.
func _inside_scroll(viewport_point: Vector2) -> bool:
	var node: Node = label.get_parent()
	while node:
		if node is ScrollContainer:
			var point: Vector2 = node.get_global_transform_with_canvas().affine_inverse() * viewport_point
			return Rect2(Vector2.ZERO, node.size).has_point(point)
		node = node.get_parent()
	return true

## Finds the annotation whose base glyph bounds contain a Label-local point.
func _annotation_at(point: Vector2) -> int:
	for item in annotations.size():
		var annotation: Dictionary = annotations[item]
		var start := clampi(annotation.start, 0, label.text.length())
		var end := clampi(annotation.end, start, label.text.length())
		for character in range(start, end):
			var rect := label.get_character_bounds(character)
			if rect.size.x > 0 and rect.size.y > 0 and rect.grow(HOVER_PADDING).has_point(point):
				return item
	return -1

## Expands one segment to the complete ruby group encoded by adjacent rb/rt pairs.
func _joined_group(index: int) -> Vector2i:
	var first := index
	while first > 0 and annotations[first].get("joined", false):
		first -= 1
	var end := index + 1
	while end < annotations.size() and annotations[end].get("joined", false):
		end += 1
	return Vector2i(first, end)

## Schedules redraws while Godot’s character bounds settle.
func _invalidate() -> void:
	_warmup = LAYOUT_FRAMES
	set_process(true)
	queue_redraw()

## Redraws for a few frames after configuration or resizing.
func _process(_delta: float) -> void:
	queue_redraw()
	_warmup -= 1
	if _warmup <= 0:
		set_process(false)

## Draws every furigana segment using the target Label’s typography.
func _draw() -> void:
	if not is_instance_valid(label) or annotations.is_empty():
		return
	var font := label.get_theme_font("font")
	var base_size := label.get_theme_font_size("font_size")
	var ruby_size := font_size(base_size)
	var color := label.get_theme_color("font_color")
	var outline_size := label.get_theme_constant("outline_size")
	var outline_color := label.get_theme_color("font_outline_color")
	for segment in _reading_segments():
		_draw_reading(segment, font, ruby_size, color, outline_size, outline_color)

## Reports whether reveal mode is off or a trigger selected this annotation.
func _annotation_visible(index: int) -> bool:
	if not hover_enabled and not click_enabled:
		return true
	for group in [hover_group, clicked_group]:
		if group.x >= 0 and index >= group.x and index < group.y:
			return true
	return false

## Converts character spans into joined per-line reading bounds.
func _reading_segments() -> Array:
	var runs := []
	for index in annotations.size():
		if not _annotation_visible(index):
			continue
		var annotation: Dictionary = annotations[index]
		var start := clampi(annotation.start, 0, label.text.length())
		var end := clampi(annotation.end, start, label.text.length())
		if end <= start:
			continue
		for segment in _line_segments(start, end):
			append_reading(runs, annotation, Vector2(segment.left, segment.right), segment.y)
	return runs

## Finds the horizontal bounds of a span on each wrapped text line.
func _line_segments(start: int, end: int) -> Array:
	var segments := []
	for index in range(start, end):
		var rect := label.get_character_bounds(index)
		if rect.size.x <= 0:
			continue
		if segments.is_empty() or absf(rect.position.y - segments[-1].y) > 1.0:
			segments.append({
				"left": rect.position.x,
				"right": rect.end.x,
				"y": rect.position.y,
			})
		else:
			segments[-1].left = minf(segments[-1].left, rect.position.x)
			segments[-1].right = maxf(segments[-1].right, rect.end.x)
	return segments

## Centers one reading and its outline over its base-text bounds.
func _draw_reading(segment: Dictionary, font: Font, ruby_size: int,
		color: Color, outline_size: int, outline_color: Color) -> void:
	var reading: String = segment.reading
	var width: float = font.get_string_size(reading, HORIZONTAL_ALIGNMENT_LEFT, -1, ruby_size).x
	var center: float = (segment.bounds.x + segment.bounds.y) / 2.0
	var baseline := Vector2(center - width / 2.0, segment.y - maxf(1.0, ruby_size * BASELINE_GAP))
	if outline_size > 0:
		draw_string_outline(font, baseline, reading, HORIZONTAL_ALIGNMENT_LEFT, -1,
			ruby_size, maxi(1, outline_size / 2), outline_color)
	draw_string(font, baseline, reading, HORIZONTAL_ALIGNMENT_LEFT, -1, ruby_size, color)
