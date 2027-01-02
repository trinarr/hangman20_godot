extends Node

const MATRIX = preload("res://tools/tests/test_matrix.gd")

const DESIGN = preload("res://scripts/core/game_design_config.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")

class QuizInterstitialAds extends Node:
	signal interstitial_shown
	signal interstitial_closed
	signal interstitial_failed_to_show(message: String)

	var loaded: bool = false
	var shows: Array[StringName] = []

	func is_native_available() -> bool:
		return true

	func show_interstitial(placement: StringName) -> bool:
		if !loaded:
			return false
		loaded = false
		shows.append(placement)
		return true

class TestUI extends "res://scripts/main_portrait.gd":
	var show_reward_ads: bool = false
	var quiz_interstitial_attempts: Array[int] = []
	var quiz_ads: QuizInterstitialAds
	var store_review_requests: Array[String] = []
	var collections: Array[Dictionary] = []
	var reward_cues: Array[StringName] = []
	var home_collection_origins: Dictionary[String, Vector2] = {}
	var inspect_intro := false

	func _play_crossword_opening_wave(grid_id: int, after_loading: bool = false) -> void:
		super._play_crossword_opening_wave(grid_id, after_loading)
		if inspect_intro and _portrait_crossword._preview != null:
			_portrait_crossword._entrance_wave.pause()

	func _ready() -> void:
		_build_root()
		_clear()
		GameSession.changed.connect(_persist_active_single_player_word_session)
		GameSession.changed.connect(_refresh_game_screen)
		GameSession.round_won.connect(_on_round_won)
		GameSession.round_lost.connect(_on_round_lost)
	func _portrait_ads_enabled() -> bool:
		return show_reward_ads
	func _store_review_store() -> String:
		return "google_play"
	func _launch_store_review(store: String) -> void:
		store_review_requests.append(store)
	func _portrait_ads_service() -> Node:
		return quiz_ads if is_instance_valid(quiz_ads) else super._portrait_ads_service()
	func _run_action_after_interstitial_if_ready(action: Callable, placement: StringName) -> void:
		if placement == &"quiz_correct":
			quiz_interstitial_attempts.append(single_player_active_word_slot)
		super._run_action_after_interstitial_if_ready(action, placement)
	func _play_single_player_reward_resource_collection(source: Control, currency: String,
		continue_button: Control = null, finished: Callable = Callable(), layer: int = 100) -> void:
		collections.append({"currency": currency, "home": is_instance_valid(_home_logo_reveal)})
		if is_instance_valid(_home_logo_reveal):
			home_collection_origins[currency] = source.get_global_transform_with_canvas() * (source.size * 0.5)
		super._play_single_player_reward_resource_collection(source, currency, continue_button, finished, layer)

var checks: int = 0
var failures: Array[String] = []

func _ready() -> void:
	run.call_deferred()

func _process(_delta: float) -> void:
	if OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)

func check(ok: bool, message: String) -> void:
	checks += 1
	if !ok:
		failures.append(message)

func home_collection_matches(main: TestUI, icon: Control, currency: String) -> Callable:
	if !is_instance_valid(icon):
		return func() -> bool: return false
	var expected: Vector2 = icon.get_global_transform_with_canvas() * (icon.size * 0.5)
	return func() -> bool:
		return main.home_collection_origins.get(currency, Vector2.ZERO).is_equal_approx(expected)

func ready_when(predicate: Callable, message: String) -> bool:
	var deadline: int = Time.get_ticks_msec() + 7000
	while !predicate.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var ready: bool = predicate.call()
	check(ready, message)
	return ready

var selected_case := OS.get_environment("HANGMAN_TEST_CASE")

func run() -> void:
	Engine.time_scale = 6.0
	if selected_case == "cat":
		await check_cat_animation()
	else:
		await check_campaign()
	print("CAMPAIGN_PROGRESSION ", JSON.stringify({"checks": checks, "failures": failures}))
	get_tree().quit(int(!failures.is_empty()))

func check_cat_animation() -> void:
	get_window().size = MATRIX.sizes().front()
	Database.load_languages(MATRIX.languages().front(), MATRIX.languages().front())
	var cat := preload("res://scripts/ui/tutorial_cat.gd").new()
	cat.size = Vector2(186, 186)
	cat.position = (get_viewport().get_visible_rect().size - cat.size) * 0.5
	add_child(cat)
	for step: int in [0, 4]:
		cat.joyful = step == 4
		await check_cat_layers(cat, get_window().size.x, step)
		await check_cat_eyes(cat, get_window().size.x, str(step))
	cat.queue_free()
	await get_tree().process_frame

func check_campaign() -> void:
	if selected_case in ["", "levels"]:
		check_campaign_rules()
	for language: String in MATRIX.languages():
		GameState.interface_language = language
		GameState.word_language = language
		Database.load_languages(language, language)
		if selected_case in ["", "levels"]:
			check_word_queues()
			check_no_repeated_crossword_words(language)
		for dimensions: Vector2i in MATRIX.sizes():
			get_window().min_size = dimensions
			get_window().size = dimensions
			if selected_case in ["", "tutorial"]:
				await check_opening_sequence(language, dimensions.x)
			if selected_case != "tutorial":
				await check_levels(language, dimensions)

func check_campaign_rules() -> void:
	check_crossword_connectivity()
	check(is_equal_approx(UIEffects.QUIZ_FEEDBACK_HOLD_SECONDS, 1.0), "The result holds for 1 second before exiting")
	for level: int in range(1, 66):
		check(DESIGN.is_bonus_level(level) == (level % 10 == 0), "Every tenth level is hard")
		var questions := 3 if level < 26 else (4 if level < 56 else 5)
		check(DESIGN.quiz_question_count(level) == questions, "Quiz length changes at levels 26 and 56")
		check(DESIGN.level_stage_count(level) == (questions if level % 10 == 5 else 1), "Only levels ending in five use quiz lengths")

func check_levels(language: String, dimensions: Vector2i) -> void:
	GameState.guided_onboarding_completed = true
	GameState.starting_reward_pending = false
	GameState.soft_currency = DESIGN.get_int("economy.starting_coins")
	for level_index: int in [3, 4, 5, 6, 10, 20]:
		if selected_case == "rewards" and level_index == 6:
			continue
		GameState.single_player = {}
		GameState.single_player_resume_states = {}
		GameState.clear_active_single_player_session(false)
		GameState.clear_pending_single_player_reward(false)
		GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
		GameState.ad_personalization_choice = GameState.AdPersonalizationChoice.DENIED
		GameState._single_player_bucket(language)["unlocked_level"] = level_index
		GameState.hearts = GameState.MAX_HEARTS
		GameSession.discard_current_round()
		var main := TestUI.new()
		main.show_reward_ads = level_index in [3, 20]
		add_child(main)
		if level_index in [5, 6, 10, 20]:
			GameState.settings[3] = 2
			main._audio_feedback.cue_requested.connect(main.reward_cues.append)
		var options: Array = main._single_player_level_theme_options(level_index)
		check(!options.is_empty(), "The level offers a theme")
		if options.is_empty():
			main.queue_free()
			await get_tree().process_frame
			continue
		main._confirm_single_player_theme_selection(level_index, int(options[0]))
		if level_index == 3:
			check(GameSession.crossword.entries.size() == 3, "Displayed level 3 starts with three crossword words")
		if level_index == 5:
			await play_quizzes(main, language, dimensions.x)
		else:
			if selected_case != "rewards" and ((level_index == 6 and dimensions.x == 960) or (level_index == 10 and dimensions.x == 690)):
				await check_failed_crossword_retry(main, language, level_index)
			await play_crossword(main, dimensions.x)
		if selected_case != "levels":
			await check_level_reward(main, language, dimensions, level_index)
		main.queue_free()
		await get_tree().process_frame

func check_level_reward(main: TestUI, language: String, dimensions: Vector2i, level_index: int) -> void:
	check(main.content.find_child("SinglePlayerRewardChain", true, false) == null, "No separate stage chain between gameplay and prize")
	if !DESIGN.is_quiz_level(level_index) and !DESIGN.is_bonus_level(level_index):
		check(main.content.find_child("StageCoinLargeReward", true, false) != null, "A normal crossword goes directly to the coin prize")
		if level_index == 3:
			await check_fixed_coin_reward_actions(main, language, dimensions.x)
		elif level_index == 4 and MATRIX.is_first(language, dimensions):
			if await ready_when(func(): return !main._portrait_stage_reward.action.button_disabled, "Level four reaches Continue"):
				main._portrait_stage_reward.action.pressed.emit()
				if await finish_review_test_home_entrance(main):
					check(main._store_review_delay == null and main.store_review_requests.is_empty(),
						"Level four does not schedule a store review")
	else:
		var prize: Node = main.content.find_child("LevelCompletionRewardPrize", true, false)
		check(prize != null and prize.has_node("ChestClosedVisual"), "Quiz and hard crossword levels open a chest")
		if DESIGN.is_quiz_level(level_index):
			var count: int = DESIGN.level_stage_count(level_index)
			var wins: int = GameState.get_single_level_guessed_count(language, level_index, count)
			check(GameState.get_pending_single_player_reward().get("amount") == [10, 25, 55, 100][wins],
				"The quiz chest pays coins by correct answer count")
			check(int(GameState.get_pending_single_player_reward().get("stars_amount", 0)) == 10 + 5 * wins,
				"The quiz chest saves stars based on correct answers")
		if level_index == 20:
			await check_bonus_chest_theme_progress(main, language, dimensions.x)
		elif MATRIX.is_first(language, dimensions):
			var before: int = GameState.get_soft_currency()
			var stars_before: int = GameState.get_stars()
			var pending: Dictionary = GameState.get_pending_single_player_reward()
			main._clear()
			GameState.load_game()
			GameState.interface_language = language
			main._resume_saved_single_player_level()
			check(GameState.get_pending_single_player_reward().get("claim_id") == pending.get("claim_id")
				and GameState.get_soft_currency() == before and GameState.get_stars() == stars_before,
				"An unclaimed chest survives a restart without paying early")
			var restored_prize: Node = main.content.find_child("LevelCompletionRewardPrize", true, false)
			check(restored_prize != null and restored_prize.has_node("ChestClosedVisual"), "Restart restores the chest presentation")
			if await ready_when(func(): return is_instance_valid(main._portrait_final_reward_continue_button) and !main._portrait_final_reward_continue_button.get("button_disabled"), "Restored chest reaches Continue"):
				if level_index == 5 and restored_prize != null:
					check(!restored_prize.visible and main.content.find_child("ChestStarPayout", true, false) != null,
						"The quiz chest gives way to the two prizes before Continue")
					var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
					if !directory.is_empty():
						await RenderingServer.frame_post_draw
						get_viewport().get_texture().get_image().save_png(directory.path_join("quiz_chest_%s_%d.png" % [language, dimensions.x]))
				main._portrait_final_reward_continue_button.pressed.emit()
				check(GameState.get_soft_currency() == before + int(pending.amount), "The chest pays its coin amount once")
				check(GameState.get_stars() == stars_before + int(pending.stars_amount), "The restored chest pays level stars once")
				check(GameState.claim_pending_single_player_reward() == 0, "Claiming the chest again adds no coins")
				check(GameState.claim_pending_single_player_level_stars() == 0, "Claiming the chest again adds no stars")
				if level_index == 5:
					await check_level_five_store_review(main)

func check_level_five_store_review(main: TestUI) -> void:
	check(main.store_review_requests.is_empty(), "The level prize does not launch a store review")
	if !await finish_review_test_home_entrance(main):
		return
	check(main.content.get_node_or_null("TournamentStartPrompt") == null,
		"Level five returns Home without opening the tournament introduction")
	if main._store_review_delay != null:
		main._store_review_delay.custom_step(2.05)
	check(main.store_review_requests == ["google_play"], "Level five allows one review request on Home")
	main.show_menu()
	if await finish_review_test_home_entrance(main):
		check(main._store_review_delay == null and main.store_review_requests == ["google_play"],
			"An ordinary Home visit does not schedule another review after level five")

func finish_review_test_home_entrance(main: TestUI) -> bool:
	if !await ready_when(func(): return is_instance_valid(main._home_logo_reveal), "Reward exit reaches Home"):
		return false
	var home := main._home_logo_reveal
	if !await ready_when(func(): return home._entrance_tween != null, "The Home entrance starts"):
		return false
	if home._entrance_tween.is_running():
		home._entrance_tween.custom_step(4.0)
	return true

func check_opening_sequence(language: String, width: int) -> void:
	GameState.single_player = {}
	GameState.single_player_resume_states = {}
	GameState.clear_active_single_player_session(false)
	GameState.clear_pending_single_player_reward(false)
	GameState.guided_onboarding_completed = false
	GameState.starting_reward_pending = true
	GameState.soft_currency = 0
	GameState.stars = 0
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	GameState.ad_personalization_choice = GameState.AdPersonalizationChoice.DENIED
	GameState.hearts = GameState.MAX_HEARTS
	GameSession.discard_current_round()
	var main := TestUI.new()
	main.show_reward_ads = true
	add_child(main)
	main.inspect_intro = true
	main._confirm_single_player_theme_selection(0, Database.get_theme_index_by_id(9))
	for level_index: int in range(3):
		var header := main._portrait_top_bar_content.find_child("GameLevelTitle", true, false) as Label
		var title := tr("TUTORIAL_TITLE") if level_index == 0 else (tr("CROSSWORD_LEVEL_TITLE") % [level_index, Database.get_theme_name(GameSession.theme_id)]).to_upper()
		check(header != null and header.text == title, "Numbering starts after the tutorial")
		check(main.single_player_active_level_index == level_index and !is_instance_valid(main._home_logo_reveal),
			"Opening crosswords follow in order without Home")
		check(GameSession.crossword.entries.size() == 2, "The tutorial and displayed levels 1–2 start with two crossword words")
		check(!GameState.is_single_player_guided_onboarding_completed() and !is_instance_valid(main._portrait_game_back_button),
			"Opening gameplay stays inside the guided sequence")
		main.collections.clear()
		var balance := Vector2i(GameState.get_soft_currency(), GameState.get_stars())
		if level_index == 0:
			await check_tutorial(main, width)
		elif level_index == 1:
			await check_guided_unlimited_attempts(main)
		else:
			await check_guided_third_level_refill(main)
		if !main.game_finished:
			await play_crossword(main, width)
		if level_index == 0:
			var chest := main.content.find_child("LevelCompletionRewardPrize", true, false) as Control
			check(is_instance_valid(chest) and chest.has_node("ChestClosedVisual"), "The tutorial reward opens a chest")
			main._portrait_handle_back_request()
			check(!is_instance_valid(main._home_logo_reveal), "Back cannot bypass the tutorial chest")
			if !await ready_when(func():
				return (is_instance_valid(main._portrait_final_reward_continue_button)
					and !main._portrait_final_reward_continue_button.get("button_disabled")),
				"The tutorial chest reaches Continue"):
				break
			check(GameState.get_soft_currency() == 600 and GameState.get_stars() == 50,
				"Opening the tutorial chest deposits the starting balance")
			if DisplayServer.get_name() != "headless":
				for heading: String in ["RewardTitle", "RewardSubtitle"]:
					var source := main.content.find_child(heading, true, false) as Label
					var image := main.content.find_child(heading + "Snapshot", true, false) as TextureRect
					check(is_instance_valid(image) and image.is_visible_in_tree() and image.texture != null
						and is_instance_valid(source) and !source.visible, "The settled tutorial heading uses its snapshot")
			check(!is_instance_valid(main._portrait_final_reward_double_button)
				and main.content.find_child("ThemeUnlockProgress", true, false) == null,
				"The tutorial chest offers only Continue")
			await capture_tutorial(width, "victory")
			var commits: Array[bool] = []
			var on_commit := func(): commits.append(GameState.has_single_level_seed(language, 1))
			GameState.save_committed.connect(on_commit)
			main._portrait_final_reward_continue_button.emit_signal("pressed")
			GameState.save_committed.disconnect(on_commit)
			check(commits.size() <= 2 and !commits.is_empty() and commits.back()
				and GameState._save_batch_depth == 0, "Continue commits the new seed with the first board after settling the chest")
			continue
		var component: Node = main._portrait_stage_reward
		if !is_instance_valid(component):
			check(false, "Each opening crossword reaches its coin result")
			break
		main._portrait_handle_back_request()
		check(!is_instance_valid(main._home_logo_reveal), "Back cannot bypass the opening result")
		if level_index < 2:
			check(component.collect == null and !is_instance_valid(main._portrait_final_reward_double_button),
				"The first two levels have only Continue")
			if !await ready_when(func(): return !component.action.button_disabled, "The opening result reaches Continue"):
				break
			check(main.collections == [{"currency": GameState.STAGE_REWARD_COINS, "home": false}],
				"The first two results animate coins on the result screen")
			await ready_when(func(): return is_equal_approx(main.COMPOSITED_FADE.get_opacity(component.action), 1.0),
				"Opening result Continue finishes appearing")
			var progress := main.content.find_child("ThemeUnlockProgress", true, false) as Control
			check(is_instance_valid(progress) and progress.is_visible_in_tree(), "The next reward shows theme unlock progress")
			await capture_tutorial(width, "next_reward")
			var saved_kinds: Array[String] = []
			var track_save := func(): saved_kinds.append(str(GameState.active_single_player_session.get("kind", "")))
			GameState.save_committed.connect(track_save)
			component.action.pressed.emit()
			GameState.save_committed.disconnect(track_save)
			if level_index == 1:
				check(saved_kinds == ["", "theme"] and GameState._save_batch_depth == 0,
					"Continue settles the level once and saves the guided theme with its seed once")
				var saved := GameState._read_save_file(GameState.SAVE_PATH)
				check(saved.active_single_player_session.theme_id == Database.get_theme_id(main.single_player_popup_selected_theme)
					and saved.single_player[language].level_seeds.has("2"), "Theme and seed are both durable before Play")
				check(get_tree().get_first_node_in_group("single_player_theme_popup") != null,
					"Level three offers theme selection directly from level two")
				main._portrait_handle_back_request()
				check(!is_instance_valid(main._home_logo_reveal), "Closing level-three theme selection keeps the guided route")
				main._confirm_single_player_theme_selection(2, int(main._single_player_level_theme_options(2)[0]))
			continue
		var collect := component.collect as StageLongButton
		check(collect != null and is_instance_valid(main._portrait_final_reward_double_button),
			"Level three displays base and rewarded actions")
		if collect == null or !await ready_when(func(): return !collect.button_disabled, "The third-level base action reveals"):
			break
		check(main.collections.is_empty() and main._portrait_pending_home_reward.x > 0
			and main._portrait_pending_home_reward.y > 0, "Level three saves both currencies before Home without flying icons")
		main.home_collection_origins.clear()
		var coin_origin_matches := home_collection_matches(main, component.prize, GameState.STAGE_REWARD_COINS)
		var star_origin_matches := home_collection_matches(main,
			main.content.find_child("StageStarLargeReward", true, false) as Control, GameState.STAGE_REWARD_STARS)
		tap_at(collect.get_global_rect().get_center())
		if await ready_when(func(): return main.collections.size() == 2, "Coins and stars start collecting after returning Home"):
			check(is_instance_valid(main._home_logo_reveal) and main.collections.all(func(item: Dictionary) -> bool: return item.home)
				and get_tree().get_first_node_in_group("single_player_theme_popup") == null,
				"Both currencies animate on Home before the next theme can open")
			check(coin_origin_matches.call() and star_origin_matches.call(),
				"Home flights start at the two large level-three icons")
			check(GameState.get_soft_currency() > balance.x and GameState.get_stars() > balance.y
				and GameState.is_single_player_guided_onboarding_completed(), "Finishing the third result completes onboarding and preserves the award")
			var totals := Vector2i(GameState.get_soft_currency(), GameState.get_stars())
			GameState.load_game()
			check(Vector2i(GameState.get_soft_currency(), GameState.get_stars()) == totals
				and !GameState.has_resumable_single_player_level(), "A restart keeps the award once and starts at Home")
	main.queue_free()
	await get_tree().process_frame

func capture_tutorial(width: int, step: String) -> void:
	var dir := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !dir.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join("tutorial_%s_%d_%s.png" % [Database.current_language, width, step]))

func check_tutorial(main: TestUI, width: int) -> void:
	var previous_sound: int = GameState.settings[3]
	GameState.settings[3] = 2
	main._audio_feedback.cue_requested.connect(main.reward_cues.append)
	if !await ready_when(func(): return main._portrait_crossword._entrance_wave != null, "Welcome wave starts"):
		return
	main.inspect_intro = false
	var board := main._portrait_crossword
	var wave := board._entrance_wave
	var anchor: Panel = board._tiles[0]
	var bounds: Rect2 = board._preview.bounds
	var distance := (bounds.end.x - board.TILE_SIZE - anchor.position.x) / (bounds.size.x - board.TILE_SIZE)
	var midpoint := main.PORTRAIT_GAME_ENTRANCE_START_DELAY + distance * main.PORTRAIT_ROUND_END_KEY_WAVE_DURATION + 0.5 * main.PORTRAIT_ROUND_END_KEY_FADE_DURATION
	wave.custom_step(midpoint / main.PORTRAIT_GAME_ENTRANCE_SPEED_MULTIPLIER)
	var column_alpha := board._preview._opacity[anchor.position.x]
	check(is_equal_approx(column_alpha, 0.75) and is_equal_approx(column_alpha, board.FADE.get_opacity(anchor))
		and is_equal_approx(anchor.scale.x, lerpf(main.PORTRAIT_ROUND_END_KEY_SCALE, 1.0, column_alpha)),
		"Decorative and playable cells share the opening wave and fade")
	await capture_tutorial(width, "entrance")
	wave.play()
	if !await ready_when(func(): return is_instance_valid(main._tutorial) and main._tutorial.visible, "Tutorial is visible"):
		return
	var tutorial := main._tutorial
	check(!main._portrait_game_entrance_active, "Tutorial waits for crossword entrance")
	check(tutorial._bubble_fade.opacity == 0.0 and tutorial._action.disabled, "Cat enters before the bubble")
	var cues_before_bubble := main.reward_cues.size()
	if !await ready_when(func(): return !tutorial._action.disabled, "First bubble fades in"):
		return
	check(main.reward_cues.size() == cues_before_bubble, "The first tutorial bubble fades in silently")
	check(tutorial._shade.color.is_equal_approx(Color(Color.BLACK, 0.64)),
		"Tutorial uses a 64% black dimmer")
	check(GameSession.revealed.count(false) == 4, "Four moves in the first crossword")
	var grid := main._portrait_crossword
	var preview := grid._preview
	var preview_ref := weakref(preview) as WeakRef
	var atlas_ref := weakref(preview._atlas) as WeakRef
	# The decorative preview is larger than the maximum playable save.
	var reference := preload("res://scripts/core/word_crossword.gd").restore(grid.model.entries[0].text, grid.model.entries)
	for word: Array in preview.INTRO_WORDS[Database.current_language]:
		var start := Vector2i(word[1], word[2])
		var direction := Vector2i.DOWN if word[3] else Vector2i.RIGHT
		check(reference._crossings(word[0], start, direction) > 0, "Preview connects without conflicts: " + word[0])
		reference._place(word[0], start, direction)
	check(reference.entries.size() == 18 and grid.model.entries.size() == 2
		and preview._positions.size() == reference.cells.size() - grid.model.cells.size(),
		"One drawing layer adds sixteen valid words to the playable pair")
	check(preview.get_child_count() == 1 and preview._atlas.get_parent() == preview
		and preview._atlas.render_target_update_mode in [SubViewport.UPDATE_ONCE, SubViewport.UPDATE_DISABLED]
		and preview._atlas.size.x * preview._atlas.size.y <= 400000,
		"Preview shares one bounded, single-update atlas without column layers")
	if reference != null:
		var numbers := {}
		for point: Vector2i in reference.cells:
			var letter: String = reference.letters[reference.cells[point]]
			var number := str(numbers.get_or_add(letter, numbers.size() + 1))
			if grid.model.cells.has(point):
				check(grid.tutorial_number(grid.model.cells[point]) == number, "Playable number stays unchanged")
			else:
				var offset: Vector2i = point - grid.model.bounds.position
				var index: int = preview._positions.find(Vector2(offset.y, offset.x) * grid.PITCH)
				check(index >= 0 and preview._numbers[index] == number, "Preview matches crossword numbering")
	check(tutorial._cat._paws.modulate.a == 1.0, "Cat arrives with paws")
	var clip: Rect2 = grid._grid_clip.get_global_rect()
	check(absf(clip.position.x) < 0.1 and absf(clip.end.x - main.get_viewport_rect().size.x) < 0.1,
		"Intro draws to both screen edges")
	check(is_equal_approx(grid._edge_material.get_shader_parameter("paper_dim"), tutorial._shade.color.a),
		"Faded paper matches the tutorial dimmer")
	var initial_cells: Array[Rect2] = []
	var normal_scale := grid._normal_scale
	check(is_equal_approx(grid._grid.scale.x, normal_scale * 0.85), "Welcome starts at 85% of the fitted pair")
	for tile: Panel in grid._tiles:
		initial_cells.append(tile.get_global_rect())
	var keyboard_top: float = INF
	for entry: Dictionary in main._portrait_game_keyboard_buttons:
		keyboard_top = minf(keyboard_top, entry.button.get_global_rect().position.y)
	var clearance: float = 18.0 * main.PORTRAIT_STAGE_LAYOUT.fit_scale(main.get_viewport_rect().size)
	check(!grid._comment_fade.visible and !grid._comment_backdrop.visible
		and !main._portrait_game_hint_buttons[0].visible, "Tutorial row replaces the comment and the hint")
	var skip := tutorial.skip_button
	check(clip.position.y > skip.get_global_rect().end.y and clip.end.y < tutorial._bubble.get_global_rect().position.y,
		"Expanded intro stays between the header and the dialogue")
	var settings := main._portrait_top_bar_content.get_node("CrosswordSettingsButton") as Control
	check(skip.is_visible_in_tree() and !settings.visible, "Skip replaces settings")
	for step: int in range(6):
		var tutorial_row := tutorial._cat.get_global_rect().merge(tutorial._bubble.get_global_rect())
		var bottom := main.get_viewport_rect().size.y if step < 3 else keyboard_top
		check(tutorial_row.position.y - grid.comment_area_top() >= clearance
			and bottom - tutorial_row.end.y >= clearance
			and absf(tutorial_row.get_center().y - (grid.comment_area_top() + bottom) * 0.5) < 1.0,
			"Tutorial row centers in the available area below the grid")
		check(main._portrait_game_input_group.visible == (step >= 3), "Keyboard appears at letter selection")
		check((grid.paper_bottom_y() >= main.get_viewport_rect().size.y) == (step < 3), "Paper hides keyboard background until letter selection")
		var padding: float = 10.0 * main.PORTRAIT_STAGE_LAYOUT.fit_scale(main.get_viewport_rect().size)
		check(is_equal_approx(tutorial._heading.position.x, padding)
			and is_equal_approx(tutorial._heading.size.x, tutorial._bubble.size.x - 2.0 * padding), "Dialogue has symmetric padding")
		check(tutorial._heading.get_content_height() <= tutorial._heading.size.y, "Tutorial text fits")
		if step == 1:
			check(tutorial._heading.get_line_count() == 2, "The number rule fits exactly two lines")
			await ready_when(func(): return preview_ref.get_ref() == null and atlas_ref.get_ref() == null and tutorial._cat._paws.modulate.a == 0.0,
				"Extra words and paws disappear for the number rule")
			check(!grid._edge_overlay.visible, "The playable pair fits without an edge fade")
			var normal_clip: Rect2 = grid._grid_clip.get_global_rect()
			check(clip.position.y < normal_clip.position.y and clip.end.y > normal_clip.end.y,
				"The intro extends above and below the normal play area")
			for index: int in initial_cells.size():
				check(initial_cells[index].size.is_equal_approx(grid.tutorial_tile(index).get_global_rect().size * 0.85),
					"Every playable cell returns to its normal size")
			await ready_when(func(): return !grid._tutorial_highlight.is_running(), "Example fill settles")
			check(tutorial._focus.visible and tutorial._focus.get_global_rect().is_equal_approx(grid.tutorial_tile(1).get_global_rect()),
				"Green ripple targets the filled example")
		if step in [1, 2]:
			check(grid.tutorial_tile(1).get_theme_stylebox("panel") == grid._styles[4], "Rule highlights example in green")
		if step >= 3:
			check(is_equal_approx(tutorial._shade.get_global_rect().end.y, grid.paper_bottom_y()),
				"Dimmer stops above the entire keyboard background")
			var needed := "ОЛТ" if Database.current_language == "ru" else "OLB"
			for entry: Dictionary in main._portrait_game_keyboard_buttons:
				var key := entry.button as StageLetterButton
				var active := needed.contains(entry.letter)
				check(key.get_global_rect().position.y >= tutorial._shade.get_global_rect().end.y
					and key.is_grouped() == !active
					and key._key_visual.get_global_rect().is_equal_approx(key.get_global_rect())
					and is_equal_approx(key.key_opacity(), 1.0 if active else 0.48),
					"Only letters with empty cells stay bright: " + entry.letter)
		if step == 3:
			await ready_when(func(): return tutorial._paw.visible, "Paw appears after the keyboard")
		if step == 4:
			await get_tree().create_timer(0.6).timeout
		check(tutorial._cat.joyful == (step == 0 or step >= 4), "Cat shows paws at welcome and after the first correct letter")
		if selected_case.is_empty() and step in [1, 4]:
			await check_cat_layers(tutorial._cat, width, 0 if step == 1 else step)
			tutorial._action.disabled = true
			await check_cat_eyes(tutorial._cat, width, str(step))
			tutorial._action.disabled = false
		await capture_tutorial(width, str(step))
		if step in [2, 3]:
			check(tutorial._focus.visible and tutorial._ring.border_color == PALETTE.SUCCESS,
				"Target cell and key have a green ring")
		if step == 4:
			check(!tutorial._focus.visible and tutorial._heading.text.contains("[color=#" + PALETTE.BUTTON_ORANGE_PRESSED.to_html(false) + "]"),
				"Counter explanation replaces the green ring with orange emphasis")
			var badge: Control = tutorial._key._count_badge
			check(badge.visible and tutorial._count_wave.get_parent() == badge.get_parent()
				and tutorial._count_wave.get_index() < badge.get_index(), "Ripple draws below the count")
		check(tutorial._count_wave.visible == (step == 4), "Only the counter explanation shows the key ripple")
		check(tutorial._key.z_index == (1 if step == 4 else 0), "Only the rippling key draws above adjacent keys")
		check(tutorial.step == step, "Tutorial step %d" % step)
		if step <= 4:
			var saved_time: float = tutorial._time
			var paw_material := tutorial._paw.material as ShaderMaterial
			tutorial.set_process(false)
			tutorial._time = 0.0
			tutorial._animate_paw()
			var high: Vector2 = tutorial._paw.position
			var high_scale: Vector2 = tutorial._paw.scale
			check(is_zero_approx(paw_material.get_shader_parameter("shadow_opacity")), "Raised paw has no shadow")
			if step == 3:
				await capture_tutorial(width, "paw_raised")
			tutorial._time = 0.5
			tutorial._animate_paw()
			var low: Vector2 = tutorial._paw.position
			check(is_equal_approx(paw_material.get_shader_parameter("shadow_opacity"), 1.0), "Lowered paw has a visible shadow")
			if step == 3:
				await capture_tutorial(width, "paw_lowered")
			var approach: Vector2 = low - high
			var expected_direction := Vector2.DOWN.rotated(tutorial._paw.rotation)
			check(approach.normalized().is_equal_approx(expected_direction)
				and high_scale == Vector2.ONE and tutorial._paw.scale == Vector2.ONE,
				"Tutorial paw moves toward the target along the claw direction at a fixed scale")
			tutorial._time = 0.75
			tutorial._animate_paw()
			check(is_equal_approx(paw_material.get_shader_parameter("shadow_opacity"), 0.5), "Paw shadow fades during the lift")
			if step in [1, 2, 3, 4]:
				var ripple := tutorial._count_wave if step == 4 else tutorial._focus
				if step == 1:
					var number_duration := tutorial.NUMBER_WAVE_DURATION
					var cycle := number_duration + tutorial.WAVE_DURATION
					for elapsed: float in [number_duration * 0.25, cycle + number_duration * 0.25]:
						tutorial._time = tutorial._rule_start + elapsed
						ripple.queue_redraw()
						await RenderingServer.frame_post_draw
						check(is_equal_approx(tutorial._wave.border_color.a, 0.85 * 0.75), "Number wave starts each cycle")
					await capture_tutorial(width, "wave_number")
					tutorial._time = tutorial._rule_start + number_duration - 0.001
					ripple.queue_redraw()
					await RenderingServer.frame_post_draw
					check(tutorial._wave.border_color.a < 0.01, "Number wave fades out before the cell wave")
					tutorial._time = tutorial._rule_start + number_duration + 0.001
				ripple.queue_redraw()
				await RenderingServer.frame_post_draw
				var wave_alpha := tutorial._wave.border_color.a
				check(tutorial._wave.border_color.is_equal_approx(Color(PALETTE.SUCCESS, wave_alpha)), "Ripple is green")
				var wave_radius := tutorial._wave.corner_radius_top_left
				await capture_tutorial(width, "wave_" + str(step))
				if step == 1:
					check(is_equal_approx(wave_alpha, 0.85 * 0.999), "Cell wave begins as soon as the number wave ends")
				tutorial._time = tutorial._rule_start + tutorial.NUMBER_WAVE_DURATION + 0.5 if step == 1 else 1.25
				ripple.queue_redraw()
				await RenderingServer.frame_post_draw
				check(tutorial._wave.border_color.a < wave_alpha and tutorial._wave.corner_radius_top_left > wave_radius,
					"Green ripple expands and fades")

			tutorial._time = saved_time
			tutorial._animate_paw()
			tutorial.set_process(true)
		if step == 3:
			var before := GameSession.to_save_data()
			for entry: Dictionary in main._portrait_game_keyboard_buttons:
				check(entry.button.remaining_count == 0, "No counts before the first guess")
				if entry.letter != tutorial.letter:
					tap_at(entry.button.get_global_rect().get_center())
			check(GameSession.to_save_data() == before and tutorial.step == step, "Other keys do nothing")
		if step >= 4:
			var marked := main._portrait_game_keyboard_buttons.filter(func(entry: Dictionary): return entry.button.remaining_count > 0)
			check(marked.size() == (1 if step == 4 else 3), "Counts reveal in sequence")
		if step == 0 or (step == 5 and width == 690):
			tap_at(skip.get_global_rect().get_center())
			await get_tree().create_timer(0.6).timeout
			var popup := get_tree().get_first_node_in_group("exit_game_popup")
			if !is_instance_valid(popup):
				check(false, "Skip opens confirmation")
				return
			if !await ready_when(func() -> bool:
				var guard: Control = popup.popup_root.get_node_or_null("PopupOpeningInputGuard")
				return guard == null or !guard.visible, "Skip confirmation opens"):
				return
			await capture_tutorial(width, "skip")
			var choice := popup.find_child("CancelButton" if step == 0 else "ConfirmButton", true, false) as Control
			var old_screen: Control = main.content
			tap_at(choice.get_global_rect().get_center())
			if step == 5:
				var time_scale := Engine.time_scale
				Engine.time_scale = 1.0
				if await ready_when(func(): return !main.game_screen_visible, "Skip starts the reward transition"):
					check(is_instance_valid(tutorial) and !tutorial.visible and !tutorial._cat.can_process()
						and !skip.visible, "The tutorial stops before the reward covers the grid")
					await check_live_reward_cover(main, old_screen, grid, "tutorial_skip_%s_%d" % [Database.current_language, width], false, true)
				Engine.time_scale = time_scale
			if !await ready_when(func(): return !get_tree().has_group("exit_game_popup") and !get_tree().has_group("popup_dimmer_fade"),
					"Choice dismisses skip confirmation"):
				return
			if step == 5:
				await ready_when(func(): return is_instance_valid(main._portrait_final_reward_continue_button),
					"Confirmed skip opens the tutorial chest")
				check(GameState.get_pending_single_player_reward().get("tutorial_reward", false)
					and main.last_result_data.get("tutorial_completed", false) and !GameSession.is_active,
					"Skip saves completion without entering free play")
				return
			check(tutorial.step == step, "Cancel keeps the current step")
		var tap_position := tutorial._action.get_global_rect().get_center()
		if step in [0, 1, 4, 5]:
			check(tutorial._action.get_global_rect().is_equal_approx(tutorial.get_global_rect()), "Dialogue accepts a tap anywhere")
			tap_position = Vector2(40, tutorial.size.y * 0.6)
		else:
			tap_at(Vector2(40, tutorial.size.y * 0.6))
			check(tutorial.step == step and !tutorial._action.disabled, "Cell and key still require precise taps")
		var old_text := tutorial._heading.text
		tap_at(tap_position)
		if step == 5:
			var outro := tutorial._outro
			outro.pause()
			outro.custom_step(main.MODAL_DIMMER_FADE_OUT_DURATION * 0.5)
			check(is_equal_approx(tutorial._shade.color.a, tutorial.DIM_ALPHA * 0.25),
				"Tutorial dimmer fades out like a popup")
			outro.custom_step((tutorial.ROW_FADE - main.MODAL_DIMMER_FADE_OUT_DURATION) * 0.5)
			check(tutorial.visible and tutorial._action.disabled and !settings.visible
				and is_equal_approx(tutorial._avatar_fade.opacity, 0.5)
				and is_equal_approx(tutorial._bubble_fade.opacity, 0.5)
				and tutorial._paw.visible and is_equal_approx(tutorial._paw.modulate.a, 0.5)
				and is_equal_approx(skip.modulate.a, 0.5), "Tutorial fades together before unlocking play")
			await capture_tutorial(width, "outro")
			outro.play()
		if step == 0:
			var zoom := tutorial._dialogue
			zoom.pause()
			zoom.custom_step(tutorial.INTRO_ZOOM_DURATION * 0.5)
			tap_at(tap_position)
			check(tutorial.step == 0 and tutorial._action.disabled and tutorial._heading.text == old_text
				and is_zero_approx(tutorial._bubble_fade.opacity) and !tutorial._focus.visible,
				"Repeated taps cannot show the rule during the zoom")
			check(is_equal_approx(grid._grid.scale.x, normal_scale * 0.925)
				and is_equal_approx(grid._preview_fade.opacity, 0.5),
				"Extra cells fade together while the pair zooms in")
			await capture_tutorial(width, "zoom")
			zoom.play()
			await ready_when(func(): return !tutorial._action.disabled, "Rule appears after the zoom")
			check(tutorial.step == 1 and tutorial._heading.text != old_text and grid._preview == null
				and is_equal_approx(grid._grid.scale.x, normal_scale), "Rule starts at the original scale")
		if step in [1, 3, 4]:
			var dialogue := tutorial._dialogue
			dialogue.pause()
			dialogue.custom_step(tutorial.TEXT_FADE * 0.5)
			check(tutorial._heading.text == old_text and is_equal_approx(tutorial._text_fade.opacity, 0.5),
				"Previous text fades before replacement")
			dialogue.custom_step(tutorial.TEXT_FADE * 0.5)
			check(tutorial._paw.visible == (step == 4) and tutorial._action.disabled,
				"Only an unchanged bubble target keeps the paw during text replacement")
			if step == 4:
				await capture_tutorial(width, "paw_text_change_" + str(step))
			dialogue.custom_step(tutorial.TEXT_FADE * 0.5)
			check(tutorial._heading.text != old_text and is_equal_approx(tutorial._text_fade.opacity, 0.5),
				"New text fades in after replacement")
			dialogue.play()
			await ready_when(func(): return !tutorial._action.disabled, "Text change finishes")
		if step == 2 and tutorial._slide != null:
			var slide := tutorial._slide
			slide.pause()
			slide.custom_step(0.19)
			check(is_equal_approx(tutorial._shade.get_global_rect().end.y, grid.paper_bottom_y()),
				"Dimmer follows the paper edge during keyboard entrance")
			check(tutorial._avatar_fade.opacity == 0.0 and tutorial._bubble_fade.opacity == 0.0 and !tutorial._paw.visible
				and main._portrait_game_input_group.position.y > 0.0 and !tutorial.accept_letter(tutorial.letter),
				"Keyboard slides while the dialogue and pointer are hidden and input is locked")
			await capture_tutorial(width, "keyboard_slide")
			var cat := tutorial._cat
			cat.set_process(false)
			slide.custom_step(tutorial.SLIDE_DURATION - 0.19 + tutorial.ROW_FADE * 0.5)
			check(is_zero_approx(cat._entrance) and is_equal_approx(tutorial._avatar_fade.opacity, 0.5)
				and tutorial._bubble_fade.opacity == 0.0, "Cat restarts inside the raised ring")
			cat._advance_animation(tutorial.ROW_FADE * 0.5)
			await capture_tutorial(width, "cat_return")
			slide.play()
			await ready_when(func(): return tutorial._slide == null, "Keyboard finishes sliding")
			cat._advance_animation(cat.RISE - cat._entrance)
			check(cat._eyes.get_shader_parameter("drop") < 0.0 and tutorial._bubble_fade.opacity == 0.0
				and tutorial._action.disabled and !tutorial._paw.visible, "Bubble and input wait for the second bounce")
			await capture_tutorial(width, "cat_return_bounce")
			cat.set_process(true)
			await ready_when(func(): return !tutorial._action.disabled, "Raised bubble appears after the cat settles")
			check(tutorial._bubble_fade.opacity == 1.0 and is_zero_approx(main._portrait_game_input_group.position.y),
				"Dialogue returns above the keyboard")
		await get_tree().process_frame
	await ready_when(func(): return !tutorial.visible, "Tutorial fade completes")
	var hint: Control = main._portrait_game_hint_buttons[0]
	if width == 960:
		check(hint.visible and hint.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and hint.has_meta(&"portrait_entrance_rest_visual_scale"), "Hint starts its standard entrance after tutorial")
	await ready_when(func(): return hint.mouse_filter != Control.MOUSE_FILTER_IGNORE, "Hint accepts taps after bounce")
	check(settings.visible and !skip.is_visible_in_tree(), "Settings return after tutorial")
	check(!tutorial.visible and GameSession.revealed.count(false) == 3, "Finish bubble releases three moves")
	check(!main.reward_cues.has(&"bubble"), "Tutorial messages appear silently")
	GameState.settings[3] = previous_sound
	check(grid._comment_fade.visible and grid._comment_backdrop.visible
		and main._portrait_game_hint_buttons[0].visible and !main._portrait_game_hint_buttons[0].disabled, "Free play restores the comment and the hint")

func check_cat_layers(cat: Control, width: int, step: int) -> void:
	var body := cat.get("_body") as TextureRect
	var eyes := body.material as ShaderMaterial
	var paws := cat.get("_paws") as Control
	cat.set_process(false)
	cat.set("_transition", 0.0)
	if step == 0:
		cat.set("_entrance", 0.0)
		cat.call("_update_layers")
		await capture_tutorial(width, "ring")
		cat.call("_advance_animation", 0.09)
		check(eyes.get_shader_parameter("drop") > 0.0 and body.scale == Vector2.ONE, "Cat rises without scaling")
		await capture_tutorial(width, "rise")
		cat.call("_advance_animation", 0.21)
		check(eyes.get_shader_parameter("drop") < 0.0 and paws.modulate.a == 0.0, "Cat bounces above rest without paws")
		await capture_tutorial(width, "bounce")
		cat.call("_advance_animation", 0.2)
		check(is_zero_approx(eyes.get_shader_parameter("drop")), "Cat settles inside its ring")
	else:
		cat.call("_advance_animation", 0.07)
		check(eyes.get_shader_parameter("pose") == 0.0 and is_equal_approx(body.modulate.a, 0.5)
			and paws.modulate.a == 0.0, "Neutral cat fades out by itself")
		await capture_tutorial(width, "neutral_fade")
		cat.call("_advance_animation", 0.07)
		check(is_zero_approx(body.modulate.a) and is_zero_approx(paws.modulate.a), "Only the ring remains at the pose switch")
		await capture_tutorial(width, "pose_switch")
		cat.call("_advance_animation", 0.07)
		check(eyes.get_shader_parameter("pose") == 1.0 and is_equal_approx(body.modulate.a, 0.5)
			and is_equal_approx(paws.modulate.a, 0.5), "Sly cat fades in with its paws")
		await capture_tutorial(width, "sly_fade")
		cat.call("_advance_animation", 0.08)
		check(body.modulate.a == 1.0 and paws.modulate.a == 1.0, "Sly cat finishes appearing")
	cat.set_process(true)

func check_cat_eyes(cat: Control, width: int, step: String) -> void:
	var eyes := (cat.get("_body") as TextureRect).material as ShaderMaterial
	var center := cat.get_global_rect().get_center()
	cat.set_process(false)
	var touch := InputEventScreenTouch.new()
	touch.position = center - Vector2(30, 30)
	touch.pressed = true
	get_viewport().push_input(touch, true)
	touch.pressed = false
	get_viewport().push_input(touch, true)
	cat.call("_process", 0.25)
	var gaze: Vector2 = eyes.get_shader_parameter("gaze")
	var rest_gaze: Vector2 = eyes.get_shader_parameter("rest_gaze")
	check(gaze.x < 0 and is_equal_approx(gaze.y, rest_gaze.y), "Upper-left touch moves the gaze only horizontally")
	await capture_tutorial(width, step + "_look")
	cat.call("_process", 0.15)
	tap_at(center + Vector2(25, 35))
	cat.set("_blink_in", 0.0)
	cat.call("_process", 0.1)
	check(eyes.get_shader_parameter("blink") == 1.0, "Both eyes close")
	await capture_tutorial(width, step + "_blink")
	cat.call("_process", 0.15)
	gaze = eyes.get_shader_parameter("gaze")
	check(gaze.x > 0 and gaze.y > 0 and eyes.get_shader_parameter("blink") == 0.0,
		"Cat reopens both eyes looking toward the click")
	cat.call("_process", 0.54)
	check(gaze.is_equal_approx(eyes.get_shader_parameter("gaze")), "A new click restarts the 0.8-second gaze hold")
	cat.call("_process", 0.03)
	var returning_gaze: Vector2 = eyes.get_shader_parameter("gaze")
	check(returning_gaze.distance_to(rest_gaze) < gaze.distance_to(rest_gaze)
		and !returning_gaze.is_equal_approx(rest_gaze), "Cat returns smoothly after 0.8 seconds")
	cat.call("_process", 0.2)
	check(rest_gaze.is_equal_approx(eyes.get_shader_parameter("gaze")), "Cat settles at the resting gaze")
	cat.set_process(true)

func check_guided_unlimited_attempts(main: TestUI) -> void:
	if !await ready_when(func(): return !main._portrait_game_entrance_active, "Unlimited crossword accepts input"):
		return
	var errors: int = 0
	for letter: String in Database.get_alphabet():
		if !GameSession.letters.has(letter):
			main._press_letter(letter)
			errors += 1
			if errors > GameSession.attempt_limit:
				break
	check(GameSession.unlimited_attempts and !is_instance_valid(main._portrait_attempt_indicators)
		and GameSession.wrong_letters.size() == errors and GameSession.total_mistakes == errors and errors > GameSession.attempt_limit
		and GameSession.is_active and !GameSession.has_deferred_loss(), "Early crossword accepts errors past the normal limit without attempt markers or an offer")

func check_guided_third_level_refill(main: TestUI) -> void:
	if !await ready_when(func(): return !main._portrait_game_entrance_active, "The third level accepts input"):
		return
	var hearts: int = GameState.get_hearts()
	var coins: int = GameState.get_soft_currency()
	var round_id: String = GameSession.round_id
	check(GameSession.attempt_limit == 3 and main._portrait_attempt_indicators.total == 3, "The third level starts with three attempts")
	for letter: String in Database.get_alphabet():
		if !GameSession.letters.has(letter):
			main._press_letter(letter)
			if GameSession.has_deferred_loss():
				break
	if !await ready_when(func(): return get_tree().get_first_node_in_group("single_player_last_chance_popup") != null,
		"The third level offers more attempts after the last mistake"):
		return
	var popup := get_tree().get_first_node_in_group("single_player_last_chance_popup")
	var stage := popup.find_child("CenteredPopupStage", true, false)
	check(stage.get_children().all(func(node: Node) -> bool: return !(node is StageRoundButton)),
		"The third-level offer has no close button")
	check(get_tree().get_nodes_in_group(&"single_player_last_chance_ad_button").is_empty(), "The free offer has no ad button")
	main._portrait_handle_modal_back_request()
	check(get_tree().get_first_node_in_group("single_player_last_chance_popup") == popup
		and GameSession.has_deferred_loss() and !main.game_finished, "Back cannot close the third-level offer")
	check(GameSession.total_mistakes == 3 and !GameSession.continued, "The pending last mistake counts before accepting")
	main._purchase_single_player_extra_attempt()
	check(GameSession.continued and GameSession.total_mistakes == 3 and GameSession.get_reward_attempts() == 0,
		"The free continuation restores no reward bonus")
	check(GameSession.is_active and GameSession.round_id == round_id and GameSession.get_remaining_attempts() == 3
		and GameState.get_hearts() == hearts and GameState.get_soft_currency() == coins, "The free refill restores three attempts on the same grid without charging")

func check_fixed_coin_reward_actions(main: TestUI, language: String, width: int) -> void:
	var reward: Node = main._portrait_stage_reward
	if reward == null:
		return
	var collect := reward.collect as StageLongButton
	var ad_button := reward.action as StageLongButton
	var amount: int = 30 + 10 * GameSession.get_remaining_attempts()
	if language == "en" and width == 690:
		if !bool(GameState.get_active_single_player_stage_reward().get("presentation_started", false)):
			await reward.presentation_visible
		check(!bool(GameState.get_active_single_player_stage_reward().get("claimed", false)),
			"The first rendered prize frame precedes the base payment")
		main._clear()
		await check_completed_prize_after_restart(language, amount)
		return
	check(collect != null and main.content.find_child("FinalRewardCollectText", true, false) == null,
		"Level four uses a blue base reward button")
	check(ad_button.button_text == ("%s %d" % [main.tr("REWARD_GET"), 2 * amount]).to_upper()
		and ad_button.icon_texture != null and ad_button.trailing_icon_texture != null,
		"Level four names the doubled amount on the ad button")
	check(reward.multiplier_meter == null and reward.selected_multiplier() == 2.0,
		"Level four keeps fixed doubling")
	if collect == null:
		return
	var star_prize := main.content.find_child("StageStarLargeReward", true, false) as Control
	var earned_stars: int = int(main.last_result_data.get("remaining_attempt_star_reward_amount", 0))
	var star_label := main.content.find_child("StageStarLargeRewardAmount", true, false) as Label
	check(earned_stars > 0 and star_label != null and star_label.text == reward._single_player_reward_chain_count_text(earned_stars),
		"The level four prize shows the credited remaining-attempt stars")
	var caption := collect.find_child("PurchaseCaption", true, false) as Label
	var price := collect.find_child("Price", true, false) as Label
	check(caption != null and caption.text == main.tr("REWARD_GET").to_upper()
		and price != null and price.text == str(amount) and collect.find_child("PriceCoin", true, false) != null,
		"The base button displays the localized caption and coin amount")
	check(is_equal_approx(collect.stage_rect.get_center().x, ad_button.stage_rect.get_center().x)
		and is_equal_approx(collect.stage_rect.position.y - ad_button.stage_rect.end.y, main._portrait_reward_button_gap()),
		"The fixed offer uses the shared button alignment and gap")
	if !await ready_when(func(): return !collect.button_disabled and main.COMPOSITED_FADE.get_opacity(collect) > 0.99,
		"The level four collect button finishes revealing"):
		return
	if star_prize != null:
		var coin_rect: Rect2 = reward.prize.get("stage_rect")
		var star_rect: Rect2 = star_prize.get("stage_rect")
		check(coin_rect.end.x < star_rect.position.x and is_equal_approx(coin_rect.position.y, star_rect.position.y)
			and is_equal_approx(coin_rect.size.x, star_rect.size.x), "Both prizes land side by side at the same size")
	var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !directory.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join("fixed_coin_reward_%s_%d.png" % [language, width]))
	if width == 690:
		main._clear()
		await check_completed_prize_after_restart(language)
		return
	var balance: int = GameState.get_soft_currency()
	tap_at(collect.get_global_rect().get_center())
	await get_tree().process_frame
	check(is_instance_valid(main._home_logo_reveal) and get_tree().get_first_node_in_group("single_player_theme_popup") == null
		and main.collections == [{"currency": GameState.STAGE_REWARD_COINS, "home": true}, {"currency": GameState.STAGE_REWARD_STARS, "home": true}],
		"A viewport click returns to Home and collects both currencies there")
	check(GameState.get_soft_currency() == balance and GameState.get_active_single_player_stage_reward().is_empty(),
		"Leaving the fixed offer does not pay the base twice")

func check_completed_prize_after_restart(language: String, coins_to_credit: int = 0) -> void:
	GameSession.discard_current_round()
	GameState.load_game()
	GameState.interface_language = language
	var main := TestUI.new()
	add_child(main)
	var balance := Vector2i(GameState.get_soft_currency(), GameState.get_stars())
	main._show_initial_screen()
	check(is_instance_valid(main._home_logo_reveal) and !GameState.has_resumable_single_player_level(),
		"Startup treats a displayed final coin prize as a completed level, not a Home Continue target")
	main._play_single_player_from_home()
	check(main.single_player_popup_level_index == 4 and GameState.get_single_player_unlocked_level(language) == 4,
		"The first campaign button press after restarting on the level-four prize opens level five")
	check(Vector2i(GameState.get_soft_currency(), GameState.get_stars()) == balance + Vector2i(coins_to_credit, 0),
		"Restart credits only the unpaid part of the displayed prize")
	GameState.load_game()
	check(!GameState.has_resumable_single_player_level()
		and Vector2i(GameState.get_soft_currency(), GameState.get_stars()) == balance + Vector2i(coins_to_credit, 0),
		"A second reload keeps the completed level and settled prize")
	main.queue_free()
	await get_tree().process_frame

func check_bonus_chest_theme_progress(main: TestUI, language: String, width: int) -> void:
	var progress := main.content.find_child("ThemeUnlockProgress", true, false) as Control
	check(progress != null, "The level 20 bonus chest creates theme progress")
	if progress == null:
		return
	var snapshot: Dictionary = progress.get_meta(&"unlock_progress")
	check(snapshot.get("theme_id") == 8 and snapshot.get("from") == 4 and snapshot.get("to") == 5
		and snapshot.get("total") == 5, "Winning level 20 advances History from 4/5 to 5/5")
	var collect := main.content.find_child("FinalRewardCollectButton", true, false) as StageLongButton
	check(collect != null and main.content.find_child("FinalRewardCollectText", true, false) == null,
		"The chest uses a standard collect button")
	if collect == null:
		return
	var caption := collect.find_child("PurchaseCaption", true, false) as Label
	var price := collect.find_child("Price", true, false) as Label
	var pending: Dictionary = GameState.get_pending_single_player_reward()
	var amount: int = int(pending.get("amount", 0))
	var stars_before: int = GameState.get_stars()
	check(caption != null and caption.text == main.tr("REWARD_GET").to_upper()
		and price != null and price.text == str(amount) and collect.find_child("PriceCoin", true, false) != null,
		"The chest collect button displays the localized base coin reward")
	var double_button: Control = main._portrait_final_reward_double_button
	var doubled_caption: String = "%s %d" % [main.tr("REWARD_GET"), 2 * amount]
	check(is_instance_valid(double_button) and double_button.get("button_text") == doubled_caption.to_upper(),
		"The chest ad button displays the localized doubled coin total")
	var bar := progress.get_node("UnlockBar") as ProgressBar
	if !await ready_when(func():
		return (progress.is_visible_in_tree() and is_equal_approx(bar.value, 5.0)
			and is_instance_valid(double_button) and !double_button.get("button_disabled")
			and !collect.button_disabled and main.COMPOSITED_FADE.get_opacity(collect) > 0.99),
		"History reaches 5/5 alongside both bonus chest actions"):
		return
	var chest := main.content.find_child("LevelCompletionRewardPrize", true, false) as Control
	for cue: StringName in [&"shake", &"burst", &"confetti", &"fill", &"full"]:
		check(main.reward_cues.count(cue) == 1, "One bonus chest cue: %s" % cue)
	var coin_prize := main.content.find_child("ChestCoinPayout", true, false) as Control
	var star_prize := main.content.find_child("ChestStarPayout", true, false) as Control
	check(chest != null and !chest.visible and coin_prize != null and star_prize != null
		and coin_prize.get_global_rect().get_center().x < chest.get_global_rect().get_center().x
		and star_prize.get_global_rect().get_center().x > chest.get_global_rect().get_center().x,
		"Coins and stars replace the opened chest on opposite sides")
	check(GameState.get_stars() == stars_before + int(pending.stars_amount)
		and bool(GameState.get_pending_single_player_reward().get("stars_claimed", false)),
		"The chest credits level stars before the reward buttons")
	var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !directory.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join("bonus_chest_progress_%s_%d.png" % [language, width]))
	var ad_rect: Rect2 = double_button.get("stage_rect")
	var base_rect: Rect2 = collect.get("stage_rect")
	check(is_equal_approx(base_rect.get_center().x, ad_rect.get_center().x)
		and is_equal_approx(base_rect.position.y - ad_rect.end.y, main._portrait_reward_button_gap()),
		"Both chest actions use the same centered layout and gap as stage rewards")
	var balance: int = GameState.get_soft_currency()
	main.home_collection_origins.clear()
	var coin_origin_matches := home_collection_matches(main, coin_prize, GameState.STAGE_REWARD_COINS)
	var star_origin_matches := home_collection_matches(main, star_prize, GameState.STAGE_REWARD_STARS)
	main.reward_cues.clear()
	tap_at(collect.get_global_rect().get_center())
	await ready_when(func(): return main.home_collection_origins.size() == 2,
		"Both chest payouts start collecting after the Home transition")
	check(is_instance_valid(main._home_logo_reveal) and get_tree().get_first_node_in_group("single_player_theme_popup") == null
		and main.collections.all(func(item: Dictionary) -> bool: return item.home),
		"A viewport click on the base chest button returns to Home for collection")
	check(coin_origin_matches.call() and star_origin_matches.call(),
		"Home flights start at the two large chest payout icons")
	await get_tree().create_timer(main._single_player_reward_collection_duration()).timeout
	check(main.reward_cues.count(&"coin") == 1, "One coin cascade for the entire flight")
	check(main.reward_cues.count(&"star") == 1, "One star arpeggio for the entire flight")
	check(GameState.get_soft_currency() == balance and GameState.get_pending_single_player_reward().is_empty(),
		"Collecting the already credited base chest clears the offer without paying twice")

func play_quizzes(main: TestUI, language: String, width: int) -> void:
	check(GameState.get_single_level_question_slots(language, 5) == [0, 1, 2], "The quiz level saves three quiz slots")
	check(GameState.get_single_level_word_assignments(language, 5).is_empty(), "Quiz-only levels do not select crosswords")
	if width == 690:
		main.quiz_ads = QuizInterstitialAds.new()
		main.add_child(main.quiz_ads)
		GameState.ads_unlocked = true
		GameState.interstitial_active_elapsed_seconds = GameState.INTERSTITIAL_INTERVAL_SECONDS
		main.quiz_ads.loaded = language == "en"
	var ids: Dictionary = {}
	for slot: int in range(3):
		var question_card := main.content.find_child("StageQuestionCard", true, false) as Control
		var progress := main.content.find_child("QuizLevelProgress", true, false) as Control
		var reward_icon := progress.find_child("QuizLevelReward", true, false) as TextureRect if progress != null else null
		if slot == 0:
			check(question_card != null and progress != null and progress.get_parent() == question_card, "The progress strip belongs to the moving question card")
			check(progress != null and is_zero_approx(progress.self_modulate.a) and is_zero_approx(progress._segments[0].self_modulate.a), "The progress strip starts hidden with the question card")
			check(reward_icon != null and reward_icon.texture == main._reward_chest_closed_texture(), "The progress strip shows the same closed chest as the level prize")
			check(reward_icon != null and !reward_icon.has_node("RewardCoinSparkleLayer"), "Chest glints wait until the first question settles")
		if !await ready_when(func(): return main._quiz_question_ready_at_msec > 0, "Question becomes interactive"):
			return
		if slot == 0:
			main._quiz_exit_button.pressed.emit()
			var exit_popup: Node = get_tree().get_first_node_in_group(&"exit_game_popup")
			if check_exit_popup_actions(exit_popup, "Quiz exit"):
				await check_exit_popup_ignores_dimmer(exit_popup, "Quiz exit")
				if is_instance_valid(exit_popup) and get_tree().get_first_node_in_group(&"exit_game_popup") == exit_popup:
					var continue_button: Control = exit_popup.find_child("ExitLevelContinueButton", true, false)
					check(is_instance_valid(continue_button), "Quiz exit offers Continue")
					if is_instance_valid(continue_button):
						tap_at(continue_button.get_global_rect().get_center())
						check(get_tree().get_first_node_in_group(&"exit_game_popup") == null and main._quiz_screen_active,
							"Continue dismisses the quiz exit confirmation and returns to the question")
		var chest_glint := reward_icon.get_node_or_null("RewardCoinSparkleLayer/Sparkle0") as Node2D if reward_icon != null else null
		check(chest_glint != null, "The small chest glints when the question is ready")
		var question_fade: Control = main.COMPOSITED_FADE.wrap(main._quiz_question_label)
		check(question_fade.opacity == 1.0 and !question_fade._compositing,
			"The settled campaign question renders directly")
		var quiz_settings := main._game_settings_popup
		check(is_instance_valid(quiz_settings) and !quiz_settings.popup_root.visible,
			"The campaign quiz prebuilds its settings without opening a modal")
		check(main.single_player_active_word_slot == slot, "Questions follow each other in order")
		var title := main._portrait_top_bar_content.find_child("GameLevelTitle", true, false) as Label
		var expected_title: String = ("УР 5 · %s" if language == "ru" else "LV 5 · %s") % Database.get_theme_name(main._quiz_selected_theme_index).to_upper()
		check(title != null and title.text == expected_title and title.get_theme_color("font_color") == Color.WHITE, "Quiz uses the localized crossword title in white")
		check(title != null and title.get_theme_font("font") == main.UI_FONTS.keyboard_font() and is_equal_approx(title.get_global_rect().get_center().x, main.get_viewport_rect().size.x * 0.5), "Quiz uses the centered crossword title font")
		check(!is_instance_valid(main._portrait_attempt_indicators) and main._portrait_top_bar_content.find_child("CrosswordAttempts", true, false) == null, "Quiz title has no attempts row")
		check(question_card != null and question_card.find_child("StageQuestionThemeTitle", true, false) == null, "The question card has no duplicate theme title")
		if slot == 0 and question_card != null and progress != null:
			var strip_rect: Rect2 = progress.get_global_rect()
			var card_rect: Rect2 = question_card.get_global_rect()
			var first_answer: Rect2 = main._quiz_answer_buttons[0].get_global_rect()
			var second_answer: Rect2 = main._quiz_answer_buttons[1].get_global_rect()
			var last_answer: Rect2 = main._quiz_answer_buttons.back().get_global_rect()
			var hint: Rect2 = main._quiz_hint_buttons[0].get_global_rect()
			var fit: float = main.PORTRAIT_STAGE_LAYOUT.fit_scale(main.get_viewport_rect().size)
			check(strip_rect.size.x < card_rect.size.x * 0.5 and is_equal_approx(strip_rect.get_center().y, card_rect.end.y), "The compact strip stays centered on the bottom edge")
			var top_gap: float = first_answer.position.y - reward_icon.get_global_rect().end.y
			var bottom_gap: float = hint.position.y - last_answer.end.y
			var total_gap: float = top_gap + bottom_gap
			var expected_top_gap: float = minf(total_gap * 0.65, maxf(12.0 * fit, total_gap - 16.0 * fit))
			check(top_gap > 0.0 and bottom_gap > 0.0 and absf(top_gap - expected_top_gap) <= fit, "The quiz puts 65% of the clearance above the answers where space permits")
			check(first_answer.size.y > 60.0 * fit and second_answer.position.y > first_answer.end.y, "The answers keep their height and stay separated")
			var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
			if !directory.is_empty():
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(directory.path_join("quiz_question_%s_%d.png" % [language, width]))
		ids[main._quiz_current_question.id] = true
		var index: int = main._quiz_correct_answer_index()
		var interrupt_first_wrong: bool = slot == 0 and language == "en" and width == 690
		var wrong_answer: bool = interrupt_first_wrong or slot == 1 or (slot == 2 and width == 690)
		var reload_answer: bool = width == 960 and ((slot == 0 and language == "ru") or (slot == 2 and language == "en"))
		var watch_answer_exit: bool = slot < 2 and !reload_answer
		var watch_final_reward: bool = slot == 2 and !reload_answer
		var previous_time_scale: float = Engine.time_scale
		if watch_answer_exit or watch_final_reward:
			Engine.time_scale = 1.0
		var selection: int = (index + 1) % main._quiz_answer_buttons.size() if wrong_answer else index
		main.reward_cues.clear()
		main._on_quiz_answer_selected(selection)
		check(main.reward_cues == [&"wrong" if wrong_answer else &"word"], "Quiz success uses the completed word accent and mistakes keep their own sound")
		var expected: Color = PALETTE.ERROR_SOFT if wrong_answer else PALETTE.SUCCESS_SOFT
		var answer_color: Color = main._quiz_answer_buttons[selection].get_theme_stylebox("normal").bg_color
		check(progress != null and progress._segments.size() == 3
			and progress._segments[slot].get_theme_stylebox("panel").bg_color == expected
			and expected == answer_color, "The progress strip uses the selected answer's fill color")
		check(GameState.get_active_single_player_stage_reward().is_empty(), "No per-question prize is created")
		check(!main._quiz_continue_button.visible, "The answer starts feedback without a Continue button")
		if slot == 1:
			var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
			var glint_tween: Tween
			if chest_glint != null:
				glint_tween = chest_glint.get_meta("reward_sparkle_tween")
				glint_tween.stop()
				chest_glint.get_node("SparkleFade").set("opacity", 0.0)
				glint_tween.custom_step(main.PORTRAIT_FINAL_REWARD_SPARKLE_FADE_IN_DURATION)
				check(is_equal_approx(chest_glint.scale.x, 0.35 * main.PORTRAIT_FINAL_REWARD_SPARKLE_PEAK_SCALE),
					"The quiz chest glint peaks at 35% of the large prize scale")
			if !directory.is_empty():
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(directory.path_join("quiz_%s_%d.png" % [language, width]))
			if glint_tween != null and glint_tween.is_valid():
				glint_tween.play()
		var outgoing_screen: Control = main.content
		var outgoing_answer: Control = main._quiz_answer_buttons[0]
		var fade_name: String = "QuizWrongFeedbackVisual" if wrong_answer else "QuizCorrectFeedbackFade"
		if watch_answer_exit:
			var exit_started: bool = await ready_when(
				func(): return main._quiz_advance_slide_out != null,
				"The answer slide starts during result feedback"
			)
			var result_fade: Control = outgoing_screen.find_child(fade_name, true, false) as Control
			if exit_started and main._quiz_advance_slide_out.is_valid():
				main._quiz_advance_slide_out.custom_step(0.05)
			check(exit_started and result_fade != null and is_equal_approx(float(result_fade.get("opacity")), 1.0)
				and outgoing_answer.position.x < 0.0 and main.single_player_active_word_slot == slot, "Feedback stays visible while answers slide left")
			if interrupt_first_wrong and exit_started:
				var outgoing_tween: Tween = main._quiz_advance_slide_out
				outgoing_tween.pause()
				if await ready_when(func(): return main.single_player_active_word_slot == 1 and main._quiz_question_replacing,
					"The first wrong answer saves the second question while the animation is pending"):
					check(is_instance_valid(result_fade) and result_fade.is_visible_in_tree()
						and !main._quiz_question_label.visible, "Feedback remains until the pending swap completes")
					outgoing_tween.kill()
		if reload_answer:
			main._clear()
			GameState.load_game()
			GameState.interface_language = language
			main._resume_saved_single_player_level()
		if slot < 2:
			if !await ready_when(func(): return main._quiz_screen_active and main.single_player_active_word_slot == slot + 1, "The next question opens after feedback or restart"):
				Engine.time_scale = previous_time_scale
				return
			check(main.content.find_child("SinglePlayerRewardChain", true, false) == null, "Questions advance directly through the chain")
			if !reload_answer:
				check(main.content == outgoing_screen and main.content.find_child("StageQuestionCard", true, false) == question_card
					and main.content.find_child("QuizLevelProgress", true, false) == progress
					and main._quiz_answer_buttons[0] == outgoing_answer, "The swap keeps the question card, progress and answer controls")
				check(main._game_settings_popup == quiz_settings and main.COMPOSITED_FADE.wrap(main._quiz_question_label) == question_fade,
					"The in-place swap retains the prepared settings and question fade")
				check(main._quiz_question_replacing and main._quiz_question_ready_at_msec == 0 and outgoing_answer.get("disabled"), "The new question waits for its incoming animation before accepting input")
				var snapshot: Dictionary = GameState.get_active_single_player_session()
				check(snapshot.get("kind") == "quiz" and snapshot.get("word_slot") == slot + 1, "The next question is saved before its animation")
				var slid_right := false
				var swap_deadline: int = Time.get_ticks_msec() + 5000
				while main._quiz_question_replacing and is_instance_valid(outgoing_answer) and Time.get_ticks_msec() < swap_deadline:
					slid_right = slid_right or outgoing_answer.position.x > 1.0
					await get_tree().process_frame
				Engine.time_scale = previous_time_scale
				check(slid_right, "The next answers slide in from the right")
				check(main._quiz_question_label.visible and outgoing_screen.find_child(fade_name, true, false) == null,
					"The next question replaces the feedback")
				check(!main._quiz_question_replacing and main._quiz_question_ready_at_msec > 0 and !outgoing_answer.disabled,
					"The next question accepts input even if the outgoing slide was cancelled")
			if is_instance_valid(main.quiz_ads):
				var ads := main.quiz_ads
				if language == "ru" and slot == 0:
					check(ads.shows.is_empty() and !main._portrait_interstitial_showing,
						"An unloaded INT does not hold the second question")
					ads.loaded = true
					await get_tree().create_timer(0.15).timeout
					check(ads.loaded and ads.shows.is_empty(),
						"An INT loaded on the second question stays available for the next placement")
				elif (language == "ru" and slot == 1) or (language == "en" and slot == 0):
					check(ads.shows == [&"quiz_correct"] and main._portrait_interstitial_showing,
						"The next question finishes appearing while the INT is still open")
					var ready_before_ad_finished: int = main._quiz_question_ready_at_msec
					await get_tree().create_timer(0.1, true, false, true).timeout
					if language == "ru":
						ads.interstitial_shown.emit()
						ads.interstitial_closed.emit()
					else:
						ads.interstitial_failed_to_show.emit("injected failure")
					ads.interstitial_closed.emit()
					check(!main._portrait_interstitial_showing and main.single_player_active_word_slot == slot + 1
						and main._quiz_question_ready_at_msec > ready_before_ad_finished,
						"INT completion resets the clock without advancing again")
		else:
			if !await ready_when(func(): return main.content.find_child("LevelCompletionRewardPrize", true, false) != null, "The final quiz answer opens the prize automatically"):
				Engine.time_scale = previous_time_scale
				return
			check(!main.game_screen_visible, "The final quiz answer opens the prize directly")
			var backdrop := main.content.get_node_or_null("PortraitBlueBackground") as FlashStageHorizontalFill
			if watch_final_reward:
				var quiz_retained: bool = is_instance_valid(outgoing_screen) and is_instance_valid(question_card)
				check(quiz_retained, "The final answer retains the quiz screen while opening the prize")
				if quiz_retained:
					var result_fade := outgoing_screen.find_child(fade_name, true, false) as Control
					check(is_instance_valid(result_fade) and result_fade.is_visible_in_tree()
						and is_equal_approx(float(result_fade.get("opacity")), 1.0)
						and !main._quiz_question_label.visible,
						"Feedback replaces the completed question behind the reward banner")
					var prefix := "quiz_reward_%s_%d" % [language, width]
					await check_live_reward_cover(main, outgoing_screen, question_card, prefix, true)
				Engine.time_scale = previous_time_scale
			else:
				check(backdrop != null and backdrop.fill_color == main.PORTRAIT_BLUE, "The restored quiz prize has a blue backdrop")
	check(ids.size() == 3, "All three quiz questions are distinct")
	var expected_interstitial_slots: Array[int] = [1, 2]
	if language == "ru" and width == 960:
		expected_interstitial_slots = [2] # The first answer was interrupted by a reload.
	check(main.quiz_interstitial_attempts == expected_interstitial_slots,
		"Quiz INT should be attempted once after either answer on nonfinal questions: %s" % str(main.quiz_interstitial_attempts))

func check_word_queues() -> void:
	var main := TestUI.new()
	for theme: int in range(Database.get_theme_count()):
		var source: Array = Database.get_words_by_index(theme, 0)
		var queue: Array = main._campaign_word_queue(theme, {})
		check(queue.size() == source.size(), "The theme queue contains the whole catalog")
		var wave: Array = DESIGN.get_array("difficulty.word_wave_order")
		if queue.size() <= wave.size():
			continue
		var ranked: Array = source.duplicate()
		ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id if a.difficulty == b.difficulty else a.difficulty < b.difficulty)
		for index: int in range(wave.size()):
			check(queue[index] == ranked[wave[index]], "The queue follows a fixed wave of difficulty")
		var used: Dictionary = {main._campaign_word_key(queue[0].text): true}
		var remainder: Array = main._campaign_word_queue(theme, used)
		check(remainder[0] == queue[1], "Consuming the first answer does not re-sort the wave")
	main.free()

func check_crossword_connectivity() -> void:
	var candidates: Array = [
		{"text": "ОБЪЁМ", "difficulty": 0.5},
		{"text": "МЁД", "difficulty": 0.6},
		{"text": "ЩУП", "difficulty": 0.5},
	]
	var board: RefCounted = GameSession.WORD_CROSSWORD.build("КОТ", 0.5, candidates, 4)
	check(board.entries.map(func(entry: Dictionary) -> String: return entry.text) == ["КОТ", "ОБЪЁМ", "МЁД"],
		"The generator keeps chained intersections and drops a word that cannot cross the grid")
	var single_word: RefCounted = GameSession.WORD_CROSSWORD.build("КОТ", 0.5, [candidates[2]], 2)
	check(single_word.entries.size() == 1, "The primary word remains playable when no candidate can cross it")
	var queue: Array = []
	queue.resize(GameSession.WORD_CROSSWORD.PREFERRED_CANDIDATES)
	queue.fill({"text": "ДВА СЛОВА", "difficulty": 0.5})
	queue.append_array(candidates)
	var rescued: RefCounted = GameSession.WORD_CROSSWORD.build_campaign("КОТ", 0.5, queue, 4)
	check(rescued.entries.size() == 2 and rescued.entries[1].text == "ОБЪЁМ",
		"A stranded primary borrows one crossing beyond the preferred window")
	queue[0] = candidates[0]
	var preferred: RefCounted = GameSession.WORD_CROSSWORD.build_campaign("КОТ", 0.5, queue, 4)
	check(preferred.entries == rescued.entries, "A connected grid keeps the later candidates for future levels")
	var completed: RefCounted = GameSession.WORD_CROSSWORD.build_campaign("КОТ", 0.5, queue, 3)
	check(completed.entries.size() == 3 and completed.entries[2].text == "МЁД",
		"The last missing crossing can extend a preferred word without repeating it")
	var legacy_entries: Array = [{"text": "КОТ", "x": 0, "y": 0, "vertical": false},
		{"text": "ЩУП", "x": 0, "y": 2, "vertical": false}]
	var restored: RefCounted = GameSession.WORD_CROSSWORD.restore("КОТ", legacy_entries)
	check(restored != null and restored.entries == legacy_entries, "Previously saved disconnected grids retain their layout")

func check_no_repeated_crossword_words(language: String) -> void:
	GameState.single_player = {}
	GameState.single_player_resume_states = {}
	GameState.clear_active_single_player_session(false)
	GameState.clear_pending_single_player_reward(false)
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	GameState._single_player_bucket(language)["unlocked_level"] = 11
	var main := TestUI.new()
	add_child(main)
	for level_index: int in [11, 12, 13]:
		var theme: int = 0 if level_index == 11 else 8
		GameState._single_player_bucket(language)["unlocked_level"] = level_index
		GameState.select_single_level_theme(language, level_index, theme, 1)
		var used: Dictionary = GameState.get_campaign_seen_words(language)
		main._start_single_player_word(level_index, 0)
		check(main.single_player_active_level_index == level_index, "The selected level starts a new grid")
		check(GameSession.crossword.entries.size() > 1, "The repetition check includes supplementary entries")
		for entry: Dictionary in GameSession.crossword.entries:
			check(!used.has(main._campaign_word_key(entry.text)), "A new grid never selects a shown word")
			check(GameState.get_campaign_seen_words(language).has(main._campaign_word_key(entry.text)), "Every displayed grid entry is recorded")
		GameState.load_game()
		for entry: Dictionary in GameSession.crossword.entries:
			check(GameState.get_campaign_seen_words(language).has(main._campaign_word_key(entry.text)), "Used grid entries survive save and reload")
		main._invalidate_single_player_level_cache()
	main.free()
	GameSession.discard_current_round()

func check_failed_crossword_retry(main: TestUI, language: String, level_index: int) -> void:
	if !await ready_when(func(): return GameSession.is_active and !main._portrait_game_entrance_active, "Crossword is ready for the loss scenario"):
		return
	var entries: Array = GameSession.crossword.entries.duplicate(true)
	var initial_cells: Array = GameSession.revealed.duplicate()
	var round_id: String = GameSession.round_id
	var coins: int = GameState.get_soft_currency()
	var stars: int = GameState.get_stars()
	var tickets: int = GameState.get_hearts()
	main._portrait_game_back_button.pressed.emit()
	# Back can arrive before the deferred popup preparation has finished.
	if !await ready_when(func(): return get_tree().has_group(&"exit_game_popup"), "The pending crossword exit opens"):
		return
	var exit_popup: Node = get_tree().get_first_node_in_group("exit_game_popup")
	if !check_exit_popup_actions(exit_popup, "Normal gameplay exit"):
		return
	await check_exit_popup_ignores_dimmer(exit_popup, "Crossword exit")
	if get_tree().get_first_node_in_group(&"exit_game_popup") == exit_popup:
		var continue_button: Control = exit_popup.find_child("ExitLevelContinueButton", true, false)
		tap_at(continue_button.get_global_rect().get_center())
		check(get_tree().get_first_node_in_group(&"exit_game_popup") == null, "Continue dismisses the crossword exit confirmation")
	check(GameSession.is_active and GameState.get_hearts() == tickets, "Continuing from a normal exit keeps the round and ticket")
	if level_index == 10:
		main.reward_cues.clear()
		var last_letter: String = ""
		for letter: String in Database.get_alphabet():
			if GameSession.letters.has(letter):
				continue
			main._press_letter(letter)
			if GameSession.has_deferred_loss():
				last_letter = letter
				break
		if !await check_attempt_offer_waits_for_keyboard(main, last_letter):
			return
		check(main.reward_cues.count(&"defeat") == 1 and !main.reward_cues.has(&"popup_open"), "The jingle replaces the attempt offer opening sound")
		check(GameSession.revealed == initial_cells, "The attempt offer keeps the solution hidden")
		var offer_cost: int = main._single_player_extra_attempt_cost()
		main._decline_single_player_extra_attempt()
		exit_popup = get_tree().get_first_node_in_group("exit_game_popup")
		check(is_instance_valid(exit_popup) and exit_popup.find_child("ExitLifeStatus", true, false) != null, "Declining opens the exit confirmation with its ticket warning")
		check(GameSession.revealed == initial_cells and GameSession.has_deferred_loss() and GameState.get_hearts() == tickets, "Declining leaves the answer hidden and keeps the ticket until confirmation")
		if !check_exit_popup_actions(exit_popup, "Exit after declining attempts"):
			return
		if !await ready_when(func(): return exit_popup.dimmer.get_meta(&"modal_close_ready", false), "The exit dialog finishes opening before the outside tap"):
			return
		tap_at(Vector2(5.0, 5.0))
		check(get_tree().get_first_node_in_group("exit_game_popup") == exit_popup and get_tree().get_first_node_in_group("single_player_last_chance_popup") == null, "Tapping outside the exit dialog after the last chance leaves it open")
		if language == "ru":
			var continue_button: Control = exit_popup.find_child("ExitLevelContinueButton", true, false)
			continue_button.pressed.emit()
		else:
			main._portrait_handle_modal_back_request()
		check(get_tree().get_first_node_in_group("single_player_last_chance_popup") != null and main._single_player_extra_attempt_cost() == offer_cost, "Cancelling exit restores the same attempt offer")
		check(main.reward_cues.count(&"defeat") == 1, "Returning to the same offer does not replay defeat")
		main._decline_single_player_extra_attempt()
	else:
		main._portrait_game_back_button.pressed.emit()
	exit_popup = get_tree().get_first_node_in_group("exit_game_popup")
	if !is_instance_valid(exit_popup):
		check(false, "Exit confirmation opens again")
		return
	var exit_button: Control = exit_popup.find_child("ExitLevelConfirmButton", true, false)
	GameState._save_blocked_by_future_version = true
	exit_button.pressed.emit()
	var confirmation_open: bool = main.game_screen_visible and is_instance_valid(exit_popup) and !exit_popup.is_queued_for_deletion()
	check(confirmation_open, "A failed save keeps the exit confirmation open at level %d" % (level_index + 1))
	var saved: Dictionary = GameState._read_save_dictionary(GameState.SAVE_PATH)
	check(saved.get("active_single_player_session", {}).get("kind") == "word" and int(saved.get("hearts", -1)) == tickets, "The previous word and ticket balance remain on disk after a failed exit save")
	if !confirmation_open:
		GameState._save_blocked_by_future_version = false
		return
	check(exit_popup.find_child("ExitLevelContinueButton", true, false).disabled, "A confirmed loss cannot return to gameplay during a save failure")
	main._portrait_handle_back_request()
	check(get_tree().get_first_node_in_group("exit_game_popup") == exit_popup, "Back keeps the confirmation available for a save retry")
	exit_button.pressed.emit()
	check(GameState.get_hearts() == tickets - 1 and get_tree().get_first_node_in_group("exit_game_popup") == exit_popup, "A repeated save failure keeps one charge and the confirmation")
	GameState._save_blocked_by_future_version = false
	exit_button.pressed.emit()
	check(is_instance_valid(main._home_logo_reveal), "Confirming exit opens Home without showing the answer")
	check(!GameSession.is_active and GameState.has_saved_crossword_retry(), "Home keeps the retry checkpoint after discarding the lost round")
	check(GameState._read_save_dictionary(GameState.SAVE_PATH).get("active_single_player_session", {}).get("kind") == "next", "Exit writes the failed round before Home opens")
	check_home_failed_level_title(main, language, level_index)
	check(GameState.get_hearts() == tickets - 1, "Confirming exit consumes exactly one ticket")
	check(!GameState.is_single_level_completed(language, level_index, 1) and GameState.get_single_player_unlocked_level(language) == level_index, "A failed crossword keeps the same level locked in")
	check(GameState.get_pending_single_player_reward().is_empty() and GameState.get_active_single_player_stage_reward().is_empty() and GameState.get_soft_currency() == coins and GameState.get_stars() == stars, "A failed crossword has no prize or currency payout")
	GameState.load_game()
	check(GameState.get_hearts() == tickets - 1 and GameState.has_saved_crossword_retry(), "Reload restores the charged ticket and retry checkpoint")
	main.show_menu()
	check_home_failed_level_title(main, language, level_index)
	var retry_snapshot: Dictionary = GameState.get_active_single_player_session()
	var previous_theme: int = GameState.get_single_level_selected_theme(language, level_index)
	main._play_single_player_from_home()
	if !await ready_when(func(): return get_tree().get_first_node_in_group(&"single_player_theme_popup") != null, "Home offers the theme roll before another attempt"):
		return
	check(!GameSession.is_active and main.single_player_popup_level_index == level_index, "Theme selection stays on the failed level before starting a new round")
	main._close_single_player_theme_popup_to_menu()
	check(GameState.get_active_single_player_session() == retry_snapshot, "Dismissing the theme roll preserves the saved retry")
	if language == "en" and level_index == 10:
		GameState.hearts = 0
		GameState.heart_recovery_at = int(Time.get_unix_time_from_system()) + GameState.HEART_RECOVERY_SECONDS
		main._play_single_player_from_home()
		check(get_tree().get_first_node_in_group(&"single_player_theme_popup") != null
			and get_tree().get_first_node_in_group(&"heart_refill_popup") == null, "An empty ticket balance still lets Home offer themes")
		main._start_single_player_popup_level(level_index)
		check(get_tree().get_first_node_in_group(&"heart_refill_popup") != null
			and get_tree().get_first_node_in_group(&"single_player_theme_popup") != null
			and !GameSession.is_active, "Play requests tickets over the open theme roll")
		main._close_heart_refill_popup()
		GameState.hearts = tickets - 1
	else:
		main._play_single_player_from_home()
	var chosen_theme := previous_theme
	if level_index == 10:
		var other_themes: Array = main._single_player_level_theme_options(level_index).filter(func(theme: int) -> bool: return theme != previous_theme)
		check(!other_themes.is_empty(), "The failed level offers another theme")
		if !other_themes.is_empty():
			chosen_theme = int(other_themes.front())
	main._select_single_player_popup_theme(level_index, chosen_theme)
	main._start_single_player_popup_level(level_index)
	if !await ready_when(func(): return main.game_screen_visible and GameSession.is_active, "Play starts the new round after theme confirmation"):
		return
	check(main.single_player_active_level_index == level_index and GameSession.theme_id == chosen_theme and GameSession.mistakes == 0,
		"The confirmed theme starts a clean round on the same level")
	if chosen_theme == previous_theme:
		check(GameSession.crossword.entries == entries and GameSession.revealed == initial_cells, "Keeping the theme restarts the same grid from its initial state")
	else:
		check(GameSession.crossword.entries != entries, "Changing the theme builds a new grid")
	check(GameSession.round_id != round_id and !GameSession.has_deferred_loss() and GameSession.get_remaining_attempts() == GameSession.attempt_limit,
		"Play starts a new round with a full attempt counter")
	check(!GameState.has_saved_crossword_retry() and GameState.get_hearts() == tickets - 1, "Starting the round replaces the retry without spending another ticket")

func check_home_failed_level_title(main: TestUI, language: String, level_index: int) -> void:
	var button: Control = main.content.find_child("HomeSinglePlayerButton", true, false)
	var title := button.find_child("LevelTitle", true, false) as Label if is_instance_valid(button) else null
	var expected: String = ("УРОВЕНЬ %d" if language == "ru" else "LEVEL %d") % level_index
	check(is_instance_valid(title) and title.text == expected
		and button.find_child("ResumeAction", true, false) == null
		and button.find_child("ChallengeSubtitle", true, false) == null,
		"Home shows only the failed level number")

func check_attempt_offer_waits_for_keyboard(main: TestUI, last_letter: String) -> bool:
	var last_key: StageLetterButton
	var keyboard_only_key: StageLetterButton
	for entry: Dictionary in main._portrait_game_keyboard_buttons:
		var key := entry["button"] as StageLetterButton
		if key.letter_text == last_letter:
			last_key = key
		elif key.letter_state == StageLetterButton.LetterState.WRONG and keyboard_only_key == null:
			keyboard_only_key = key
	check(last_key != null and keyboard_only_key != null, "The last-chance scenario has two wrong keys")
	if last_key == null or keyboard_only_key == null:
		return false
	# Use a negative key animation without a linked crossword glyph, as used by hints.
	keyboard_only_key.configure(keyboard_only_key.letter_text, StageLetterButton.LetterState.WRONG,
		keyboard_only_key.letter_font_size, true, true)
	for entry: Dictionary in main._portrait_game_keyboard_buttons:
		var key := entry["button"] as StageLetterButton
		if key.letter_state != StageLetterButton.LetterState.WRONG:
			continue
		key._start_feedback()
		key._letter_bounce_tween.pause()
		if key != last_key and key != keyboard_only_key:
			key._letter_bounce_tween.custom_step(2.0)
	await get_tree().process_frame
	var offer_group := &"single_player_last_chance_popup"
	main._portrait_handle_back_request()
	check(get_tree().get_first_node_in_group(&"exit_game_popup") == null, "System Back cannot bypass the pending attempt offer")
	main._portrait_game_back_button.pressed.emit()
	check(get_tree().get_first_node_in_group(&"exit_game_popup") == null, "The crossword exit button cannot bypass the pending attempt offer")
	var grid: Control = main._portrait_crossword
	var wrong_glyph := grid._tiles[grid.selected_cell].get_node_or_null("WrongGuessFade") as Control
	check(is_instance_valid(wrong_glyph) and wrong_glyph.visible and get_tree().get_first_node_in_group(offer_group) == null, "The last mistake starts its glyph animation before opening the offer")
	var growth: float = last_key.LETTER_MARK_BOUNCE_GROW_DURATION / last_key.WRONG_LETTER_FEEDBACK_SPEED
	var shake: float = last_key._wrong_shake_step * last_key.WRONG_GUESS_SHAKE_OFFSETS.size()
	var settle: float = last_key.LETTER_MARK_BOUNCE_SETTLE_DURATION / last_key.WRONG_LETTER_FEEDBACK_SPEED
	var last_tween: Tween = last_key._letter_bounce_tween
	last_tween.custom_step(growth + last_key._wrong_shake_step * 0.5)
	check(last_key._label.scale == last_key.LETTER_MARK_BOUNCE_SCALE and get_tree().get_first_node_in_group(offer_group) == null, "The offer stays hidden during the shake")
	last_tween.custom_step(shake - last_key._wrong_shake_step * 0.5 + settle * 0.5)
	check(last_key._label.scale != Vector2.ONE and get_tree().get_first_node_in_group(offer_group) == null, "The offer stays hidden during the return to normal size")
	last_tween.custom_step(settle)
	await get_tree().process_frame
	check(get_tree().get_first_node_in_group(offer_group) == null, "The offer also waits for negative keyboard feedback without a crossword glyph")
	check(!main.reward_cues.has(&"defeat"), "No defeat jingle while the keyboard is still moving")
	keyboard_only_key._letter_bounce_tween.custom_step(2.0)
	if !await ready_when(func(): return get_tree().get_first_node_in_group(offer_group) != null, "The offer opens once the keyboard finishes"):
		return false
	check(last_key._label.scale.is_equal_approx(Vector2.ONE) and keyboard_only_key._label.scale.is_equal_approx(Vector2.ONE) and (!is_instance_valid(wrong_glyph) or !wrong_glyph.visible), "Both keys rest and the wrong glyph is gone when the offer opens")
	return true

func tap_at(position: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		get_viewport().push_input(event, true)

func check_exit_popup_ignores_dimmer(popup: Node, context: String) -> void:
	if !await ready_when(func() -> bool:
		var guard: Control = popup.popup_root.get_node_or_null("PopupOpeningInputGuard")
		return guard == null or !guard.visible,
		context + " finishes opening before the outside tap"):
		return
	tap_at(Vector2(5.0, 5.0))
	await get_tree().process_frame
	check(get_tree().get_first_node_in_group(&"exit_game_popup") == popup,
		context + " stays open after tapping the dimmer")

func check_exit_popup_actions(popup: Node, context: String) -> bool:
	var stage: Node = popup.find_child("CenteredPopupStage", true, false) if is_instance_valid(popup) else null
	if !is_instance_valid(stage):
		check(false, context + " opens the exit confirmation")
		return false
	var close_buttons: Array[Node] = stage.get_children().filter(func(node: Node) -> bool: return node is StageRoundButton)
	check(close_buttons.is_empty(), context + " has no circular close button")
	var has_actions: bool = is_instance_valid(stage.find_child("ExitLevelContinueButton", true, false)) and is_instance_valid(stage.find_child("ExitLevelConfirmButton", true, false))
	check(has_actions, context + " offers Continue and Exit")
	return has_actions and close_buttons.is_empty()

func check_paid_continuation(main: TestUI, purchases: int) -> void:
	var errors := 0
	for purchase in range(purchases):
		var previous_jingles := main.reward_cues.count(&"defeat")
		for letter: String in Database.get_alphabet():
			if GameSession.letters.has(letter) or GameSession.wrong_letters.has(letter):
				continue
			main._press_letter(letter)
			errors += 1
			if GameSession.has_deferred_loss():
				break
		if !await ready_when(func(): return get_tree().get_first_node_in_group("single_player_last_chance_popup") != null,
				"Paid continuation opens"):
			return
		check(main.reward_cues.count(&"defeat") == previous_jingles + 1, "Running out of attempts plays defeat again after a purchase")
		var before := GameState.get_soft_currency()
		var cost := main._single_player_extra_attempt_cost()
		main._purchase_single_player_extra_attempt()
		check(GameState.get_soft_currency() == before - cost and GameSession.get_remaining_attempts() == 2 + purchase,
			"Purchase restores playable attempts at the offered cost")
		check(GameSession.total_mistakes == errors and GameSession.continued and GameSession.get_reward_attempts() == 0,
			"Purchases preserve all errors and never restore the reward bonus")
		await ready_when(func(): return !get_tree().has_group("single_player_last_chance_popup"), "Paid offer closes")

func play_crossword(main: TestUI, width: int) -> void:
	if !await ready_when(func(): return GameSession.is_active and !main._portrait_game_entrance_active, "Crossword becomes interactive"):
		return
	var grid: Control = main._portrait_crossword
	var level_index: int = main.single_player_active_level_index
	if width == 690 and level_index in [3, 20]:
		for letter: String in Database.get_alphabet():
			if !GameSession.letters.has(letter):
				main._press_letter(letter)
			if GameSession.get_remaining_attempts() == 1:
				break
		check(GameSession.get_remaining_attempts() == 1, "Two mistakes reduce the crossword reward")
	var paid := (level_index == 6 and width == 690) or (level_index == 10 and width == 960)
	if paid:
		await check_paid_continuation(main, 2 if level_index == 6 else 1)
	var remaining_attempts: int = 0 if paid or level_index == 2 else GameSession.get_remaining_attempts()
	var stars_before: int = GameState.get_stars()
	var expected: Array = DESIGN.opening_crossword_words(
		main.single_player_active_level_index + 1, Database.current_language, Database.get_theme_id(GameSession.theme_id))
	var visible_codes: Dictionary = {}
	if !expected.is_empty():
		check(GameSession.crossword.entries.map(func(entry: Dictionary) -> String: return entry.text) == expected, "Tutorial uses its authored crossword")
		for index: int in range(grid._tiles.size()):
			var number: Label = grid._number_labels[index]
			if number != null and number.visible and grid._glyphs[index].visible:
				visible_codes[number.text] = grid._glyphs[index].text
	var last_cell := -1
	var words_before_victory := 0
	for move: int in range(GameSession.revealed.count(false)):
		if grid._waiting_for_next_word() and !await ready_when(func(): return !grid._waiting_for_next_word(), "The crossword advances after the word wave"):
			return
		var cell: int = grid.selected_cell
		if cell < 0:
			check(false, "Unsolved crossword has a selected cell")
			return
		var letter: String = GameSession.letters[cell]
		if !expected.is_empty():
			letter = visible_codes.get(grid._number_labels[cell].text, "")
			if letter.is_empty():
				check(false, "The tutorial supplies every letter needed to solve the crossword")
				return
		last_cell = cell
		words_before_victory = grid._completed_words.size()
		main._press_letter(letter)
	if GameSession.is_active:
		check(false, "All crossword guesses finish the level")
		return
	if DESIGN.is_bonus_level(level_index):
		var pending: Dictionary = GameState.get_pending_single_player_reward()
		check(pending.get("amount") == 60 + 20 * remaining_attempts
			and pending.get("stars_amount") == 20 + 8 * remaining_attempts
			and GameState.get_stars() == stars_before, "The bonus chest holds both rewards until payout")
	elif level_index > 0:
		check(GameState.get_active_single_player_stage_reward().get("amount") == 30 + 10 * remaining_attempts
			and GameState.get_stars() == stars_before + 10 + 4 * remaining_attempts,
			"A regular crossword pays both rewards based on remaining attempts")
	check(!grid._input_enabled and main._portrait_game_keyboard_buttons.all(func(entry: Dictionary) -> bool: return entry.button.disabled), "Solving the grid locks all answers")
	check(
		last_cell >= 0 and grid._glyphs[last_cell].scale == main.PORTRAIT_WORD_LETTER_BOUNCE_START_SCALE
		and main._portrait_word_letter_bounce_active_count > 0 and grid._victory_wave == null,
		"The standard bounce of the last guessed letter starts before the victory wave"
	)
	var time_scale: float = Engine.time_scale
	Engine.time_scale = 1.0
	if !await ready_when(func(): return is_instance_valid(grid) and grid._victory_wave != null, "The victory wave starts after the last letter settles"):
		Engine.time_scale = time_scale
		return
	var wave: Tween = grid._victory_wave
	wave.pause()
	var prepared: Control
	if level_index in [0, 1, 3]:
		# Exercise the mobile path on the desktop GPU, leaving other levels on the fallback.
		await main._prepare_crossword_reward_labels(main.content, main.result_transition_generation)
		prepared = main._prepared_reward_title
		check(is_instance_valid(prepared) and !prepared.is_visible_in_tree()
			and prepared.get_parent() != main.content and main.content.is_visible_in_tree(),
			"The prepared reward stays hidden during the victory wave")
	check(main._portrait_word_letter_bounce_active_count == 0, "The last guessed letter finishes its standard bounce before the victory wave")
	check(!grid.has_pending_word_wave(), "Victory includes no separate word wave")
	if level_index == 20:
		check(words_before_victory > 0 and main.reward_cues.count(&"word") == words_before_victory,
			"Each intermediate word has one sound and the final move leaves room for victory")
		check(main.reward_cues.count(&"win") == 1, "One jingle for the completed crossword")
	var prefix := "crossword_reward_%s_%d_level_%d" % [Database.current_language, width, main.single_player_active_level_index + 1]
	await check_victory_wave_steps(grid, wave, prefix if main.single_player_active_level_index == 3 else "")
	check(main.game_screen_visible, "The reward waits for the last letters to settle")
	var old_screen: Control = main.content
	wave.custom_step(grid._bounce_settle)
	for index: int in range(grid._glyphs.size()):
		if grid._glyphs[index] != null:
			check(grid._tiles[index].z_index == 0, "The victory wave restores the cell draw order")
			check(grid._tiles[index].get_theme_stylebox("panel") == grid._styles[0],
				"Every cell uses the standard style again before the reward covers the grid")
	if await ready_when(func(): return !main.game_screen_visible, "The reward opens as soon as the victory wave finishes"):
		if prepared != null:
			check(is_instance_valid(prepared) and prepared.get_parent() == main.content
				and main._portrait_top_bar_content.get_meta(&"reward_title_block") == prepared
				and main._prepared_reward_title == null, "Victory reuses the prepared title exactly once")
		await check_live_reward_cover(main, old_screen, grid, prefix)
	Engine.time_scale = time_scale
	if main.single_player_active_level_index == 1:
		var action: Control = main._portrait_stage_reward.action if is_instance_valid(main._portrait_stage_reward) else null
		await ready_when(func(): return is_instance_valid(action) and !action.get("button_disabled"), "The live transition reaches the coin prize Continue button")

func check_victory_wave_steps(grid: Control, wave: Tween, capture_prefix: String) -> void:
	var vertical: bool = bool(grid.model.entries[grid._selected_word].vertical) != grid.model.should_transpose()
	var axis := Vector2.DOWN if vertical else Vector2.RIGHT
	var lanes: Dictionary[float, Array] = {}
	for index: int in range(grid._glyphs.size()):
		if grid._glyphs[index] != null:
			var coordinate: float = grid._tiles[index].position.dot(axis)
			if !lanes.has(coordinate):
				lanes[coordinate] = []
			lanes[coordinate].append(index)
	var coordinates := lanes.keys()
	coordinates.sort()
	var first: float = coordinates.front()
	var span: float = coordinates.back() - first
	var step: float = minf(grid._wave_step, grid._wave_max_travel / maxf(span / grid.PITCH, 1.0))
	var sample_offset: float = minf(step, grid._bounce_grow) * 0.5
	var directory := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	for lane: int in range(coordinates.size()):
		var sample: float = (coordinates[lane] - first) / grid.PITCH * step + sample_offset
		wave.custom_step(maxf(0.0, sample - wave.get_total_elapsed_time()))
		var previous_z: int = grid._tiles[lanes[coordinates[lane - 1]][0]].z_index if lane > 0 else 0
		for index: int in lanes[coordinates[lane]]:
			check(grid._tiles[index].z_index > previous_z, "Each new lane draws above the previous lane during the victory wave")
			check(grid._tiles[index].scale.x > 1.0 and grid._glyphs[index].scale == Vector2.ONE
				and grid._tiles[index].z_index > 0 and grid._tiles[index].get_theme_stylebox("panel").bg_color != grid._styles[0].bg_color,
				"Each cell bounces and turns green when the wave reaches its lane")
		if lane == 0 and coordinates.size() > 1:
			for index: int in lanes[coordinates.back()]:
				check(grid._tiles[index].scale == Vector2.ONE and grid._tiles[index].z_index == 0
					and grid._tiles[index].get_theme_stylebox("panel").bg_color == grid._styles[0].bg_color,
					"Trailing cells stay at rest until the wave reaches them")
		if lane == int(coordinates.size() / 2) and !capture_prefix.is_empty() and !directory.is_empty():
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(directory.path_join(capture_prefix + "_victory_wave.png"))

	var halfway: float = span / grid.PITCH * step + grid._bounce_grow + grid._bounce_settle * 0.5
	wave.custom_step(halfway - wave.get_total_elapsed_time())
	var normal: StyleBoxFlat = grid._styles[0]
	var green: StyleBoxFlat = grid._styles[4]
	for index: int in lanes[coordinates.back()]:
		var style: StyleBoxFlat = grid._tiles[index].get_theme_stylebox("panel")
		check(style.bg_color.is_equal_approx(green.bg_color.lerp(normal.bg_color, 0.5))
			and style.border_color.is_equal_approx(green.border_color.lerp(normal.border_color, 0.5)),
			"Cell fill and border fade back together as the cell settles")

func check_live_reward_cover(main: TestUI, old_screen: Control, source_visual: Control, capture_prefix: String, fade_quiz: bool = false, skipped: bool = false) -> void:
	var cover: Node = main.content.find_child("ScreenCoverTransition", true, false)
	var title: Label = main.content.find_child("RewardTitle", true, false) as Label
	var frozen := !fade_quiz and !skipped and RenderingServer.get_rendering_device() != null
	check(cover != null and cover.has_source and cover.uses_live_source() != frozen,
		"Only settled crosswords are frozen before the reward")
	var expected_title := "ЗАВЕРШЕН" if Database.interface_language == "ru" else "COMPLETED"
	if main.last_result_data.get("tutorial_completed", false):
		expected_title = tr("TUTORIAL_COMPLETE")
	check(title != null and title.text == expected_title, "The live gameplay screen gets the localized level completion title")
	if cover == null or !cover.has_source or title == null:
		return
	var layer: Control = cover._snapshot if frozen else cover._live_layer
	if !is_instance_valid(layer):
		check(false, "The reward transition has a visible layer")
		return
	var old_screen_id: int = old_screen.get_instance_id()
	var title_block: Control = main._portrait_top_bar_content.get_meta(&"reward_title_block") as Control
	var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if fade_quiz:
		if !await ready_when(func(): return main.COMPOSITED_FADE.get_opacity(source_visual) < 0.65, "The quiz UI starts fading"):
			return
		var question_opacity: float = main.COMPOSITED_FADE.get_opacity(source_visual)
		check(question_opacity > 0.0 and is_zero_approx(main.COMPOSITED_FADE.get_opacity(title_block)) and is_zero_approx(cover.coverage)
			and title_block.get("stage_rect") == main.PORTRAIT_SINGLE_REWARD_TITLE_BLOCK_CENTER_RECT,
			"Quiz UI fades before the banner appears or the background changes")
		if !directory.is_empty():
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(directory.path_join(capture_prefix + "_fade.png"))
	if !await ready_when(func(): return main.COMPOSITED_FADE.get_opacity(title_block) > 0.99, "The completion banner appears"):
		return
	if fade_quiz:
		check(is_zero_approx(main.COMPOSITED_FADE.get_opacity(source_visual)), "The quiz UI is gone when the banner appears")
	check(is_instance_valid(old_screen) and old_screen.is_inside_tree() and is_instance_valid(source_visual)
		and source_visual.is_visible_in_tree() != frozen and is_zero_approx(cover.coverage),
		"The old grid is hidden only when its snapshot is ready")
	if frozen:
		check(!cover._background.visible, "The opaque grid suppresses drawing the reward backdrop during the bounce")
	check(title_block.z_index > layer.z_index, "The banner remains above the incoming background")
	var title_panel := main.content.find_child("RewardTitlePanel", true, false) as Panel
	check(title_panel != null and title_panel.get_theme_stylebox("panel").bg_color == main.PORTRAIT_BLUE,
		"The completion banner starts with the final dark blue fill")
	check(main.content.find_child("SinglePlayerRewardChain", true, false) == null, "Gameplay transitions directly to its prize")
	var settle_duration: float = main.PORTRAIT_SINGLE_REWARD_TITLE_SETTLE_DURATION * main.PORTRAIT_CROSSWORD_REWARD_TITLE_DURATION_MULTIPLIER
	await get_tree().create_timer(settle_duration + 0.05).timeout
	check(title_block.get("stage_rect") == main.PORTRAIT_SINGLE_REWARD_TITLE_BLOCK_CENTER_RECT
		and is_zero_approx(cover.coverage), "The settled completion banner holds before the move and backdrop fade")
	if fade_quiz:
		var old_background := main.content.get_node("PortraitGameBackground") as Control
		check(is_zero_approx(main.COMPOSITED_FADE.get_opacity(source_visual))
			and old_background.is_visible_in_tree() and is_equal_approx(old_background.modulate.a, 1.0),
			"The quiz UI has faded by the hold while its background stays visible")
	if !directory.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join(capture_prefix + "_title.png"))
	if !await ready_when(func(): return cover.coverage > 0.15, "The blue patterned background starts covering gameplay"):
		return
	if frozen:
		check(cover._background.is_visible_in_tree(), "The reward backdrop is visible during the grid fade")
	var banner_rect: Rect2 = title_block.get("stage_rect")
	var top_rect: Rect2 = main.PORTRAIT_SINGLE_REWARD_TITLE_BLOCK_TOP_RECT
	check(banner_rect.position.y > top_rect.position.y
		and banner_rect.position.y < main.PORTRAIT_SINGLE_REWARD_TITLE_BLOCK_CENTER_RECT.position.y,
		"The backdrop fades in while the completion banner is moving up")
	check(cover.coverage < 1.0 and is_instance_valid(layer) and layer.is_visible_in_tree(),
		"The transition retains its layer until the background is opaque")
	if !directory.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join(capture_prefix + "_cover.png"))
	if !await ready_when(func(): return title_block.get("stage_rect") == top_rect, "The completion banner reaches the top"):
		return
	check(is_equal_approx(cover.coverage, 1.0), "The backdrop is fully opaque when the banner reaches the top")
	var backdrop := main.content.find_child("FinalRewardBackgroundOverlay", true, false) as FlashStageHorizontalFill
	check(backdrop != null and backdrop.follows_safe_top_inset
		and is_equal_approx(backdrop.global_position.y, title_block.global_position.y),
		"The dark top bar extends to the banner below the resource counters")
	for counter: Control in [main._portrait_currency_counter_visual, main._portrait_star_counter_visual]:
		check(is_instance_valid(counter) and backdrop != null and counter.get_global_rect().end.y <= backdrop.global_position.y,
			"The resource counter stays entirely above the theme pattern")
	if !await ready_when(func(): return cover.complete and !is_instance_id_valid(old_screen_id), "The fully opaque background releases the old gameplay screen"):
		return
	check(title.is_visible_in_tree() and main.content.find_child("FinalRewardThemePattern", true, false) != null, "The same completion banner stays above the patterned reward screen")
