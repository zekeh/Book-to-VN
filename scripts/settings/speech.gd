extends Constants

const LANGUAGE_SAMPLE_SIZE := 50

static var _ja := RegEx.create_from_string("[\\x{3040}-\\x{30FF}]")
static var _ko := RegEx.create_from_string("[\\x{AC00}-\\x{D7AF}]")
static var _zh := RegEx.create_from_string("[\\x{4E00}-\\x{9FFF}]")

## Returns platform text-to-speech voices, or an empty list when unsupported.
static func voices() -> Array:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		return []
	return DisplayServer.tts_get_voices()

## Infers Japanese, Korean, Chinese, or English from a text sample.
static func detect_language(sample: String) -> String:
	if _ja.search(sample):
		return "ja"
	if _ko.search(sample):
		return "ko"
	if _zh.search(sample):
		return "zh"
	return "en"

## Selects a valid saved voice or the closest language match for a book.
static func choose(enabled: bool, selected: String, passages: PackedStringArray) -> String:
	if not enabled:
		return ""
	if OS.has_feature("windows") and selected.begins_with("sapi:"):
		return selected
	var available := voices()
	if available.is_empty():
		return ""
	for voice in available:
		if voice.id == selected:
			return voice.id
	var language := detect_language("\n".join(passages.slice(0, LANGUAGE_SAMPLE_SIZE)))
	for voice in available:
		if voice.language.begins_with(language):
			return voice.id
	return available[0].id
