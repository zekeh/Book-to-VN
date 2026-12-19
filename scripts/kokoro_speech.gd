extends AudioStreamPlayer

signal page_finished(id: int)
signal failed(id: int)

const MODEL_DIR := "plugins/godot_kokoro/models"
const CACHE_LIMIT := 16 * 1024 * 1024
# Speaker order in Sherpa-ONNX's Kokoro v1.0 voices.bin (54 speakers).
const SPEAKERS := [
	"af_alloy", "af_aoede", "af_bella", "af_heart", "af_jessica", "af_kore", "af_nicole",
	"af_nova", "af_river", "af_sarah", "af_sky", "am_adam", "am_echo", "am_eric",
	"am_fenrir", "am_liam", "am_michael", "am_onyx", "am_puck", "am_santa",
	"bf_alice", "bf_emma", "bf_isabella", "bf_lily", "bm_daniel", "bm_fable", "bm_george",
	"bm_lewis", "ef_dora", "em_alex", "ff_siwis", "hf_alpha", "hf_beta", "hm_omega",
	"hm_psi", "if_sara", "im_nicola", "jf_alpha", "jf_gongitsune", "jf_nezumi",
	"jf_tebukuro", "jm_kumo", "pf_dora", "pm_alex", "pm_santa", "zf_xiaobei", "zf_xiaoni",
	"zf_xiaoxiao", "zf_xiaoyi", "zm_yunjian", "zm_yunxi", "zm_yunxia", "zm_yunyang", "em_santa",
]
const LANGUAGES := {
	"a": "en-us", "b": "en-gb", "e": "es", "f": "fr", "h": "hi",
	"i": "it", "j": "ja", "p": "pt-br", "z": "zh",
}

var _worker := Thread.new()
var _engine: Node
var _language := ""
var _id := 0
var _generating := 0
var _speaker := 0
var _parts := PackedStringArray()
var _queued: AudioStreamWAV
var _waiting_for_kana := false
var _warmup := Timer.new()
var _pending_language := ""
var _cache: Dictionary[String, AudioStreamWAV] = {}
var _cache_bytes := 0
var _generating_key := ""

static func _folder() -> String:
	var root := ProjectSettings.globalize_path("res://") if OS.has_feature("editor") \
		else OS.get_executable_path().get_base_dir()
	return root.path_join(MODEL_DIR)

static func _speaker_language(speaker: int) -> String:
	if speaker < 0 or speaker >= SPEAKERS.size():
		return ""
	return LANGUAGES[SPEAKERS[speaker][0]]

static func _voice_language(voice: String) -> String:
	return _speaker_language(SPEAKERS.find(voice.trim_prefix("kokoro:")))

static func voices() -> Array:
	if not ClassDB.class_exists("TextToSpeech"):
		return []
	var folder := _folder()
	for file in ["model.onnx", "voices.bin", "tokens.txt", "espeak-ng-data/phontab"]:
		if not FileAccess.file_exists(folder.path_join(file)):
			return []
	var table := FileAccess.open(folder.path_join("voices.bin"), FileAccess.READ)
	if not table:
		return []
	var count := mini(SPEAKERS.size(), table.get_length() / (510 * 256 * 4))
	var result := []
	for i in count:
		var key: String = SPEAKERS[i]
		var label := key.get_slice("_", 1).capitalize()
		result.append({"id": "kokoro:" + key, "name": label, "language": _speaker_language(i)})
	return result

func _ready() -> void:
	set_process(false)
	finished.connect(_advance)
	settings.windows_speech.reading_ready.connect(_reading_ready)
	# Let the user finish choosing a voice before loading a different language.
	_warmup.one_shot = true
	_warmup.wait_time = 0.5
	_warmup.timeout.connect(_prepare_voice)
	add_child(_warmup)
	settings.speech_changed.connect(_schedule_warmup)
	_prepare_voice()

func _schedule_warmup() -> void:
	_pending_language = ""
	_warmup.start()

func _prepare_voice() -> void:
	if not settings.tts_enabled or not settings.tts_voice.begins_with("kokoro:") or voices().is_empty():
		return
	_pending_language = _voice_language(settings.tts_voice)
	if _pending_language.is_empty():
		return
	if _pending_language == "ja":
		settings.windows_speech.start()
	_start_warmup()

func _start_warmup() -> void:
	if _pending_language.is_empty() or _worker.is_started() or _id:
		return
	var lang := _pending_language
	_pending_language = ""
	if _language != lang:
		_generating = 0
		if _worker.start(_load_model.bind(lang)) == OK:
			set_process(true)

func speak(text: String, voice: String, volume: int, id: int) -> void:
	_id = id
	_speaker = SPEAKERS.find(voice.trim_prefix("kokoro:"))
	volume_linear = volume / 100.0
	if _speaker < 0:
		_fail()
		return
	# Sherpa treats kanji as Chinese, even with the Japanese eSpeak voice.
	if voice.begins_with("kokoro:j"):
		_waiting_for_kana = true
		settings.windows_speech.request_reading(_reading_pieces(text), id)
	else:
		_reading_ready(id, text)

# WindowsJapanesePhoneticAnalyzer returns no words at 100 characters or more.
static func _reading_pieces(text: String) -> PackedStringArray:
	var pieces := PackedStringArray()
	while text.length() > 99:
		var cut := 99
		while cut > 40 and not "。！？\n".contains(text[cut - 1]):
			cut -= 1
		if cut == 40:
			cut = 99
		pieces.append(text.left(cut))
		text = text.substr(cut)
	if not text.is_empty():
		pieces.append(text)
	return pieces

func _reading_ready(id: int, text: String) -> void:
	if _id != id:
		return
	_waiting_for_kana = false
	var cjk: bool = ["j", "z"].has(SPEAKERS[_speaker][0])
	_parts.append_array(_speech_parts(text.strip_edges(), cjk))
	_advance()

# Start on a short sentence, then grow the lookahead as audio plays.
static func _speech_parts(text: String, cjk: bool) -> PackedStringArray:
	var parts := PackedStringArray()
	var limit := 36 if cjk else 90
	while text.length() > limit:
		var cut := limit
		var minimum := limit / 3
		while cut > minimum and not ".!?。！？\n".contains(text[cut - 1]):
			cut -= 1
		if cut == minimum:
			cut = limit
			var pause := maxi(text.rfind(" ", limit), text.rfind("、", limit - 1))
			if pause > minimum:
				cut = pause + 1
		parts.append(text.left(cut))
		text = text.substr(cut).strip_edges()
		limit = clampi(cut + cut / 2, limit, 90 if cjk else 200)
	if not text.is_empty():
		parts.append(text)
	return parts

func cancel() -> void:
	if _waiting_for_kana:
		settings.windows_speech.stop()
	_waiting_for_kana = false
	_id = 0
	_parts.clear()
	_queued = null
	stop()
	stream = null
	_start_warmup()

func _advance() -> void:
	if not _id or _waiting_for_kana:
		return
	if not playing and _queued:
		stream = _queued
		_queued = null
		play()
	if _worker.is_started() and _generating == _id:
		return
	if not _parts.is_empty() and not _queued:
		var key := str(_speaker) + ":" + _parts[0]
		if _cache.has(key):
			_queued = _cache[key]
			_parts.remove_at(0)
			_advance()
			return
		if _worker.is_started():
			return
		_generating = _id
		_generating_key = key
		var text := _parts[0]
		_parts.remove_at(0)
		if _worker.start(_generate.bind(text, _speaker)) != OK:
			_fail()
			return
		set_process(true)
	elif not playing:
		var done := _id
		_id = 0
		page_finished.emit(done)
		_start_warmup()

func _process(_delta: float) -> void:
	if _worker.is_alive():
		return
	set_process(false)
	var result: Variant = _worker.wait_to_finish()
	if _generating and _id == _generating:
		var audio := result as AudioStreamWAV
		if not audio:
			_fail()
			return
		_cache_audio(_generating_key, audio)
		_queued = audio
	_advance()
	_start_warmup()

func _cache_audio(key: String, audio: AudioStreamWAV) -> void:
	var bytes := audio.data.size()
	if bytes > CACHE_LIMIT:
		return
	while _cache_bytes + bytes > CACHE_LIMIT:
		var oldest: String = _cache.keys()[0]
		_cache_bytes -= _cache[oldest].data.size()
		_cache.erase(oldest)
	_cache[key] = audio
	_cache_bytes += bytes

func _fail() -> void:
	var id := _id
	cancel()
	failed.emit(id)

# Only this worker touches the detached extension node. Model loading and
# synthesis are both blocking, so neither runs on the UI thread.
func _load_model(lang: String) -> bool:
	if not _engine:
		_engine = ClassDB.instantiate("TextToSpeech")
		_engine.set_num_threads(clampi(OS.get_processor_count() / 2, 1, 4))
		_engine.set_max_sentences(1)
	if _language != lang:
		var folder := _folder()
		var lexicon := folder.path_join("lexicon-zh.txt") if lang == "zh" else ""
		_engine.load_model(folder.path_join("model.onnx"), folder.path_join("voices.bin"),
			folder.path_join("tokens.txt"), folder.path_join("espeak-ng-data"), lexicon, "", lang)
		if not _engine.is_model_loaded():
			_language = ""
			return false
		_language = lang
	return true

func _generate(text: String, speaker: int) -> AudioStreamWAV:
	if not _load_model(_speaker_language(speaker)):
		return null
	_engine.set_speaker_id(speaker)
	return _engine.speak(text)

func _exit_tree() -> void:
	if _worker.is_started():
		_worker.wait_to_finish()
	if _engine:
		_engine.free()
