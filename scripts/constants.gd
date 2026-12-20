class_name Constants
extends RefCounted

const DEFAULT_DIRS := {
	"books": "res://books/", "backgrounds": "res://backgrounds/",
	"fonts": "res://fonts/", "music": "res://music/",
}
const IMPORT_HISTORY := "user://auto_imports.cfg"
const CREAM = Color("fff3d9")
const INK = Color("18243bef")
const FONT_SIZE = 24
const FONT_PREVIEW := """あのイーハトーヴォの
すきとおった風、
夏でも底に冷たさをもつ青いそら、
うつくしい森で飾られたモリーオ市、
郊外のきうきらひかる草の波。
紙达飴葛銷鯖解噌著
ABCDEFGHIJKLM
abcdefghijklm
1234567890"""
const FONT_TYPES := ["ttf", "otf", "ttc", "woff", "woff2"]
const IMAGE_TYPES := ["png", "jpg", "jpeg", "webp", "gif"]
const AUDIO_TYPES := ["ogg", "mp3", "wav"]
const BOOK_TYPES := ["epub", "srt"]
const CONFIG_PATH := "user://settings.cfg"
const MIN_SIZE := 14
const MAX_SIZE := 48
const DEFAULT_READING_SPEED := 12000
const MAX_READING_SPEED := 100000
const NVL_STEPS := [1, 2, 3, 4, 5, 6]
const DEFAULT_WINDOW := Vector2i(1100, 700)
const WINDOW_SIZES := [Vector2i(480, 800), Vector2i(800, 600), DEFAULT_WINDOW,
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i.ZERO]
const NVL_PAGE_SIZE := 6
const BACK_TAP_FRACTION := 0.2
const CHAPTER_INTRO_SECONDS := 2.0
const MIN_Y_SIZE := 46
const MIN_X_SIZE := 76

const MSEC_PER_SEC := 1000
const SECONDS_PER_MINUTE := 60
const SECONDS_PER_HOUR := 60 * SECONDS_PER_MINUTE
const PERCENT_SCALE := 100
const VOLUME_MAX := PERCENT_SCALE
const DEFAULT_MUSIC_VOLUME := 40
const DEFAULT_NVL_STEP := 3
const HINT_FONT_SIZE := 16
const SMALL_FONT_SIZE := 17
const BUTTON_FONT_SIZE := 18
const LABEL_FONT_SIZE := 20
const SECTION_FONT_SIZE := 22
const TITLE_FONT_SIZE := 32
const ROW_GAP := 8
