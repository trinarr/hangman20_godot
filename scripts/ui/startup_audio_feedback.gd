extends Node
## Only the consent popup needs audio before Main's background load completes.
signal cue_requested(cue: StringName)

const SOUND_SETTING_INDEX: int = 3
const POPUP_CLIPS := {
	&"click": preload("res://audio/tap.wav"),
	&"popup_open": preload("res://audio/open.wav"),
	&"popup_close": preload("res://audio/close.wav"),
}

var _voices: Dictionary[StringName, AudioStreamPlayer] = {}

func enabled() -> bool:
	return GameState.settings.size() > SOUND_SETTING_INDEX and int(GameState.settings[SOUND_SETTING_INDEX]) == 2

func stop_all() -> void:
	for player: AudioStreamPlayer in _voices.values():
		player.stop()

func request(cue: StringName, _index: int = 0) -> void:
	if enabled() and is_inside_tree():
		_play(cue, &"ui", POPUP_CLIPS[cue], 1.0)

func _play(cue: StringName, channel: StringName, stream: AudioStream, pitch: float) -> void:
	var player: AudioStreamPlayer = _voices.get(channel)
	if player == null:
		player = AudioStreamPlayer.new()
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(player)
		_voices[channel] = player
	player.stream = stream
	player.pitch_scale = pitch
	player.play()
	cue_requested.emit(cue)

func play_click() -> void:
	request(&"click")

func play_popup_open() -> void:
	request(&"popup_open")
