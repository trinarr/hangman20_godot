extends Node

const MATRIX = preload("res://tools/tests/test_matrix.gd")
## Compare the outgoing gameplay frame with the incoming prize or next level.
class TestUI extends "res://scripts/main_portrait.gd":
	func _ready() -> void:
		_build_root()
		_clear()
	func _portrait_ads_enabled() -> bool:
		return false

var main: TestUI
var checks := 0
var failures: Array[String] = []
var tag := ""

func check(ok: bool, message: String) -> void:
	checks += 1
	if !ok:
		failures.append(tag + ": " + message)
		push_error(tag + ": " + message)

func _ready() -> void:
	run.call_deferred()

func _process(_delta: float) -> void:
	if OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)

func frame() -> Image:
	for index in range(3):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()

func save_frame(image: Image, phase: String) -> void:
	var directory := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !directory.is_empty():
		image.save_png(directory.path_join("cover_%s_%s.png" % [tag, phase]))

func mix_error(actual: Image, source: Image, destination: Image, amount: float) -> float:
	var maximum := 0.0
	# Exclude the independent top HUD; the full body includes hero, chain, clips
	# and the moving prize. Freeze all other tweens for a deterministic comparison.
	var first_y: int = 0 if tag.ends_with("_word") else int(actual.get_height() * 0.25)
	for y in range(first_y, actual.get_height() - 20, 7):
		for x in range(20, actual.get_width() - 20, 7):
			var expected := source.get_pixel(x, y).lerp(destination.get_pixel(x, y), amount)
			var value := actual.get_pixel(x, y)
			maximum = maxf(maximum, maxf(absf(value.r - expected.r), maxf(absf(value.g - expected.g), absf(value.b - expected.b))))
	return maximum

func open_quiz(restored: bool) -> void:
	main._quiz_mode_active = true
	main._quiz_single_player_embedded = true
	main._quiz_selected_theme_index = 0
	main._quiz_current_question = main.QUIZ_SELECTION.shuffled(Database.get_quiz_questions_by_theme_index(0)[0])
	main._quiz_answer_locked = false
	main._quiz_selected_answer_index = -1
	main._quiz_fifty_fifty_used = restored
	main._quiz_replace_question_used = false
	main._quiz_question_replacing = false
	main._quiz_question_ready_at_msec = 0
	main._show_quiz_game_screen()
	check((main._quiz_question_ready_at_msec > 0) == restored, "Only a restored question skips the entrance")
	var deadline := Time.get_ticks_msec() + 5000
	while main._quiz_question_ready_at_msec == 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check(main._quiz_question_ready_at_msec > 0, "Visible question starts the speed timer")
	await frame()

func show_prize(language: String, stage: bool) -> void:
	main._clear()
	GameSession.discard_current_round()
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	GameState.single_player = {}
	GameState.clear_pending_single_player_reward(false)
	GameState.clear_active_single_player_session(false)
	main._invalidate_single_player_level_cache()
	GameState._single_player_bucket(language)["unlocked_level"] = 4
	if stage:
		main._confirm_single_player_theme_selection(1, Database.get_theme_index_by_id(9))
		var entrance_deadline := Time.get_ticks_msec() + 5000
		while main._portrait_game_entrance_active and Time.get_ticks_msec() < entrance_deadline:
			await get_tree().process_frame
		check(!main._portrait_game_entrance_active and GameSession.is_active, "Crossword is playable before completion")
		await frame()
		for letter: String in GameSession.letters:
			GameSession.guess(letter, true)
		main.game_finished = true
		main.last_result_is_win = true
		main.last_result_data = main._single_player_mark_current_word_finished({}, true, true, true, true, GameSession.get_reward_attempts())
		await frame()
	else:
		main.single_player_active_level_index = 4
		main.single_player_active_word_slot = 2
		GameState.select_single_level_theme(language, 4, 0, 3)
		var statuses: Array = GameState.ensure_single_level_progress(language, 4, 3)
		statuses.fill(1)
		await open_quiz(false)
		GameState.pending_single_player_reward = GameState._normalize_pending_single_player_reward({
			"language": language, "level_index": 4, "word_count": 3, "amount": 35, "stars_amount": 10})
		main.last_result_data = {"single_player_level_index": 4, "single_player_word_slot": 2,
			"single_player_total_count": 3, "single_player_level_completed": true}
		main.last_result_is_win = true
	var motion := main.content.get_node_or_null("PortraitGameBackground/PortraitGameThemePattern/PatternMotion") as Control
	var movement: Tween = motion.get_meta("pattern_move_tween") if motion != null else null
	main._show_single_player_reward_chain_screen(main.content, stage)
	if !stage:
		check(is_instance_valid(motion) and main.content.is_ancestor_of(motion)
			and motion.get_meta("pattern_move_tween") == movement and movement.is_running(),
			"Reward inherits the running quiz pattern without restarting it")

func await_cover() -> Node:
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		for cover: Node in main.ui.find_children("ScreenCoverTransition", "", true, false):
			if !cover.complete and (cover._animation != null or cover.has_source):
				return cover
		await get_tree().process_frame
	return null

func verify_prize_flight(prize: Control) -> void:
	check(is_instance_valid(prize), "Prize exists at the start of the flight")
	if !is_instance_valid(prize):
		return
	var animations: Array[Tween] = get_tree().get_processed_tweens()
	for animation: Tween in animations:
		animation.pause()
	var previous_rect: Rect2 = prize.get("stage_rect")
	for animation: Tween in animations:
		if animation.is_valid():
			animation.custom_step(0.025)
	var early: float = main.COMPOSITED_FADE.get_opacity(prize)
	for animation: Tween in animations:
		if animation.is_valid():
			animation.custom_step(0.025)
	var late: float = main.COMPOSITED_FADE.get_opacity(prize)
	check(early > 0.0 and late > early and late < 1.0, "Flying prize progressively fades in")
	check(!previous_rect.is_equal_approx(prize.get("stage_rect")), "Prize moves while fading in")
	if tag.ends_with("_stage"):
		for shadow: TextureRect in prize.get_meta("main_reward_icon_shadow_layers"):
			check(is_zero_approx(main.COMPOSITED_FADE.get_opacity(shadow)), "Prize shadow stays hidden during flight")
	var visible_prize := await frame()
	save_frame(visible_prize, "prize_flight")
	main.COMPOSITED_FADE.set_opacity(prize, 0.0)
	var hidden_prize := await frame()
	check(visible_prize.get_data() != hidden_prize.get_data(), "Intermediate prize opacity draws visible GPU pixels")
	main.COMPOSITED_FADE.set_opacity(prize, late)
	for animation: Tween in animations:
		if animation.is_valid():
			animation.play()

func verify_pixels(cover: Node) -> void:
	check(cover.has_source and (is_instance_valid(cover._snapshot) or cover.uses_live_source()), "Transition retains its real source")
	if tag.ends_with("_stage") and RenderingServer.get_rendering_device() != null:
		check(is_instance_valid(cover._snapshot) and cover._snapshot.texture is Texture2DRD,
			"The settled crossword stays on the GPU beneath the prize")
	check(is_instance_valid(cover._blocker) and cover._blocker.mouse_filter == Control.MOUSE_FILTER_STOP, "Cover blocks repeat input")
	# Let the destination create its deferred pattern tween before freezing the
	# other animations. Keep the cover itself at the same point during setup.
	if cover._animation != null:
		cover._animation.pause()
	await frame()
	var animations: Array[Tween] = get_tree().get_processed_tweens()
	for animation: Tween in animations:
		animation.pause()
	if cover._animation != null:
		cover._animation.custom_step(0.05)
		var early: float = cover.coverage
		cover._animation.custom_step(0.05)
		check(early > 0.0 and cover.coverage > early and cover.coverage < 1.0, "Page tween advances through intermediate values")
	cover.coverage = 0.0
	var source := await frame()
	save_frame(source, "source")
	cover.coverage = 1.0
	var destination := await frame()
	save_frame(destination, "destination")
	check(mix_error(source, destination, destination, 0.0) > 0.1, "Source and destination body pixels are distinct")
	for amount: float in [0.25, 0.5, 0.75]:
		cover.coverage = amount
		var middle := await frame()
		var error := mix_error(middle, source, destination, amount)
		check(error <= 3.0 / 255.0, "Body is a uniform composite at %.2f (error %.4f)" % [amount, error])
		save_frame(middle, "middle_%d" % int(amount * 100))
	cover.coverage = 0.0
	var restored := await frame()
	check(mix_error(restored, source, source, 0.0) <= 2.0 / 255.0, "Opaque source restores without missing hero or chain pixels")
	# Hiding/showing a live source may rebuild its composited branches. Do this
	# independent zero-pixel check only after the uniform-mixing comparisons.
	cover.coverage = 1.0
	var live: Array[Control] = []
	if is_instance_valid(cover._snapshot):
		cover._snapshot.hide()
	else:
		for reference: WeakRef in cover._live_sources:
			var source_visual: Control = reference.get_ref()
			if is_instance_valid(source_visual):
				live.append(source_visual)
				source_visual.hide()
	var independent_destination := await frame()
	check(mix_error(destination, independent_destination, independent_destination, 0.0) <= 2.0 / 255.0, "Full coverage leaves no outgoing snapshot pixels")
	if is_instance_valid(cover._snapshot):
		cover._snapshot.show()
	for source_visual: Control in live:
		source_visual.show()
	for animation: Tween in animations:
		if animation.is_valid():
			animation.play()

func check_first_prize_to_word(language: String, dimensions: Vector2i, legacy: bool = false) -> void:
	tag = "%s_%dx%d_%s_prize_word" % [language, dimensions.x, dimensions.y, "legacy" if legacy else "first"]
	main._clear()
	GameSession.discard_current_round()
	GameState.single_player = {}
	GameState.clear_pending_single_player_reward(false)
	GameState.clear_active_single_player_session(false)
	GameState.select_single_level_theme(language, 0, Database.get_theme_index_by_id(9), 1)
	GameState.ensure_single_level_progress(language, 0, 1)[0] = 1
	GameState._single_player_bucket(language)["unlocked_level"] = 1
	var result := {"single_player_level_index": 0, "single_player_word_slot": 0,
		"single_player_total_count": 1, "single_player_level_completed": true, "single_player_stage_won": true}
	if legacy:
		result["single_player_level_summary_view"] = true
		GameState.pending_single_player_reward = GameState._normalize_pending_single_player_reward({
			"language": language, "level_index": 0, "word_count": 1, "amount": 35, "stars_amount": 0})
	GameState.set_active_single_player_session({"kind": "next", "language": language,
		"level_index": 0, "word_slot": 0, "theme_id": 9, "data": {"result": result,
		"reward_currency": "coins", "reward_amount": 0 if legacy else GameState.GAME_DESIGN.get_int("economy.rewards.single_stage_level.amount"),
		"reward_claimed": legacy, "reward_double_resolved": legacy}})
	main.single_player_active_level_index = 0
	main.single_player_active_word_slot = 0
	main.last_result_data = result
	main.last_result_is_win = true
	main._invalidate_single_player_level_cache()
	main._show_single_player_reward_chain_screen()
	var deadline := Time.get_ticks_msec() + 5000
	var action: Control = main._portrait_final_reward_continue_button if legacy else main._portrait_stage_reward.action
	while Time.get_ticks_msec() < deadline and action.get("button_disabled"):
		await get_tree().process_frame
	check(!action.get("button_disabled"), "First prize really reaches its Continue action")
	if legacy:
		check(main.content.find_child("LevelCompletionRewardPrize", true, false) != null and main.content.find_child("StageCoinLargeReward", true, false) == null, "Legacy first prize uses its original completion-reward presentation")
	await frame()
	var balance: int = GameState.get_soft_currency()
	action.pressed.emit()
	var cover: Node = await await_cover()
	check(is_instance_valid(cover) and GameSession.is_active and main.single_player_active_level_index == 1, "First prize starts Hangman through the shared page cover")
	if !is_instance_valid(cover):
		return
	check(main._portrait_game_entrance_active, "Word entrance stays pending beneath the outgoing prize")
	await verify_pixels(cover)
	var snapshot: Control = cover._snapshot
	var blocker: Control = cover._blocker
	check(cover.reveal(0.5) == cover._animation, "Repeated reveal reuses the existing transition")
	cover._animation.custom_step(5.0)
	await get_tree().process_frame
	check(cover.complete and cover._snapshot == null and cover._blocker == null and cover._page_anchor == null, "Completed page cover releases the snapshot, anchor and input blocker")
	check(GameState.get_soft_currency() == balance and GameState.get_pending_single_player_reward().is_empty(), "Transition never repeats the first prize payout")
	await get_tree().create_timer(1.5).timeout
	check(!main._portrait_game_entrance_active and GameSession.is_active, "Word entrance finishes after the page is uncovered")
	check(!is_instance_valid(snapshot) and !is_instance_valid(blocker), "Outgoing prize resources are freed")
	# A second page cover exercises navigation away halfway through the fade.
	var interrupted := main.SCREEN_COVER_TRANSITION.new()
	main.content.add_child(interrupted)
	interrupted.prepare_page(main.content, main._capture_tabbed_page_texture())
	interrupted.reveal(0.5)
	interrupted._animation.custom_step(0.1)
	var interrupted_snapshot: Control = interrupted._snapshot
	var interrupted_blocker: Control = interrupted._blocker
	main._clear()
	await get_tree().process_frame
	check(!is_instance_valid(interrupted) and !is_instance_valid(interrupted_snapshot) and !is_instance_valid(interrupted_blocker), "Leaving mid-page-cover releases every owned overlay")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Screen-cover pixel regression requires GPU")
		get_tree().quit(1)
		return
	if OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	GameState.guided_onboarding_completed = true
	main = TestUI.new()
	add_child(main)
	for language: String in MATRIX.languages():
		GameState.set_word_language(language)
		GameState.interface_language = language
		Database.load_languages(language, language)
		for dimensions: Vector2i in MATRIX.sizes(Vector2i(1080, 1920)):
			# A minimized desktop window can be clamped to the monitor height.
			# Render the requested pixels before scaling to the window.
			get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
			get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
			get_window().content_scale_size = dimensions
			get_window().size = dimensions
			var resize_deadline := Time.get_ticks_msec() + 2000
			var resized_image := await frame()
			while resized_image.get_size() != dimensions and Time.get_ticks_msec() < resize_deadline:
				resized_image = await frame()
			check(resized_image.get_size() == dimensions, "GPU frame has requested pixel dimensions: %s / %s" % [resized_image.get_size(), dimensions])
			tag = "%s_%dx%d_restored_quiz" % [language, dimensions.x, dimensions.y]
			main.single_player_active_level_index = 4
			await open_quiz(true)
			for target: String in ["summary", "stage"]:
				tag = "%s_%dx%d_%s" % [language, dimensions.x, dimensions.y, target]
				await show_prize(language, target == "stage")
				var cover := await await_cover()
				check(is_instance_valid(cover), "Gameplay starts the shared cover")
				if !is_instance_valid(cover):
					continue
				var generation: int = main.result_transition_generation
				# The previous quiz still owns its completed cover. Exercise the
				# real input blocker instead of calling an internal action directly.
				for down: bool in [true, false]:
					var tap := InputEventMouseButton.new()
					tap.button_index = MOUSE_BUTTON_LEFT
					tap.position = get_viewport().get_visible_rect().size * Vector2(0.5, 0.85)
					tap.pressed = down
					get_viewport().push_input(tap, true)
				check(main.result_transition_generation == generation, "Repeat tap cannot replace a pending transition")
				if target == "summary":
					check(cover.uses_live_source() and cover._snapshot == null and is_instance_valid(cover._blocker),
						"Quiz transition retains live controls and blocks input")
					var motion := main.content.find_child("PatternMotion", true, false) as Control
					var start := motion.position
					while cover.coverage < 0.45 and !cover.complete:
						await RenderingServer.frame_post_draw
					check(main.ui.find_children("PatternMotion", "", true, false).size() == 1
						and motion.is_visible_in_tree() and motion.position != start,
						"One moving quiz pattern remains during the header fade")
					save_frame(get_viewport().get_texture().get_image(), "real")
				else:
					await verify_pixels(cover)
				# The title movement owns coverage for live gameplay.
				if !cover.complete:
					await cover.finished
				check(cover.complete and is_equal_approx(cover.coverage, 1.0) and cover._snapshot == null and cover._blocker == null, "Full coverage releases snapshot and input blocker")
				await get_tree().process_frame
				var prize: Control = main.content.find_child("StageCoinLargeReward" if target == "stage" else "LevelCompletionRewardPrize", true, false)
				check(is_instance_valid(prize), "Prize remains after landing")
				if is_instance_valid(prize):
					var flight_deadline := Time.get_ticks_msec() + 3000
					while main.COMPOSITED_FADE.get_opacity(prize) <= 0.0 and Time.get_ticks_msec() < flight_deadline:
						await get_tree().process_frame
					await verify_prize_flight(prize)
					if target == "summary":
						var burst_deadline := Time.get_ticks_msec() + 5000
						while prize.visible and Time.get_ticks_msec() < burst_deadline:
							await get_tree().process_frame
						check(!prize.visible, "Opened chest gives way to its payouts")
						for payout_name: String in ["ChestCoinPayout", "ChestStarPayout"]:
							var payout: Control = main.content.find_child(payout_name, true, false)
							check(is_instance_valid(payout) and payout.is_visible_in_tree(), payout_name + " appears after the burst")
					else:
						await get_tree().create_timer(1.6).timeout
						for shadow: TextureRect in prize.get_meta("main_reward_icon_shadow_layers"):
							check(is_equal_approx(main.COMPOSITED_FADE.get_opacity(shadow), 1.0), "Prize shadow appears after landing")
				await show_prize(language, target == "stage")
				var cancelled := await await_cover()
				check(is_instance_valid(cancelled), "Second cover starts before cancellation")
				if is_instance_valid(cancelled):
					var blocker: Control = cancelled._blocker
					main._clear()
					var cleared_generation: int = main.result_transition_generation
					await get_tree().create_timer(0.6).timeout
					check(!is_instance_valid(cancelled) and !is_instance_valid(blocker), "Leaving mid-cover releases every owned visual")
					check(main.result_transition_generation == cleared_generation, "Cancelled transition cannot revive the destination")
			await check_first_prize_to_word(language, dimensions)
			await check_first_prize_to_word(language, dimensions, true)
	main.queue_free()
	await get_tree().process_frame
	print("STAGE_SCREEN_COVER_RENDER " + JSON.stringify({"checks": checks, "failures": failures}))
	get_tree().quit(1 if !failures.is_empty() else 0)
