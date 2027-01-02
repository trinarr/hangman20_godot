extends Node
## Tests real key feedback and the main action queue with isolated saves.

class TestUI:
	extends "res://scripts/main_portrait.gd"
	var sounds: Array[bool] = []
	func _ready() -> void:
		_build_root()
		_clear()
	func _play_letter_feedback_sound(is_correct: bool) -> void:
		sounds.append(is_correct)
		super._play_letter_feedback_sound(is_correct)
	func _portrait_ads_enabled() -> bool:
		return false

var main: TestUI
var keys: Dictionary = {}
var checks: int = 0
var failures: Array[String] = []
var reveal_scale: Vector2 = Vector2.ZERO
var reveal_bounce_running: bool = false
var reveal_sound_count: int = 0

func _ready() -> void:
	call_deferred("run")

func check(value: bool, label: String) -> void:
	checks += 1
	if !value:
		failures.append(label)

func add_key(letter: String, state: int = 0, animated: bool = false) -> StageLetterButton:
	var button := main._stage_letter_button(Rect2(0, 0, 44, 44), Callable(), letter, state, state != 0, 29, animated)
	keys[letter] = button
	return button

func changed() -> void:
	for letter: String in keys:
		var button: StageLetterButton = keys[letter]
		if !is_instance_valid(button):
			continue
		var state: int = StageLetterButton.LetterState.NORMAL
		if GameSession.correct_letters.has(letter):
			state = StageLetterButton.LetterState.CORRECT
		elif GameSession.wrong_letters.has(letter):
			state = StageLetterButton.LetterState.WRONG
		if button.letter_state != state:
			button.configure(letter, state, 29, state != 0, main.pending_letter_markers.has(letter))

func observe_wrong_reveal(_is_correct: bool, button: StageLetterButton) -> void:
	reveal_scale = button._label.scale
	reveal_bounce_running = button._letter_bounce_tween.is_running()
	reveal_sound_count = main.sounds.size()

func start_feedback_paused(button: StageLetterButton) -> void:
	# Isolate the phase assertions from long asset-loading frames.
	button._start_feedback()
	button._letter_bounce_tween.pause()

func resume_feedback(button: StageLetterButton) -> void:
	button._letter_bounce_tween.play()

func finish_bounce(button: StageLetterButton) -> void:
	button._letter_bounce_tween.custom_step(1.0)

func check_audio() -> void:
	var feedback := main._audio_feedback
	var previous: int = int(GameState.settings[3])
	GameState.settings[3] = 2
	for cue: StringName in feedback.CLIPS:
		feedback.request(cue)
		var found := false
		for player: AudioStreamPlayer in feedback.get_children():
			if player.stream == feedback.CLIPS[cue] and player.playing:
				found = true
		check(found, "Playing imported cue %s" % cue)
	for cue: StringName in feedback.TAKES:
		var channel: StringName = &"answer" if cue in [&"correct", &"wrong"] else (&"ui" if cue == &"click" else cue)
		var player: AudioStreamPlayer = feedback._voices[channel]
		var heard := {}
		for take: int in [1, 2, 0]:
			feedback.request(cue)
			heard[player.stream] = true
			check(player.playing and player.stream == feedback.TAKES[cue][take], "Cycle %s take %d" % [cue, take])
		check(heard.size() == 3, "Three distinct takes for %s" % cue)
	var count: int = feedback.get_child_count()
	feedback.request(&"coin")
	check(feedback.get_child_count() == count and feedback._voices[&"star"].playing,
		"Coin collections reuse one voice without interrupting stars")
	main._toggle_setting(3)
	feedback.request(&"win")
	check(feedback.get_child_count() == count, "Mute does not allocate a voice")
	for player: AudioStreamPlayer in feedback.get_children():
		check(!player.playing, "Mute stops active voices and blocks new cues")
	GameState.settings[3] = previous

func check_reels() -> void:
	var cues: Array[StringName] = []
	main._audio_feedback.cue_requested.connect(cues.append)
	var counters := main._ensure_resource_counters()
	var vibration: int = GameState.settings[4]
	GameState.settings[4] = 2
	counters._reward_vibration_checked = true
	counters._reward_vibration_supported = true
	main.single_player_popup_stage_content = main.content
	main._single_player_popup_theme_card_visuals = [{}, {}, {}]
	main._start_single_player_theme_slot_animation(1, [0, 1, 2], [1, 2, 0])
	var track: Tween = main._single_player_theme_slot_tweens.back()
	track.custom_step(0.2)
	check(cues.count(&"reel") == 2, "Only the longest track drives reel ticks")
	check(counters._next_reward_impact_ms > 0, "Reel crossings trigger shared soft haptics")
	GameState.settings[4] = vibration
	main._cancel_single_player_theme_slot_animation()
	check(!track.is_valid(), "Closing the picker cancels pending ticks")
	main._single_player_popup_theme_card_visuals.clear()
	main.single_player_popup_stage_content = null

func run() -> void:
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	GameSession.start_round(WordData.new("АБВА", 0.2, -1, -1))
	# Leave the round active after the three wrong guesses used to test feedback.
	GameSession.attempt_limit = 4
	main = TestUI.new()
	add_child(main)
	check_audio()
	GameState.settings[3] = 2
	check_reels()
	GameSession.changed.connect(changed)
	GameSession.hint_letters_selected.connect(main._on_hint_letters_selected)
	var layer := StageLetterButton.FADE.new()
	main.content.add_child(layer)
	layer.opacity = StageLetterButton.USED_OPACITY
	var wrong: StageLetterButton = add_key("Г")
	wrong.bind_used_layer(layer, false)
	wrong.feedback_started.connect(observe_wrong_reveal.bind(wrong))
	main._press_letter_at("Г")
	check(GameSession.wrong_letters.has("Г"), "wrong guess recorded immediately")
	check(main.sounds.is_empty(), "wrong guess has no immediate sound")
	check(wrong.disabled and wrong.key_opacity() == 1.0, "key rejects input before the deferred animation")
	check(wrong._label.get_theme_color("font_color") == wrong.UI_PALETTE.ERROR, "wrong letter turns red")
	start_feedback_paused(wrong)
	await get_tree().process_frame
	resume_feedback(wrong)
	var bounce: Tween = wrong._letter_bounce_tween
	check(bounce != null and bounce.is_running(), "wrong letter starts bounce")
	var growth_duration: float = StageLetterButton.LETTER_MARK_BOUNCE_GROW_DURATION / StageLetterButton.WRONG_LETTER_FEEDBACK_SPEED
	bounce.custom_step(growth_duration * 0.4)
	check(wrong._label.scale.x > 1.0, "letter grows before sound")
	check(main.sounds.is_empty(), "sound waits during growth")
	var mid_bounce_scale: Vector2 = wrong._label.scale
	check(wrong.key_opacity() == 1.0, "wrong key stays opaque during growth")
	wrong.configure("Г", 1, 29, true, false)
	check(wrong._letter_bounce_tween == bounce and bounce.is_running(), "same-state refresh preserves feedback")
	check(wrong._label.scale == mid_bounce_scale, "refresh preserves bounce scale")
	check(wrong.key_opacity() == 1.0, "refresh keeps key opaque during growth")
	bounce.custom_step(growth_duration * 0.8)
	check(reveal_scale.is_equal_approx(StageLetterButton.LETTER_MARK_BOUNCE_SCALE), "sound starts at peak scale")
	check(reveal_bounce_running and reveal_sound_count == 1, "sound starts during the bounce")
	check(wrong._label.scale.x < reveal_scale.x and bounce.is_running(), "letter shrinks after sound")
	check(main.sounds == [false], "wrong sound plays once")
	var mid_opacity: float = wrong.key_opacity()
	check(mid_opacity > StageLetterButton.USED_OPACITY and mid_opacity < 1.0, "wrong key starts fading as its letter shrinks")
	check(wrong._label.get_theme_color("font_color") == wrong.UI_PALETTE.DISABLED, "a fading wrong key is gray")
	wrong.configure("Г", 1, 29, true, false)
	check(wrong.key_opacity() == mid_opacity, "refresh preserves intermediate opacity")
	var settle_duration: float = StageLetterButton.LETTER_MARK_BOUNCE_SETTLE_DURATION / StageLetterButton.WRONG_LETTER_FEEDBACK_SPEED
	bounce.custom_step(settle_duration * 0.35)
	check(wrong.key_opacity() < mid_opacity and wrong.key_opacity() > StageLetterButton.USED_OPACITY, "wrong key continues fading during the return")
	bounce.custom_step(settle_duration * 0.65 - growth_duration * 0.2 + 0.001)
	check(wrong.is_grouped() and !wrong._key_visual._compositing and wrong._label.scale.is_equal_approx(Vector2.ONE) and is_equal_approx(wrong.key_opacity(), StageLetterButton.USED_OPACITY), "wrong letter returns as the key reaches final opacity")
	check(main.sounds.size() == 1, "completion does not repeat sound")
	main._press_letter_at("Г")
	check(main.sounds.size() == 1 and main._pending_wrong_letter_feedback.is_empty(), "duplicate guess has no sound")
	# Different quick guesses keep independent feedback actions.
	var first: StageLetterButton = add_key("Д")
	var second: StageLetterButton = add_key("Ж")
	main._press_letter_at("Д")
	main._press_letter_at("Ж")
	start_feedback_paused(first)
	start_feedback_paused(second)
	await get_tree().process_frame
	resume_feedback(first)
	resume_feedback(second)
	check(main.sounds.size() == 1, "quick guesses wait for their bounces")
	finish_bounce(first)
	check(main.sounds.size() == 2, "first quick guess gets a sound")
	finish_bounce(second)
	check(main.sounds.size() == 3, "second quick guess gets its own sound")
	GameSession.hint_letters_selected.emit(PackedStringArray(["К"]), true)
	check(main.sounds == [false, false, false, true], "reveal hint produces one correct sound")
	# Correct letters keep their immediate sound and fade while settling.
	var correct: StageLetterButton = add_key("А")
	main._press_letter_at("А")
	check(main.sounds == [false, false, false, true, true], "correct sound unchanged")
	check(correct._label.get_theme_color("font_color") == correct.UI_PALETTE.SUCCESS_BORDER, "correct letter turns green")
	start_feedback_paused(correct)
	await get_tree().process_frame
	resume_feedback(correct)
	var correct_grow: float = StageLetterButton.LETTER_MARK_BOUNCE_GROW_DURATION
	var correct_settle: float = StageLetterButton.LETTER_MARK_BOUNCE_SETTLE_DURATION
	correct._letter_bounce_tween.custom_step(correct_grow * 0.5)
	check(correct._label.scale.x > 1.0 and correct._key_visual.opacity == 1.0, "correct key stays opaque during growth")
	correct._letter_bounce_tween.custom_step(correct_grow * 0.5 + correct_settle * 0.25)
	check(correct._label.scale.x < StageLetterButton.LETTER_MARK_BOUNCE_SCALE.x and correct._key_visual.opacity < 1.0, "correct key starts fading as its letter shrinks")
	check(correct._label.get_theme_color("font_color") == correct.UI_PALETTE.DISABLED, "a fading correct key without more occurrences is gray")
	correct._letter_bounce_tween.custom_step(correct_settle * 0.75 + 0.001)
	check(correct._label.scale.is_equal_approx(Vector2.ONE) and is_equal_approx(correct._key_visual.opacity, StageLetterButton.USED_OPACITY), "correct letter returns as the key reaches final opacity")
	# Restored used keys do not replay feedback.
	var restored: StageLetterButton = add_key("М", 1, false)
	await get_tree().process_frame
	check(is_equal_approx(restored._key_visual.opacity, StageLetterButton.USED_OPACITY) and restored._letter_bounce_tween == null, "restored used key is immediately translucent")
	check(restored._label.get_theme_color("font_color") == restored.UI_PALETTE.DISABLED, "a restored translucent key is gray")
	check(main.sounds.size() == 5, "restore produces no sound")
	var partial: StageLetterButton = add_key("Б")
	partial.bind_used_layer(layer, false)
	partial.configure("Б", StageLetterButton.LetterState.PARTIAL, 29, false, true, 2)
	start_feedback_paused(partial)
	await get_tree().process_frame
	resume_feedback(partial)
	var partial_gradient := partial._face.material as ShaderMaterial
	partial._letter_bounce_tween.custom_step(correct_grow * 0.5)
	check(partial._label.get_theme_color("font_color") == partial.UI_PALETTE.SUCCESS_BORDER and !partial._count_badge.visible and is_zero_approx(partial_gradient.get_shader_parameter("reveal")), "the key stays white and hides its first badge during letter growth")
	partial._letter_bounce_tween.custom_step(correct_grow * 0.5 + correct_settle * 0.5)
	check(!partial._count_badge.visible and !partial._count_label.visible and is_equal_approx(partial_gradient.get_shader_parameter("reveal"), 0.5), "the first gradient fades in as the letter returns, before the badge appears")
	partial.configure("Б", StageLetterButton.LetterState.PARTIAL, 29, false, false, 2)
	partial._letter_bounce_tween.custom_step(correct_settle * 0.5 + partial._count_badge_bounce_duration * 0.2)
	check(partial._count_badge.visible and partial._count_label.visible and partial._count_label.text == "2" and is_equal_approx(partial_gradient.get_shader_parameter("reveal"), 1.0) and !partial._count_badge.scale.is_equal_approx(Vector2.ONE) and partial._label.scale.is_equal_approx(Vector2.ONE), "the badge bounces only after the face and letter settle")
	finish_bounce(partial)
	check(partial._label.scale.is_equal_approx(Vector2.ONE) and partial._label.get_theme_color("font_color") == partial.UI_PALETTE.TEXT_DARK and partial._count_label.visible and partial._count_label.text == "2" and partial._count_label.get_theme_color("font_color") == Color.WHITE and partial._key_visual.opacity == 1.0 and partial._face.material == partial_gradient, "a reusable correct key keeps a white counter and gradient after settling")
	partial.configure("Б", StageLetterButton.LetterState.PARTIAL, 29, false, false, 1)
	partial.configure("Б", StageLetterButton.LetterState.CORRECT, 29, true, true)
	start_feedback_paused(partial)
	partial._letter_bounce_tween.custom_step(correct_grow + correct_settle * 0.5)
	check(partial._count_label.visible and partial._count_label.text == "1" and partial._face.material == partial_gradient and partial._key_visual.opacity == 1.0, "the last count and gradient stay fully visible during the final return")
	finish_bounce(partial)
	check(!partial._count_badge.visible and !partial._count_label.visible and partial._face.material == null and partial.is_grouped() and is_equal_approx(partial.key_opacity(), StageLetterButton.USED_OPACITY), "the final count, badge and gradient clear when the bounce ends")
	partial.configure("Б", StageLetterButton.LetterState.PARTIAL, 29, false, false, 2)
	check(!partial.is_grouped() and partial.key_opacity() == 1.0 and partial._key_visual.get_global_rect().is_equal_approx(partial.get_global_rect()), "a reactivated key leaves the shared layer at its original bounds")
	partial.configure("Б", StageLetterButton.LetterState.PARTIAL, 29, false, true, 2, true)
	start_feedback_paused(partial)
	partial._letter_bounce_tween.custom_step(growth_duration * 0.5)
	check(partial._label.get_theme_color("font_color") == partial.UI_PALETTE.ERROR and partial._face.material == partial_gradient and partial._count_label.visible, "a misplaced letter turns red and keeps its gradient and counter")
	finish_bounce(partial)
	check(partial._label.get_theme_color("font_color") == partial.UI_PALETTE.TEXT_DARK and partial._face.material == partial_gradient and partial._count_label.visible, "the misplaced key returns to dark text after its feedback")
	# Reconfiguration cancels an old delayed reveal.
	main._queue_wrong_letter_feedback(PackedStringArray(["Н"]))
	var canceled: StageLetterButton = add_key("Н", 1, true)
	start_feedback_paused(canceled)
	await get_tree().process_frame
	var canceled_bounce: Tween = canceled._letter_bounce_tween
	canceled.configure("Н", 0)
	check(!canceled_bounce.is_valid(), "state change cancels old bounce")
	await get_tree().process_frame
	check(canceled._key_visual.opacity == 1.0 and main.sounds.size() == 5, "canceled feedback restores the unplayed key")
	main._pending_wrong_letter_feedback.clear()
	# Closing a screen clears queues and kills delayed callbacks.
	main._queue_wrong_letter_feedback(PackedStringArray(["О"]))
	var closing: StageLetterButton = add_key("О", 1, true)
	start_feedback_paused(closing)
	await get_tree().process_frame
	var closing_bounce: Tween = closing._letter_bounce_tween
	var old_generation: int = main.result_transition_generation
	keys.clear()
	main._clear()
	check(main._pending_wrong_letter_feedback.is_empty(), "screen clear discards pending sound")
	await get_tree().process_frame
	check(!is_instance_valid(closing) and !closing_bounce.is_valid(), "screen clear destroys key and bounce")
	main._queue_wrong_letter_feedback(PackedStringArray(["О"]))
	main._on_letter_feedback_started(false, "О", old_generation)
	check(main.sounds.size() == 5 and main._pending_wrong_letter_feedback.has("О"), "old screen callback cannot consume new action")
	main._on_letter_feedback_started(false, "О", main.result_transition_generation)
	check(main.sounds.size() == 6 and main._pending_wrong_letter_feedback.is_empty(), "current screen callback consumes action")
	GameSession.changed.disconnect(changed)
	GameSession.hint_letters_selected.disconnect(main._on_hint_letters_selected)
	GameSession.start_round(WordData.new("АБВГДЕЖЗИ", 0.2, -1, -1))
	for i: int in range(6):
		main._press_letter_at("АБВГДЕ"[i])
		var answer: AudioStreamPlayer = main._audio_feedback._voices[&"answer"]
		check(is_equal_approx(answer.pitch_scale, 1.0), "Consecutive correct letters keep their original pitch")
	main._press_letter_at("Я")
	main._press_letter_at("Ж")
	check(is_equal_approx(main._audio_feedback._voices[&"answer"].pitch_scale, 1.0), "A miss does not change the next correct letter's pitch")
	# The guesses above run in one frame. Let the mixer release replaced voices.
	await get_tree().create_timer(0.3).timeout
	check(!main._audio_feedback._voices[&"answer"].playing, "The last letter decays without looping")
	main.queue_free()
	await get_tree().process_frame
	print("LETTER_FEEDBACK_SEQUENCE " + JSON.stringify({"checks": checks, "failures": failures}))
	get_tree().quit(0 if failures.is_empty() else 1)
