extends Control

const MIN_RUBY_SIZE := 8
const RUBY_SCALE := 0.46
const LAYOUT_FRAMES := 3
const BASELINE_GAP := 0.12

var label: Label
var annotations := []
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
func configure(target: Label, items: Array) -> void:
	label = target
	annotations = items
	visible = not items.is_empty()
	_invalidate()
	if not label.resized.is_connected(_invalidate):
		label.resized.connect(_invalidate)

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

## Converts character spans into joined per-line reading bounds.
func _reading_segments() -> Array:
	var runs := []
	for annotation in annotations:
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
