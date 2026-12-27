extends "res://tools/tests/rewards.gd"
## Exercise the real reward actions without requesting the native ad SDK.
const REWARDED_FIXTURE = preload("res://tools/tests/rewarded_stage_fixture.gd")

class InterstitialAds extends Node:
	signal interstitial_shown
	signal interstitial_closed
	signal interstitial_failed_to_show(message: String)
	var placements: Array[StringName] = []
	var ready_to_show: bool = true

	func show_interstitial(placement: StringName) -> bool:
		placements.append(placement)
		return ready_to_show

class TestUI extends "res://scripts/main_portrait.gd":
	var ads_enabled := false
	var ads: Node
	var progress_reveals: Array[bool] = []
	func _start_level_theme_progress_reveal(progress: Control) -> void:
		if is_instance_valid(progress):
			var button: Control = find_child("FinalRewardCollectButton", true, false)
			if !is_instance_valid(button):
				button = _portrait_final_reward_continue_button
			progress_reveals.append(is_instance_valid(button) and !button.get("button_disabled")
				and is_zero_approx(COMPOSITED_FADE.get_opacity(button)) and !progress.visible)
		super._start_level_theme_progress_reveal(progress)
	func _ready() -> void:
		_build_root()
		_clear()
	func _portrait_ads_enabled() -> bool:
		return ads_enabled
	func _portrait_ads_service() -> Node:
		return ads
	func _should_auto_resume_guided_single_player() -> bool:
		return false

func run() -> void:
	GameState.guided_onboarding_completed = true
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	main = TestUI.new()
	add_child(main)
	Engine.time_scale = 8.0
	var unlock_level: int = GameState.GAME_DESIGN.get_int("tournament.unlock_completed_levels")
	Database.load_languages("ru", "ru")
	await test_crossword_preparation(unlock_level)
	for language: String in ["ru", "en"]:
		Database.load_languages(language, "ru")
		for ads_enabled: bool in [false, true]:
			main.ads_enabled = ads_enabled
			get_window().min_size = Vector2i(690, 1536) if ads_enabled else Vector2i(960, 1600)
			get_window().size = get_window().min_size
			for level_number: int in [unlock_level - 1, unlock_level, unlock_level + 1]:
				for won: bool in [false, true]:
					GameState.tournament_state = {}
					await setup_level_summary(level_number - 1)
					GameState.hearts = GameState.MAX_HEARTS if won else 0
					record_stage(won)
					main.progress_reveals.clear()
					await present_summary()
					var progress := main.find_child("ThemeUnlockProgress", true, false) as Control
					if is_instance_valid(progress):
						check(main.progress_reveals == [true],
							"Theme progress begins exactly once when the collect or Continue button starts fading in")
					var coins := GameState.get_soft_currency()
					var stars := GameState.get_stars()
					var action: Control
					if ads_enabled:
						action = main.find_child("FinalRewardCollectButton", true, false)
						check_coin_actions(action)
					else:
						action = main._portrait_final_reward_continue_button
					check(is_instance_valid(action) and !action.disabled, "Reward exit action is available after the payout")
					if !is_instance_valid(action):
						continue
					action.pressed.emit()
					var generation: int = main.result_transition_generation
					main._claim_single_player_final_reward()
					check(main.result_transition_generation == generation, "Repeated reward exit cannot rebuild the destination")
					await wait_for_transition()
					if level_number == unlock_level:
						check(is_instance_valid(main._home_logo_reveal), "Tournament unlock exits to Home for both outcomes and reward button styles")
						check(get_tree().get_nodes_in_group("single_player_theme_popup").is_empty(), "Unlock exit never opens the next-theme popup")
						check(get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).size() == 1, "Unlock exit automatically presents exactly one tournament introduction")
						var directory := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
						if !directory.is_empty() and DisplayServer.get_name() != "headless":
							await get_tree().create_timer(0.8).timeout
							await RenderingServer.frame_post_draw
							check(get_viewport().get_texture().get_image().save_png(directory.path_join("level_exit_%s_ads%d_win%d.png" % [language, int(ads_enabled), int(won)])) == OK, "Capture the automatic introduction on Home")
					else:
						check(is_instance_valid(main._home_logo_reveal) and get_tree().get_nodes_in_group("single_player_theme_popup").is_empty(),
							"Other levels also return Home with no theme picker")
					check(GameState.get_soft_currency() == coins and GameState.get_stars() == stars, "Reward exit cannot repeat the paid coins or stars")
					check(GameState.get_pending_single_player_reward().is_empty(), "Reward exit clears the completion offer")
					GameState.load_game()
					check(GameState.get_soft_currency() == coins and GameState.get_stars() == stars and GameState.get_pending_single_player_reward().is_empty(), "Reload preserves payment and the resolved offer")
	await test_exit_edges(unlock_level)
	await test_base_reward_interstitial(unlock_level)
	await test_single_stage_unlock()
	await test_refill_navigation()
	main.queue_free()
	await get_tree().process_frame
	print("LEVEL_REWARD_NAVIGATION checks=%d failures=%d" % [checks, failures.size()])
	get_tree().quit(1 if !failures.is_empty() else 0)

func wait_for_transition() -> void:
	var deadline := Time.get_ticks_msec() + 6000
	while is_instance_valid(main._home_transition) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check(!is_instance_valid(main._home_transition), "Loading cover is released")
	await get_tree().process_frame

func test_crossword_preparation(unlock_level: int) -> void:
	var quiz_level: int = GameState.GAME_DESIGN.get_int("progression.quiz.level_interval")
	await setup_level(quiz_level - 1, [], 1)
	record_stage(true)
	main._show_single_player_reward_chain_screen()
	await settle()
	check(Database.get_quiz_load_status() != OK, "Quiz stays cold during the reward")
	main._portrait_stage_reward.action.pressed.emit()
	check(!is_instance_valid(main._home_transition), "Reward returns directly to Home")
	await settle()
	check(Database.get_quiz_load_status() != OK, "Upcoming quiz stays cold on Home")
	var indexed_themes: Array = Database._words_by_index_cache.keys()
	main._play_single_player_from_home()
	check(!is_instance_valid(main._home_transition), "Home opens the picker without a loading screen")
	await settle()
	check(main.single_player_popup_level_index == quiz_level and main._reward_art.pending_count() == 0,
		"Picker needs no texture loads")
	check(Database._words_by_index_cache.keys() == indexed_themes, "Quiz reels do not index crossword words")
	check(Database.get_quiz_load_status() != OK and main._reward_art._reserved.is_empty(),
		"Question text and rewards stay cold until popup Play")
	main._start_single_player_popup_level(quiz_level)
	check(is_instance_valid(main._home_transition) and main._home_transition.get_script() == main.HOME_BLUE_TRANSITION_SCRIPT
		and main._home_transition.loading != null and main._home_logo_reveal._reveal_material.get_shader_parameter("reverse_departure"),
		"Popup Play starts one combined load")
	var deadline := Time.get_ticks_msec() + 4000
	while is_instance_valid(main._home_transition) and !is_instance_valid(main._home_transition._loading_screen) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if is_instance_valid(main._home_transition):
		var screen: Control = main._home_transition._loading_screen
		check(is_instance_valid(screen) and screen._logo == null and screen._version == null
			and screen._percentage.is_visible_in_tree() and screen._progress_group.position.y > screen.size.y * 0.75,
			"Campaign loading keeps the startup percentage near the bottom without logo or version")
	await wait_for_transition()
	check(Database.get_quiz_load_status() == OK and main._reward_art.ready_count(main.CHEST_ART) == 2, "Catalog and chest are ready together")
	check(main._quiz_screen_active and main._reward_art.pending_count() == 0, "Quiz opens after its textures load")
	# Keep the two textures resident while returning to the saved question.
	var chest: Array = []
	for path: String in main.CHEST_ART:
		chest.append(ResourceLoader.get_cached_ref(path))
	main.show_menu()
	await settle()
	main._play_single_player_from_home()
	check(is_instance_valid(main._home_transition) and main._home_transition.get_script() == main.HOME_BLUE_TRANSITION_SCRIPT
		and main._home_transition.loading == null and main._home_logo_reveal._reveal_material.get_shader_parameter("reverse_departure"),
		"Warm quiz reverses the Home peel without loading")
	await wait_for_transition()
	check(main._quiz_screen_active, "Warm quiz returns to the saved question")
	chest.clear()
	main.show_menu()
	await settle()
	Database._loaded_quiz_language = ""
	Database._quiz_questions_by_theme_cache.clear()
	Database._quiz_questions_by_id.clear()
	main._play_single_player_from_home()
	check(is_instance_valid(main._home_transition) and main._home_transition.loading != null,
		"Cold saved quiz loads on Play")
	await wait_for_transition()
	check(main._quiz_screen_active and Database.get_quiz_load_status() == OK,
		"Saved quiz restores directly after its catalog is ready")
	await setup_level(unlock_level - 1, [], 1)
	main.show_menu()
	await settle()
	main._start_single_player_word(unlock_level - 1, 0)
	check(is_instance_valid(main._home_transition) and main._home_logo_reveal._reveal_material.get_shader_parameter("reverse_departure"),
		"Bonus round reverses the Home peel before loading")
	# Observe the signal before the destination's later wave callback.
	# At 8x speed even a few settling frames can finish the whole entrance.
	var held_until_finish := [false]
	main._home_transition.finished.connect(func():
		held_until_finish[0] = main.game_screen_visible and main._portrait_game_waiting_for_home_opening \
			and !main._portrait_crossword._field.visible and main._portrait_game_input_group.visible
	, CONNECT_ONE_SHOT)
	await wait_for_transition()
	check(held_until_finish[0], "Keyboard is visible and the grid waits until the loader releases the screen")
	var entrance_deadline := Time.get_ticks_msec() + 4000
	while main._portrait_game_entrance_active and Time.get_ticks_msec() < entrance_deadline:
		await get_tree().process_frame
	check(!main._portrait_game_entrance_active and main._portrait_crossword._input_enabled,
		"Crossword accepts input after the wave")
	check(GameState.tournament_state.is_empty(), "Preparing art does not start the tournament")
	check(main._campaign_load([], main.TOURNAMENT_START_POPUP.ART) == null, "Warm tournament skips another loading screen")
	main._clear()
	check(main._intro_art._reserved.is_empty(), "Leaving the round releases tournament art")

func test_refill_navigation() -> void:
	await setup_level(2, [], 1)
	main.ads_enabled = false
	main.last_result_data = {"single_player_level_index": 2, "single_player_retry_crossword": true}
	GameState.hearts = 0
	GameState.heart_recovery_at = int(Time.get_unix_time_from_system()) + 60
	main._retry_crossword_level(2)
	var waiting := get_tree().get_first_node_in_group(&"heart_refill_popup")
	main._portrait_handle_back_request()
	await get_tree().process_frame
	check(is_instance_valid(waiting) and get_tree().get_first_node_in_group(&"heart_refill_popup") == waiting,
		"Back leaves the guided retry waiting in the same popup")
	GameState.hearts = 1
	main._sync_heart_refill_after_resume()
	await get_tree().process_frame
	check(get_tree().get_nodes_in_group(&"heart_refill_popup").is_empty()
		and main.single_player_active_level_index == 2 and !is_instance_valid(main._home_logo_reveal),
		"The first recovered ticket resumes level three without opening Home")

	await setup_level(4, [], 1)
	main.last_result_data = {"single_player_level_index": 4, "single_player_retry_crossword": true}
	GameState.hearts = 0
	GameState.heart_recovery_at = int(Time.get_unix_time_from_system()) + 60
	main._retry_crossword_level(4)
	check(get_tree().get_first_node_in_group(&"heart_refill_popup") != null, "Regular retry opens a dismissible refill popup")
	main._portrait_handle_back_request()
	await get_tree().process_frame
	check(get_tree().get_nodes_in_group(&"heart_refill_popup").is_empty() and is_instance_valid(main._home_logo_reveal),
		"Closing the regular refill returns to Home")

func check_coin_actions(action: Control) -> void:
	var collect := action as StageLongButton
	var ad_button := main._portrait_final_reward_double_button as StageLongButton
	var amount: int = int(GameState.get_pending_single_player_reward().amount)
	check(collect != null and main.find_child("FinalRewardCollectText", true, false) == null,
		"Every level summary uses the native base reward button")
	check(ad_button != null and ad_button.button_text == ("%s %d" % [main.tr("REWARD_GET"), 2 * amount]).to_upper(),
		"Every level summary labels the ad with its doubled coin total")
	if collect == null or ad_button == null:
		return
	var caption := collect.find_child("PurchaseCaption", true, false) as Label
	var price := collect.find_child("Price", true, false) as Label
	check(caption != null and caption.text == main.tr("REWARD_GET").to_upper()
		and price != null and price.text == str(amount) and collect.find_child("PriceCoin", true, false) != null,
		"Every level summary labels the base button with its localized coin amount")
	check(is_equal_approx(collect.stage_rect.get_center().x, ad_button.stage_rect.get_center().x)
		and is_equal_approx(collect.stage_rect.position.y - ad_button.stage_rect.end.y, main._portrait_reward_button_gap()),
		"Level summaries with and without a chest share the button alignment and gap")

func setup_level_summary(level_index: int) -> void:
	var quiz: bool = GameState.GAME_DESIGN.is_quiz_level(level_index)
	# Keep legacy two-stage reward coverage on adjacent crossword levels.
	var count: int = GameState.GAME_DESIGN.level_stage_count(level_index) if quiz else 2
	var prior_wins: Array = []
	prior_wins.resize(count - 1)
	prior_wins.fill(true)
	await setup_level(level_index, prior_wins, count)
	if quiz:
		GameState.set_single_level_question_slots("ru", level_index, range(count), false)
		main._invalidate_single_player_level_cache()

func prepare_unlock_reward(unlock_level: int) -> void:
	GameState.tournament_state = {}
	await setup_level_summary(unlock_level - 1)
	GameState.hearts = GameState.MAX_HEARTS
	record_stage(true)
	await present_summary()

func test_exit_edges(unlock_level: int) -> void:
	main.ads_enabled = true
	for rewarded_first: bool in [true, false]:
		await prepare_unlock_reward(unlock_level)
		var coins := GameState.get_soft_currency()
		var level_stars := GameState.get_stars()
		var bonus := int(GameState.get_pending_single_player_reward().amount)
		var request_id := begin_ad("final")
		var generation: int = main.result_transition_generation
		if rewarded_first:
			main._on_final_reward_ad_rewarded(request_id, "coins", 1)
			check(main.result_transition_generation == generation, "Rewarded signal cannot leave the prize while the ad is still open")
		main._on_final_reward_ad_closed(request_id)
		if !rewarded_first:
			check(main.result_transition_generation == generation, "Ad close without a reward keeps the unresolved offer")
			main._on_final_reward_ad_rewarded(request_id, "coins", 1)
		await wait_for_transition()
		check(is_instance_valid(main._home_logo_reveal) and get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).size() == 1, "Both rewarded/closed orders return Home with one tournament intro")
		check(GameState.get_soft_currency() == coins + bonus, "Ad exit pays the configured bonus once")
		check(GameState.get_stars() == level_stars, "The ad doubles coins only")
		generation = main.result_transition_generation
		main._on_final_reward_ad_rewarded(request_id, "coins", 1)
		main._on_final_reward_ad_closed(request_id)
		check(main.result_transition_generation == generation and GameState.get_soft_currency() == coins + bonus, "Repeated ad callbacks cannot restart Home or pay twice")
	await test_ad_load_and_show(unlock_level)
	await prepare_unlock_reward(unlock_level)
	var coins := GameState.get_soft_currency()
	var stars := GameState.get_stars()
	main._clear()
	GameState.load_game()
	main._resume_saved_single_player_level()
	await wait_for_transition()
	check(is_instance_valid(main._home_logo_reveal) and get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).size() == 1, "Interrupted presented reward resumes Home with the tournament intro")
	check(GameState.get_soft_currency() == coins and GameState.get_stars() == stars
		and GameState.get_pending_single_player_reward().is_empty(), "Recovery cannot pay level coins or stars twice")
	main.content.get_node("TournamentStartPrompt")._play()
	await get_tree().create_timer(1.0).timeout
	await settle()
	var editor: Node = main._portrait_leaderboard.get_node_or_null("ProfileEditorPopup")
	check(is_instance_valid(editor) and editor.rename_only, "First mandatory introduction opens tournament and nickname editor")
	if is_instance_valid(editor):
		editor._save_name_button.pressed.emit()
		await settle()
	main.show_menu()
	await get_tree().process_frame
	check(get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).is_empty(), "A later Home visit does not repeat the resolved introduction")
	await prepare_unlock_reward(unlock_level)
	main._claim_single_player_final_reward()
	main._show_leaderboard_screen(true)
	await get_tree().process_frame
	check(is_instance_valid(main._portrait_leaderboard) and get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).is_empty(), "An obsolete deferred intro cannot appear over a newer page")
	await prepare_unlock_reward(unlock_level)
	main._claim_single_player_final_reward()
	var blocker := CanvasLayer.new()
	main.add_child(blocker)
	blocker.add_to_group(main.PORTRAIT_MODAL_POPUP_GROUP)
	await wait_for_transition()
	check(get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).is_empty(), "Automatic intro waits for the current Home modal")
	main.TOURNAMENT_START_POPUP.present_after_home_return.call_deferred(main, main.result_transition_generation)
	blocker.remove_from_group(main.PORTRAIT_MODAL_POPUP_GROUP)
	blocker.queue_free()
	for _frame in range(3):
		await get_tree().process_frame
	check(get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).size() == 1, "Automatic intro appears after the blocking modal closes")
	main.content.get_node("TournamentStartPrompt")._go()
	for _frame in range(3):
		await get_tree().process_frame
	check(get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).is_empty(), "Duplicate automatic requests cannot reopen a dismissed introduction")
	await prepare_unlock_reward(unlock_level)
	var now: int = GameState._tournament_now()
	var config: Dictionary = GameState.GAME_DESIGN.get_value("tournament")
	GameState.tournament_state = GameState.TOURNAMENT_MODEL.create(now - int(config.duration_seconds), "ru", config, 812)
	GameState.tournament_state.player_stars = 2000000000
	var identifier: String = GameState.tournament_state.id
	main._claim_single_player_final_reward()
	await settle()
	check(GameState.tournament_state.id == identifier and get_tree().get_nodes_in_group(main.TOURNAMENT_FINISH_POPUP.GROUP).size() == 1, "Unclaimed tournament prize takes precedence over the automatic intro")
	check(get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).is_empty(), "Automatic intro cannot replace an unclaimed tournament prize")

func test_ad_load_and_show(unlock_level: int) -> void:
	var ads := REWARDED_FIXTURE.Ads.new()
	var native := REWARDED_FIXTURE.NativeAds.new()
	ads._native = native
	ads._sdk_ready = true
	add_child(ads)
	main.ads = ads

	await prepare_unlock_reward(unlock_level)
	main._on_final_reward_double_pressed()
	var request_id: String = main._portrait_reward_ad_request_id
	check(ads.is_rewarded_request_pending(request_id) and native.shows == 0, "Main prize waits for the ad to load")
	var collect := main.find_child("FinalRewardCollectButton", true, false) as StageLongButton
	check(!collect.disabled, "The base reward button remains available during ad loading")
	collect.pressed.emit()
	check(!ads.is_rewarded_request_pending(request_id) and !main._portrait_final_reward_waiting_for_ad, "Collecting the base reward cancels the pending show")
	check(!GameState.rewarded_double_requests.has(request_id), "Cancelling the pending show removes its receipt")
	ads._on_rewarded_video_ad_loaded()
	await wait_for_transition()
	check(native.shows == 0, "Late ad load cannot reopen the cancelled show")
	check(get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).size() == 1, "Collecting the base reward introduces the tournament while the ad is loading")

	await prepare_unlock_reward(unlock_level)
	main._on_final_reward_double_pressed()
	request_id = main._portrait_reward_ad_request_id
	check(native.shows == 1 and ads._rewarded_show_open and !ads.is_rewarded_request_pending(request_id), "Cached ad starts a native show")
	# The native overlay owns input during the show. Cancel the load guard
	# directly to exercise its contract without sending an impossible click.
	main._portrait_reward_load_guard.cancel(false)
	check(ads._rewarded_show_open and main._portrait_final_reward_waiting_for_ad and GameState.rewarded_double_requests.has(request_id), "Cancelling a load guard leaves the open ad and its receipt intact")
	ads._on_rewarded_failed_for_request(request_id, "test")
	collect = main.find_child("FinalRewardCollectButton", true, false) as StageLongButton
	check(main._portrait_reward_double_context == &"final" and !main._portrait_final_reward_waiting_for_ad and !collect.disabled, "The base reward remains available after a failed ad")
	check(!GameState.rewarded_double_requests.has(request_id), "Failed show removes its unearned receipt")
	collect.pressed.emit()
	await wait_for_transition()
	check(get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).size() == 1, "Collecting the base reward still introduces the tournament after an ad failure")
	main.ads = null
	ads.queue_free()

func test_base_reward_interstitial(unlock_level: int) -> void:
	var ads := InterstitialAds.new()
	add_child(ads)
	main.ads = ads
	main.ads_enabled = true
	for outcome: String in ["closed", "failed", "unavailable", "single_stage"]:
		if outcome == "single_stage":
			await setup_level(3, [], 1)
			record_stage(true)
			main._show_single_player_reward_chain_screen()
			await settle()
		else:
			await prepare_unlock_reward(unlock_level)
		GameState.ads_unlocked = true
		GameState.interstitial_active_elapsed_seconds = GameState.INTERSTITIAL_INTERVAL_SECONDS
		ads.ready_to_show = outcome != "unavailable"
		ads.placements.clear()
		var collect: Control = main.find_child("StageCoinRewardCollect" if outcome == "single_stage" else "FinalRewardCollectButton", true, false)
		check(is_instance_valid(collect), "Base reward has a blue collect button")
		if !is_instance_valid(collect):
			continue
		var coins := GameState.get_soft_currency()
		var stars := GameState.get_stars()
		collect.pressed.emit()
		check(ads.placements == [&"level_reward_base"], "Both level reward formats use the new placement")
		var claimed_coins := GameState.get_soft_currency()
		var claimed_stars := GameState.get_stars()
		check(claimed_coins >= coins and claimed_stars >= stars and GameState.get_pending_single_player_reward().is_empty(), "Base reward is settled before INT closes")
		if ads.ready_to_show:
			check(main._portrait_interstitial_showing and !is_instance_valid(main._home_logo_reveal), "Ready INT delays navigation")
			collect.pressed.emit()
			check(ads.placements.size() == 1, "Repeated base reward press cannot show twice")
			if outcome == "failed":
				ads.interstitial_failed_to_show.emit("test")
			else:
				ads.interstitial_shown.emit()
				ads.interstitial_closed.emit()
		await wait_for_transition()
		var generation: int = main.result_transition_generation
		ads.interstitial_closed.emit()
		check(is_instance_valid(main._home_logo_reveal) and main.result_transition_generation == generation, "Base reward returns Home once after close, failure or unavailable INT")
		check(GameState.get_soft_currency() == claimed_coins and GameState.get_stars() == claimed_stars, "INT completion does not credit the reward again")
		await get_tree().process_frame
	main.ads = null
	ads.queue_free()

func test_single_stage_unlock() -> void:
	var config: Dictionary = GameState.GAME_DESIGN.get_value("tournament")
	var original_level: int = int(config.unlock_completed_levels)
	config.unlock_completed_levels = 3
	main.ads_enabled = false
	GameState.tournament_state = {}
	await setup_level(2, [], 1)
	record_stage(true)
	main._show_single_player_reward_chain_screen()
	await settle()
	check(is_instance_valid(main.content.find_child("StageCoinLargeReward", true, false)) and GameState.get_stars() == 100, "A configured single-stage unlock presents one coin prize without adding stars")
	main._portrait_stage_reward.action.pressed.emit()
	await wait_for_transition()
	check(is_instance_valid(main._home_logo_reveal) and get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).size() == 1, "A configured single-stage unlock returns Home with an intro after its coin reward")
	config.unlock_completed_levels = original_level
