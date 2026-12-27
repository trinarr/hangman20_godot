extends Node
class TestUI extends "res://scripts/main_portrait.gd":
	func _ready() -> void:
		_build_root()
		_clear()
	func _portrait_ads_enabled() -> bool:
		return false
var checks := 0
var failures := 0
var now := 1800000000
func check(value: bool, message: String) -> void:
	checks += 1
	if !value:
		failures += 1
		push_error(message)
func settle() -> void:
	for _i in range(6):
		await get_tree().process_frame
func clock_text(seconds: int) -> String:
	return "%02d:%02d:%02d" % [seconds / 3600, (seconds / 60) % 60, seconds % 60]
func _process(_delta: float) -> void:
	if OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)
	if DisplayServer.get_name() == "headless":
		RenderingServer.frame_post_draw.emit()
func _ready() -> void:
	run.call_deferred()
func capture_rank(stage: String) -> void:
	var directory := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !directory.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		check(get_viewport().get_texture().get_image().save_png(directory.path_join("trophy_" + stage + ".png")) == OK, "Save rank preview")

func run() -> void:
	var unlock_count: int = GameState.GAME_DESIGN.get_int("tournament.unlock_completed_levels")
	var unlock_level := unlock_count - 1
	GameState.tournament_time_source = func(): return now
	GameState.single_player = {}
	GameState.tournament_state = {}
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	var main := TestUI.new()
	add_child(main)
	main.show_menu()
	await settle()
	main._home_logo_reveal.freeze_entrance()
	main._sync_home_button_entrance(1.0, 1.0, main._home_start_buttons)
	main._finish_home_button_entrance(main._home_start_buttons)
	var button: Control = main.content.find_child("HomeTournamentButton", true, false)
	check(button != null and button.visible, "Home includes tournament shortcut")
	check(button.stage_rect.position.x < 120 and button.stage_rect.position.y < 142.8, "Shortcut sits left above logo")
	check(button in main._home_start_buttons, "Shortcut participates in Home entrance/departure")
	check(button.caption.text in ["УРОВЕНЬ %d" % unlock_level, "LEVEL %d" % unlock_level], "Locked shortcut shows unlock level")
	check(button.find_child("TrophyCircle", true, false) == null and button._lock.visible, "Locked trophy shows lock without circle backing")
	var trophy: TextureRect = button.find_child("TrophyIcon", true, false)
	check(trophy.size == Vector2(72, 72) and trophy.position == Vector2(14, 14), "Trophy retains enlarged size and is raised by five units")
	check(button._lock.size.is_equal_approx(Vector2(34.32, 40.56)) and is_equal_approx(button._lock.position.y, trophy.position.y - 10) and is_equal_approx(button._lock.get_rect().end.x, trophy.get_rect().end.x + 3), "Enlarged lock is ten units above and three units right of trophy corner")
	check(button._lock_shadows.size() == 1 and button._lock_shadows[0].visible, "Locked trophy has shader shadows")
	check(!button._rank.visible, "Locked shortcut hides player rank")
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = Vector2(50, 45)
	button._gui_input(down)
	await get_tree().create_timer(0.07).timeout
	check(button.visual_scale.x < 1.0 and button.size.is_equal_approx(Vector2(115, 124.2)), "Standard press animation shrinks visuals without shrinking hit area")
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = down.position
	button._gui_input(up)
	await get_tree().create_timer(0.18).timeout
	check(is_equal_approx(button.visual_scale.x, 1.0), "Release restores button scale")
	check(!is_instance_valid(main._portrait_leaderboard) and !is_instance_valid(main._home_transition), "Locked tap never opens leaderboard or starts transition")
	check(is_instance_valid(main._portrait_ad_toast) and main._portrait_ad_toast.visible and main._portrait_ad_toast._message_label.text.contains(str(unlock_level)), "Locked tap shows standard toast with configured unlock level")
	check(main._portrait_ad_toast.get_global_rect().position.y >= 0.0 and main._portrait_ad_toast.get_global_rect().end.y < get_viewport().get_visible_rect().size.y * 0.2, "Locked tournament uses the shared top system toast")
	var toast_label: Label = main._portrait_ad_toast._message_label
	check(toast_label.get_theme_font("font").get_string_size(toast_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, toast_label.get_theme_font_size("font_size")).x <= toast_label.size.x + 1, "Unlock toast fits without clipping required level")
	for language: String in ["ru", "en"]:
		Database.interface_language = language
		TranslationServer.set_locale(language)
		button.refresh()
		check(button.caption.text == ("УРОВЕНЬ %d" if language == "ru" else "LEVEL %d") % unlock_level, "Unlock level localized")
	GameState._single_player_bucket("ru")["theme_unlock_completed_levels"] = unlock_count
	main._portrait_ad_toast.hide_message()
	# Direct standings access requires a completed introduction.
	GameState.tournament_intro_completed = true
	check(GameState.start_tournament(), "Unlocked user can explicitly join")
	check(!button._lock.visible and !button._lock_shadows[0].visible, "Unlock hides lock and its shadow together")
	var duration: int = GameState.TOURNAMENT_MODEL.duration_seconds(GameState.GAME_DESIGN.get_value("tournament"), OS.is_debug_build())
	check(button.caption.text == clock_text(duration), "Active tournament updates shortcut using configured duration")
	var rank: Control = button._rank
	check(rank.visible and rank._digits.text == ("3" if OS.is_debug_build() else "1") and !rank._arrow.visible, "Active tournament immediately shows current player rank without movement")
	check(rank.position.is_equal_approx(button.LOCK_RECT.get_center() + Vector2(0, 5)), "Rank sits five units below locked icon center")
	check(rank._prefix.text == "#" and rank._digits.has_node("DisplayTextShaderEffect"), "Rank uses shared display style")
	var elapsed := maxi(1, duration / 2)
	if OS.is_debug_build():
		now += elapsed
	else:
		for opponent: Dictionary in GameState.tournament_state.opponents:
			opponent.events = [{"at": 0, "stars": 10}]
	button._timer.timeout.emit()
	var motion: Tween = rank._motion
	motion.pause()
	motion.custom_step(0.125)
	check(rank._digits.position.y < 0 and rank._outgoing.position.y > 0, "Demotion rolls down")
	await capture_rank("roll")
	motion.custom_step(0.27)
	check(rank._block.scale.x > 1.0 and rank._fade.opacity < 1.0 and rank._arrow.visible, "Arrow enters as the number settles")
	motion.play()
	await motion.finished
	check(rank._digits.text == "10" and rank._arrow.position.y < 0 and !rank._arrow.promoted, "Two-digit rank has red arrow above")
	await capture_rank("down")
	GameState.record_tournament_stars(50)
	motion = rank._motion
	motion.pause()
	motion.custom_step(0.05)
	check(rank._fade.opacity < 1.0 and rank._digits.text == "10", "Old arrow fades before rolling")
	motion.custom_step(0.18)
	check(rank._digits.position.y > 0 and rank._outgoing.position.y < 0, "Promotion rolls up")
	button.refresh()
	check(rank._motion == motion, "Repeated snapshot preserves animation")
	motion.play()
	await motion.finished
	check(rank._digits.text == "1" and rank._arrow.promoted and rank._arrow.position.y > 0 and rank._block.scale == Vector2.ONE, "Promotion settles with green arrow below")
	await capture_rank("up")
	await get_tree().process_frame
	now = int(GameState.tournament_state.started_at) + elapsed
	button.refresh()
	check(button.caption.text == clock_text(duration - elapsed), "Shortcut timer uses saved tournament deadline")
	button._timer.timeout.emit()
	check(button.caption.text == clock_text(duration - elapsed), "Visible shortcut updates on timer tick")
	button.pressed.emit()
	check(is_instance_valid(main._home_transition), "Unlocked tap starts existing whole-page transition")
	await get_tree().create_timer(0.4).timeout
	await settle()
	check(is_instance_valid(main._portrait_leaderboard) and main._portrait_leaderboard._tournament_selected, "Shortcut opens tournament directly")
	var view: Control = main._portrait_leaderboard
	check(view._weekly.position.x < view._players.position.x, "Tournament tab comes first")
	check(view._tournament.visible and !view.scroll.visible, "Global content stays hidden on direct tournament entry")
	check(view._tournament.own_row.get_meta("rank") == 1, "Standings confirm the promotion displayed on Home")
	main._show_leaderboard_screen()
	await settle()
	check(!main._portrait_leaderboard._tournament_selected, "Existing ranking entry preserves Global destination")
	now = int(GameState.tournament_state.ends_at)
	GameState.tournament_state.player_stars = 0
	main.show_menu()
	await settle()
	var restored: Control = main.content.find_child("HomeTournamentButton", true, false)
	check(restored != null and restored.caption.text == "TOURNAMENT", "Returning Home rebuilds correct shortcut state")
	check(!restored._rank.visible, "Expired tournament hides player rank")
	await check_wrapped_status_toasts(main)
	var callbacks_before := GameState.tournament_changed.get_connections().size()
	main.queue_free()
	await settle()
	check(GameState.tournament_changed.get_connections().size() < callbacks_before, "Leaving Home disconnects shortcut signals")
	GameState.tournament_time_source = Callable()
	print("HOME_TOURNAMENT checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func check_wrapped_status_toasts(main: Node) -> void:
	var original_size: Vector2i = get_window().size
	get_window().min_size = Vector2i.ONE
	for dimensions: Vector2i in [Vector2i(960, 1600), Vector2i(690, 1536)]:
		get_window().size = dimensions
		await settle()
		for language: String in ["ru", "en"]:
			var message: String = "Не удалось сохранить выбор. Попробуйте ещё раз." if language == "ru" else "Couldn't save your choice. Please try again"
			main._show_portrait_status_toast(message)
			await get_tree().create_timer(0.2).timeout
			var toast: Control = main._portrait_ad_toast
			var label: Label = toast._message_label
			var bounds: Rect2 = toast.get_global_rect()
			var margin: float = main.PORTRAIT_STAGE_LAYOUT.fit_scale(get_viewport().get_visible_rect().size) * toast.TOAST_SCREEN_EDGE_MARGIN
			check(label.get_theme_font_size("font_size") == 20 and label.scale == Vector2.ONE, "Game toasts keep their font size and proportions")
			check(label.get_line_count() > 1 and label.get_visible_line_count() == label.get_line_count(), "Game toasts show all wrapped lines")
			check(bounds.position.x >= margin - 0.1 and bounds.end.x <= get_viewport().get_visible_rect().size.x - margin + 0.1 and bounds.position.y >= 0.0, "Game toasts retain screen margins")
			var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
			if !directory.is_empty():
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(directory.path_join("toast_game_%s_%d.png" % [language, dimensions.x]))
			main._show_portrait_status_toast("OK", true)
			check(is_equal_approx(toast.size.y, toast.TOAST_HEIGHT), "Short game toasts restore the normal height")
			toast.hide_message()
	get_window().size = original_size
	await settle()
