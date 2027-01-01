extends Node

const MATRIX = preload("res://tools/tests/test_matrix.gd")
const SCREEN = preload("res://scripts/ui/portrait_leaderboard.gd")
const MODEL = preload("res://scripts/core/tournament_model.gd")
class TestUI extends "res://scripts/main_portrait.gd":
	func _ready() -> void:
		_build_root()
		_clear()
	func _should_auto_resume_guided_single_player() -> bool:
		return false
var checks := 0
var failures := 0
var now := 1800000000
func check(ok: bool, message: String) -> void:
	checks += 1
	if !ok:
		failures += 1
		push_error(message)
func settle() -> void:
	for _i in range(5):
		await get_tree().process_frame
func _process(_delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		RenderingServer.frame_post_draw.emit()
	elif OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)
func _ready() -> void:
	call_deferred("run")

func inspect_rows(main: Node, view: Control, page: Control) -> void:
	# Static geometry is checked after the first entry; motion has its own suite.
	if page._list_entrance.is_playing():
		await page._list_entrance._tween.finished
		await settle()
	var previous_size := get_window().size
	var previous_language: String = Database.interface_language
	for dimensions: Vector2i in MATRIX.sizes(Vector2i(1080, 1920)):
		get_window().min_size = dimensions
		get_window().size = dimensions
		await settle()
		check(is_equal_approx(page.get_global_rect().end.y, (view.size.y - 12.0) * view.scale.y), "Tournament fills the available height to the bottom margin")
		for language: String in MATRIX.languages():
			Database.interface_language = language
			TranslationServer.set_locale(language)
			# The fixture keeps one live screen while switching languages. Refresh its static captions too.
			view._weekly.get_node("TabCaption").text = tr("LEADERBOARD_TOURNAMENT")
			view._players.get_node("TabCaption").text = tr("LEADERBOARD_PLAYERS")
			main.ui.find_child("LeaderboardTitle", true, false).text = tr("LEADERBOARD_TITLE").to_upper()
			page.refresh()
			await settle()
			var play: Control = page.play_button
			check(play.is_visible_in_tree() and play.size == Vector2(318, 56) and is_equal_approx(play.get_rect().get_center().x, page.size.x * 0.5), "Play is centered below tournament standings")
			check(is_equal_approx(page.scroll.get_rect().end.y + 15, play.position.y), "Play sits 15 units below the scroll area")
			check(is_equal_approx(page.position.y + play.get_rect().end.y + 25, view.size.y), "Play leaves 25 units to the screen bottom")
			check(play.attention_bounce_enabled and play._attention_bounce_tween != null, "Play runs the standard shine and bounce loop")
			check(play.button_text == tr("PLAY_GAME").to_upper(), "Tournament action follows interface language")
			check(page.find_child("TournamentAction", true, false) == null, "Standings contain no start, claim or next-tournament action")
			var pill_rect: Rect2 = page.countdown.get_global_rect()
			check(is_equal_approx(pill_rect.get_center().y, page.get_global_rect().position.y), "Tab lower edge bisects the countdown pill")
			check(is_equal_approx(pill_rect.get_center().x, view._weekly.get_global_rect().get_center().x), "Countdown is centered beneath the Tournament tab caption")
			check(page.countdown.digits.text.count(":") == 2 and page.countdown.find_child("TournamentStartClockIcon", true, false) != null, "Standings reuse the introduction clock and plain countdown digits")
			check(page.find_child("TournamentPodium", true, false) == null and page.scroll.position.y <= 24.0, "All tournament ranks use one list directly below the tabs")
			for rank in range(1, 4):
				var card: Control = page.rows.get_child(rank - 1)
				var face: Control = card.get_node("CardFace")
				var avatar: Button = face.get_node("PlayerAvatar")
				var counter: Control = face.get_node("PlayerScore")
				check(counter.get_node("ScoreValue").get_theme_font("font") == page.FONTS.keyboard_font(), "Tournament score uses the popup description font")
				var prize: TextureRect = face.get_node("TournamentRowReward")
				var nickname: Label = face.get_node("PlayerName")
				check(card.get_meta("rank") == rank and avatar.size.is_equal_approx(Vector2.ONE * SCREEN.ROW.AVATAR_SIZE) and card.custom_minimum_size.y == SCREEN.ROW.ROW_HEIGHT, "Prize ranks use ordinary list rows in 1-2-3 order")
				check(face.get_node("PlayerRankMedal").texture == SCREEN.ROW.RANK_MEDALS[rank - 1], "Top ranks use the same medals as the finish popup")
				check(prize.texture == (load(page.GIFT_PATH) if rank == 1 else load(page.COIN_PACK_PATH)) and prize.get_rect().end.x < counter.position.x and nickname.get_rect().end.x < prize.position.x, "Reward sits between nickname and score without overlap")
				check(is_equal_approx(counter.position.x - prize.get_rect().end.x, 4.0) and face.find_children("TournamentRewardShadow*", "TextureRect", false, false).size() == 1, "Reward uses the same light icon-shadow style as the star and sits close to its counter")
				check(face.get_node("TournamentRewardShadowExtrusion01").material.get_shader_parameter("shadow_color") == counter.get_node("ScoreStarShadowExtrusion01").material.get_shader_parameter("shadow_color") and prize.z_index == 1, "Reward and star share the exact shadow colour and artwork depth")
				if rank != 1:
					var amount: Label = face.get_node("TournamentRowRewardAmount")
					check(amount.get_theme_font("font") == page.FONTS.heavy_display_font(), "Tournament coin amount uses the heavy MSDF font")
					var effect := amount.get_node_or_null("DisplayTextShaderEffect") as DisplayTextEffect
					check(effect != null and effect._outline_scale == 1.0 and effect._shadow_offset_scale == 1.0,
						"Tournament coin amount uses the large reward outline and shadow")
					check(is_equal_approx(amount.position.y, prize.get_rect().end.y - 18) and amount.get_theme_font_size("font_size") == roundi(16 * 1.15), "Larger coin amount overlaps its reward icon")
					check(face.get_node("TournamentRowRewardAmount").text == "x%d" % int(page._snapshot.rewards[rank - 1]), "Coin row displays its configured reward")
				var expected: Dictionary = page._snapshot.rows[rank - 1]
				if expected.mine:
					expected = GameState.get_player_profile()
				check(avatar.get_meta("character_id") == expected.character_id and avatar.get_meta("frame_id") == expected.frame_id, "Prize-row avatar keeps its saved profile")
			var face: Panel = page.rows.get_child(0).get_node("CardFace")
			var own_face: Panel = page.own_row.get_node("CardFace")
			check(face.size == Vector2(SCREEN.CARD_WIDTH, 68) and face.get_theme_stylebox("panel").bg_color == SCREEN.PALETTE.PRESS_HIGHLIGHT, "Tournament uses global row geometry and ordinary face: size=%s color=%s mine=%s" % [face.size, face.get_theme_stylebox("panel").bg_color, page._snapshot.rows[0].mine])
			check(own_face.get_theme_stylebox("panel").bg_color == SCREEN.PALETTE.BUTTON_SELECTED_ACCENT, "Tournament highlights own row with the global accent")
			var avatar: Button = own_face.get_node("PlayerAvatar")
			var profile: Dictionary = GameState.get_player_profile()
			check(avatar.get_meta("character_id") == profile.character_id and avatar.get_meta("frame_id") == profile.frame_id, "Own tournament avatar uses the selected profile")
			check(face.get_node("PlayerScore").size == view.pinned.get_node("CardFace/PlayerScore").size, "Both lists use the same score plate")
			var shared_portrait: AtlasTexture = view._portraits.AVATAR.portrait(profile.character_id)
			check(page.portraits == view._portraits and avatar.get_node("AvatarTexture").texture == shared_portrait, "Tournament reuses the global portrait textures")
			var frozen_appearances_match := true
			for index in range(3, page._snapshot.rows.size()):
				var entry: Dictionary = page._snapshot.rows[index]
				if !bool(entry.mine):
					var rival_avatar: Button = page.rows.get_child(index).get_node("CardFace/PlayerAvatar")
					frozen_appearances_match = frozen_appearances_match and rival_avatar.get_meta("character_id") == entry.character_id and rival_avatar.get_meta("frame_id") == entry.frame_id
			check(frozen_appearances_match, "Tournament rows render the saved real or synthetic appearance")
			check(face.get_global_rect().position.x >= 0 and face.get_global_rect().end.x <= get_viewport().get_visible_rect().size.x, "Tournament card fits narrow and tall screens")
			var capture_dir := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
			if !capture_dir.is_empty() and DisplayServer.get_name() != "headless":
				# Let the first-visit name confirmation clear the Global tab caption.
				if is_instance_valid(main._portrait_ad_toast) and main._portrait_ad_toast.visible:
					await get_tree().create_timer(3.0).timeout
				page.scroll.scroll_vertical = 0
				await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var path := capture_dir.path_join("tournament_%dx%d_%s.png" % [dimensions.x, dimensions.y, language])
				check(get_viewport().get_texture().get_image().save_png(path) == OK, "Save GPU tournament preview")
	get_window().min_size = previous_size
	get_window().size = previous_size
	Database.interface_language = previous_language
	TranslationServer.set_locale(previous_language)
	await settle()

func run() -> void:
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	GameState.guided_onboarding_completed = true
	GameState.tournament_time_source = func(): return now
	GameState.tournament_state = {}
	GameState.single_player = {}
	var main := TestUI.new()
	add_child(main)
	await settle()
	main._show_leaderboard_screen()
	await settle()
	var view: Control = main._portrait_leaderboard
	check(!view._weekly.disabled and view._weekly.get_meta("tab_title") in ["Турнир", "Tournament"], "Inactive weekly tab replaced by available tournament")
	view._weekly.pressed.emit()
	await settle()
	var page: Control = view._tournament
	check(page.visible and !view.scroll.visible and !view._status.visible and !view._retry.visible, "Tournament tab replaces all global content")
	check(GameState.tournament_state.is_empty() and !page.scroll.visible and page.play_button == null, "Viewing an empty tab never starts a tournament or builds a preview")
	check(page.rows.get_child_count() == 0 and page.find_child("TournamentAction", true, false) == null, "Empty standings contain no placeholder avatars or legacy start button")
	var unlock_level: int = GameState.GAME_DESIGN.get_int("tournament.unlock_completed_levels")
	GameState._single_player_bucket("ru")["theme_unlock_completed_levels"] = unlock_level
	GameState._single_player_bucket(Database.current_language)["unlocked_level"] = unlock_level
	main.show_menu()
	main.show_tournament()
	check(GameState.get_tournament_snapshot().phase == "active", "Home starts a durable tournament before the standings open")
	main.content.get_node("TournamentStartPrompt")._play()
	await get_tree().create_timer(1.0).timeout
	await settle()
	view = main._portrait_leaderboard
	var editor: Node = view.get_node_or_null("ProfileEditorPopup")
	check(is_instance_valid(editor) and editor.rename_only, "First tournament opens the nickname editor")
	if is_instance_valid(editor):
		editor._save_name_button.pressed.emit()
		await settle()
	page = view._tournament
	check(page.visible and page.scroll.visible, "Home opens existing active standings with real participants")
	check(page._snapshot.phase == "active" and page.find_child("TournamentAction", true, false) == null, "Active standings have no tournament action")
	var own_avatar: Button = page.own_row.find_child("PlayerAvatar", true, false)
	check(own_avatar.get_meta("character_id") == GameState.get_player_profile().character_id and own_avatar.get_meta("frame_id") == GameState.player_frame_id, "Player's first-place avatar uses the selected profile")
	check(page.rows.get_child_count() == page._snapshot.rows.size(), "All ranks belong to the same scroll list")
	check(page.rows.find_children("PlayerRankDirection", "", true, false).is_empty(), "First tournament visit has no previous ranks")
	var initial_rank := int(page._snapshot.rank)
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	var attempt_stars := GameSession.get_remaining_attempts()
	main._grant_remaining_attempt_star_reward({}, true)
	check(int(GameState.tournament_state.player_stars) == attempt_stars, "Actual single-player remaining-attempt reward scores")
	main.single_player_active_level_index = unlock_level
	main.single_player_active_word_slot = 0
	var result: Dictionary = main._single_player_mark_current_word_finished({}, true, true, true)
	check(result.get("single_player_stage_reward_currency") == GameState.STAGE_REWARD_COINS, "Normal level result offers a coin prize")
	check(int(GameState.tournament_state.player_stars) == attempt_stars, "A coin prize does not score tournament stars")
	main._single_player_mark_current_word_finished({}, true, true, true)
	check(int(GameState.tournament_state.player_stars) == attempt_stars, "Duplicate actual word result cannot add tournament stars")
	GameState.clear_active_single_player_session(false)
	main.single_player_active_level_index = -1
	main.single_player_active_word_slot = -1
	var id := str(GameState.tournament_state.id)
	view._failed()
	view.set_snapshot({"top": [{"player_id": "1", "rank": 1, "stars": 100}], "me": {"player_id": "1", "rank": 1, "stars": 100}})
	await settle()
	check(!view.scroll.visible and !view.pinned.visible and !view._status.visible, "Late global responses never overlap tournament")
	var elapsed: int = GameState.TOURNAMENT_MODEL.duration_seconds(GameState.GAME_DESIGN.get_value("tournament"), OS.is_debug_build()) / 2
	for index in range(9):
		GameState.tournament_state.opponents[index].events = [{"at": elapsed, "stars": 20 + index}]
	GameState.tournament_state.opponents[0].merge({"nickname":"PublicSnapshot", "profile_id":"player:501", "character_id":2, "frame_id":5, "is_real":true}, true)
	# Keep the progress inspection inside the configured tournament duration.
	var first_slot: int = page.rows.get_child(0).get_instance_id()
	var first_portrait: int = page.rows.get_child(0).get_node("CardFace/PlayerAvatar").get_instance_id()
	now += elapsed
	page.refresh()
	await settle()
	check(int(page._snapshot.rank) > 3, "Independent opponent progression moves player out of podium")
	check(page.own_row.get_meta("rank_change") == initial_rank - int(page._snapshot.rank) and !page.own_row.get_node("CardFace/PlayerRankDirection").promoted, "Player drops from the initial rank with a down arrow")
	check(page.rows.get_child(0).get_node("CardFace/PlayerRankDirection").promoted, "New leader has an up arrow alongside the medal")
	check(page.rows.get_child(0).get_instance_id() == first_slot, "Rank slot survives a change of occupant")
	check(page.rows.get_child(0).get_node("CardFace/PlayerAvatar").get_instance_id() == first_portrait, "Rank slot reuses its portrait")
	await inspect_rows(main, view, page)
	check(page.find_child("TournamentPinnedPlayer", true, false) == null, "Tournament has no pinned player strip")
	check(is_equal_approx(page.own_row.modulate.a, 1), "Own row remains visible in the regular list")
	var first_row_position: Vector2 = page.rows.get_child(0).get_global_rect().position
	page.scroll.scroll_vertical = 100000
	await settle()
	check(page.scroll.scroll_vertical > 0, "Tournament list scrolls when its rows exceed the viewport")
	check(!page.rows.get_child(0).get_global_rect().position.is_equal_approx(first_row_position), "Prize ranks scroll together with all other players")
	check(is_equal_approx(page.own_row.modulate.a, 1), "Scrolling keeps own row visible")
	var saved_scroll: int = page.scroll.scroll_vertical
	page.refresh()
	await settle()
	check(page.scroll.scroll_vertical == saved_scroll, "Timer refresh preserves scroll position")
	view._players.pressed.emit()
	await settle()
	check(!page.play_button.is_visible_in_tree(), "Global standings hide the tournament play button")
	check(page.play_button._attention_bounce_tween == null and page.play_button.visual_scale == Vector2.ONE, "Hidden Play stops bouncing and resets scale")
	check(page.countdown.is_visible_in_tree() and is_equal_approx(view.scroll.position.y, page.position.y + page.scroll.position.y), "Countdown remains visible on Global and both scroll masks share the same top gap")
	var frozen_rows: Dictionary = page._snapshot
	var countdown_before: String = page.countdown.digits.text
	now += 1
	await get_tree().create_timer(1.1).timeout
	check(is_same(frozen_rows, page._snapshot), "Hidden standings only tick the clock")
	check(page.countdown.is_visible_in_tree() and page.countdown.digits.text != countdown_before, "Countdown continues ticking while Tournament body is hidden")
	check(!page.visible and view._status.visible and view._retry.visible and !view.scroll.visible, "Global tab remains available and reports its offline read instead of showing cached rows")
	view._weekly.pressed.emit()
	await settle()
	check(GameState.tournament_state.id == id, "Tab switching never regenerates tournament")
	check(page.play_button._attention_bounce_tween != null, "Returning to the tournament restarts the attention loop")
	check(page.own_row.get_meta("rank_change") < 0, "Timer and tab switch preserve the visit baseline")
	var revisit := SCREEN.TOURNAMENT_PAGE.new()
	revisit.score_formatter = page.score_formatter
	add_child(revisit)
	check(revisit.own_row.get_meta("rank_change") == 0, "Reopening compares against the latest displayed ranks")
	GameState.record_tournament_stars(1000)
	check(revisit.own_row.get_node("CardFace/PlayerRankDirection").promoted, "Overtaking rivals promotes the player on the next visit")
	check(page.own_row.get_meta("rank_change") == initial_rank - 1, "Original visit still compares against its own initial rank")
	var winning_score: int = GameState.tournament_state.player_stars
	GameState.tournament_state.player_stars = attempt_stars
	revisit.refresh()
	check(!revisit.own_row.has_node("CardFace/PlayerRankDirection"), "Returning to the original place removes the arrow")
	GameState.tournament_state.player_stars = winning_score
	revisit.dispose()
	revisit.free()
	now = int(GameState.tournament_state.ends_at)
	page.refresh()
	check(!page.play_button.visible, "Finished standings hide Play")
	check(page.play_button._attention_bounce_tween == null, "Expiry stops the attention loop")
	check(page._snapshot.phase == "finished" and page.find_child("TournamentAction", true, false) == null, "Deadline freezes the standings without exposing a claim button")
	check(int(page._snapshot.reward) == 500, "Winner retains the configured prize until Home handles the claim")
	var coins_before := GameState.get_soft_currency()
	view._check_tournament_expiry()
	await settle()
	var finish: Node = main.content.get_node("TournamentFinishPrompt")
	check(is_instance_valid(finish.popup) and GameState.get_soft_currency() == coins_before, "Expiry opens the Home reward popup without granting coins")
	finish._claim()
	await settle()
	check(GameState.get_tournament_snapshot().phase == "claimed" and GameState.get_soft_currency() == coins_before + 500, "Claim persists tournament coins before presentation")
	check(GameState.tournament_state.id == id, "Claim never auto-starts next tournament")
	await inspect_reward(main, 1, 500)
	# Exercise all podium destinations using the same frozen tournament schedule.
	for rank in [2, 3]:
		Database.interface_language = "en" if rank == 2 else "ru"
		TranslationServer.set_locale(Database.interface_language)
		get_window().min_size = Vector2i(690, 1536) if rank == 2 else Vector2i(1080, 1920)
		get_window().size = get_window().min_size
		await settle()
		GameState.tournament_state.claimed = false
		now = int(GameState.tournament_state.ends_at)
		GameState.tournament_state.last_seen = now
		GameState.tournament_state.finished = true
		GameState.tournament_state.player_stars = 100
		for index in range(9):
			GameState.tournament_state.opponents[index].events = [{"at": 1, "stars": 200 if index < rank - 1 else 0}]
		GameState.tournament_state.final_rows = MODEL.standings(GameState.tournament_state, now)
		var current_page: Control = main._portrait_leaderboard._tournament
		current_page.refresh()
		var amount := int(current_page._snapshot.reward)
		check(int(current_page._snapshot.rank) == rank and amount == int(GameState.GAME_DESIGN.get_array("tournament.rewards_coins")[rank - 1]), "Podium award matches the configured balance")
		var before := GameState.get_soft_currency()
		main._portrait_leaderboard._check_tournament_expiry()
		await settle()
		main.content.get_node("TournamentFinishPrompt")._claim()
		await settle()
		check(GameState.get_soft_currency() == before + amount, "Other podium places receive configured coins")
		await inspect_reward(main, rank, amount)
	# Closing during gift pressure/flash must cancel its callbacks safely.
	var before_close := GameState.get_soft_currency()
	main._show_tournament_reward({"rank": 1, "amount": 500})
	var interrupted: Node = main._portrait_tournament_reward
	check(interrupted.action == null, "An instant claim can start without a prepared button")
	await get_tree().create_timer(0.4).timeout
	check(is_instance_valid(interrupted.action) and interrupted.action.button_disabled,
		"Flight prepares a disabled Continue button when the popup had no time to do so")
	main._show_leaderboard_screen(true)
	check(interrupted._stopped, "Leaving during gift opening immediately stops its presentation")
	await get_tree().create_timer(1.5).timeout
	check(GameState.get_soft_currency() == before_close, "Interrupted gift animation never changes the persisted balance")
	get_window().min_size = Vector2i(960, 1600)
	get_window().size = Vector2i(960, 1600)
	await settle()
	view = main._portrait_leaderboard
	page = view._tournament
	# Inspect both localizations using the existing CSV translations.
	for language: String in MATRIX.languages():
		Database.interface_language = language
		TranslationServer.set_locale(language)
		page.refresh()
		check(page.countdown.digits.text.count(":") == 2 and page.find_child("TournamentAction", true, false) == null, "Localized active standings have a timer without a next-tournament action")
	main.show_menu()
	check(!page._live and view._expiry_timer.is_stopped(), "Close stops tournament timer immediately")
	check(!GameState.tournament_changed.is_connected(page.refresh), "Close removes tournament subscription")
	await settle()
	await inspect_play(main)
	main.queue_free()
	await settle()
	GameState.tournament_time_source = Callable()
	print("TOURNAMENT_UI checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func inspect_play(main: Node) -> void:
	GameState.clear_active_single_player_session(false)
	GameState.clear_pending_single_player_reward(false)
	var bucket: Dictionary = GameState._single_player_bucket(Database.current_language)
	for level in [15, 20]:
		bucket.unlocked_level = level
		main._show_leaderboard_screen(true)
		var accent: Color = main.UI_PALETTE.SUCCESS if level == 15 else main.UI_PALETTE.CHALLENGE_NORMAL
		check(main._portrait_leaderboard._tournament.play_button.normal_tint == accent, "Tournament uses the level accent for %d" % level)
	const LEVEL := 12
	bucket.unlocked_level = LEVEL
	GameState.reset_single_level_attempt(Database.current_language, LEVEL)
	main._invalidate_single_player_level_cache()
	main._show_leaderboard_screen(true)
	await settle()
	var play: Control = main._portrait_leaderboard._tournament.play_button
	check(play.button_text == tr("PLAY_GAME").to_upper() and play.normal_tint == play.ORANGE_NORMAL_TINT, "Ordinary level offers orange Play")
	play.pressed.emit()
	await settle()
	check(is_instance_valid(main.single_player_popup_stage_content) and main.single_player_popup_level_index == LEVEL, "Play opens theme selection over standings")
	main._remove_single_player_theme_popup()
	await settle()
	check(play.is_visible_in_tree(), "Closing theme selection preserves the tournament")
	play.pressed.emit()
	await settle()
	main._select_single_player_popup_theme(LEVEL, main._single_player_level_theme_options(LEVEL)[0])
	main._start_single_player_popup_level(LEVEL)
	await settle()
	check(GameSession.is_active and main.game_screen_visible, "Tournament picker starts a round")
	var round_id := GameSession.round_id
	main._show_leaderboard_screen(true)
	await settle()
	play = main._portrait_leaderboard._tournament.play_button
	for language: String in MATRIX.languages():
		Database.interface_language = language
		TranslationServer.set_locale(language)
		main._portrait_leaderboard._tournament.refresh()
		check(play.button_text == tr("COMMON_CONTINUE").to_upper(), "Saved round offers localized Continue")
	play.pressed.emit()
	await settle()
	check(main.game_screen_visible and GameSession.is_active and GameSession.round_id == round_id, "Continue restores the same round")

func inspect_reward(main: Node, rank: int, amount: int) -> void:
	var reward: Node = main._portrait_tournament_reward
	check(is_instance_valid(reward) and reward._gift == (rank == 1), "Claim opens the corresponding campaign reward presentation")
	var before := GameState.get_soft_currency()
	check(!GameState.claim_tournament_reward().ok, "Duplicate claim during presentation is rejected")
	var deadline: int = Time.get_ticks_msec() + 5000
	while (reward.action == null or reward.action.button_disabled) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check(reward.action != null and !reward.action.button_disabled, "Continue appears after the tournament coin collection")
	check(reward.prize_amount.text == "x%d" % amount, "Gift and coin screens display the credited tournament amount")
	var visible_prize: Control = reward._gift_payouts[0] if rank == 1 else reward.prize
	check(visible_prize.is_visible_in_tree() and is_equal_approx(float(main.COMPOSITED_FADE.get_opacity(visible_prize)), 1.0), "Tournament prize finishes at full opacity")
	check(visible_prize.find_child("RewardCoinSparkleLayer", true, false) != null, "The visible tournament prize gets its glints automatically")
	check(is_equal_approx(float(main.COMPOSITED_FADE.wrap(reward.prize_amount).get("opacity")), 1.0), "Gift and coin amounts finish their composite reveal")
	var title: Control = main.content.find_child("TournamentRewardTitle", true, false)
	var heading: Control = title
	if DisplayServer.get_name() != "headless":
		heading = main.content.find_child("TournamentRewardTitleSnapshot", true, false)
	check(is_instance_valid(title) and is_instance_valid(heading) and heading.is_visible_in_tree()
		and title.get_global_rect().position.y >= 0, "Each prize screen retains its navigation title")
	if rank == 1:
		check(reward.prize.get_meta("reward_chest_open_visual").visible, "First-place gift opens using the campaign chest")
		check(!reward.prize.has_node("RewardCoinSparkleLayer"), "The tournament chest does not glint")
	var capture_dir := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !capture_dir.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		check(get_viewport().get_texture().get_image().save_png(capture_dir.path_join("tournament_reward_%d.png" % rank)) == OK, "Save GPU reward preview")
	reward._request_continue()
	check(reward._stopped, "Navigation stops the outgoing reward immediately")
	reward._request_continue()
	await settle()
	check(!get_tree().get_nodes_in_group(main.TOURNAMENT_START_POPUP.GROUP).is_empty(), "Continue opens the new-tournament introduction")
	check(GameState.get_soft_currency() == before and GameState.get_tournament_snapshot().phase == "active", "Animation and repeated Continue cannot grant coins; the next tournament is active")
	main.content.get_node("TournamentStartPrompt")._go()
	await settle()
	main._show_leaderboard_screen(true)
	await settle()
