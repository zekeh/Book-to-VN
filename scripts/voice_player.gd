extends AudioStreamPlayer

signal decode_failed
signal passage_finished

var generation := 0
var completed := false
var speaking := false
var speech_backend: Node

var clip_mode := false

## Connects clip, Windows SAPI, and platform speech completion callbacks.
func _ready() -> void:
	set_process(false)
	finished.connect(_clip_finished)
	settings.windows_speech.finished.connect(_speech_finished)
	settings.windows_speech.failed.connect(_speech_failed)
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		DisplayServer.tts_set_utterance_callback(DisplayServer.TTS_UTTERANCE_ENDED, _speech_finished)

## Starts speech using SAPI or the platform TTS backend and honors paused processing.
func speak(text: String, voice: String, volume: int) -> void:
	speaking = true
	if voice.begins_with("sapi:"):
		speech_backend = settings.windows_speech
		speech_backend.speak(text, voice, volume, generation)
	else:
		speech_backend = null
		DisplayServer.tts_speak(text, voice, volume, 1.0, 1.0, generation)
	if process_mode == Node.PROCESS_MODE_DISABLED:
		pause_voice(true)

## Reports failure only for the current speech generation.
func _speech_failed(id: int) -> void:
	if speaking and id == generation:
		speaking = false
		decode_failed.emit()

## Finishes only the current speech generation, ignoring stale callbacks.
func _speech_finished(id: int) -> void:
	# A stopped page can finish asynchronously after a turn or Replay.
	if speaking and id == generation:
		speaking = false
		completed = true
		passage_finished.emit()

## Pauses or resumes speech and this node’s processing.
func pause_voice(paused: bool) -> void:
	process_mode = Node.PROCESS_MODE_DISABLED if paused else Node.PROCESS_MODE_INHERIT
	if speaking:
		if speech_backend:
			settings.windows_speech.pause_voice(paused)
		elif paused:
			DisplayServer.tts_pause()
		else:
			DisplayServer.tts_resume()

## Emits completion for a played voice clip.
func _clip_finished() -> void:
	if clip_mode:
		completed = true
		passage_finished.emit()

## Invalidates callbacks and stops speech, clips, and the current stream.
func cancel() -> void:
	generation += 1
	if speaking:
		speaking = false
		if speech_backend:
			settings.windows_speech.stop()
		else:
			DisplayServer.tts_stop()
	completed = false
	clip_mode = false
	stop()
	stream = null

## Plays a voice clip once, disabling any imported music looping.
func play_clip(clip: AudioStream) -> void:
	cancel()
	# Imported audio may be set to loop as music. Never loop a spoken line.
	if clip is AudioStreamWAV and clip.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		clip = clip.duplicate()
		clip.loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif (clip is AudioStreamMP3 or clip is AudioStreamOggVorbis) and clip.loop:
		clip = clip.duplicate()
		clip.loop = false
	clip_mode = true
	stream = clip
	play()
