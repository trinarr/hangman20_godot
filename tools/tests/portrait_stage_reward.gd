extends Node

const MATRIX = preload("res://tools/tests/test_matrix.gd")

class CountingOffer extends "res://scripts/ui/portrait_stage_reward.gd":
	var full_configurations: int = 0
	func _sync_final_reward_double_button_content(button: Control) -> void:
		full_configurations += 1
		super._sync_final_reward_double_button_content(button)

class MetadataUI extends "res://scripts/main.gd":
	var level_builds: int = 0
	func _ready() -> void:
		pass
	func _single_player_level_data(_level: int) -> Dictionary:
		level_builds += 1
		return {"question_slots": [1]}

class TestUI:
	extends "res://scripts/main_portrait.gd"
	var ads_enabled: bool = false
	var claims: int = 0
	var claim_scale: float = 0.0
	var doubles: int = 0
	var quiz_stage: bool = true
	var level_builds: int = 0
	func _single_player_level_data(level: int) -> Dictionary:
		level_builds += 1
		return super._single_player_level_data(level)
	func _ready() -> void:
		_build_root()
		_clear()
	func _portrait_ads_enabled() -> bool:
		return ads_enabled
	func _portrait_ads_service() -> Node:
		return null
	func _single_player_stage_is_quiz(_level: int, _slot: int) -> bool:
		return quiz_stage
	func _play_stage_reward_prize_claim(source: Control, currency: String = GameState.STAGE_REWARD_COINS) -> void:
		claims += 1
		claim_scale = source.scale.x
		super._play_stage_reward_prize_claim(source, currency)
	func _on_final_reward_double_pressed() -> void:
		doubles += 1

var main: TestUI
var checks: int = 0
var failures: Array[String] = []
var standalone_claims: int = 0
var standalone_doubles: int = 0
var standalone_continues: int = 0

func check(value: bool, label: String) -> void:
	checks += 1
	if !value:
		failures.append(label)

func check_blue_reward_background(label: String) -> void:
	var background := main.content.get_node_or_null("PortraitBlueBackground") as FlashStageHorizontalFill
	check(background != null and background.fill_color == main.PORTRAIT_BLUE
		and background.size.is_equal_approx(get_viewport().get_visible_rect().size), label)

func fixture(ads: bool, completed: bool = false, count: int = 2, level_number: int = 5) -> void:
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	GameState.active_single_player_session = {"kind": "next", "data": {"reward_currency": GameState.STAGE_REWARD_COINS, "reward_amount": 25,
		"reward_claimed": false, "reward_double_resolved": false, "reward_double_claimed": false}}
	main.ads_enabled = ads
	main.last_result_is_win = true
	main.single_player_active_level_index = level_number - 1
	main.single_player_active_word_slot = 0
	main.last_result_data = {"single_player_level_index": level_number - 1, "single_player_word_slot": 0,
		"single_player_total_count": count, "single_player_level_completed": completed}
	main._show_single_player_reward_chain_screen()

func _standalone_claim(_source: Control) -> void:
	standalone_claims += 1

func _standalone_double() -> void:
	standalone_doubles += 1

func _standalone_continue() -> void:
	standalone_continues += 1

func _process(_delta: float) -> void:
	if DisplayServer.get_name() != "headless" and OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)

func _ready() -> void:
	call_deferred("run")

func check_regular_crossword_reward() -> void:
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	var original_size: Vector2i = get_window().size
	var original_min: Vector2i = get_window().min_size
	main.ads_enabled = false
	main.quiz_stage = false
	for language: String in MATRIX.languages():
		GameState.set_word_language(language)
		GameState.interface_language = language
		Database.load_languages(language, language)
		for dimensions: Vector2i in MATRIX.sizes():
			get_window().min_size = dimensions
			get_window().size = dimensions
			main._clear()
			await check_offer_update_work(language, dimensions.x)
			GameSession.discard_current_round()
			GameState.single_player = {}
			GameState.single_player_resume_states = {}
			GameState.clear_active_single_player_session(false)
			GameState.clear_pending_single_player_reward(false)
			GameState.guided_onboarding_completed = false
			GameState.soft_currency = GameState.GAME_DESIGN.get_int("economy.starting_coins")
			GameState.stars = 0
			GameState.starting_reward_pending = false
			GameState._single_player_bucket(language)["unlocked_level"] = 1
			var before: int = GameState.soft_currency
			var theme: int = Database.get_theme_index_by_id(9)
			main._confirm_single_player_theme_selection(1, theme)
			check(main.single_player_active_level_index == 1 and !GameSession.is_tutorial_crossword(), "First regular crossword follows the tutorial")
			for letter: String in GameSession.letters:
				GameSession.guess(letter, true)
			var attempts: int = GameSession.get_reward_attempts()
			var payout: Vector2i = GameState.GAME_DESIGN.crossword_win_reward(attempts, false)
			var attempt_stars: int = payout.y
			main.game_finished = true
			main.last_result_is_win = true
			main.last_result_data = main._single_player_mark_current_word_finished({}, true, true, true, true, attempts)
			check(attempt_stars > 0 and GameState.stars == attempt_stars, "Regular crossword credits its stars")
			var stage: Dictionary = GameState.get_active_single_player_stage_reward()
			var expected: int = payout.x
			check(stage.get("currency") == GameState.STAGE_REWARD_COINS and int(stage.get("amount", 0)) == expected, "Real first word has one coin reward")
			check(GameState.get_pending_single_player_reward().is_empty() and GameState.soft_currency == before, "No second completion reward or early coin payment is created")
			main._show_single_player_reward_chain_screen()
			check_blue_reward_background("The campaign reward starts with a full blue background")
			check(main.content.find_child("SinglePlayerRewardChain", true, false) == null, "One-stage level never constructs an intermediate chain")
			check(is_instance_valid(main.content.find_child("StageCoinLargeReward", true, false)), "One-stage level directly constructs the shared coin prize")
			var progress_stage := main.content.find_child("ThemeUnlockProgressStage", true, false) as Control
			check(progress_stage != null and progress_stage.get("stage_rect") == main._portrait_level_theme_progress_rect(main.PORTRAIT_LEVEL_THEME_PROGRESS_SIZE), "One-stage coin reward uses the theme progress slot under the level title")
			var initial_progress := main.content.find_child("ThemeUnlockProgress", true, false) as Control
			if !is_instance_valid(initial_progress) or !is_instance_valid(main._portrait_stage_reward):
				check(false, "Regular prize needs a reward component and theme progress")
				continue
			check(!initial_progress.has_node("UnlockBarFrame") and !initial_progress.has_node("UnlockThemeIcon"), "Hidden progress defers its icon and shadow")
			var previous_coin: Control = main._portrait_currency_counter_visual
			var previous_star: Control = main._portrait_star_counter_visual
			check(initial_progress != null and !initial_progress.visible and initial_progress.get_node("UnlockBar").value == 1.0, "Theme progress starts hidden at the pre-level value")
			check(!bool(GameState.get_active_single_player_stage_reward().get("presentation_started", false)), "Hidden first prize has no presentation marker")
			if MATRIX.is_first(language, dimensions):
				await check_direct_prize_flight()
			main._clear()
			GameState.load_game()
			main._resume_saved_single_player_level()
			check(main._portrait_currency_counter_visual == previous_coin and main._portrait_star_counter_visual == previous_star, "Resume reuses both reward counters")
			check_blue_reward_background("The restored coin prize starts with a full blue background")
			check(is_instance_valid(main._portrait_stage_reward) and GameState.soft_currency == before, "Restart before visibility reopens the first prize without paying it early")
			await check_direct_prize_flight()
			await check_direct_prize_bounce()
			var button: Control = main._portrait_stage_reward.action
			var restored_progress := main.content.find_child("ThemeUnlockProgress", true, false) as Control
			if !is_instance_valid(restored_progress):
				check(false, "Restored prize needs theme progress")
				continue
			await campaign_wait(func() -> bool: return !button.button_disabled or restored_progress.visible, "First level begins revealing progress and Continue")
			check(!button.button_disabled and restored_progress.visible, "The first level reveals theme progress and Continue in the same frame")
			check(restored_progress.has_node("UnlockThemeIcon/Artwork"), "Progress builds the icon on first reveal")
			await get_tree().create_timer(3.0).timeout
			check(get_tree().get_nodes_in_group("single_player_theme_popup").is_empty(), "First prize waits for its Continue before opening theme selection")
			var prize: Control = main.content.find_child("StageCoinLargeReward", true, false)
			check(is_instance_valid(prize) and prize.find_child("CoinPackVisual", true, false) != null, "The single tile opens the shared large coin prize")
			var stars := main.content.find_child("StageStarLargeReward", true, false) as Control
			await check_prize_glints([prize, stars], "stage_reward_glints_%s_%d.png" % [language, dimensions.x])
			check(!button.button_disabled and GameState.soft_currency == before + expected and GameState.stars == attempt_stars, "The only first-level reward pays coins once and preserves only remaining-attempt stars")
			check(restored_progress != null and restored_progress.is_visible_in_tree() and restored_progress.get_node("UnlockBar").value == 2.0, "Restored coin reward reveals and advances theme progress by one level")
			GameState.claim_active_single_player_stage_reward()
			check(GameState.soft_currency == before + expected and GameState.stars == attempt_stars, "Repeated stage claim cannot pay coins twice or grant stage stars")
			var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				var image := get_viewport().get_texture().get_image()
				var stage_scale := minf(image.get_width() / 480.0, image.get_height() / 800.0)
				var pixels := 3.0 * stage_scale
				var theme_artwork := restored_progress.get_node("UnlockThemeIcon/Artwork") as TextureRect
				check(is_equal_approx(theme_artwork.material.get_shader_parameter("outline_pixels"), stage_scale),
					"Theme unlock artwork uses one stage unit at %s" % dimensions)
				for prize_name: String in ["StageCoinLargeReward", "StageStarLargeReward"]:
					var holder := main.content.find_child(prize_name, true, false) as Control
					var visual := holder.find_child("CoinPackVisual", true, false) as TextureRect
					var shadow := holder.find_child("SingleStageLevelCoinRewardShadowExtrusion01", true, false) as TextureRect
					check(is_equal_approx(visual.material.get_shader_parameter("outline_pixels"), pixels)
						and is_equal_approx(shadow.material.get_shader_parameter("outline_pixels"), pixels),
						"Large prize and shadow use three stage units at %s" % dimensions)
				if !directory.is_empty():
					image.save_png(directory.path_join("first_level_coins_%s_%d.png" % [language, dimensions.x]))
			# A restart after presentation settles the same receipt and never creates
			# another prize or stage stars; normal Continue follows the same exit.
			if dimensions.x == 690:
				main._clear()
				GameState.load_game()
				main._resume_saved_single_player_level()
			else:
				button.pressed.emit()
			await get_tree().process_frame
			check(!get_tree().get_nodes_in_group("single_player_theme_popup").is_empty() and GameState.get_pending_single_player_reward().is_empty(), "After the first regular prize the player selects a theme")
			GameState.load_game()
			check(GameState.soft_currency == before + expected and GameState.stars == attempt_stars, "First level reload preserves one coin payment and only remaining-attempt stars")

	get_window().min_size = original_min
	get_window().size = original_size
	main.quiz_stage = true

func check_direct_prize_flight() -> void:
	var component: Node = main._portrait_stage_reward
	var source_rect: Rect2 = component.prize.get("stage_rect")
	var stars := main.content.find_child("StageStarLargeReward", true, false) as Control
	check(stars != null, "The first-level prize displays the earned stars")
	var star_source: Rect2 = stars.get("stage_rect") if stars != null else Rect2()
	# A restored screen can spend an entire fade interval building its first
	# frame. Slow that frame before pausing and stepping the real flight tween.
	var previous_speed: float = Engine.time_scale
	Engine.time_scale = 0.01
	if !await campaign_wait(func(): return component._transition_started, "Direct prize begins its entrance"):
		Engine.time_scale = previous_speed
		return
	var prize: Control = component.prize
	var target: Rect2 = component._primary_prize_rect()
	var animations: Array[Tween] = get_tree().get_processed_tweens()
	for animation: Tween in animations:
		animation.pause()
	Engine.time_scale = previous_speed
	var flight: Tween = component._animations.back()
	# Replay from its authored source so first-frame construction time cannot
	# consume either of the intermediate samples.
	flight.stop()
	prize.set("stage_rect", source_rect)
	main.COMPOSITED_FADE.set_opacity(prize, 0.0)
	flight.custom_step(0.025)
	var early_rect: Rect2 = prize.get("stage_rect")
	var early: float = main.COMPOSITED_FADE.get_opacity(prize)
	flight.custom_step(0.025)
	var late_rect: Rect2 = prize.get("stage_rect")
	var late: float = main.COMPOSITED_FADE.get_opacity(prize)
	check(early_rect.get_center().y > late_rect.get_center().y and late_rect.get_center().y > target.get_center().y, "Direct prize flies upward from the main reward source geometry")
	check(early > 0.0 and late > early and late < 1.0, "Direct prize fades in throughout the flight (%.4f -> %.4f)" % [early, late])
	check(!prize.has_node("RewardCoinSparkleLayer") and (stars == null or !stars.has_node("RewardCoinSparkleLayer")),
		"Neither icon glints during the flight")
	if stars != null:
		var star_flight: Tween = component._animations[-2]
		star_flight.stop()
		stars.set("stage_rect", star_source)
		main.COMPOSITED_FADE.set_opacity(stars, 0.0)
		star_flight.custom_step(0.05)
		var star_rect: Rect2 = stars.get("stage_rect")
		check(is_equal_approx(star_rect.get_center().y, late_rect.get_center().y)
			and is_equal_approx(main.COMPOSITED_FADE.get_opacity(stars), late), "Stars and coins rise and fade in together")
	check(!bool(GameState.get_active_single_player_stage_reward().get("presentation_started", false)), "Flight never marks the prize presented before landing")
	for holder: Control in [prize, stars]:
		if holder != null:
			for shadow: TextureRect in holder.get_meta("main_reward_icon_shadow_layers", []):
				check(is_zero_approx(main.COMPOSITED_FADE.get_opacity(shadow)), "Direct prize shadow waits until landing")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		for shadow: TextureRect in prize.get_meta("main_reward_icon_shadow_layers"):
			check(shadow.get("_state").is_empty(), "Transparent prize shadow skips mask preparation during flight")
		if stars != null:
			var coin_visual := prize.find_child("CoinPackVisual", true, false) as Control
			var star_visual := stars.find_child("CoinPackVisual", true, false) as Control
			check(star_visual.size.is_equal_approx(coin_visual.size)
				and star_visual.size.is_equal_approx(late_rect.size)
				and late_rect.size.x > early_rect.size.x and late_rect.size.x < target.size.x,
				"Both large icons draw at the same intermediate growing size in flight")
		var visible_prize: Image = get_viewport().get_texture().get_image()
		main.COMPOSITED_FADE.set_opacity(prize, 0.0)
		await RenderingServer.frame_post_draw
		check(visible_prize.get_data() != get_viewport().get_texture().get_image().get_data(), "Direct flight draws visible intermediate GPU pixels")
		main.COMPOSITED_FADE.set_opacity(prize, late)
	for animation: Tween in animations:
		if animation.is_valid():
			animation.play()

func check_direct_prize_bounce() -> void:
	var component: Node = main._portrait_stage_reward
	var coins: Control = component.prize
	var stars: Control = component.reward_source(GameState.STAGE_REWARD_STARS)
	if stars == null:
		return
	var rest_scale: Vector2 = coins.scale
	var previous_speed: float = Engine.time_scale
	Engine.time_scale = 0.25
	if await campaign_wait(func(): return coins.scale.x > rest_scale.x * 1.05, "Direct prize grows after landing"):
		check(stars.scale.is_equal_approx(coins.scale), "Stars bounce in sync with the coin pack")
		check(!coins.has_node("RewardCoinSparkleLayer") and !stars.has_node("RewardCoinSparkleLayer"),
			"Neither icon glints during the bounce")
		var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
		if DisplayServer.get_name() != "headless" and !directory.is_empty():
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(directory.path_join(
				"direct_prizes_bounce_%s_%d.png" % [Database.current_language, get_window().size.x]))
		if await campaign_wait(func(): return coins.pivot_offset.is_zero_approx(), "Coin bounce finishes"):
			check(stars.scale.is_equal_approx(rest_scale) and stars.pivot_offset.is_zero_approx(),
				"Both icons settle back to their landing size together")
			check(!coins.has_node("RewardCoinSparkleLayer") and !stars.has_node("RewardCoinSparkleLayer"),
				"Neither icon glints while their shadows fade in")
	Engine.time_scale = previous_speed

func check_prize_glints(visuals: Array[Control], capture_name: String = "") -> void:
	var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	var capture := DisplayServer.get_name() != "headless" and !directory.is_empty() and !capture_name.is_empty()
	var animations: Array[Tween] = []
	for visual: Control in visuals:
		if is_instance_valid(visual):
			await campaign_wait(func(): return visual.has_node("RewardCoinSparkleLayer"),
				"Prize glints start after the entrance")
		var layer := visual.get_node_or_null("RewardCoinSparkleLayer") if is_instance_valid(visual) else null
		var label: String = str(visual.name) if is_instance_valid(visual) else "missing prize"
		if is_instance_valid(visual) and is_instance_valid(visual.get_parent()) and visual.name == &"PayoutVisual":
			label = str(visual.get_parent().name)
		check(layer != null and layer.get_child_count() == 3, "Three glints start automatically on " + label)
		if DisplayServer.get_name() != "headless" and is_instance_valid(visual):
			await RenderingServer.frame_post_draw
			for shadow: TextureRect in visual.get_meta("main_reward_icon_shadow_layers", []):
				check(!shadow.get("_state").is_empty(), "Visible prize shadow resumes rendering on %s (alpha=%s, visible=%s, size=%s)" % [
					label, shadow.self_modulate.a, shadow.is_visible_in_tree(), shadow.size])
		if layer == null:
			continue
		for sparkle: Node2D in layer.get_children():
			var animation := sparkle.get_meta(&"reward_sparkle_tween") as Tween if sparkle.has_meta(&"reward_sparkle_tween") else null
			check(animation != null and animation.is_valid(), "A live glint tween belongs to " + label)
			if capture and animation != null and animation.is_valid():
				animation.stop()
				main._reset_reward_coin_sparkle(sparkle)
				var delay: float = float(sparkle.get_meta("reward_sparkle_delay")) * 1.3
				animation.custom_step(delay + main.PORTRAIT_FINAL_REWARD_SPARKLE_FADE_IN_DURATION)
				animations.append(animation)
	if capture:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join(capture_name))
		for animation: Tween in animations:
			if animation.is_valid():
				animation.play()

func check_reward_policy_and_timing() -> void:
	main._clear()
	main.quiz_stage = false
	var policy: Dictionary = GameState.GAME_DESIGN.get_value("economy.rewards.single_stage_level")
	var original_amount: int = int(policy.amount)
	var original_currency: String = str(policy.currency)
	policy.amount = original_amount + 7
	check(main._single_player_stage_reward_amount(0, 0, 1) == original_amount + 7, "Single-stage amount comes from its explicit policy")
	policy.currency = GameState.STAGE_REWARD_STARS
	check(main._single_player_stage_reward_currency(0, 0, 1) == GameState.STAGE_REWARD_STARS, "Single-stage currency comes from GameDesignConfig")
	check(main._single_player_stage_reward_currency(4, 0, 3) == GameState.STAGE_REWARD_STARS and main._single_player_stage_reward_amount(4, 0, 3) == GameState.WORD_REWARD_COINS, "Single-stage policy does not change ordinary word stages")
	policy.amount = original_amount
	policy.currency = original_currency
	for durations: Vector2 in [Vector2(0.9, 0.05), Vector2(0.05, 0.9)]:
		var parent := Control.new()
		add_child(parent)
		var component: Node = preload("res://scripts/ui/portrait_stage_reward.gd").new()
		add_child(component)
		component.PORTRAIT_FINAL_REWARD_CHAIN_HOLD_DURATION = 0.001
		component.PORTRAIT_FINAL_REWARD_REPLACE_DURATION = durations.x
		component.PORTRAIT_FINAL_REWARD_BACKGROUND_FADE_DURATION = durations.y
		component.build(parent, 20, Rect2(180, 380, 120, 120), false, 1)
		var chain := Control.new()
		parent.add_child(chain)
		var icon := TextureRect.new()
		chain.add_child(icon)
		var count := Label.new()
		chain.add_child(count)
		var background := ColorRect.new()
		background.size = get_viewport().get_visible_rect().size
		parent.add_child(background)
		var claims := [0]
		component.claim_peak.connect(func(_source: Control) -> void: claims[0] += 1)
		for index in range(5):
			await get_tree().process_frame
		component.begin_transition(chain, null, icon, count, component.prize, background, null,
			component.prize_glow, component.prize_amount, component.action, component.collect)
		await get_tree().create_timer(0.2).timeout
		check(!component._claim_emitted and claims[0] == 0, "Neither shorter animation may start the payout before the longer one finishes")
		var moving_rect: Rect2 = component.prize.stage_rect
		await get_tree().create_timer(0.15).timeout
		check(!component.prize.stage_rect.is_equal_approx(moving_rect), "Prize keeps moving while waiting for background coverage")
		await component.presentation_visible
		check(component.prize.stage_rect.is_equal_approx(component._portrait_final_reward_center_rect(component.PORTRAIT_FINAL_REWARD_COIN_SIZE)) and component._cover.complete, "Visible-prize signal waits for both flight and background coverage")
		check(claims[0] == 0, "Visibility marker precedes the bounce payout")
		await get_tree().create_timer(0.4).timeout
		check(claims[0] == 1, "Each timing order produces one payout peak")
		component.queue_free()
		parent.queue_free()
		await get_tree().process_frame
	main.quiz_stage = true

func check_restart_after_visible_prize() -> void:
	main._clear()
	main.ads_enabled = false
	main.quiz_stage = false
	var language: String = Database.current_language
	GameState.reset_single_level_attempt(language, 0, true, true, false)
	GameState.select_single_level_theme(language, 0, Database.get_theme_index_by_id(9), 1)
	var statuses: Array = GameState.ensure_single_level_progress(language, 0, 1)
	statuses[0] = 1
	GameState.clear_pending_single_player_reward(false)
	var result: Dictionary = {"single_player_level_index": 0, "single_player_word_slot": 0,
		"single_player_total_count": 1, "single_player_level_completed": true, "single_player_stage_won": true}
	var amount: int = GameState.GAME_DESIGN.get_int("economy.rewards.single_stage_level.amount")
	GameState.set_active_single_player_session({"kind": "next", "language": language, "level_index": 0,
		"word_slot": 0, "theme_id": 9, "data": {"result": result, "reward_currency": GameState.STAGE_REWARD_COINS,
		"reward_amount": amount, "reward_claimed": false, "reward_double_resolved": false}}, true)
	main.single_player_active_level_index = 0
	main.single_player_active_word_slot = 0
	main.last_result_data = result
	main.last_result_is_win = true
	var before: int = GameState.soft_currency
	main._show_single_player_reward_chain_screen()
	check(!bool(GameState.get_active_single_player_stage_reward().get("presentation_started", false)), "The post-visible restart fixture starts with no marker")
	await main._portrait_stage_reward.presentation_visible
	check(bool(GameState.get_active_single_player_stage_reward().get("presentation_started", false)) and GameState.soft_currency == before, "Actual visible frame persists intent before payout")
	main._clear()
	GameState.load_game()
	main._resume_saved_single_player_level()
	check(GameState.soft_currency == before + amount and get_tree().get_nodes_in_group("single_player_theme_popup").is_empty() and main.single_player_active_level_index == 1, "Restart after visibility settles the same prize once and starts level two directly")
	GameState.load_game()
	check(GameState.soft_currency == before + amount, "Repeated restart after visibility cannot pay again")
	main.quiz_stage = true

func run() -> void:
	var metadata := MetadataUI.new()
	var assignments: Dictionary = GameState._single_player_bucket(Database.current_language)["level_question_slots"]
	var previous: Dictionary = assignments.duplicate(true)
	assignments.erase("98")
	check(metadata._single_player_stage_is_quiz(98, 1) and metadata.level_builds == 1, "Legacy metadata can still derive its quiz assignment")
	assignments["98"] = [2]
	check(!metadata._single_player_stage_is_quiz(98, 1) and metadata._single_player_stage_is_quiz(98, 2), "Saved quiz slots determine the stage type")
	assignments["98"] = []
	check(!metadata._single_player_stage_is_quiz(98, 2), "An explicitly downgraded quiz stays a word stage")
	check(metadata._single_player_level_word_count(98) == metadata._single_player_level_word_target(98) and metadata.level_builds == 1, "Saved stage metadata and configured count never select content")
	assignments.clear()
	assignments.merge(previous, true)
	metadata.free()
	GameState.ad_personalization_choice = GameState.AdPersonalizationChoice.ACCEPTED
	main = TestUI.new()
	add_child(main)
	await check_reward_policy_and_timing()
	await check_regular_crossword_reward()
	await check_legacy_prize_and_currency()
	await check_prize_without_double()
	await check_restart_after_visible_prize()
	# Legacy coin-paying single-stage snapshots still use the same stage offer.
	fixture(false, true, 1)
	check(main.content.find_child("StageCoinLargeReward", true, false) != null, "one-stage level uses large stage reward")
	main._clear()
	# Older saves can also hold a separate coin completion reward for a one-stage level.
	main.quiz_stage = false
	GameState.active_single_player_session = {}
	GameState.pending_single_player_reward = GameState._normalize_pending_single_player_reward({
		"language": Database.current_language, "level_index": 0, "word_count": 1,
		"amount": 35, "stars_amount": 0})
	main.last_result_data = {"single_player_level_index": 0, "single_player_word_slot": 0,
		"single_player_total_count": 1, "single_player_level_completed": true, "single_player_level_summary_view": true}
	main._portrait_single_reward_resume_without_intro = true
	main._show_single_player_reward_chain_screen()
	check_blue_reward_background("The legacy completion reward starts with a full blue background")
	var legacy_progress := main.content.find_child("ThemeUnlockProgress", true, false) as Control
	check(legacy_progress != null, "Legacy coin completion reward builds theme progress without a star award")
	if legacy_progress != null:
		await campaign_wait(func() -> bool: return legacy_progress.is_visible_in_tree(), "Legacy coin completion reward reveals its saved progress")
	await check_prize_glints([main.content.find_child("LevelCompletionRewardPrize", true, false) as Control])
	main._clear()
	await check_legacy_completion_chest()
	main._clear()
	# Level rewards use the shared prize visuals too: keep their claim sequence intact.
	GameState.active_single_player_session = {}
	GameState.pending_single_player_reward = GameState._normalize_pending_single_player_reward({
		"language": Database.current_language, "level_index": 9, "word_count": 3,
		"amount": 35, "stars_amount": 10})
	var coins_before_summary: int = GameState.get_soft_currency()
	var stars_before_summary: int = GameState.get_stars()
	main.last_result_is_win = true
	main.last_result_data = {"single_player_level_index": 9, "single_player_word_slot": 2,
		"single_player_total_count": 3, "single_player_level_completed": true, "single_player_level_summary_view": true}
	main.ads_enabled = false
	main._portrait_single_reward_resume_without_intro = true
	main._show_single_player_reward_chain_screen()
	check_blue_reward_background("The hard crossword chest starts with a full blue background before the patterned cover")
	check(main.content.find_child("ChestCoinPayout", true, false) == null, "First frame skips hidden chest payouts")
	if !await campaign_wait(func(): return main.content.find_child("ChestStarPayout", true, false) != null, "Chest prepares both prizes before opening"):
		return
	var capture_dir: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !capture_dir.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(capture_dir.path_join("chest_blue_intro.png"))
	var coins := main.content.find_child("ChestCoinPayout", true, false) as Control
	var stars := main.content.find_child("ChestStarPayout", true, false) as Control
	var chest := main.content.find_child("LevelCompletionRewardPrize", true, false) as Control
	var face := chest.get_node("ChestClosedVisual").material as ShaderMaterial
	check(face == chest.get_node("ChestOpenVisual").material and !chest.has_node("ChestFlashOverlay")
		and !chest.has_meta("main_reward_icon_shadow_layers"), "Payout chest uses one face pass without an invisible shadow")
	var coin_glow := coins.get_node_or_null("PayoutGlow") as TextureRect
	var star_glow := stars.get_node_or_null("PayoutGlow") as TextureRect
	var saw_payout := false
	var saw_chest_fade := false
	var saw_pressure_flash := false
	var saw_early_payout_glint := false
	var saw_launch_on_burst := false
	var saw_glow_during_settle := false
	# Sample the short burst and settle phases even on a slow hidden GPU window.
	var previous_speed := Engine.time_scale
	Engine.time_scale = 0.25
	var summary_deadline: int = Time.get_ticks_msec() + 22000
	while Time.get_ticks_msec() < summary_deadline:
		var chest_alpha: float = main.COMPOSITED_FADE.get_opacity(chest)
		var chest_open: bool = chest.get_node("ChestOpenVisual").visible
		var coin_alpha: float = main.COMPOSITED_FADE.get_opacity(coins)
		var star_alpha: float = main.COMPOSITED_FADE.get_opacity(stars)
		var flash_alpha: float = face.get_shader_parameter("flash")
		saw_chest_fade = saw_chest_fade or (chest_open and chest_alpha > 0.15 and chest_alpha < 0.8)
		if !saw_launch_on_burst and chest_open and flash_alpha > 0.05 and coin_alpha > 0.1 and coin_alpha < 0.9 and star_alpha > 0.1:
			saw_launch_on_burst = true
			check(coins.get_global_rect().get_center().x < chest.get_global_rect().get_center().x
				and stars.get_global_rect().get_center().x > chest.get_global_rect().get_center().x,
				"Both prizes are already moving apart during the burst")
			check(coin_glow != null and star_glow != null and coin_glow.self_modulate.a < 0.01
				and star_glow.self_modulate.a < 0.01, "Separate glows stay transparent while the prizes grow")
			if !capture_dir.is_empty() and DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(capture_dir.path_join("chest_payout_burst.png"))
		if !saw_glow_during_settle and coin_glow != null and star_glow != null:
			var coin_visual := coins.get_node("PayoutVisual") as Control
			if is_equal_approx(coin_alpha, 1.0) and coin_visual.scale.x > 1.0 \
				and coin_glow.self_modulate.a > 0.1 and coin_glow.self_modulate.a < 0.5 and star_glow.self_modulate.a > 0.1:
				saw_glow_during_settle = true
				if !capture_dir.is_empty() and DisplayServer.get_name() != "headless":
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png(capture_dir.path_join("chest_payout_transition.png"))
		saw_payout = saw_payout or (coin_alpha > 0.9 and star_alpha > 0.9)
		saw_pressure_flash = saw_pressure_flash or (chest.is_visible_in_tree() and flash_alpha > 0.5 and chest.get_meta("reward_chest_closed_visual").visible)
		if chest.visible:
			saw_early_payout_glint = saw_early_payout_glint or coins.has_node("PayoutVisual/RewardCoinSparkleLayer") \
				or stars.has_node("PayoutVisual/RewardCoinSparkleLayer")
		if saw_payout and !chest.visible and Engine.time_scale != previous_speed:
			Engine.time_scale = previous_speed
			summary_deadline = Time.get_ticks_msec() + 4000
		await get_tree().process_frame
	Engine.time_scale = previous_speed
	check(saw_launch_on_burst, "Both prizes launch while the open chest still carries the burst flash")
	check(saw_glow_during_settle, "Both glows fade in while the prize icons shrink")
	check(saw_chest_fade and saw_payout, "The open chest fades into the coin and star prizes")
	check(saw_pressure_flash, "closed chest visibly whitens before opening")
	check(!chest.has_node("RewardCoinSparkleLayer"), "The chest has no glints during or after opening")
	check(!saw_early_payout_glint, "Coins and stars wait until the chest transition has finished before glinting")
	check(GameState.get_soft_currency() == coins_before_summary + 35 and GameState.get_stars() == stars_before_summary + 10, "shared visuals preserve level coin/star grants")
	check(bool(GameState.pending_single_player_reward.get("claimed", false)) and bool(GameState.pending_single_player_reward.get("stars_claimed", false)), "level claim flags stay durable")
	check(main.content.find_child("SinglePlayerRewardHeroViewport", true, false) == null, "level summary still omits hero viewport")
	check(!main.content.find_child("LevelCompletionRewardPrize", true, false).visible, "The faded chest stays hidden")
	var star_amount := main.content.find_child("ChestStarPayout", true, false).find_child("PayoutAmount", true, false) as Label
	check(star_amount.text == "x10" and is_equal_approx(main.COMPOSITED_FADE.wrap(star_amount).get("opacity"), 1.0),
		"The final star amount is visible after the prizes separate")
	check(main.content.find_child("FinalRewardContinueButton", true, false).self_modulate.a > 0.99, "level summary action restores visible alpha")
	check(main.content.find_child("FinalRewardGlow", true, false) == null, "The chest has no shared centered glow")
	for prize: Control in [coins, stars]:
		var prize_glow := prize.get_node_or_null("PayoutGlow") as TextureRect
		check(prize_glow != null and prize_glow.self_modulate.a > 0.5 and prize_glow.size.x < main.PORTRAIT_FINAL_REWARD_GLOW_SIZE.x
			and (prize_glow.position + prize_glow.size * 0.5).is_equal_approx(prize.size * 0.5),
			"Each prize has a small visible glow centered under its icon")
	await check_prize_glints([coins.get_node("PayoutVisual") as Control, stars.get_node("PayoutVisual") as Control],
		"chest_payout_glints.png")
	main._clear()
	# Standalone presentation has no dependency on the gameplay adapter.
	var parent := Control.new()
	parent.theme = main.ui.theme
	add_child(parent)
	var component := preload("res://scripts/ui/portrait_stage_reward.gd").new()
	parent.add_child(component)
	component.claim_peak.connect(_standalone_claim)
	component.double_requested.connect(_standalone_double)
	component.continue_requested.connect(_standalone_continue)
	var source_rect := Rect2(180, 380, 120, 120)
	component.build(parent, 25, source_rect, true, 5)
	var child_count: int = parent.get_child_count()
	component.build(parent, 25, source_rect, true, 5)
	check(parent.get_child_count() == child_count, "duplicate build is ignored")
	var chain := Control.new()
	parent.add_child(chain)
	var source := Control.new()
	chain.add_child(source)
	var count_label := Label.new()
	chain.add_child(count_label)
	main.queue_free()
	await get_tree().process_frame
	var balances: Vector2i = Vector2i(GameState.get_soft_currency(), GameState.get_stars())
	component.begin_transition(chain, null, source,
		count_label, component.prize, null, null, component.prize_glow,
		component.prize_amount, component.action, component.collect)
	component.begin_transition(chain, null, source,
		count_label, component.prize, null, null, component.prize_glow,
		component.prize_amount, component.action, component.collect)
	await get_tree().create_timer(3.0).timeout
	check(standalone_claims == 1, "standalone transition emits one peak intent after adapter deletion")
	check(!bool(component.action.get("button_disabled")) and !bool(component.collect.get("button_disabled")), "standalone actions become available")
	component._on_claim_peak(component.prize)
	check(standalone_claims == 1, "repeat peak does not repeat claim intent")
	component.action.emit_signal("pressed")
	component.collect.emit_signal("pressed")
	check(standalone_doubles == 1 and standalone_continues == 1, "standalone actions emit intents")
	check(Vector2i(GameState.get_soft_currency(), GameState.get_stars()) == balances, "standalone component never changes balances")
	component.stop()
	check(!component.multiplier_meter.running, "stop cancels the moving meter")
	component.action.emit_signal("pressed")
	component.collect.emit_signal("pressed")
	check(standalone_doubles == 1 and standalone_continues == 1, "stopped presentation ignores actions")
	check(component._animations.is_empty(), "stop cancels all stage animations")
	parent.queue_free()
	print("PORTRAIT_STAGE_REWARD " + JSON.stringify({"checks": checks, "failures": failures}))
	await get_tree().process_frame
	get_tree().quit(0 if failures.is_empty() else 1)

func check_legacy_completion_chest() -> void:
	# A saved multi-stage crossword may resume between the two currency claims.
	main.ads_enabled = false
	main.quiz_stage = false
	main.last_result_is_win = true
	GameState.active_single_player_session = {}
	GameState.pending_single_player_reward = GameState._normalize_pending_single_player_reward({
		"language": Database.current_language, "level_index": 5, "word_count": 3,
		"word_slot": 2, "amount": 35, "stars_amount": 25, "claimed": true})
	var coins_before := GameState.get_soft_currency()
	var stars_before := GameState.get_stars()
	main.last_result_data = {"single_player_level_index": 5, "single_player_word_slot": 2,
		"single_player_total_count": 3, "single_player_level_completed": true, "single_player_level_summary_view": true}
	main._portrait_single_reward_resume_without_intro = true
	main._show_single_player_reward_chain_screen()
	if !await campaign_wait(func(): return GameState.pending_single_player_reward.get("stars_claimed", false),
		"Legacy completion credits the remaining stars"):
		return
	check(main.content.find_child("ChestStarPayout", true, false) != null, "Legacy rewards use the shared chest")
	check(GameState.get_soft_currency() == coins_before and GameState.get_stars() == stars_before + 25,
		"Resuming a partial claim does not pay the coins twice")
	check(GameState.claim_pending_single_player_level_stars() == 0, "Legacy stars are paid once")

func check_offer_update_work(language: String, width: int) -> void:
	var parent := Control.new()
	parent.theme = main.ui.theme
	add_child(parent)
	var component := CountingOffer.new()
	parent.add_child(component)
	component.build(parent, 40, Rect2(180, 380, 120, 120), true, 5)
	for _i in range(4): await get_tree().process_frame
	var icon := component.action.get_node("Icon") as Control
	var caption := component.action.find_child("Text", true, false) as Label
	var coin := component.action.get_node("TrailingIcon") as Control
	main.COMPOSITED_FADE.set_opacity(component.action, 1.0)
	var positions := Vector3(icon.position.x, caption.global_position.x, coin.position.x)
	var amount_center := -1.0
	for cursor: float in [0.1, 0.3, 0.5, 0.1]:
		component.multiplier_meter.set_cursor(cursor)
		component._update_ad_amount()
		var amount := roundi(40 * component.selected_multiplier())
		check(caption.text.ends_with("\t%d" % amount) and caption.tab_stops.size() == 1,
			"Offer displays the selected amount in its own column")
		if !caption.tab_stops.is_empty():
			var number_width := caption.get_theme_font("font").get_string_size(
				str(amount), HORIZONTAL_ALIGNMENT_LEFT, -1.0, caption.get_theme_font_size("font_size")).x
			var center := caption.tab_stops[0] + number_width * 0.5
			if amount_center < 0.0:
				amount_center = center
			check(is_equal_approx(center, amount_center), "Offer amount stays centered at %d coins" % amount)
		check(positions.is_equal_approx(Vector3(icon.position.x, caption.global_position.x, coin.position.x)),
			"Offer icons and caption stay fixed at %d coins" % amount)
		if !OS.get_environment("HANGMAN_UI_CAPTURE_DIR").is_empty() and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			campaign_capture(main, "offer_%d" % amount, language, width)
	var configurations: int = component.full_configurations
	var nodes: int = parent.find_children("*", "", true, false).size()
	for index in range(100):
		component.multiplier_meter.set_cursor(0.1 if index % 2 == 0 else 0.5)
		component._update_ad_amount()
	check(component.full_configurations == configurations, "Sector changes only update the amount, without rebuilding icons/fonts/shadows")
	for _i in range(4): await get_tree().process_frame
	check(parent.find_children("*", "", true, false).size() == nodes, "Repeated amount changes do not accumulate visual nodes")
	component._reveal_final_reward_actions(component.action, component.collect)
	var delay: Tween = component._animations.back()
	delay.pause()
	var reveal_after: float = component.PORTRAIT_FINAL_REWARD_ACTION_REVEAL_DURATION + component.PORTRAIT_FINAL_REWARD_COLLECT_DELAY
	delay.custom_step(reveal_after - 0.01)
	check(bool(component.collect.get("button_disabled")), "Collect remains disabled until the shared decline delay elapses")
	component.stop()
	check(!delay.is_valid() and is_zero_approx(main.COMPOSITED_FADE.get_opacity(component.collect)), "Leaving during the delay cancels the collect reveal")
	parent.queue_free()
	await get_tree().process_frame

func campaign_wait(predicate: Callable, message: String) -> bool:
	var deadline: int = Time.get_ticks_msec() + 10000
	while !predicate.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var ready: bool = predicate.call()
	check(ready, message)
	return ready

func campaign_capture(ui: Node, tag: String, language: String, width: int) -> void:
	var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !directory.is_empty() and DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(directory.path_join("campaign_%s_%s_%d.png" % [tag, language, width]))

func check_legacy_prize_and_currency() -> void:
	var policy: Dictionary = GameState.GAME_DESIGN.get_value("economy.rewards.single_stage_level")
	var old_currency: String = str(policy.currency)
	for language: String in MATRIX.languages():
		GameState.word_language = language
		GameState.interface_language = language
		Database.load_languages(language,language)
		for dimensions: Vector2i in MATRIX.sizes():
			main._clear()
			get_window().min_size = dimensions
			get_window().size = dimensions
			GameState.single_player = {}
			GameState.single_player_resume_states = {}
			GameState.clear_active_single_player_session(false)
			GameState.clear_pending_single_player_reward(false)
			GameState.guided_onboarding_completed = true
			GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
			GameState.soft_currency = 250
			GameState.stars = 0
			main.ads_enabled = false
			main.quiz_stage = false
			var currency: String = "coins" if dimensions.x==960 else "stars"
			policy.currency = currency
			GameState.select_single_level_theme(language,1,Database.get_theme_index_by_id(9),1)
			GameState._single_player_bucket(language)["unlocked_level"] = 2
			GameState.ensure_single_level_progress(language,1,1)[0] = 2
			var result: Dictionary = {"single_player_level_index":1,"single_player_word_slot":0,
				"single_player_total_count":1,"single_player_level_completed":true,"single_player_stage_won":false}
			GameState.set_active_single_player_session({"kind":"next","language":language,"level_index":1,"word_slot":0,"theme_id":9,
				"data":{"result":result,"reward_currency":"coins","reward_amount":0,"reward_claimed":true,"reward_double_resolved":true}})
			main._invalidate_single_player_level_cache()
			if MATRIX.is_first(language, dimensions):
				GameState._save_write_in_progress = true
				main._resume_saved_single_player_level()
				GameState._save_write_in_progress = false
				check(is_instance_valid(main._home_logo_reveal), "Failed repair during resume leaves a real Home screen for retry")
			main._resume_saved_single_player_level()
			if await campaign_wait(func(): return is_instance_valid(main._portrait_stage_reward) and !main._portrait_stage_reward.action.get("button_disabled") and main.COMPOSITED_FADE.get_opacity(main._portrait_stage_reward.action)>0.99, "Legacy zero prize opens for either configured currency"):
				var amount: int = int(policy.amount)
				check(GameState.soft_currency==(250+amount if currency=="coins" else 250) and GameState.stars==(amount if currency=="stars" else 0), "Repaired prize pays the selected currency exactly once")
				check(main.content.find_child("SinglePlayerRewardChain",true,false)==null, "Currency never decides whether a one-stage chain is shown")
				check(main.content.find_child("StageCoinRewardDoubleButton",true,false)==null, "Prize without ad availability has no doubling action")
				await check_prize_glints([main._portrait_stage_reward.prize])
				campaign_capture(main,"legacy_"+currency,language,dimensions.x)
				main._portrait_stage_reward.action.pressed.emit()
				await get_tree().process_frame
				check(get_tree().get_nodes_in_group("single_player_theme_popup").size()==1, "Either currency exits to the next theme after collection")
	policy.currency = old_currency
	main._clear()
	main.quiz_stage = true

func check_prize_without_double() -> void:
	main._clear()
	main.quiz_stage = false
	main.ads_enabled = true
	GameState.single_player = {}
	GameState.pending_single_player_reward = {}
	GameState.clear_active_single_player_session(false)
	GameState.word_language = "ru"
	Database.load_languages("ru","ru")
	GameState._single_player_bucket("ru")["unlocked_level"] = 1
	GameState.select_single_level_theme("ru",0,Database.get_theme_index_by_id(9),1)
	GameState.set_single_level_question_slots("ru",0,[])
	GameState.ensure_single_level_progress("ru",0,1)[0] = 1
	GameState.set_active_single_player_session({"kind":"next","language":"ru","level_index":0,"word_slot":0,
		"theme_id":9,"data":{"result":{"single_player_level_index":0,"single_player_word_slot":0,
		"single_player_total_count":1,"single_player_level_completed":true,"single_player_stage_won":true},
		"reward_currency":"coins","reward_amount":25,"reward_claimed":false,"reward_double_resolved":true}})
	main._invalidate_single_player_level_cache()
	var before: int = GameState.soft_currency
	main._resume_saved_single_player_level()
	if await campaign_wait(func(): return is_instance_valid(main._portrait_stage_reward) and main.COMPOSITED_FADE.get_opacity(main._portrait_stage_reward.action)>0.99, "Unshown prize is independent of an already resolved doubling choice"):
		check(GameState.soft_currency==before+25, "Base prize remains payable without a pending doubling offer")
		check(main._portrait_stage_reward.action.name==&"StageCoinRewardContinueButton" and main._portrait_final_reward_double_button==null, "Ad availability cannot resurrect resolved doubling")
		if RenderingServer.get_rendering_device() != null:
			await check_reward_store_snapshot()
	main._clear()
	main.ads_enabled = false

func check_reward_store_snapshot() -> void:
	await RenderingServer.frame_post_draw
	var page: Control = main.content
	var balance := GameState.get_soft_currency()
	var views := GameState.coin_refill_ad_views_remaining
	var until := GameState.coin_refill_ad_cooldown_until
	GameState.coin_refill_ad_views_remaining = 0
	GameState.coin_refill_ad_cooldown_until = GameState._coin_refill_ad_now() + 60
	main._open_coin_store(Callable(main, "_return_to_single_player_reward_from_coin_store"))
	var store := get_tree().get_first_node_in_group(&"coin_refill_popup")
	var frame := store.find_child("PopupBackdropSnapshot", true, false)
	var button := store.find_child("CoinRefillAdButton", true, false)
	var timer := button.get_node_or_null("CoinRefillCooldownTimer") as Timer
	check(frame != null and timer != null and !timer.is_stopped() and button.button_disabled, "Ad cooldown runs above the frozen reward")
	GameState.coin_refill_ad_views_remaining = 1
	GameState.coin_refill_ad_cooldown_until = 0
	if timer != null:
		timer.timeout.emit()
	check(!button.button_disabled and is_instance_valid(frame) and frame.texture != null, "Ad offer becomes available while the reward stays frozen")
	main._close_coin_store()
	check(main.content == page and GameState.get_soft_currency() == balance and (!is_instance_valid(frame) or frame.texture == null), "Shop returns to the same reward without replaying the grant")
	GameState.coin_refill_ad_views_remaining = views
	GameState.coin_refill_ad_cooldown_until = until
