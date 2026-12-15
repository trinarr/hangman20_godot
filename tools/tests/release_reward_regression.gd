extends Node
# Run through tools/run_reward_tests.py --suite release_reward_regression.

class TestUI:
	extends "res://scripts/main_portrait.gd"
	var test_ads: Node
	var hint_word_index: int
	func _open_letter_hint_word_index() -> int:
		return hint_word_index
	func _portrait_ads_service() -> Node:
		return test_ads
	func _portrait_ads_enabled() -> bool:
		return test_ads != null
	func _ready() -> void:
		pass
	func _remove_single_player_last_chance_popup() -> void:
		pass
	func _clear_hero_animation_overlay() -> void:
		pass
	func _show_portrait_ad_not_ready_toast() -> void:
		pass

class NativeAds:
	extends RefCounted
	var interstitial_shows: int = 0
	var rewarded_shows: int = 0
	var fullscreen_results: Dictionary = {}
	func loadInterstitial(_id: String) -> void:
		pass
	func loadRewardedVideo(_id: String) -> void:
		pass
	func showFullscreenAdForRequest(_id: String, format: String, _queue_ms: int, _grace_ms: int) -> bool:
		if format == "rewarded":
			rewarded_shows += 1
		else:
			interstitial_shows += 1
		return true
	func pollFullscreenAdForRequest(id: String) -> String:
		return fullscreen_results.get(id, "")

class TestAds:
	extends "res://addons/GodotAndroidYandexAds/yandex_ads.gd"
	func _enter_tree() -> void:
		pass
	func is_native_available() -> bool:
		return _native != null

class CountedState:
	extends "res://scripts/core/game_state.gd"
	var commits: int = 0
	func _home_profile_save_game() -> bool:
		commits += 1
		return true

class TestDoubleButton:
	extends Control
	var button_disabled: bool = false

var failures: Array[String] = []
var checks: int = 0

func check(value: bool, label: String) -> void:
	checks += 1
	if !value:
		failures.append(label)
		push_error("FAIL: " + label)
	else:
		print("PASS: " + label)

func _ready() -> void:
	call_deferred("run_tests")

func fixture_word() -> WordData:
	var candidate: Dictionary = Database.get_words_by_index(0, 0)[0]
	return WordData.new(str(candidate["text"]), float(candidate["difficulty"]), 0, int(candidate["index"]), str(candidate["id"]))

func run_tests() -> void:
	var root: Node = get_tree().root
	var ui := TestUI.new()
	root.add_child(ui)
	GameSession.changed.connect(ui._persist_active_single_player_word_session)
	GameState.rewarded_action_requests.clear()
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	ui.single_player_active_level_index = 4
	ui.single_player_active_word_slot = 0
	GameSession.start_round(fixture_word())
	GameSession.mistakes = GameSession.attempt_limit - 1
	GameSession.loss_deferred = true
	ui._advance_single_player_extra_attempt_offer()
	ui._advance_single_player_extra_attempt_offer()
	ui._advance_single_player_extra_attempt_offer()
	var saved: Dictionary = GameState.get_active_single_player_session()["data"].duplicate(true)
	check(int(saved["attempt_offer_cost"]) == 200 and int(saved["attempt_offer_size"]) == 3, "save escalating offer capped at three attempts")
	ui._reset_single_player_extra_attempt_offers()
	ui._restore_attempt_offer(saved)
	check(GameSession.restore_from_save_data(saved), "restore saved round")
	check(ui._single_player_extra_attempt_cost() == 200 and ui._single_player_extra_attempt_count() == 3, "restore capped offer before changed signal")
	check(ui._advance_single_player_extra_attempt_offer() == 250, "next offer continues at 250")
	check(GameSession.round_id == str(saved["round_id"]), "round identity survives restore")

	var context: Dictionary = ui._action_reward_context(&"extra_attempt", -1)
	var request_id: String = GameState.begin_rewarded_action_request("extra_attempt", context)
	ui._portrait_rewarded_request_id = request_id
	ui._portrait_rewarded_action = &"extra_attempt"
	ui._on_action_request_closed(request_id)
	check(GameState.rewarded_action_requests.has(request_id), "close retains unconfirmed receipt")
	var before_views: int = GameState.extra_attempt_ad_views_remaining
	ui._on_action_request_rewarded(request_id, "", 1)
	check(!GameSession.has_deferred_loss() and GameSession.get_remaining_attempts() == 3, "close-before-reward restores three attempts")
	check(GameSession.continued and GameSession.total_mistakes == 3 and GameSession.get_reward_attempts() == 0,
		"Rewarded continuation restores play without restoring the bonus")
	check(GameState.extra_attempt_ad_views_remaining == before_views - 1, "attempt quota consumed once")
	ui._on_action_request_rewarded(request_id, "", 1)
	check(GameState.extra_attempt_ad_views_remaining == before_views - 1, "duplicate callback ignored")

	GameSession.open_hint_used = true
	GameSession.open_hint_ad_reuse_available = true
	request_id = GameState.begin_rewarded_action_request("hint_open", ui._action_reward_context(&"hint_open", -1))
	var old_round: String = GameSession.round_id
	GameSession.start_round(fixture_word())
	check(!GameSession.continued and GameSession.total_mistakes == 0 and GameSession.get_reward_attempts() == GameSession.attempt_limit,
		"The next round starts with a fresh bonus")
	var revealed_before: Array = GameSession.revealed.duplicate()
	var hints_before: int = GameState.get_hint_count(GameState.HINT_OPEN_LETTER)
	ui._on_action_request_rewarded(request_id, "", 1)
	check(GameSession.round_id != old_round and GameSession.revealed == revealed_before, "late hint does not alter another word")
	check(GameState.get_hint_count(GameState.HINT_OPEN_LETTER) == hints_before + 1, "late hint preserved in inventory")
	ui._on_action_request_rewarded(request_id, "", 1)
	check(GameState.get_hint_count(GameState.HINT_OPEN_LETTER) == hints_before + 1, "inventory grant is idempotent")

	var legacy_hints: int = GameState.get_hint_count(GameState.HINT_REMOVE_WRONG)
	hints_before = GameState.get_hint_count(GameState.HINT_OPEN_LETTER)
	request_id = GameState.begin_rewarded_action_request("hint_remove", {})
	GameState.rewarded_action_requests[request_id]["earned"] = true
	GameState.save_game()
	GameState.load_game()
	ui._retry_action_rewards()
	ui._on_action_request_rewarded(request_id, "", 1)
	check(GameState.get_hint_count(GameState.HINT_OPEN_LETTER) == hints_before + 1
		and GameState.get_hint_count(GameState.HINT_REMOVE_WRONG) == legacy_hints
		and !GameState.rewarded_action_requests.has(request_id), "Old earned ad saves one reveal-letter hint and cannot pay twice")

	var before_coins: int = GameState.get_soft_currency()

	var coin_refill_reward: int = ui.PORTRAIT_COIN_REFILL_REWARDED_AMOUNT
	GameState.coin_refill_ad_views_remaining = GameState.COIN_REFILL_AD_MAX_VIEWS
	GameState.coin_refill_ad_cooldown_until = 0
	request_id = GameState.begin_rewarded_action_request("coin_refill", {})
	ui._portrait_rewarded_request_id = request_id
	ui._portrait_rewarded_action = &"coin_refill"
	ui._on_action_request_rewarded(request_id, "", 1)
	check(GameState.get_soft_currency() == before_coins + coin_refill_reward, "Current Rewarded callback saves the coin refill before close")
	ui._on_action_request_rewarded(request_id, "", 1)
	ui._on_action_request_closed(request_id)
	ui._on_action_request_closed(request_id)
	check(!GameState.rewarded_action_requests.has(request_id)
		and GameState.get_soft_currency() == before_coins + coin_refill_reward, "Repeated Rewarded and Closed cannot grant the refill twice")
	before_coins = GameState.get_soft_currency()
	GameState.coin_refill_ad_views_remaining = GameState.COIN_REFILL_AD_MAX_VIEWS
	GameState.coin_refill_ad_cooldown_until = 0
	request_id = GameState.begin_rewarded_action_request("coin_refill", {})
	GameState.rewarded_action_requests[request_id]["earned"] = true
	GameState.save_game()
	GameState.rewarded_action_requests.clear()
	GameState.load_game()
	check(GameState.rewarded_action_requests.has(request_id), "earned receipt survives save/load")
	ui._retry_action_rewards()
	check(GameState.get_soft_currency() == before_coins + coin_refill_reward, "recovered receipt awards configured coin-refill amount")
	GameState.load_game()
	ui._on_action_request_rewarded(request_id, "", 1)
	check(GameState.get_soft_currency() == before_coins + coin_refill_reward, "consumed receipt stays consumed after reload")

	var counted := CountedState.new()
	counted.begin_save_batch()
	for i: int in range(16):
		counted.reset_single_level_attempt("en", 4, true, false)
		counted.get_or_create_single_level_seed("en", 4)
	check(counted.commits == 0, "no disk writes while exploring 16 variants")
	counted.end_save_batch()
	check(counted.commits == 1, "one final commit for theme search")
	counted.free()

	var ads := TestAds.new()
	var native := NativeAds.new()
	ads._native = native
	ads._connect_native_signals()
	ads._sdk_ready = true
	ads.interstitial_id = "test-interstitial"
	ads.rewarded_id = "test-rewarded"
	root.add_child(ads)
	check(!ads.show_interstitial(), "unloaded interstitial does not block navigation")
	ads._on_interstitial_loaded()
	await get_tree().process_frame
	check(native.interstitial_shows == 0, "late interstitial load does not auto-show")
	check(ads.show_interstitial() and native.interstitial_shows == 1, "ready interstitial shows")
	check(!ads.show_rewarded_video("overlap"), "rewarded cannot start during an interstitial")
	ads._on_interstitial_ad_dismissed()
	check(ads.show_rewarded_video("cancelled"), "rewarded can wait for load")
	ads._on_rewarded_video_ad_loaded()
	check(ads.cancel_pending_rewarded_request("cancelled"), "pending rewarded cancelled")
	await get_tree().process_frame
	check(native.rewarded_shows == 0, "queued callback cannot revive cancelled show")
	check(!ads.show_rewarded_video("invalid", &"", func() -> bool: return false), "context validated immediately before native show")
	check(native.rewarded_shows == 0, "invalid context never reaches SDK")
	check(ads.show_rewarded_video("valid", &"", func() -> bool: return true), "valid rewarded starts")
	check(native.rewarded_shows == 1, "exactly one native rewarded show")
	ads._on_rewarded_closed_for_request("valid")
	ads._rewarded_loaded = true
	ui.test_ads = ads
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	GameSession.start_round(fixture_word(), 3)
	ui.hint_word_index = 1
	GameSession.open_hint_used = true
	var origin := Control.new()
	ui.add_child(origin)
	ui._portrait_game_input_group = origin
	GameState._single_player_bucket(Database.current_language)["unlocked_level"] = GameState.GAME_DESIGN.get_int("progression.hints.open_letter_unlocked_from_level") - 1
	GameSession.open_hint_ad_reuse_available = false
	check(!ui._show_portrait_rewarded_action(&"hint_open") and native.rewarded_shows == 1, "unavailable hint reuse cannot show a cached ad")
	GameSession.open_hint_ad_reuse_available = true
	check(GameSession.can_use_open_letter_hint_ad(1), "hint fixture meets production eligibility before showing")
	var hint_cells: PackedInt32Array = GameSession.crossword.word_cell_indices(1)
	var revealed_before_ad: Array = GameSession.revealed.duplicate()
	check(ui._show_portrait_rewarded_action(&"hint_open"), "UI creates tagged rewarded request")
	var first_request: String = ui._portrait_rewarded_request_id
	if ads.is_rewarded_request_pending(first_request):
		ads._on_rewarded_video_ad_loaded()
		await get_tree().process_frame
	native.fullscreen_results[first_request] = "recovered"
	ads._fullscreen_poll_after_ms = 0
	ads._poll_fullscreen_show()
	check(ui._portrait_rewarded_request_id.is_empty() and !GameState._fullscreen_ad_active, "recovered hint releases UI")
	ui.hint_word_index = 0
	ads._on_rewarded_for_request(first_request, "", 1)
	check(!GameSession.open_hint_ad_reuse_available, "tagged late callback reaches original hint")
	var after_hint: Array = GameSession.revealed.duplicate()
	var new_cells: Array[int] = []
	for index: int in range(after_hint.size()):
		if after_hint[index] and !revealed_before_ad[index]:
			new_cells.append(index)
	check(new_cells.size() == 1 and hint_cells.has(new_cells[0]), "A late ad reveals one cell in the word selected when it was requested")
	ads._on_rewarded_for_request(first_request, "", 1)
	check(GameSession.revealed == after_hint, "tagged duplicate cannot reveal another letter")

	GameSession.open_hint_ad_reuse_available = true
	check(ui._show_portrait_rewarded_action(&"hint_open"), "second UI request can load")
	var second_request: String = ui._portrait_rewarded_request_id
	ui._on_action_request_closed(first_request)
	check(ui._portrait_rewarded_request_id == second_request, "old close cannot clear newer request")
	ui._portrait_rewarded_request_started_msec -= 12001
	check(!ui._action_request_can_show(second_request), "12-second wait expires")
	ads._on_rewarded_video_ad_loaded()
	await get_tree().process_frame
	check(!ads._rewarded_pending_show and ui._portrait_rewarded_request_id.is_empty(), "expired load releases pending request and UI")
	check(!GameState.rewarded_action_requests.has(second_request), "cancelled load removes unearned receipt")

	# A recovered whole-level x2 must leave its durable receipt for a late award.
	GameState.pending_single_player_reward = {"amount": 50, "claimed": true, "double_resolved": false, "double_claimed": false, "language": Database.current_language, "level_index": 4}
	ui._portrait_reward_double_context = &"final"
	var double_button := TestDoubleButton.new()
	ui.add_child(double_button)
	ui._portrait_final_reward_double_button = double_button
	GameState.ads_unlocked = true
	GameState.interstitial_active_elapsed_seconds = GameState.INTERSTITIAL_INTERVAL_SECONDS
	ads._rewarded_loaded = true
	ui._on_final_reward_double_pressed()
	var double_request: String = ui._portrait_reward_ad_request_id
	check(!double_request.is_empty() and ads._rewarded_show_open and GameState._fullscreen_ad_active, "whole-level x2 takes the fullscreen lock")
	check(!GameState.is_interstitial_ready(), "interstitial cannot claim the UI lock during rewarded")
	before_coins = GameState.get_soft_currency()
	native.fullscreen_results[double_request] = "recovered_shown"
	ads._fullscreen_poll_after_ms = 0
	ads._poll_fullscreen_show()
	check(!ui._portrait_final_reward_waiting_for_ad and !GameState._fullscreen_ad_active, "recovered x2 releases the waiting UI")
	check(!double_button.button_disabled and GameState.is_interstitial_ready(), "recovery restores x2 and preserves interstitial eligibility")
	check(GameState.rewarded_double_requests.has(double_request) and GameState.get_soft_currency() == before_coins, "recovered x2 retains its receipt without granting currency")
	ui._portrait_reward_double_context = &""
	ads._interstitial_loaded = true
	check(ads.show_interstitial(), "next interstitial starts while an x2 receipt awaits reward")
	ads._on_rewarded_failed_for_request(double_request, "old failure")
	ads._on_rewarded_for_request(double_request, "", 1)
	ads._on_rewarded_for_request(double_request, "", 1)
	check(ads._interstitial_show_open and GameState.get_soft_currency() == before_coins + 50, "late x2 grants the original bonus once during a newer ad")
	ads._on_interstitial_ad_dismissed()

	before_coins = GameState.get_soft_currency()
	request_id = GameState.begin_rewarded_action_request("coin_refill", {})
	GameState._save_blocked_by_future_version = true
	ui._on_action_request_rewarded(request_id, "", 1)
	check(GameState.get_soft_currency() == before_coins and GameState.rewarded_action_requests.has(request_id), "save failure retains earned receipt without crediting")
	GameState._save_blocked_by_future_version = false
	ui._retry_action_rewards()
	check(GameState.get_soft_currency() == before_coins + coin_refill_reward and !GameState.rewarded_action_requests.has(request_id), "retry credits retained receipt once")
	before_coins = GameState.get_soft_currency()
	request_id = GameState.begin_rewarded_action_request("coin_refill", {})
	GameState.coin_refill_ad_views_remaining = 0
	GameState.coin_refill_ad_cooldown_until = int(Time.get_unix_time_from_system()) + 3600
	var cooldown: int = GameState.coin_refill_ad_cooldown_until
	ui._on_action_request_rewarded(request_id, "", 1)
	check(GameState.get_soft_currency() == before_coins + coin_refill_reward, "earned reward honoured after quota runs out")
	check(GameState.coin_refill_ad_views_remaining == 0 and GameState.coin_refill_ad_cooldown_until == cooldown, "late grant neither makes quota negative nor extends cooldown")
	_check_hint_refill_receipts(ui, ads, native)
	await _check_quiz_hint_refill_clock(ui, ads)
	await get_tree().create_timer(2.1).timeout
	ads.free()
	ui.free()
	print("RELEASE_REWARD_REGRESSION " + JSON.stringify({"checks": checks, "failures": failures}))
	get_tree().quit(1 if !failures.is_empty() else 0)

func _check_hint_refill_receipts(ui: TestUI, ads: TestAds, native: NativeAds) -> void:
	var legacy := GameState._migrate_save_payload({
		"save_version": 14, "hint_counts": {GameState.HINT_OPEN_LETTER: 3},
	})
	check(legacy["hint_counts"][GameState.HINT_OPEN_LETTER] == 3
		and legacy["hint_refill_ad_views_remaining"] == 5 and legacy["hint_refill_ad_cooldown_until"] == 0,
		"migration preserves existing stock and initializes the ad quota")
	var popup := Control.new()
	popup.set_meta(&"hint_key", GameState.HINT_OPEN_LETTER)
	ui.add_child(popup)
	popup.add_to_group(&"hint_refill_popup")
	var purchase := TestDoubleButton.new()
	popup.add_child(purchase)
	purchase.add_to_group(&"hint_refill_purchase_button")
	GameState.hint_counts[GameState.HINT_OPEN_LETTER] = 0
	GameState.hint_refill_ad_views_remaining = 5
	GameState.hint_refill_ad_cooldown_until = 0
	GameState.interstitial_active_elapsed_seconds = GameState.INTERSTITIAL_INTERVAL_SECONDS
	ads._rewarded_loaded = true
	var shows_before: int = native.rewarded_shows
	check(ui._show_portrait_rewarded_action(&"hint_refill") and native.rewarded_shows == shows_before + 1,
		"hint refill placement opens a rewarded ad using the popup context")
	check(purchase.button_disabled, "coin purchase is disabled during the rewarded refill")
	var open_request: String = ui._portrait_rewarded_request_id
	var revealed: Array = GameSession.revealed.duplicate()
	ads._on_rewarded_for_request(open_request, "", 1)
	check(GameState.get_hint_count(GameState.HINT_OPEN_LETTER) == 1 and GameSession.revealed == revealed
		and popup.is_inside_tree(), "reward before close adds the hint to stock without revealing a letter")
	ads._on_rewarded_closed_for_request(open_request)
	check(get_tree().get_first_node_in_group(&"hint_refill_popup") == null,
		"rewarded refill popup closes when the native ad is dismissed")
	check(!GameState.is_interstitial_ready() and GameState.interstitial_active_elapsed_seconds == 0.0,
		"earned hint refill resets the interstitial interval")
	GameState.load_game()
	check(GameState.interstitial_active_elapsed_seconds == 0.0, "interstitial reset survives save reload")
	GameState.interstitial_active_elapsed_seconds = 10.0
	ads._on_rewarded_for_request(open_request, "", 1)
	check(GameState.interstitial_active_elapsed_seconds == 10.0, "duplicate hint reward does not reset the interval again")

	var hint_key: String = GameState.HINT_QUIZ_REPLACE_QUESTION
	GameState.hint_counts[hint_key] = 0
	GameState.hint_refill_ad_views_remaining = 2
	GameState.hint_refill_ad_cooldown_until = 0
	var cost: int = GameState.get_hint_refill_cost(hint_key)
	GameState.soft_currency = cost
	GameState._save_blocked_by_future_version = true
	check(!GameState.purchase_hint_refill(hint_key) and GameState.get_hint_count(hint_key) == 0
		and GameState.get_soft_currency() == cost, "failed hint pack write rolls back stock and coins")
	GameState._save_blocked_by_future_version = false
	var request := GameState.begin_rewarded_action_request("hint_refill", {"hint_key": hint_key})
	ui._portrait_rewarded_request_id = request
	ui._portrait_rewarded_action = &"hint_refill"
	ui._on_action_request_closed(request)
	GameState._save_blocked_by_future_version = true
	ui._on_action_request_rewarded(request, "", 1)
	check(GameState.get_hint_count(hint_key) == 0 and GameState.hint_refill_ad_views_remaining == 2,
		"closed hint ad with a failed write preserves stock and quota")
	GameState._save_blocked_by_future_version = false
	check(GameState.save_game(), "earned hint refill receipt persists for restart")
	GameState.load_game()
	ui._retry_action_rewards()
	ui._on_action_request_rewarded(request, "", 1)
	check(GameState.get_hint_count(hint_key) == 1 and GameState.hint_refill_ad_views_remaining == 1
		and !GameState.rewarded_action_requests.has(request), "restarted receipt grants one hint of the requested type exactly once")
	var second_type: String = GameState.HINT_QUIZ_FIFTY_FIFTY
	GameState.hint_counts[second_type] = 0
	request = GameState.begin_rewarded_action_request("hint_refill", {"hint_key": second_type})
	ui._on_action_request_rewarded(request, "", 1)
	GameState.load_game()
	check(GameState.get_hint_count(second_type) == 1 and GameState.get_hint_refill_ad_views_remaining() == 0
		and GameState.get_hint_refill_ad_cooldown_seconds() > 0, "hint types share the saved ad limit and cooldown")
	GameState.hint_refill_ad_cooldown_until = int(Time.get_unix_time_from_system()) - 1
	check(GameState.get_hint_refill_ad_views_remaining() == 5, "hint ad quota resets after cooldown")

func _check_quiz_hint_refill_clock(ui: TestUI, ads: TestAds) -> void:
	var hint_key: String = GameState.HINT_QUIZ_FIFTY_FIFTY
	GameState.hint_counts[hint_key] = 0
	GameState.interstitial_active_elapsed_seconds = GameState.INTERSTITIAL_INTERVAL_SECONDS
	var popup := Control.new()
	popup.set_meta(&"hint_key", hint_key)
	ui.add_child(popup)
	popup.add_to_group(&"hint_refill_popup")
	ui._quiz_screen_active = true
	ui._quiz_question_ready_at_msec = Time.get_ticks_msec()
	var question_ready: int = ui._quiz_question_ready_at_msec
	ads._rewarded_loaded = true
	check(ui._show_portrait_rewarded_action(&"hint_refill"), "quiz hint refill requests a ready ad")
	var failed_request: String = ui._portrait_rewarded_request_id
	ads._on_rewarded_failed_for_request(failed_request, "rejected show")
	check(ui._quiz_question_ready_at_msec == question_ready and ui._quiz_hint_refill_ad_started_at_msec == -1
		and GameState.is_interstitial_ready(), "failed show leaves both clocks unchanged")

	check(ui._show_portrait_rewarded_action(&"hint_refill"), "quiz hint refill waits for an unloaded ad")
	var watched_request: String = ui._portrait_rewarded_request_id
	check(ads.is_rewarded_request_pending(watched_request) and ui._quiz_hint_refill_ad_started_at_msec == -1,
		"loading a rewarded ad does not pause the quiz clock")
	ads._on_rewarded_video_ad_loaded()
	await get_tree().process_frame
	check(ads._rewarded_show_open and ui._quiz_hint_refill_ad_started_at_msec >= question_ready,
		"quiz clock pauses at native show handoff")
	ui._on_action_request_closed(failed_request)
	check(ui._quiz_hint_refill_ad_started_at_msec >= question_ready, "stale close leaves the active quiz pause intact")
	await get_tree().create_timer((ui.PORTRAIT_QUIZ_FAST_ANSWER_WINDOW_MSEC + 350) / 1000.0).timeout
	var show_started: int = ui._quiz_hint_refill_ad_started_at_msec
	var before_close: int = Time.get_ticks_msec()
	ads._on_rewarded_closed_for_request(watched_request)
	var resumed_time: int = ui._quiz_question_ready_at_msec
	var paused_msec: int = resumed_time - question_ready
	check(paused_msec >= before_close - show_started and paused_msec <= Time.get_ticks_msec() - show_started
		and ui._quiz_hint_refill_ad_started_at_msec == -1,
		"close excludes exactly the show duration even before the reward arrives")
	ads._on_rewarded_for_request(watched_request, "", 1)
	check(GameState.get_hint_count(hint_key) == 1 and ui._quiz_question_ready_at_msec == resumed_time,
		"late reward grants the hint without changing the resumed quiz clock")
	check(ui._take_quiz_speed_tier() == ui.PORTRAIT_QUIZ_SPEED_LIGHTNING,
		"an immediate quiz answer retains its speed bonus after the ad")
