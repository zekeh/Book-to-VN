class_name AnimatedView
extends TextureRect

var animation: Animated
var frame_index := 0
var frame_elapsed := 0.0

## Replaces the animation, resets timing, and updates or clears the texture.
func set_animation(anim: Animated) -> void:
	animation = anim
	frame_index = 0
	frame_elapsed = 0.0
	texture = anim.frames[0] if anim and not anim.frames.is_empty() else null

## Displays an animated GIF when available and otherwise a static image.
func set_media(path: String) -> void:
	var anim := Animated.load(path)
	if anim and not anim.frames.is_empty():
		set_animation(anim)
	else:
		set_animation(null)
		texture = null if path.is_empty() else BookConfig.Assets.static_texture(path)

## Advances visible animation frames according to their durations.
func _process(delta: float) -> void:
	if animation == null or animation.frames.is_empty() or animation.durations.is_empty() or not is_visible_in_tree():
		return
	frame_elapsed += delta * Constants.MSEC_PER_SEC
	while frame_elapsed >= maxi(animation.durations[frame_index], 1):
		frame_elapsed -= maxi(animation.durations[frame_index], 1)
		frame_index = (frame_index + 1) % animation.frames.size()
		texture = animation.frames[frame_index]
