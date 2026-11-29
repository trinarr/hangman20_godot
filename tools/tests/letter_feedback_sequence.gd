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
	func _sync_hero_pose_state() -> void:
		pass
	func _play_hero_wrong_guess_animation(_mistakes: int) -> void:
		pass
	func _play_hero_correct_guess_animation() -> void:
		pass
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
		elif GameSession.wrong_letters.has(letter) or GameSession.removed_wrong_letters.has(letter):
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

func run() -> void:
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	GameSession.start_round(WordData.new("АБВА", 0.2, -1, -1))
	# Leave the round active after the three wrong guesses used to test feedback.
	GameSession.attempt_limit = 4
	main = TestUI.new()
	add_child(main)
	GameSession.changed.connect(changed)
	GameSession.hint_letters_selected.connect(main._on_hint_letters_selected)
	var wrong: StageLetterButton = add_key("Г")
	wrong.feedback_started.connect(observe_wrong_reveal.bind(wrong))
	main._press_letter_at("Г")
	check(GameSession.wrong_letters.has("Г"), "wrong guess recorded immediately")
	check(main.sounds.is_empty(), "wrong guess has no immediate sound")
	check(wrong.disabled and wrong._key_visual.opacity == 1.0, "key rejects input before the deferred animation")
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
	check(wrong._key_visual.opacity == 1.0, "wrong key stays opaque during growth")
	wrong.configure("Г", 1, 29, true, false)
	check(wrong._letter_bounce_tween == bounce and bounce.is_running(), "same-state refresh preserves feedback")
	check(wrong._label.scale == mid_bounce_scale, "refresh preserves bounce scale")
	check(wrong._key_visual.opacity == 1.0, "refresh keeps key opaque during growth")
	bounce.custom_step(growth_duration * 0.8)
	check(reveal_scale.is_equal_approx(StageLetterButton.LETTER_MARK_BOUNCE_SCALE), "sound starts at peak scale")
	check(reveal_bounce_running and reveal_sound_count == 1, "sound starts during the bounce")
	check(wrong._label.scale.x < reveal_scale.x and bounce.is_running(), "letter shrinks after sound")
	check(main.sounds == [false], "wrong sound plays once")
	var mid_opacity: float = wrong._key_visual.opacity
	check(mid_opacity > StageLetterButton.USED_OPACITY and mid_opacity < 1.0, "wrong key starts fading as its letter shrinks")
	check(wrong._label.get_theme_color("font_color") == wrong.UI_PALETTE.DISABLED, "a fading wrong key is gray")
	wrong.configure("Г", 1, 29, true, false)
	check(wrong._key_visual.opacity == mid_opacity, "refresh preserves intermediate opacity")
	var settle_duration: float = StageLetterButton.LETTER_MARK_BOUNCE_SETTLE_DURATION / StageLetterButton.WRONG_LETTER_FEEDBACK_SPEED
	bounce.custom_step(settle_duration * 0.35)
	check(wrong._key_visual.opacity < mid_opacity and wrong._key_visual.opacity > StageLetterButton.USED_OPACITY, "wrong key continues fading during the return")
	bounce.custom_step(settle_duration * 0.65 - growth_duration * 0.2 + 0.001)
	check(wrong._label.scale.is_equal_approx(Vector2.ONE) and is_equal_approx(wrong._key_visual.opacity, StageLetterButton.USED_OPACITY), "wrong letter returns as the key reaches final opacity")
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
	# Several removed letters share one action and one sound.
	var removed_a: StageLetterButton = add_key("К")
	var removed_b: StageLetterButton = add_key("Л")
	GameSession.removed_wrong_letters.append_array(PackedStringArray(["К", "Л"]))
	GameSession.hint_letters_selected.emit(PackedStringArray(["К", "Л"]), false)
	GameSession.changed.emit()
	check(main.sounds.size() == 3, "remove hint has no immediate sound")
	start_feedback_paused(removed_a)
	start_feedback_paused(removed_b)
	await get_tree().process_frame
	resume_feedback(removed_a)
	resume_feedback(removed_b)
	finish_bounce(removed_b)
	check(main.sounds.size() == 4, "first removed letter produces sound")
	finish_bounce(removed_a)
	check(main.sounds.size() == 4 and main._pending_wrong_letter_feedback.is_empty(), "multi-letter hint produces one sound")
	# Correct letters keep their immediate sound and fade while settling.
	var correct: StageLetterButton = add_key("А")
	main._press_letter_at("А")
	check(main.sounds == [false, false, false, false, true], "correct sound unchanged")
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
	check(!partial._count_badge.visible and !partial._count_label.visible and partial._face.material == null and is_equal_approx(partial._key_visual.opacity, StageLetterButton.USED_OPACITY), "the final count, badge and gradient clear when the bounce ends")
	partial.configure("Б", StageLetterButton.LetterState.PARTIAL, 29, false, false, 2)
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
	main.queue_free()
	await get_tree().process_frame
	print("LETTER_FEEDBACK_SEQUENCE " + JSON.stringify({"checks": checks, "failures": failures}))
	get_tree().quit(0 if failures.is_empty() else 1)
