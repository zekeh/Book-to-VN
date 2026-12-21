extends Node

const LINE_FEED := 10

signal voices_ready
signal finished(id: int)
signal failed(id: int)
signal reading_ready(id: int, text: String)

# Godot uses OneCore instead of SAPI 5 when both are present. Keep one
# SAPI session for the picker and playback. Book text is stdin data only.
const BRIDGE := """
$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$reader = [IO.StreamReader]::new([Console]::OpenStandardInput(), $utf8)
$voice = New-Object -ComObject SAPI.SpVoice
$tokens = @{}
$voices = @(foreach ($token in $voice.GetVoices()) {
    $id = 'sapi:' + $token.Id
    $tokens[$id] = $token
    $lang = ''
    try {
        $lcid = [Convert]::ToInt32($token.GetAttribute('Language').Split(';')[0], 16)
        $lang = [Globalization.CultureInfo]::GetCultureInfo($lcid).Name
    } catch {}
    @{id=$id; name=$token.GetDescription(); language=$lang}
})
[Console]::WriteLine((ConvertTo-Json -InputObject $voices -Compress))
$active = 0
$analyzer = [type]('Windows.Globalization.JapanesePhoneticAnalyzer, ' +
    'Windows.Globalization, ContentType=WindowsRuntime')
while ($true) {
    $read = $reader.ReadLineAsync()
    while ($active -and !$read.IsCompleted) {
        if ($voice.WaitUntilDone(50)) {
            [Console]::WriteLine($active)
            $active = 0
        }
    }
    $line = $read.Result
    if ($null -eq $line) { break }
    $cmd = ConvertFrom-Json -InputObject $line
    try {
        switch ($cmd.action) {
            'reading' {
                # JapanesePhoneticAnalyzer silently returns nothing at 100+ characters.
                $reading = ''
                foreach ($piece in @($cmd.text)) {
                    $words = $analyzer::GetWords([string]$piece)
                    $reading += ($words.YomiText -join '')
                }
                $reply = @{id=$cmd.id; text=$reading}
                [Console]::WriteLine((ConvertTo-Json -InputObject $reply -Compress))
            }
            'speak' {
                if (!$tokens.ContainsKey($cmd.voice)) { throw 'Voice unavailable' }
                $voice.Voice = $tokens[$cmd.voice]
                $voice.Volume = $cmd.volume
                # Async, purge previous speech, and treat book text as plain text.
                $null = $voice.Speak($cmd.text, 19)
                $active = $cmd.id
            }
            'pause' { if ($active) { $voice.Pause() } }
            'resume' { if ($active) { $voice.Resume() } }
            'stop' {
                $active = 0
                $null = $voice.Speak('', 3)
            }
        }
    } catch {
        [Console]::WriteLine(-[int]$cmd.id)
        $active = 0
    }
}
"""

var voices: Array = []
var _process_info := {}
var _buffer := PackedByteArray()
var _ready_for_speech := false
var _active := 0
var _pending := {}
var _paused := false

## Disables polling until the PowerShell speech bridge is started.
func _ready() -> void:
	set_process(false)

## Starts one persistent SAPI PowerShell process when available on Windows.
func start() -> void:
	if not OS.has_feature("windows") or not _process_info.is_empty():
		return
	var exe := OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
	if not FileAccess.file_exists(exe):
		return
	_process_info = OS.execute_with_pipe(exe, ["-NoProfile", "-NonInteractive", "-Command", BRIDGE])
	set_process(not _process_info.is_empty())

## Queues a SAPI utterance with its generation ID and volume.
func speak(text: String, voice: String, volume: int, id: int) -> void:
	_request({"action": "speak", "voice": voice, "text": text, "volume": volume}, id)

## Requests Japanese phonetic readings for text pieces.
func request_reading(pieces: PackedStringArray, id: int) -> void:
	_request({"action": "reading", "text": Array(pieces)}, id)

## Starts the bridge and queues work until its voice inventory is ready.
func _request(command: Dictionary, id: int) -> void:
	start()
	_active = id
	# Drain the voice list first: a large inventory can fill the output pipe.
	if not _ready_for_speech and not _process_info.is_empty():
		_pending = command
	else:
		_send(command)

## Pauses or resumes the active utterance after pending startup work.
func pause_voice(paused: bool) -> void:
	_paused = paused
	if _active and _pending.is_empty():
		_send({"action": "pause" if paused else "resume"})

## Stops speech and clears pending work, pause state, and the active generation.
func stop() -> void:
	if _active and _pending.is_empty():
		_active = 0
		_send({"action": "stop"})
		set_process(false)
	_pending = {}
	_active = 0
	_paused = false

## Writes one JSON command to the bridge or reports a broken pipe.
func _send(command: Dictionary) -> void:
	command.id = _active
	if _process_info.is_empty() or not _process_info.stdio.store_line(JSON.stringify(command)):
		_failed()
	else:
		set_process(true)

## Clears speech state and emits failure for the active generation.
func _failed() -> void:
	var id := _active
	_active = 0
	_pending = {}
	_paused = false
	if id:
		failed.emit(id)

## Drains bridge output line by line and detects process termination.
func _process(_delta: float) -> void:
	if not OS.is_process_running(_process_info.pid):
		set_process(false)
		_process_info.clear()
		_buffer.clear()
		_ready_for_speech = false
		voices.clear()
		_failed()
		return
	var pipe: FileAccess = _process_info.stdio
	var available := pipe.get_length()
	if not available:
		return
	_buffer.append_array(pipe.get_buffer(available))
	var newline := _buffer.find(LINE_FEED)
	while newline >= 0:
		var line := _buffer.slice(0, newline).get_string_from_utf8().strip_edges()
		_buffer = _buffer.slice(newline + 1)
		_handle_line(line)
		newline = _buffer.find(LINE_FEED)
	set_process(not _ready_for_speech or _active != 0)

## Handles voice inventory, reading replies, completion IDs, and failure IDs.
func _handle_line(line: String) -> void:
	if not _ready_for_speech:
		_read_voices(line)
	elif line.begins_with("{"):
		var reply: Dictionary = JSON.parse_string(line)
		if _active and reply.id == _active:
			_active = 0
			reading_ready.emit(int(reply.id), reply.text)
	elif _active and line.to_int() == _active:
		_active = 0
		finished.emit(line.to_int())
	elif _active and line.to_int() == -_active:
		_failed()

## Parses the initial voice list and releases any queued speech request.
func _read_voices(line: String) -> void:
	var result: Variant = JSON.parse_string(line)
	if not result is Array:
		return
	voices = result
	_ready_for_speech = true
	voices_ready.emit()
	if _pending.is_empty():
		return
	_send(_pending)
	_pending = {}
	if _paused:
		pause_voice(true)

## Kills the bridge so no SAPI speech can outlive the application.
func _exit_tree() -> void:
	# Kill the bridge outright so a long SAPI utterance cannot linger.
	if not _process_info.is_empty() and _process_info.has("pid"):
		OS.kill(_process_info.pid)
	_process_info.clear()
