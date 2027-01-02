extends "res://scripts/ui/startup_audio_feedback.gd"
## Bounded voices owned by the active screen. UI actions replace the tap in
## the same frame. Reward sounds can overlap the result jingle.
const CLIPS := {
	&"click": POPUP_CLIPS[&"click"],
	&"popup_open": POPUP_CLIPS[&"popup_open"],
	&"popup_close": POPUP_CLIPS[&"popup_close"],
	&"reel": preload("res://audio/reel.wav"),
	&"correct": preload("res://audio/correct.wav"),
	&"wrong": preload("res://audio/wrong.wav"),
	&"word": preload("res://audio/word.wav"),
	&"win": preload("res://audio/win.wav"),
	&"defeat": preload("res://audio/defeat.wav"),
	&"star": preload("res://audio/star.wav"),
	&"coin": preload("res://audio/coin.wav"),
	&"shake": preload("res://audio/shake.wav"),
	&"burst": preload("res://audio/burst.wav"),
	&"confetti": preload("res://audio/confetti.wav"),
	&"fill": preload("res://audio/fill.wav"),
	&"full": preload("res://audio/full.wav"),
}
const TAKES := {
	&"click": [CLIPS[&"click"], preload("res://audio/tap2.wav"), preload("res://audio/tap3.wav")],
	&"correct": [CLIPS[&"correct"], preload("res://audio/correct2.wav"), preload("res://audio/correct3.wav")],
	&"wrong": [CLIPS[&"wrong"], preload("res://audio/wrong2.wav"), preload("res://audio/wrong3.wav")],
	&"reel": [CLIPS[&"reel"], preload("res://audio/reel2.wav"), preload("res://audio/reel3.wav")],
}

var _next_take: Dictionary[StringName, int] = {}

func request(cue: StringName, index: int = 0) -> void:
	if !enabled() or !is_inside_tree():
		return
	var channel: StringName = cue
	var pitch := 1.0
	match cue:
		&"click", &"popup_open", &"popup_close":
			channel = &"ui"
		&"correct", &"wrong":
			channel = &"answer"
		&"reel":
			pitch = 0.95 + 0.025 * index
		&"win", &"defeat":
			channel = &"result"
	var stream: AudioStream = CLIPS[cue]
	if TAKES.has(cue):
		var takes: Array = TAKES[cue]
		var take: int = _next_take.get(cue, 0)
		stream = takes[take]
		_next_take[cue] = (take + 1) % takes.size()
	_play(cue, channel, stream, pitch)
