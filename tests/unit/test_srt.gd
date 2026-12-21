extends "res://tests/test_case.gd"

## Verifies cue parsing, millisecond precision, and state reset between books.
func run(_tree: SceneTree) -> void:
	var folder := temp_folder("srt")
	var path := folder.path_join("sample.srt")
	_check_valid_parse(path)
	_check_replacement_parse(path)
	_check_audio_reset()

## Checks valid cues, skipped reversed cues, entity cleanup, and fractional times.
func _check_valid_parse(path: String) -> void:
	write_text(path, """1
00:00:01,250 --> 00:00:03,5
<b>Hello</b> &amp; goodbye

2
00:00:04,000 --> 00:00:03,000
Invalid reversed cue

3
00:01:00.000 --> 00:01:02.000
Second passage
""")
	check(SRT.read_book(path), "Valid SRT was rejected")
	check(SRT.passages.size() == 2, "Expected two valid cues")
	check(SRT.passages[0] == "Hello & goodbye", "Tags or XML entities were not cleaned")
	check(SRT.starts[0] == 1250 and SRT.ends[0] == 3500, "Fractional milliseconds were parsed incorrectly")
	check(SRT.ends[1] == 62000, "Minute/second conversion was incorrect")

## Checks that loading a replacement book clears prior cue arrays.
func _check_replacement_parse(path: String) -> void:
	write_text(path, "1\n00:00:00,000 --> 00:00:01,000\nOnly cue\n")
	check(SRT.read_book(path), "Replacement SRT was rejected")
	check(SRT.passages.size() == 1 and SRT.starts.size() == 1 and SRT.ends.size() == 1,
		"SRT static arrays retained cues from the previous parse")
	check(SRT.passages[0] == "Only cue", "Replacement SRT contains stale text")

## Checks that missing audio clears previously discovered chapter metadata.
func _check_audio_reset() -> void:
	SRT.chapter_starts = PackedInt32Array([4])
	SRT.chapter_titles = PackedStringArray(["Old"])
	SRT.read_audio_chapters("")
	check(SRT.chapter_starts.is_empty() and SRT.chapter_titles.is_empty(),
		"Missing audio did not reset chapter metadata")
