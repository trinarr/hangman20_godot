extends Node
class PackageInfoMock extends RefCounted:
	var build_number: Variant = 4
	func getClass() -> Object:
		return self
	func getField(field_name: String) -> Object:
		return self if field_name == "versionCode" else null
	func getInt(instance: Object) -> Variant:
		return instance.build_number

class TestUI extends "res://scripts/main_portrait.gd":
	var coin_store_enabled := false
	var captured_texture: ImageTexture
	var captured_live_page: bool = false
	func _capture_tabbed_page_texture() -> Texture2D:
		# Dummy headless rendering cannot read GPU pixels. Supply a known frame
		# at the same capture boundary; device/render tests use the real method.
		captured_live_page = is_instance_valid(_portrait_profile) or is_instance_valid(_portrait_leaderboard)
		var frame := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		frame.set_pixel(0, 0, Color.RED)
		frame.set_pixel(1, 0, Color.GREEN)
		frame.set_pixel(0, 1, Color.BLUE)
		frame.set_pixel(1, 1, Color.WHITE)
		captured_texture = ImageTexture.create_from_image(frame)
		return captured_texture
	func _ready() -> void:
		_build_root()
		_clear()
		GameState.soft_currency_changed.connect(_on_soft_currency_changed)
	func _portrait_ads_enabled() -> bool:
		return coin_store_enabled

class KeyboardEditor extends "res://scripts/ui/profile_editor_popup.gd":
	var keyboard_height_override := 0
	var ime_active_override := false
	func _keyboard_height() -> int:
		return keyboard_height_override
	func _nickname_has_ime_text() -> bool:
		return ime_active_override

class ProfileSyncMock extends Node:
	signal answered(success: bool)
	var calls := 0
	var pending := false
	func has_pending_profile_sync() -> bool:
		return pending
	func sync_profile_and_wait() -> bool:
		calls += 1
		pending = true
		var success: bool = await answered
		pending = !success
		return success

var checks := 0
var failures := 0
var main: TestUI

func check(value: bool, message: String) -> void:
	checks += 1
	if !value:
		failures += 1
		push_error(message)

func tap_at(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	get_viewport().push_input(motion, true)
	await get_tree().process_frame
	for down: bool in [true, false]:
		var pointer := InputEventMouseButton.new()
		pointer.position = point
		pointer.global_position = point
		pointer.button_index = MOUSE_BUTTON_LEFT
		pointer.pressed = down
		get_viewport().push_input(pointer, true)
		await get_tree().process_frame

func press_rename_key(code: Key, character := 0) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.unicode = character
		event.pressed = pressed
		get_viewport().push_input(event, true)
	await get_tree().process_frame

func finish_animation(tween: Tween) -> void:
	if tween != null and tween.is_valid():
		tween.pause()
		tween.custom_step(1.0)
	await settle()

func settle() -> void:
	for _frame in range(6):
		await get_tree().process_frame

func capture_editor_offer(phase: String) -> void:
	var directory := OS.get_environment("HANGMAN_PROFILE_PREVIEW_DIR")
	if directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(directory.path_join("profile-%s-%s-%d.png" % [phase, Database.interface_language, get_window().size.x]))

func _process(_delta: float) -> void:
	if DisplayServer.get_name() != "headless" and OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)

func _ready() -> void:
	run.call_deferred()

func check_leaderboard_profile_return() -> void:
	var view: Control = main._portrait_leaderboard
	var transport = preload("res://tools/tests/leaderboard_transport_mock.gd").new()
	add_child(transport)
	transport._access_token = "test-access"
	var fixture = preload("res://tools/tests/leaderboard.gd").new()
	var service = preload("res://tools/tests/leaderboard_client_mock.gd").new()
	service.transport = transport
	service.language = Database.interface_language
	service.profile = GameState.get_player_profile()
	add_child(service)
	view.service.leaderboard_ready.disconnect(view._received)
	view.service.sync_failed.disconnect(view._failed)
	view.service = service
	service.leaderboard_ready.connect(view._received)
	service.sync_failed.connect(view._failed)
	transport.replies = [fixture.reply(80, true, Database.interface_language)]
	service.refresh(true, true)
	for _frame in range(200):
		await get_tree().process_frame
		if !service._busy and !transport._busy and transport.active_calls == 0:
			break
	check(!service._busy and !view._snapshot.is_empty(), "Profile-return fixture loads standings through the connected service")
	if view.is_processing():
		await view.window_ready
	service.use_game_profile = true
	var previous_tournament := GameState.tournament_state.duplicate(true)
	GameState.tournament_state = preload("res://scripts/core/tournament_model.gd").create(
		GameState._tournament_now(), Database.interface_language,
		GameState.GAME_DESIGN.get_value("tournament"), 12345, [], OS.is_debug_build())
	view._tournament.refresh()
	await settle()
	var previous_profile := GameState.get_player_profile()
	var previous_custom_name := GameState.player_name_is_custom
	for tournament in [false, true]:
		view._select_tab(tournament)
		await settle()
		view.scroll.scroll_vertical = 600
		view._tournament.scroll.scroll_vertical = 100
		await settle()
		var global_scroll: int = view.scroll.scroll_vertical
		var tournament_scroll: int = view._tournament.scroll.scroll_vertical
		var global_row: Control = view.own_row
		check(global_row == null or global_row in view._pool, "Scrolled list only retains nearby player cards")
		var tournament_row: Control = view._tournament.own_row
		var requests: int = transport.calls.size()
		# Opening can interrupt the short release tween after an actual card tap.
		var pressed_card: Control = tournament_row if tournament else view.pinned
		pressed_card.get_node("PlayerPress")._set_press_scale(true, false)
		view.profile_requested.emit()
		await settle()
		check(main._portrait_profile.selected_tab == "profile", "Own player card opens profile")
		check(is_instance_valid(view) and !view.visible and view.process_mode == Node.PROCESS_MODE_DISABLED, "Profile retains a hidden paused leaderboard")
		GameState.player_name = "Updated Player" if tournament else "Changed Player"
		GameState.settings[5] = 2
		GameState.player_frame_id = 3
		GameState.player_name_is_custom = true
		transport.replies = [{"status":503}]
		check(!(await service.sync_profile_and_wait()), "Profile upload reports a transport failure")
		check(!view._has_error and view.own_row == global_row and view.scroll.scroll_vertical == global_scroll, "Failed profile upload preserves the hidden standings and scroll")
		check(!transport.calls.back().payload.p_include_top, "Failed profile upload does not request standings")
		var acknowledgement: Dictionary = fixture.reply(80, false, Database.interface_language)
		acknowledgement.body.me.merge(GameState.get_player_profile(), true)
		transport.replies = [acknowledgement]
		check(await service.sync_profile_and_wait(), "Profile upload can be retried successfully")
		check(!transport.calls.back().payload.p_include_top and transport.calls.size() == requests + 2, "Successful profile retry uploads only the profile")
		main._close_profile_screen()
		await finish_animation(main._home_transition._tween)
		check(main._portrait_leaderboard == view and view._live and view.visible, "Profile back restores the same live leaderboard")
		check(view._tournament_selected == tournament, "Profile back preserves the selected leaderboard tab")
		check(view.scroll.scroll_vertical == global_scroll and view._tournament.scroll.scroll_vertical == tournament_scroll, "Profile back preserves both scroll positions including the hidden tab")
		check(view.own_row == global_row and view._tournament.own_row == tournament_row, "Profile changes preserve global and tournament row instances")
		check(transport.calls.size() == requests + 2, "Profile back makes no additional leaderboard request")
		check(!view._list_entrance.is_playing() and !view._tournament._list_entrance.is_playing(), "Profile back does not replay either leaderboard entrance")
		var restored_rows: Array = [view.pinned]
		if tournament:
			restored_rows.append(tournament_row)
		else:
			check(tournament_row == null and view._tournament.rows.get_child_count() == 0, "Global ranking leaves tournament rows unbuilt")
		if global_row == null:
			view.scroll.scroll_vertical = int(view._own_index * view.ROW_HEIGHT)
			await settle()
			restored_rows.append(view.own_row)
		else:
			restored_rows.append(global_row)
		for row: Control in restored_rows:
			check(row.get_node("PlayerPress").visual_scale.is_equal_approx(Vector2.ONE), "Profile back restores an interrupted card release")
			var face: Control = row.get_node("CardFace")
			check(face.get_node("PlayerName").text == GameState.player_name, "Profile back updates own nickname in every card")
			check(face.get_node("PlayerAvatar").get_meta("character_id") == 2 and face.get_node("PlayerAvatar").get_meta("frame_id") == 3, "Profile back updates own character and frame in every card")
		view.scroll.scroll_vertical = global_scroll
		await settle()
		var capture_dir := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
		if !capture_dir.is_empty() and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(capture_dir.path_join("profile_return_%s.png" % ("tournament" if tournament else "global")))
	GameState.player_name = str(previous_profile.nickname)
	GameState.settings[5] = int(previous_profile.character_id)
	GameState.player_frame_id = int(previous_profile.frame_id)
	GameState.player_name_is_custom = previous_custom_name
	GameState.tournament_state = previous_tournament
	# An unrelated destination must release the retained screen and its signals.
	view.profile_requested.emit()
	await settle()
	GameSession.start_round(WordData.new("TEST", 0.2, -1, -1))
	main.show_game_screen()
	await settle()
	check(!is_instance_valid(view) and !is_instance_valid(main._profile_leaderboard), "Unrelated navigation frees the retained leaderboard")
	main._show_leaderboard_screen(true)
	await finish_animation(main._tabbed_header_tween)
	service.queue_free()
	transport.queue_free()
	fixture.free()

func run() -> void:
	# TestUI bypasses the loading screen that creates the first player profile.
	GameState.ensure_initial_player_profile()
	var preview_size := OS.get_environment("HANGMAN_PROFILE_PREVIEW_SIZE").split("x")
	if preview_size.size() == 2:
		get_window().min_size = Vector2i(int(preview_size[0]), int(preview_size[1]))
		get_window().size = get_window().min_size
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	GameState.guided_onboarding_completed = false
	main = TestUI.new()
	add_child(main)
	if !OS.get_environment("HANGMAN_PROFILE_PREVIEW_LANGUAGE").is_empty():
		Database.interface_language = OS.get_environment("HANGMAN_PROFILE_PREVIEW_LANGUAGE")
		TranslationServer.set_locale(Database.interface_language)
	main.show_menu()
	await settle()
	var avatar: Button = main.content.find_child("HomeAvatarButton", true, false)
	check(avatar != null, "Home replaces settings entry with avatar")
	check(!avatar.visible, "Avatar remains hidden before the tutorial")
	var counter_center: float = (main._portrait_active_currency_counter_rect.position.x + main._portrait_active_star_counter_rect.end.x) * 0.5
	check(is_equal_approx(counter_center, main.PORTRAIT_STAGE_SIZE.x * 0.5), "Home counters are centered across the screen before tutorial")
	check(GameState.complete_single_player_guided_onboarding(), "Tutorial completion is saved")
	check(avatar.visible, "Completing tutorial reveals the existing Home avatar")
	var home_star_size: Vector2 = main._portrait_active_star_counter_rect.size
	counter_center = (main._portrait_active_currency_counter_rect.position.x + main._portrait_active_star_counter_rect.end.x) * 0.5
	check(is_equal_approx(counter_center, (main.PORTRAIT_HOME_AVATAR_RECT.end.x + main.PORTRAIT_STAGE_SIZE.x) * 0.5), "Home counters move beside the avatar immediately after tutorial")
	check(avatar.get_theme_stylebox("normal").bg_color == Color("#FFDA91") and avatar.frame_color == main.PORTRAIT_UI_PALETTE.BUTTON_BLUE, "Home avatar uses a blue frame and the cat background")
	check(avatar.get_theme_stylebox("pressed").bg_color == Color("#FFDA91"), "Home avatar keeps its background when pressed")
	check(avatar.size.is_equal_approx(main.PORTRAIT_HOME_AVATAR_RECT.size), "Shared appearance preserves the compact Home avatar bounds")
	avatar.button_down.emit()
	await avatar._press_tween.finished
	check(is_equal_approx(avatar.scale.x, 0.94) and avatar.pivot_offset == avatar.size * 0.5, "Avatar press shrinks around its center")
	avatar.button_up.emit()
	await avatar._press_tween.finished
	check(avatar.scale.is_equal_approx(Vector2.ONE), "Avatar release restores its scale")
	var has_gear := false
	for control in main._portrait_top_bar_content.find_children("*", "Control", true, false):
		if control.get_script() == main.STAGE_ROUND_BUTTON_SCRIPT and control.get("icon_texture") == main.PORTRAIT_MENU_SETTINGS_ICON:
			has_gear = true
	check(!has_gear, "Home top bar omits settings gear")
	# Exercise the actual tabbed fade, including an early click during Home entrance.
	var opening_home: Control = main.content
	var opening_logo: Control = main._home_logo_reveal
	var opening_progress: float = opening_logo.get("_reveal_progress")
	avatar.pressed.emit()
	var opening_transition: CanvasLayer = main._home_transition
	check(opening_transition.opening, "Profile uses a whole-page fade without paper departure")
	check(is_instance_valid(main._portrait_profile), "Profile is built immediately without waiting for paper")
	var opening_surface: SubViewportContainer = main.content.get_parent().get_parent()
	check(opening_surface.name == "OpeningTabbedPage" and is_zero_approx(opening_surface.modulate.a), "New page starts transparent above Home")
	check(main.content.get_parent() is SubViewport, "All page components render into one texture")
	check(main._tabbed_header_tween == null, "Opening has no independent header color tween")
	check(opening_surface.get("page_viewport").size == main.get_window().size, "Page rendering covers the physical viewport")
	check(opening_home.get_parent() == main.ui and is_equal_approx(opening_home.modulate.a, 1.0), "Home remains intact underneath the new page")
	main._open_tabbed_page(Callable(main, "_show_leaderboard_screen"))
	check(main._home_transition == opening_transition, "Repeated navigation cannot interrupt the opening fade")
	# Advance the fade deterministically; a slow frame can exceed its entire duration.
	opening_transition._tween.pause()
	opening_transition._tween.custom_step(0.12)
	await get_tree().process_frame
	check(opening_surface.modulate.a > 0.0 and opening_surface.modulate.a < 1.0, "New screen itself fades in")
	var home_frame: TextureRect = opening_transition.get("_home_frame")
	var home_layer: Control = opening_home
	if is_instance_valid(home_frame):
		check(!opening_home.visible and home_frame.texture is Texture2DRD, "GPU snapshot replaces the paused Home during opening")
		home_layer = home_frame
	check(home_layer.is_visible_in_tree() and is_equal_approx(home_layer.modulate.a, 1.0), "Home stays opaque until the new screen covers it")
	check(is_equal_approx(opening_logo.get("_reveal_progress"), opening_progress), "Opening freezes Home paper instead of folding it")
	check(!opening_logo.material.get_shader_parameter("reverse_departure"), "Opening does not enable reverse paper shader")
	await finish_animation(opening_transition._tween)
	check(is_instance_valid(main._portrait_profile), "Avatar opens profile screen")
	check(!is_instance_valid(opening_home), "Home is removed after the new page is fully visible")
	check(main.content.get_parent() == main.ui and !is_instance_valid(opening_surface), "Destination returns to native UI and releases the transition surface")
	check(main.content.find_child("PatternMotion", true, false) == null, "Profile paper has no theme pattern")
	var profile_background: Control = main.content.find_child("TabbedPageBackground", true, false)
	check(profile_background != null and profile_background.get("fill_color") == main.PORTRAIT_BLUE, "Profile body joins active blue tab")
	check(main._portrait_header_fill.get("fill_color").is_equal_approx(main.PORTRAIT_DARK_BLUE), "Opening darkens header")
	var profile: Control = main._portrait_profile
	check(profile.selected_tab == "profile", "Avatar opens Profile tab")
	check(!is_instance_valid(profile.settings_scroll), "Profile tab creates no settings content")
	check(is_instance_valid(profile.player_profile) and profile.player_profile.visible, "Profile builds the player information and statistics")
	var player_body: Control = profile.player_profile
	check(player_body._values.size() == 4 and !player_body._values.has("stars_earned"), "Stars appear only in the identity block")
	check(player_body.identity.get_parent() == player_body and !player_body.statistics_scroll.is_ancestor_of(player_body.identity), "Identity block stays outside statistics scroll")
	var stars: Control = player_body.identity.get_node("PlayerCurrentStars")
	var star_icon: TextureRect = stars.get_node("LeaderboardStarIcon")
	var plate: Panel = stars.get_node("CounterBackground")
	check(stars.size.is_equal_approx(home_star_size) and star_icon.get_rect().has_point(plate.position + Vector2(0, plate.size.y * 0.5)), "Profile star overlaps the left edge of a Home-sized counter")
	check(player_body.identity._nickname.get_theme_font("font") == player_body.FONTS.button_font(), "Nickname uses the bold button font")
	check(player_body.identity._nickname.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT and is_equal_approx(stars.position.x + star_icon.position.x, player_body.identity._nickname.position.x), "Visible star and nickname share a left edge")
	check(stars.value == main._soft_currency_balance_text(GameState.get_stars()), "Profile shows the wallet balance")
	var profile_avatar: Button = player_body.identity.get_node("ProfileAvatar")
	check(!profile_avatar.disabled and profile_avatar.pressed.is_connected(player_body._open_editor), "Profile avatar opens the draft editor")
	var badge_right: float = profile_avatar.position.x + profile_avatar.extra_hit_rect.end.x
	check(player_body.identity._nickname.position.x > badge_right and stars.position.x > badge_right, "Name and balance clear the avatar and edit badge")
	check(is_equal_approx(stars.position.y, player_body.identity._nickname.get_rect().end.y) and stars.get_rect().end.y <= player_body.identity.size.y, "Balance starts at the bottom of the nickname with no layout gap")
	GameState.stars_changed.emit(82)
	check(stars.value == "82", "Balance follows wallet changes")
	GameState.stars_changed.emit(GameState.get_stars())
	var saved_profile_name: String = GameState.player_name
	for sample: String in ["ТёплыйЧай1340", "Сизифович" + "Ш".repeat(10), "Ш".repeat(GameState.PLAYER_PROFILE.NAME_MAX_LENGTH), "Ш".repeat(24), "W".repeat(24), "Bob"]:
		GameState.player_name = sample
		player_body.refresh()
		await settle()
		var nickname: Label = player_body.identity._nickname
		var font := nickname.get_theme_font("font")
		var font_size := nickname.get_theme_font_size("font_size")
		check(nickname.text == sample and font.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= nickname.size.x, "Profile shows the complete wide nickname without ellipsis")
		check(nickname.get_rect().position.x >= 0 and nickname.get_rect().end.x <= player_body.identity.size.x, "Nickname stays within the identity block")
		if sample == "Ш".repeat(GameState.PLAYER_PROFILE.NAME_MAX_LENGTH):
			check(font_size >= 16, "A maximum-length wide nickname stays legible")
		if sample == "Bob" or sample == "ТёплыйЧай1340":
			check(font_size == 26, "Names that fit retain the original font size after a wide name")
		await capture_editor_offer("nickname-" + str(sample.length()) + "-" + str(sample.unicode_at(0)))
	GameState.player_name = saved_profile_name
	player_body.refresh()
	check(profile_avatar.size == Vector2(90, 90) and profile_avatar.frame_width == 6, "Profile avatar uses a 90-unit frame with a scaled border")
	var paper: TextureRect = player_body.identity.get_node("IdentityPaper")
	check(paper.get_global_rect().position.x <= 0 and paper.get_global_rect().end.x >= main.get_viewport_rect().size.x, "Profile paper reaches both screen edges")
	check(paper.size.y == player_body.identity.size.y and paper.mouse_filter == Control.MOUSE_FILTER_IGNORE and paper.material.get_shader_parameter("tear_progress") == 1.0, "Torn paper covers the identity without intercepting input")
	check(profile_avatar.extra_hit_rect.has_point(Vector2(profile_avatar.size.x, 0)), "Edit badge overlaps the top right corner")
	check(profile_avatar.outer_outline_width == profile_avatar.SMALL_OUTLINE_WIDTH and profile_avatar._outer_frame_style.border_color == profile_avatar.PALETTE.TEXT_DARK, "Large and compact avatars share the same thin outer blue outline")
	check(profile_avatar.has_node("ProfileAvatarEdit") and profile_avatar.get_theme_stylebox("normal").bg_color == Color("#FFDA91"), "Edit badge shares the avatar transform above the cat background")
	var statistics_list: Control = player_body.statistics_scroll.get_node("ProfileStatisticsList")
	check(statistics_list.get_child_count() == 4 and statistics_list.find_children("StatDivider", "ColorRect", true, false).size() == 3, "Four statistics share a panel with three separators")
	check(statistics_list.size.y == 276, "Statistics panel fits four rows without a blank fifth row")
	for id in range(1, 7):
		var tile := player_body.identity.AVATAR.portrait(id) as AtlasTexture
		if id == 1:
			check(tile.atlas == preload("res://assets/profile/default_avatar.res") and tile.region == Rect2(0, 0, 504, 504), "Default portrait uses calm tutorial cat")
		elif id == 6:
			check(tile.atlas == preload("res://assets/profile/cats.png") and tile.region == Rect2(4, 0, 504, 504), "Avatar 6 uses the pirate")
		else:
			check(tile.region.size == Vector2(504, 504), "Costumed cat portrait has a square atlas region")
	check(profile_avatar._image.texture == profile_avatar.avatar_texture, "Avatar shows its saved cat")
	profile_avatar.pressed.emit()
	profile_avatar.pressed.emit()
	var editor: CanvasLayer = player_body._editor
	check(!editor.close_button.visible and !editor._stage.open_bounce_complete, "Editor starts the standard popup entrance")
	await settle()
	await finish_animation(editor._stage._open_tween)
	check(editor._stage.open_bounce_complete and editor.close_button.visible, "Standard popup bounce reveals the close button")
	var shell: Control = editor._stage.get_child(0)
	check(shell.corner_radius == editor.popup_style.corner_radius and shell.fill_color == editor.PALETTE.UI_BLUE_DARK, "Editor uses the rounded blue popup shell")
	check(editor._form.get_node_or_null("RandomizeProfileDraft") == null and editor.save_button.stage_rect.get_center().x == editor.FORM_SIZE.x * 0.5, "Save is the only centered bottom action")
	check(editor._preview.has_node("IdentityPaper") and editor._form.get_parent() == editor._stage, "Only the draft identity has paper")
	check(editor._portraits.size() == 6 and editor._tabs.size() == 2 and editor._preview._stars == null, "Editor opens with six cats, two tabs and no balance")
	check(editor._tabs[1].get_node("TabCaption").text == ("Рамка" if Database.interface_language == "ru" else "Frame"), "Frame tab uses singular title")
	var draft_label: Label = editor._preview._nickname
	check(!editor._preview.has_node("ResultWordMarker") and draft_label.get_theme_color("font_color") == editor.PALETTE.TEXT_DARK, "Draft nickname uses dark text directly on paper")
	check(!draft_label.has_node("DisplayTextShaderEffect") and draft_label.get_theme_constant("outline_size") == 0 and draft_label.get_theme_color("font_shadow_color").a == 0, "Draft nickname has no outline or shadow")
	check(draft_label.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT, "Draft nickname aligns left")
	check(!editor._preview._avatar.has_node("ProfileAvatarEdit") and editor._preview._pencil.color_preset == editor.IDENTITY.ROUND_BUTTON.ColorPreset.BLUE and player_body.identity._pencil.color_preset == editor.IDENTITY.ROUND_BUTTON.ColorPreset.BLUE, "Blue edit badges are on the profile avatar and the draft nickname")
	var initial_check: Control = editor._swatches[editor._selected_color_index].get_node("SelectionCheck")
	check(initial_check.visible and initial_check.scale == Vector2.ONE and initial_check.modulate.a == 1.0, "Opening shows the selected check without an animation")
	check(is_equal_approx(editor.close_button.stage_rect.position.y - shell.stage_rect.end.y, editor.popup_style.close_gap), "Editor uses the standard close gap")
	var editor_preview_dir := OS.get_environment("HANGMAN_PROFILE_PREVIEW_DIR")
	check(editor.save_button.button_disabled and editor.save_button.disabled, "Opening an unchanged profile disables Save")
	check(editor.save_button.button_text == tr("PROFILE_SAVE").to_upper() and editor.save_button.color_preset == editor.LONG.ColorPreset.ORANGE, "Unchanged profile opens with the disabled Save caption")
	check(editor._rename_popup.popup_root.get_node_or_null("PopupCoinBalance") != null, "Editor reuses the popup top-bar coin counter")
	var editor_coin_visual: Control = editor._rename_popup.popup_root.get_node("PopupCoinBalance/CurrencyCounterVisual")
	check(is_equal_approx(editor_coin_visual.pivot_offset.x, get_viewport().get_visible_rect().size.x * 0.5), "Editor coin counter is centered in the actual viewport")
	editor.save_button.pressed.emit()
	check(!editor._closing, "Save cannot submit an unchanged profile")
	if !editor_preview_dir.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(editor_preview_dir.path_join("character-editor-%s-%d.png" % [Database.interface_language, get_window().size.x]))
	var frame_caption: Label = editor._tabs[1].get_node("TabCaption")
	editor._tabs[1].button_down.emit()
	check(frame_caption.scale == Vector2.ONE * 0.94 and editor._tabs[1].scale == Vector2.ONE and editor._portraits[0].visible, "Holding the inactive tab presses only its text")
	await capture_editor_offer("frame-pressed")
	editor._tabs[1].button_up.emit()
	check(frame_caption.scale == Vector2.ONE and editor._portraits[0].visible, "Cancelled press restores caption without switching tabs")
	check(editor.save_button.stage_rect.position.y == 433 and is_equal_approx(editor.save_button.stage_rect.size.x, main._portrait_popup_button_rect(Rect2(90, 0, 300, 56)).size.x), "Save stays at the bottom of the compact form")
	check(profile_avatar.visible and is_equal_approx(profile_avatar.modulate.a, 1.0), "Opening does not hide the original avatar")
	var automatic_base: String = GameState.player_name_base
	check(GameState.apply_server_player_id("123") and editor.nickname.get_line_edit().text == automatic_base + "123" and !editor._nickname_changed, "Automatic server suffix updates an untouched open editor")
	check(editor.save_button.button_disabled, "Automatic nickname synchronization leaves an unchanged draft disabled")
	var saved_identity: Dictionary = GameState.get_player_profile()
	for sample: String in ["Bob", "Ш".repeat(15), saved_identity.nickname]:
		editor._preview.preview(sample, saved_identity.character_id, saved_identity.frame_id)
		var text_width := draft_label.get_theme_font("font").get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, draft_label.get_theme_font_size("font_size")).x
		var pencil_rect: Rect2 = editor._preview._pencil.get_rect()
		var hit_rect: Rect2 = editor._preview._name_hit.get_rect()
		check(hit_rect.position == draft_label.position and is_equal_approx(hit_rect.end.x, pencil_rect.position.x), "Name hit area follows text up to the pencil")
		check(is_equal_approx(pencil_rect.position.x, draft_label.position.x + text_width + 10) and pencil_rect.end.x <= editor._preview.size.x, "Pencil follows fitted nickname and stays inside the preview")
		if sample != saved_identity.nickname:
			await capture_editor_offer("pencil-" + str(sample.length()))
	var draft_edit: LineEdit = editor.nickname.get_line_edit()
	draft_edit.text = saved_identity.nickname
	draft_edit.text_changed.emit(draft_edit.text)
	check(editor.save_button.button_disabled, "Returning to the saved nickname disables Save despite earlier edits")
	check(editor.save_button.button_text == tr("PROFILE_SAVE").to_upper(), "Restoring the nickname restores the Save caption")
	editor._select_avatar(1 if saved_identity.character_id != 1 else 6)
	check(!editor.save_button.button_disabled, "Changing only the character enables Save")
	editor._select_avatar(saved_identity.character_id)
	check(editor.save_button.button_disabled, "Returning to the saved character disables Save")
	check(editor.save_button.button_text == tr("PROFILE_SAVE").to_upper(), "Restoring the character restores the Save caption")
	editor._select_color(int(saved_identity.frame_id) % editor.COLORS.size())
	check(!editor.save_button.button_disabled, "Changing only the frame enables Save")
	editor._select_color(int(saved_identity.frame_id) - 1)
	check(editor.save_button.button_disabled, "Returning to the saved frame disables Save")
	check(editor.save_button.button_text == tr("PROFILE_SAVE").to_upper(), "Restoring the frame restores the Save caption")
	# The close button finishes its entrance after the popup bounce.
	var deadline := Time.get_ticks_msec() + 2500
	while editor._root.has_node("PopupOpeningInputGuard") and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await tap_at(editor._preview._pencil.get_global_rect().get_center())
	check(editor.nickname.is_visible_in_tree() and editor._rename_popup.layer > editor.layer, "Rename popup blocks the underlying picker")
	var original_name := draft_edit.text
	await press_rename_key(KEY_BACKSPACE)
	check(draft_edit.text == original_name.left(-1), "Rename accepts Backspace without tapping the field")
	await press_rename_key(KEY_A, "a".unicode_at(0))
	check(draft_edit.text == original_name.left(-1) + "a" and editor.nickname._visual_text == draft_edit.text, "Rename shows typed letters without tapping the field")
	var random_button: StageRoundButton = editor._rename_card.get_node("RandomizeName")
	check(random_button.stage_rect.position.x > editor._save_name_button.stage_rect.end.x and random_button.stage_rect.size == Vector2(56, 56), "Dice sit to the right of the rename action")
	check(tr("PROFILE_RENAME") == ("Изменить имя" if Database.interface_language == "ru" else "Edit name"), "Rename heading is localized")
	var before_roll := GameState.get_player_profile()
	for roll in range(2):
		var last_name := draft_edit.text
		random_button.pressed.emit()
		check(draft_edit.text != last_name and editor.PROFILE.valid_custom_name(draft_edit.text) and draft_edit.text == editor.nickname._visual_text, "Dice replace the draft with a valid local suggestion")
		check(draft_edit.caret_column == draft_edit.text.length() and GameState.get_player_profile() == before_roll and !GameState.player_name_free_change_used, "Rolling moves the caret without committing or spending the free rename")
	draft_edit.text = "UnsavedChoice"
	draft_edit.text_changed.emit(draft_edit.text)
	check(GameState.apply_server_player_id("456") and draft_edit.text == "UnsavedChoice", "Server suffix preserves edited input")
	saved_identity = GameState.get_player_profile()
	draft_edit.text = "Кот Матрос" if Database.interface_language == "ru" else "Sailor Cat"
	var free_name := draft_edit.text
	draft_edit.text_changed.emit(draft_edit.text)
	var first_sync := ProfileSyncMock.new()
	add_child(first_sync)
	editor.profile_service = first_sync
	var initial_coins := GameState.soft_currency
	check(editor.save_button.button_disabled and !editor._save_name_button.button_disabled, "Typing a name enables only name saving")
	check(editor._displayed_save_cost == 0 and editor._save_name_button.button_text == tr("COMMON_FREE").to_upper() and editor._save_name_button.color_preset == editor.LONG.ColorPreset.GREEN, "First rename has a green Free action")
	await finish_animation(editor._rename_popup.stage._open_tween)
	await get_tree().create_timer(0.4).timeout
	check(draft_edit.has_focus() and draft_edit.get_theme_color("caret_color").a > 0 and draft_edit.alignment == HORIZONTAL_ALIGNMENT_CENTER, "Rename starts with a visible centered input caret")
	check(draft_edit.caret_blink, "Rename uses native caret blinking")
	var visible_name: Label = editor.nickname._display_label
	var name_font := visible_name.get_theme_font("font")
	var name_size := visible_name.get_theme_font_size("font_size")
	var name_width := name_font.get_string_size(free_name, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x
	for column: int in [0, 2, free_name.length()]:
		var prefix_width := name_font.get_string_size(free_name.left(column), HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x
		var local_point := Vector2((draft_edit.size.x - name_width) * 0.5 + prefix_width, draft_edit.size.y * 0.5)
		var tap_point := draft_edit.get_global_transform_with_canvas() * local_point
		for down: bool in [true, false]:
			var tap := InputEventMouseButton.new()
			tap.position = tap_point
			tap.global_position = tap_point
			tap.button_index = MOUSE_BUTTON_LEFT
			tap.pressed = down
			get_viewport().push_input(tap, true)
			await get_tree().process_frame
		check(draft_edit.caret_column == column, "Nickname tap keeps caret at %d, got %d" % [column, draft_edit.caret_column])
		await capture_editor_offer("caret-" + str(column))
		if column == 2 and !editor_preview_dir.is_empty():
			await get_tree().create_timer(draft_edit.caret_blink_interval).timeout
			await capture_editor_offer("caret-blink")
			check(draft_edit.caret_column == column, "Blinking preserves the insertion point")
	await capture_editor_offer("free")
	editor._save_name_button.pressed.emit()
	editor._save_name_button.pressed.emit()
	check(first_sync.calls == 1 and editor._saving and editor._rename_close.button_disabled, "First rename saves once and blocks closing")
	random_button.pressed.emit()
	check(random_button.button_disabled and draft_edit.text == free_name, "Pending rename blocks new suggestions")
	first_sync.answered.emit(false)
	check(!GameState.player_name_free_change_used and editor._rename_popup.popup_root.visible and draft_edit.text == free_name, "Rejected free rename retains input and free change")
	editor._save_name_button.pressed.emit()
	first_sync.answered.emit(true)
	check(!editor._rename_popup.popup_root.visible and editor._preview._nickname.text == free_name and editor.save_button.button_disabled, "Name committed independently of appearance")
	check(main._portrait_ad_toast._message_label.text == tr("PROFILE_NAME_SAVED").to_upper(), "Rename confirms only the name")
	main._portrait_ad_toast.hide_message()
	GameState.load_game()
	check(GameState.player_name == free_name and GameState.player_name_free_change_used and GameState.soft_currency == initial_coins, "Free rename persists without appearance Save")
	saved_identity = GameState.get_player_profile()
	await get_tree().create_timer(0.2).timeout
	await tap_at(draft_label.get_global_transform_with_canvas() * Vector2(4, draft_label.size.y * 0.5))
	check(editor._rename_popup.popup_root.visible, "First letter opens rename after saving a new nickname")
	check(draft_edit.has_focus() and draft_edit.is_editing() and draft_edit.caret_column == free_name.length(), "Reopening starts editing at the end of the saved name")
	draft_edit.text = "Undo me"
	draft_edit.text_changed.emit(draft_edit.text)
	check(editor._displayed_save_cost == editor.DESIGN.get_int("economy.profile_name_change_cost") and editor._save_name_button.color_preset == editor.LONG.ColorPreset.ORANGE and editor._purchase_price.text == str(editor._displayed_save_cost), "Repeat rename has an orange Save and price")
	check(is_equal_approx(editor.FADE.get_opacity(editor._purchase_content), 1.0), "Paid offer is fully visible")
	editor._rename_close.pressed.emit()
	check(!editor._closing and !editor._rename_popup.popup_root.visible and draft_edit.text == free_name, "Cross cancels only the new name")
	editor.profile_service = null
	first_sync.queue_free()
	editor._tabs[0].pressed.emit()
	for index in range(6):
		var tile: Button = editor._portraits[index]
		tile.pressed.emit()
		check(tile.visible and editor.selected_character == [1, 6, 2, 3, 4, 5][index] and editor._preview._avatar.avatar_texture == tile.avatar_texture, "Selecting a cat updates the shared preview")
		check(tile.solid_background_color != Color.WHITE and tile.get_theme_stylebox("normal").bg_color == editor._preview._avatar.get_theme_stylebox("normal").bg_color, "Preview and tile share the selected cat background")
		var avatar_check: Control = tile.get_node("Selected")
		check(avatar_check.visible and avatar_check.scale == Vector2.ONE and avatar_check.modulate.a == 1.0, "Avatar check appears immediately at full size")
		check(GameState.get_player_profile() == saved_identity, "Only the draft changes before Save")
	editor._tabs[1].button_down.emit()
	editor._tabs[1].pressed.emit()
	editor._tabs[1].button_up.emit()
	check(frame_caption.scale == Vector2.ONE, "Tab release does not double-scale the caption")
	check(editor._tabs[1].has_meta("tab_release_tween") and editor._tabs[1].scale.is_equal_approx(Vector2.ONE * 0.94), "Frame tab starts the Settings release animation")
	await finish_animation(editor._tabs[1].get_meta("tab_release_tween"))
	check(editor._tabs[1].scale.is_equal_approx(Vector2.ONE), "Frame tab settles at full size")
	check(!editor.nickname.is_visible_in_tree() and !editor._portraits[0].visible and editor._swatches.size() == 6, "Frame tab has six choices")
	editor._form.get_node("FrameColor1").pressed.emit()
	check(editor.frame_color == main.PORTRAIT_UI_PALETTE.CHALLENGE_NORMAL, "Color swatch updates the draft frame")
	check(editor.nickname.marker_color == editor.PALETTE.MARKER_INFO, "Nickname marker stays blue")
	var title_found := false
	for label: Label in editor._stage.find_children("*", "Label", true, false):
		if label.text == tr("PROFILE_EDIT_TITLE").to_upper():
			title_found = true
	check(title_found, "Editor has a standard localized uppercase title")
	check(editor.FORM_SIZE.x == 424 and editor.nickname.max_input_length == 15 and editor.nickname.get_line_edit().max_length == 0, "Editor limits filtered nicknames to fifteen characters after discarding invalid input")
	for index in range(editor._swatches.size()):
		var swatch: Button = editor._swatches[index]
		check(swatch.get_theme_stylebox("normal").bg_color == Color.WHITE and swatch.get_theme_stylebox("normal").border_width_left == editor._portraits[index].frame_width, "All frame samples share the thick frame and white background")
		check(swatch.get_rect() == editor._portraits[index].get_rect() and swatch.get_node("SelectionCheck").visible == (index == 1), "Frames share avatar geometry and only the selected frame displays a check")
	var selected_check: Control = editor._swatches[1].get_node("SelectionCheck")
	check(selected_check.size == Vector2(34, 34), "Frame check retains its authored size")
	for index in [2, 1, 5]:
		editor._swatches[index].pressed.emit()
		check(!selected_check.visible, "Previous check disappears immediately")
		selected_check = editor._swatches[index].get_node("SelectionCheck")
		check(selected_check.visible and selected_check.scale == Vector2.ONE and selected_check.modulate.a == 1.0, "Frame check appears immediately at full size")
	check(editor._preview._avatar.frame_color == Color("#FFCC33"), "Sixth frame previews yellow")
	check(editor._preview._avatar.solid_background_color == Color("#F598AA"), "Yellow frame preserves king background")
	await capture_editor_offer("frames")
	var last_letter := draft_label.get_theme_font("font").get_string_size(free_name, HORIZONTAL_ALIGNMENT_LEFT, -1, draft_label.get_theme_font_size("font_size")).x - 4
	await tap_at(draft_label.get_global_transform_with_canvas() * Vector2(last_letter, draft_label.size.y * 0.5))
	check(editor._rename_popup.popup_root.visible, "Last letter opens rename from the frame tab")
	await finish_animation(editor._rename_popup.stage._open_tween)
	await get_tree().create_timer(0.4).timeout
	check(editor._rename_close.visible and editor._rename_card.get_node_or_null("CancelName") == null, "Standard rename shell uses the close cross for cancellation")
	await capture_editor_offer("rename")
	var draft_cat: int = editor.selected_character
	var draft_frame: int = editor._selected_color_index
	random_button.pressed.emit()
	check(editor.selected_character == draft_cat and editor._selected_color_index == draft_frame and GameState.player_name == free_name and GameState.soft_currency == initial_coins, "Paid suggestion leaves appearance, name and balance unchanged")
	var selected_swatch: Button = editor._swatches[1]
	selected_swatch.button_down.emit()
	await finish_animation(selected_swatch._press_tween)
	selected_swatch.button_up.emit()
	await finish_animation(selected_swatch._press_tween)
	check(selected_swatch.scale.is_equal_approx(Vector2.ONE), "Selected frame retains avatar size after pressing")
	var wide_name := "Ш".repeat(18)
	var resolved: Dictionary = editor.nickname._resolved_display_font(wide_name, 320)
	check(resolved.measured_width <= 320 and resolved.font_size <= editor.nickname.input_font_size, "Wide nickname fits using the shared input font adaptation")
	check(editor.nickname.input_font_size == roundi(26 * 1.2) and editor.nickname.stage_rect.size.is_equal_approx(Vector2(344,62.4)), "Nickname retains the enlarged font and height inside the standard popup")
	var nickname_edit: LineEdit = editor.nickname.get_line_edit()
	for step: Array in [[" ", ""], ["Я", "Я"], ["Я ", "Я"], ["Я  ", "Я"], ["Я@", "Я"], ["Яё", "Я ё"], ["Я ё ", "Я ё"], ["Я ё3", "Я ё 3"]]:
		nickname_edit.text = step[0]
		nickname_edit.caret_column = nickname_edit.text.length()
		nickname_edit.text_changed.emit(nickname_edit.text)
		check(nickname_edit.text == step[1] and editor.nickname._visual_text == step[1], "Typing words keeps separators internal and never exposes edge spaces")
	for sample: String in ["  Ан  ", "    ", "Ан ", " Ан", "12345678901234567 X"]:
		nickname_edit.text = sample
		nickname_edit.caret_column = sample.length()
		nickname_edit.text_changed.emit(sample)
		check(nickname_edit.text == editor.PROFILE.filter_name_input(sample) and nickname_edit.text == nickname_edit.text.strip_edges(), "Pasting or reaching the limit cannot leave an edge space")
	var move_caret := InputEventKey.new()
	move_caret.keycode = KEY_LEFT
	move_caret.pressed = true
	editor._on_nickname_navigation(move_caret)
	for sample: String in ["Bob", "Bob "]:
		nickname_edit.text = sample
		nickname_edit.caret_column = sample.length()
		nickname_edit.text_changed.emit(sample)
	editor._on_nickname_navigation(move_caret)
	nickname_edit.text = "Bobb"
	nickname_edit.text_changed.emit(nickname_edit.text)
	check(nickname_edit.text == "Bobb", "Moving the caret cancels the pending separator")
	nickname_edit.text = "A  B"
	nickname_edit.caret_column = 2
	nickname_edit.text_changed.emit(nickname_edit.text)
	check(nickname_edit.text == "A B" and nickname_edit.caret_column == 2, "Filtering retains the caret after an internal space")
	for sample: String in ["", "Я", "  ", " Я "]:
		nickname_edit.text = sample
		nickname_edit.text_changed.emit(sample)
		check(editor._save_name_button.disabled and editor._save_name_button.button_disabled, "Empty or one-character nickname disables Save, ignoring outer spaces")
		check(is_equal_approx(editor.FADE.get_opacity(editor._purchase_content), editor.PALETTE.DISABLED_OPACITY), "Disabled paid content uses the composited opacity controller")
		editor._save_name_button.pressed.emit()
		check(!editor._closing, "Invalid nickname cannot close the popup through Save")
	for sample: String in ["A  B", "A_B", "A-B", "A😀", "A\tB", "A\u00a0B", "A\u200bB", "\tAB", "AB\n"]:
		nickname_edit.text = sample
		nickname_edit.caret_column = sample.length()
		nickname_edit.text_changed.emit(sample)
		var filtered: String = editor.PROFILE.filter_name_input(sample)
		check(nickname_edit.text == filtered and editor.nickname._visual_text == filtered, "Unsupported characters and repeated spaces never remain in the native or visible field")
		check(nickname_edit.caret_column == filtered.length(), "Filtering at the end keeps the caret after the retained text")
		check(editor._save_name_button.button_disabled == !editor.PROFILE.valid_custom_name(filtered), "Save availability follows the filtered nickname")
	nickname_edit.text = "An@na"
	nickname_edit.caret_column = 3
	nickname_edit.text_changed.emit(nickname_edit.text)
	check(nickname_edit.text == "Anna" and nickname_edit.caret_column == 2, "Rejecting a character in the middle preserves the caret position")
	nickname_edit.text = "@".repeat(20) + "Яё Bob  1234567890123456789"
	nickname_edit.text_changed.emit(nickname_edit.text)
	check(nickname_edit.text == "Яё Bob 12345678" and editor.nickname._visual_text == nickname_edit.text, "Pasted invalid characters do not consume the fifteen allowed slots")
	for sample: String in ["Яё", "AB", " Ан ", "Ёж 12", "12"]:
		nickname_edit.text = sample
		nickname_edit.text_changed.emit(sample)
		check(!editor._save_name_button.disabled, "Two-character nickname re-enables Save")
	nickname_edit.text = "Draft name"
	nickname_edit.text_changed.emit(nickname_edit.text)
	check(editor.nickname._visual_text == "Draft name", "Nickname field updates its displayed draft")
	for language: String in ["ru", "en"]:
		for suffix: String in ["", "7", "12345678", "1234567890", "1234567890123", "9223372036854775807", "not-a-numeric-id"]:
			var previous_generated := ""
			for roll in range(12):
				var generated: String = GameState.PROFILE_NICKNAMES.random_name(language, previous_generated, suffix)
				check(GameState.PLAYER_PROFILE.valid_custom_name(generated) and generated != previous_generated and !generated.contains(" "), "Generated nickname stays valid and changes with every request")
				if suffix in ["7", "12345678", "1234567890"]:
					check(generated.ends_with(suffix), "Numeric server ID is appended in full without clipping")
				else:
					check(!generated[-1].is_valid_int(), "Missing, invalid or unrepresentable ID uses the two-word fallback")
				previous_generated = generated
	var committed_name := "Кот Капитан" if Database.interface_language == "ru" else "Captain Cat"
	nickname_edit.text = "  " + committed_name + "  "
	nickname_edit.text_changed.emit(nickname_edit.text)
	GameState.add_soft_currency(editor.DESIGN.get_int("economy.profile_name_change_cost"))
	await capture_editor_offer("paid")
	editor._select_avatar(6)
	var committed_character: int = editor.selected_character
	var committed_frame: int = editor._selected_color_index + 1
	var old_profile: Dictionary = GameState.get_player_profile()
	var rename_cost: int = GameState.get_player_name_change_cost(committed_name)
	GameState.soft_currency = rename_cost - 1
	GameState.soft_currency_changed.emit(GameState.soft_currency)
	check(!editor._save_name_button.button_disabled and editor._purchase_price.get_theme_color("font_color") == editor.PALETTE.PRICE_ERROR, "Insufficient coins leave paid Save pressable with a red price")
	await capture_editor_offer("insufficient")
	main.coin_store_enabled = true
	var screen_coin_rect: Rect2 = main._portrait_active_currency_counter_rect
	editor._save_name_button.pressed.emit()
	check(main._portrait_coin_store_active and !get_tree().get_nodes_in_group("coin_refill_popup").is_empty(), "Insufficient paid Save opens the existing coin store")
	var store_layer: CanvasLayer = get_tree().get_nodes_in_group("coin_refill_popup")[-1]
	var store_coin_visual: Control = store_layer.find_child("CurrencyCounterVisual", true, false)
	check(store_coin_visual.pivot_offset.is_equal_approx(editor_coin_visual.pivot_offset), "Store counter opens at the same horizontal and vertical position as the editor counter: %s / %s" % [store_coin_visual.pivot_offset, editor_coin_visual.pivot_offset])
	check(main._portrait_active_currency_counter_rect == screen_coin_rect, "Stacked counters preserve the underlying screen HUD rectangle")
	await settle()
	await capture_editor_offer("store")
	check(!editor._closing and nickname_edit.text == committed_name and GameState.get_player_profile() == old_profile and GameState.soft_currency == rename_cost - 1, "Opening the store preserves the draft, profile and coins")
	GameState.add_soft_currency(1)
	check(editor._purchase_price.get_theme_color("font_color") == Color.WHITE, "Top-up restores the sufficient price color while the editor is covered")
	var popup_balances: Array[Node] = editor._rename_popup.popup_root.get_node("PopupCoinBalance").find_children("*", "Label", true, false)
	var balance_captions: Array[String] = []
	for balance_label: Label in popup_balances:
		balance_captions.append(balance_label.text)
	check(balance_captions.has(main._soft_currency_balance_text(rename_cost)), "Popup coin counter updates after a top-up: " + str(balance_captions))
	main._close_coin_store()
	check(is_instance_valid(editor) and !editor._closing and !main._portrait_coin_store_active and nickname_edit.text == committed_name, "Closing the store returns to the same live editor draft")
	main._open_coin_store(editor._return_from_coin_store)
	store_layer = get_tree().get_nodes_in_group("coin_refill_popup")[-1]
	store_coin_visual = store_layer.find_child("CurrencyCounterVisual", true, false)
	check(store_coin_visual.pivot_offset.is_equal_approx(editor_coin_visual.pivot_offset), "Reopening the store still inherits the surviving editor counter")
	main._close_coin_store()
	await settle()
	main.coin_store_enabled = false
	var profile_sync := ProfileSyncMock.new()
	add_child(profile_sync)
	editor.profile_service = profile_sync
	GameState._save_blocked_by_future_version = true
	editor._save_name_button.pressed.emit()
	check(!editor._closing and main._portrait_ad_toast.visible and GameState.get_player_profile() == old_profile, "Failed profile save keeps the editor open and restores persisted fields")
	GameState._save_blocked_by_future_version = false
	editor._save_name_button.pressed.emit()
	editor._save_name_button.pressed.emit()
	check(is_instance_valid(editor) and editor._saving and !editor._closing and profile_sync.calls == 1, "Save waits for the server and ignores duplicate presses")
	check(editor._save_name_button.button_disabled and editor._save_name_button.button_text == tr("PROFILE_SAVING").to_upper() and !editor._purchase_content.visible, "Saving replaces the price with a disabled Please wait caption")
	check(editor._preview._pencil.button_disabled and editor.close_button.button_disabled, "Pending save blocks edits and the close button")
	for tile: Button in editor._portraits:
		check(tile.disabled, "Pending save disables all cats")
	for swatch: Button in editor._swatches:
		check(swatch.disabled, "Pending save disables every frame button")
	check(!nickname_edit.editable, "Pending save makes the nickname field read-only")
	var waiting_character: int = editor.selected_character
	var waiting_frame: int = editor._selected_color_index
	editor._portraits[waiting_character % 6].pressed.emit()
	editor._swatches[(waiting_frame + 1) % editor._swatches.size()].pressed.emit()
	check(editor.selected_character == waiting_character and editor._selected_color_index == waiting_frame and nickname_edit.text == committed_name, "Direct stale signals cannot change the pending draft")

	editor.close()
	check(!editor._closing, "Close cannot interrupt the pending server save")
	await settle()
	await capture_editor_offer("saving")
	profile_sync.answered.emit(false)
	check(is_instance_valid(editor) and !editor._saving and !editor._closing and !editor._save_name_button.button_disabled, "Server failure leaves a retryable editor open")
	check(editor._purchase_price.text == str(rename_cost) and main._portrait_ad_toast.visible, "Server failure restores the paid offer and uses the top status toaster")
	for tile: Button in editor._portraits:
		check(!tile.disabled, "Server failure restores cat selection")
	for swatch: Button in editor._swatches:
		check(!swatch.disabled, "Server failure restores all frame buttons")
	check(nickname_edit.editable and !editor.close_button.button_disabled, "Server failure restores editing and manual closing")

	check(GameState.get_player_profile() == old_profile and GameState.soft_currency == rename_cost, "Server failure restores identity and refunds the rename while keeping the draft")
	check(nickname_edit.text == committed_name, "Failed save retains the edited nickname for retry")
	await settle()
	await capture_editor_offer("save-error")
	editor._save_name_button.pressed.emit()
	check(editor._saving and GameState.soft_currency == 0 and profile_sync.calls == 2, "Retry in the same popup charges the refunded price")
	profile_sync.answered.emit(false)
	check(!editor._saving and GameState.soft_currency == rename_cost and GameState.get_player_profile() == old_profile, "Repeated failure refunds immediately and restores identity again")
	editor.close()
	check(!editor._rename_popup.popup_root.visible and !editor._closing, "Closing rename keeps appearance open")
	editor.close()
	await settle()
	check(!is_instance_valid(editor) and GameState.get_player_profile() == old_profile, "Closing a failed save keeps the original profile")
	GameState.load_game()
	check(GameState.get_player_profile() == old_profile and GameState.soft_currency == rename_cost, "Original identity and refund survive reload after closing")
	# Inject the same service before _ready, as a new popup uses the surviving autoload.
	editor = player_body.EDITOR.new()
	editor.host = main
	editor.popup_style = player_body.editor_style
	editor.profile_service = profile_sync
	player_body._editor = editor
	player_body.add_child(editor)
	await settle()
	await finish_animation(editor._stage._open_tween)
	check(editor.nickname.get_line_edit().text == old_profile.nickname and editor.selected_character == int(old_profile.character_id) and editor._selected_color_index + 1 == int(old_profile.frame_id), "Reopening restores the original identity rather than the discarded draft")
	check(profile_sync.calls == 2 and GameState.soft_currency == rename_cost, "Reopening does not submit or spend coins")
	editor._open_rename()
	editor.nickname.get_line_edit().text = committed_name
	editor.nickname.get_line_edit().text_changed.emit(committed_name)
	editor.selected_character = committed_character
	editor._select_color(committed_frame - 1)
	editor._update_name_action(committed_name)
	await capture_editor_offer("save-reopened")
	editor._save_name_button.pressed.emit()
	editor._save_name_button.pressed.emit()
	check(profile_sync.calls == 3 and GameState.soft_currency == 0, "Retry charges the refunded price once")
	profile_sync.answered.emit(true)
	check(!editor._rename_popup.popup_root.visible and !editor._closing and GameState.player_name == committed_name, "Paid rename closes only its own popup")
	check(GameState.settings[5] == old_profile.character_id and GameState.player_frame_id == old_profile.frame_id and GameState.soft_currency == 0, "Rename does not commit draft appearance")
	check(editor.selected_character == committed_character and editor._selected_color_index + 1 == committed_frame and editor.save_button.button_text == tr("PROFILE_SAVE").to_upper() and !editor.save_button.button_disabled, "Appearance draft remains ready for free Save")
	editor.save_button.pressed.emit()
	check(profile_sync.calls == 4 and GameState.soft_currency == 0, "Appearance saves for free after rename")
	profile_sync.answered.emit(true)
	await settle()
	check(!is_instance_valid(editor) and profile_avatar.visible and is_equal_approx(profile_avatar.modulate.a, 1.0), "Save closes once and restores the avatar")
	check(main._portrait_ad_toast.visible and main._portrait_ad_toast._message_label.text == tr("PROFILE_SAVE_SUCCESS").to_upper() and main._portrait_ad_toast._status_icon.is_success, "Successful server save shows the standard green success toast")
	var toast_top: float = main._portrait_ad_toast.get_global_rect().position.y
	var header_bottom: float = main.PORTRAIT_STAGE_LAYOUT.safe_top_inset_pixels(get_viewport().get_visible_rect().size) + main.PORTRAIT_STAGE_LAYOUT.fit_scale(get_viewport().get_visible_rect().size) * (main.PORTRAIT_STAGE_LAYOUT.SAFE_TOP_EXTRA_MARGIN + main.PORTRAIT_HEADER_HEIGHT)
	check(toast_top > header_bottom, "System toast appears below the header counters")
	await capture_editor_offer("save-success")
	main._portrait_ad_toast.hide_message()
	check(GameState.player_name == committed_name and GameState.settings[5] == committed_character and GameState.player_frame_id == committed_frame, "Save commits nickname, character and stable frame ID")
	check(GameState.soft_currency == 0, "Repeated Save clicks debit the rename price only once")
	check(player_body.identity._nickname.text == committed_name and profile_avatar.frame_color == GameState.PLAYER_PROFILE.FRAME_COLORS[committed_frame - 1], "Profile identity refreshes after saving")
	var saved_label: Label = player_body.identity._nickname
	check(!player_body.identity.has_node("ResultWordMarker") and saved_label.get_theme_color("font_color") == profile_avatar.PALETTE.TEXT_DARK, "Saved nickname uses leaderboard text color directly on paper")
	check(saved_label.material == null and !saved_label.has_node("DisplayTextShaderEffect") and saved_label.get_theme_constant("outline_size") == 0 and saved_label.get_theme_color("font_shadow_color").a == 0, "Saved nickname has no outline or shadow")
	profile_avatar.pressed.emit()
	var committed_profile: Dictionary = GameState.get_player_profile()
	player_body._editor.nickname.get_line_edit().text = "DiscardedDraft"
	player_body._editor._select_avatar(player_body._editor.selected_character % 6 + 1)
	player_body._editor._select_color((committed_frame % 5))
	player_body._editor.close()
	await settle()
	check(!is_instance_valid(player_body._editor) and is_equal_approx(profile_avatar.modulate.a, 1.0), "Closing during the standard entrance leaves the avatar visible")
	check(GameState.get_player_profile() == committed_profile, "Closing without Save discards the profile draft")
	profile_avatar.pressed.emit()
	await settle()
	await finish_animation(player_body._editor._stage._open_tween)
	player_body._editor.close_button.pressed.emit()
	await settle()
	check(!is_instance_valid(player_body._editor) and profile_avatar.visible, "Standard close icon dismisses the popup and restores the source")
	var keyboard_editor := KeyboardEditor.new()
	keyboard_editor.popup_style = player_body.editor_style
	player_body.add_child(keyboard_editor)
	keyboard_editor._open_rename()
	var ime_edit: LineEdit = keyboard_editor.nickname.get_line_edit()
	keyboard_editor.ime_active_override = true
	ime_edit.text = "Ё@ж"
	ime_edit.caret_column = 2
	ime_edit.text_changed.emit(ime_edit.text)
	check(ime_edit.text == "Ё@ж" and ime_edit.caret_column == 2 and keyboard_editor.nickname._visual_text == "Ёж", "Active IME keeps its native composition while the visible nickname is filtered")
	check(keyboard_editor._save_name_button.button_disabled, "Active IME cannot save a pending composition")
	keyboard_editor._save_name_button.pressed.emit()
	check(!keyboard_editor._closing, "Save never commits an active keyboard composition")
	keyboard_editor.ime_active_override = false
	await settle()
	check(ime_edit.text == "Ёж" and ime_edit.caret_column == 1 and !keyboard_editor._save_name_button.button_disabled, "Finished IME composition filters the native buffer and restores Save")
	await settle()
	await finish_animation(keyboard_editor._stage._open_tween)
	await finish_animation(keyboard_editor._rename_popup.stage._open_tween)
	var normal_rect: Rect2 = keyboard_editor._rename_card.get_global_rect()
	keyboard_editor.keyboard_height_override = roundi(keyboard_editor.get_window().size.y * 0.15)
	keyboard_editor._layout()
	check(keyboard_editor._rename_card.get_global_rect().is_equal_approx(normal_rect), "Keyboard below the input does not move or resize the popup")
	keyboard_editor.keyboard_height_override = roundi(keyboard_editor.get_window().size.y * 0.8)
	keyboard_editor._layout()
	var lifted_rect: Rect2 = keyboard_editor._rename_card.get_global_rect()
	check(lifted_rect.position.y < normal_rect.position.y, "Overlapping keyboard lifts the nickname popup")
	var native_input_rect: Rect2 = keyboard_editor.nickname.get_global_rect()
	var input_bottom: float = native_input_rect.end.y
	var keyboard_top: float = keyboard_editor._root.get_viewport_rect().size.y * (1.0 - float(keyboard_editor.keyboard_height_override) / keyboard_editor.get_window().size.y)
	check(input_bottom < keyboard_top, "Lifted nickname clears the keyboard")
	keyboard_editor.keyboard_height_override = 0
	keyboard_editor._layout()
	check(keyboard_editor._rename_card.get_global_rect().is_equal_approx(normal_rect), "Hiding the keyboard restores the authored position")
	keyboard_editor._close_rename()
	keyboard_editor.close()
	await settle()
	var bottom_margin: float = 12.0 * player_body.scale.y
	check(is_equal_approx(player_body.get_global_rect().end.y, main.get_viewport_rect().size.y - bottom_margin), "Profile fills the height to the bottom margin")
	player_body.size.y = player_body.statistics_scroll.position.y + 200.0
	await settle()
	var identity_at: Vector2 = player_body.identity.global_position
	player_body.statistics_scroll.scroll_vertical = 9999
	await settle()
	check(player_body.identity.global_position.is_equal_approx(identity_at), "Scrolling statistics leaves identity fixed")
	check(player_body.statistics_scroll.get_v_scroll_bar().max_value > player_body.statistics_scroll.get_v_scroll_bar().page, "Statistics scroll in short available space")
	profile._layout()
	await settle()

	check(get_tree().get_nodes_in_group("settings_popup").is_empty(), "Profile does not create full settings popup")
	var title: Label = main.content.find_child("ProfileTitle", true, false)
	check(title != null and title.text == title.text.to_upper(), "Profile uses standard uppercase header")
	var preview_dir := OS.get_environment("HANGMAN_PROFILE_PREVIEW_DIR")
	if !preview_dir.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preview_dir.path_join("player-profile-%s-%d.png" % [Database.interface_language, get_viewport().get_visible_rect().size.x]))
	var tab: Button = profile._buttons.profile
	check(is_equal_approx(tab.get_parent().stage_rect.size.y, 65), "Tabs have height 65")
	check(tab.get_theme_stylebox("normal").corner_radius_bottom_left == 0, "Active tab has connected square bottom")
	var tab_caption: Label = tab.get_node("TabCaption")
	check(tab_caption.get_node_or_null("DisplayTextShaderEffect") != null, "Tab text uses heading shader")
	var settings_tab: Button = profile._buttons.settings
	var settings_caption: Label = settings_tab.get_node("TabCaption")
	settings_tab.button_down.emit()
	check(settings_caption.scale == Vector2.ONE * 0.94 and settings_tab.scale == Vector2.ONE and tab_caption.scale == Vector2.ONE, "Only inactive Settings caption shrinks on press")
	await capture_editor_offer("settings-pressed")
	settings_tab.pressed.emit()
	settings_tab.button_up.emit()
	check(settings_caption.scale == Vector2.ONE, "Settings caption resets on selection")
	await settle()
	check(profile.selected_tab == "settings" and profile.settings_scroll.visible and !profile.player_profile.visible, "Settings tab opens full settings content and hides profile")
	check(main.settings_toggle_buttons.has(3) and main.settings_toggle_buttons.has(4), "Full settings retains sound and vibration")
	var sound_label: Label = profile.settings_scroll.find_child("SettingsSoundLabel", true, false)
	check(is_equal_approx(sound_label.get_parent().stage_rect.position.x, 30.0), "Settings labels use 30-unit side inset")
	check(is_equal_approx(main.settings_toggle_buttons[3].stage_rect.end.x, 450.0), "Settings toggle uses 30-unit right inset")
	check(main.settings_word_language_buttons.has("ru") and main.settings_word_language_buttons.has("en"), "Full settings retains word-language controls")
	check(is_instance_valid(main._settings_ad_consent_button), "Full settings retains personalized ad control")
	var toggles: Array = main.settings_toggle_buttons.values() + main.settings_word_language_buttons.values()
	toggles.append(main._settings_ad_consent_button)
	for toggle: Control in toggles:
		check(toggle.get("caption_font") == main.UI_FONTS.button_font() and !toggle.get("caption_regular_display"),
			"Settings toggles use the standard button font and display effect")
	var labels: Array[String] = []
	for label in profile.settings_scroll.find_children("*", "Label", true, false):
		labels.append(label.text)
	check(labels.has(main._about_version_text()), "Full settings retains version")
	var version_label: Label = main.find_child("SettingsVersion", true, false)
	check(version_label != null and version_label.get_theme_font_size("font_size") == 14
		and version_label.get_theme_font("font") == main.UI_FONTS.keyboard_font()
		and version_label.get_theme_color("font_color") == main.PORTRAIT_UI_PALETTE.TEXT_PALE_BLUE, "Settings version uses muted MSDF text at the existing size")
	check(version_label.get_node_or_null("DisplayTextShaderEffect") == null
		and version_label.get_theme_color("font_shadow_color") == Color.TRANSPARENT
		and version_label.get_theme_constant("outline_size") == 0, "Settings version has no outline or shadow")
	var links := main.find_child("SettingsLegalLinks", true, false) as RichTextLabel
	var green_link_tag: String = "[color=#%s]" % main.PORTRAIT_UI_PALETTE.SUCCESS_SOFT.to_html(false)
	check(links != null and links.get_theme_font("normal_font") == main.UI_FONTS.keyboard_font()
		and "[url=privacy][u]" + green_link_tag in links.text
		and "[url=terms][u]" + green_link_tag in links.text
		and links.get_theme_color("default_color") == Color.WHITE
		and links.get_signal_connection_list("meta_clicked").size() == 1, "Settings retains both clickable document links in MSDF")
	var version_presets := ConfigFile.new()
	check(version_presets.load("res://export_presets.cfg") == OK, "Version fixture reads export preset")
	check(main._about_version_text().ends_with("%s (%s)" % [ProjectSettings.get_setting("application/config/version"), version_presets.get_value("preset.0.options", "version/code")]), "Settings displays version and build number")
	var package_info := PackageInfoMock.new()
	check(package_info.get("versionCode") == null, "Android fixture does not expose instance fields through Object.get")
	check(main._android_package_build_number(package_info) == "4", "Android build number uses Java field reflection")
	for invalid_build: Variant in [null, "<null>", 0, -1]:
		package_info.build_number = invalid_build
		check(main._android_package_build_number(package_info).is_empty(), "Invalid Android build never becomes visible text")
	check(profile.settings_scroll.stage_content.get_child_count() >= 15, "Full settings retains links and contact controls")
	var old_sound: int = GameState.settings[3]
	main.settings_toggle_buttons[3].emit_signal("pressed")
	check(GameState.settings[3] != old_sound, "Sound button retains existing action")
	var settings_scroll = profile.settings_scroll
	var settings_bar: VScrollBar = settings_scroll.get_v_scroll_bar()
	check(settings_bar.max_value <= settings_bar.page, "Full settings needs no scrolling when its content fits")
	var short_settings_height: float = settings_scroll.content_height * 0.8
	check(is_equal_approx(settings_scroll.get_global_rect().end.y, main.get_viewport_rect().size.y - bottom_margin), "Settings fills the height to the bottom margin")
	settings_scroll.stage_rect.size.y = short_settings_height
	settings_scroll._sync_to_stage()
	await settle()
	check(settings_bar.max_value > settings_bar.page, "Full settings scrolls when available height is short")
	var settings_position: Vector2 = settings_scroll.stage_content.global_position
	settings_scroll.scroll_vertical = roundi(settings_bar.max_value - settings_bar.page)
	await settle()
	check(settings_scroll.scroll_vertical > 0 and settings_scroll.stage_content.global_position.y < settings_position.y, "Full settings scroll moves the actual content")
	profile._layout()
	await settle()
	check(settings_bar.max_value <= settings_bar.page and settings_scroll.scroll_vertical == 0, "Full settings removes scrolling when the content fits again")
	var old_scroll = profile.settings_scroll
	tab.button_down.emit()
	check(tab_caption.scale == Vector2.ONE * 0.94 and tab_caption.pivot_offset == tab_caption.size * 0.5, "Profile caption presses around its center")
	await capture_editor_offer("profile-pressed")
	tab.button_up.emit()
	check(tab_caption.scale == Vector2.ONE and profile.selected_tab == "settings", "Cancelling Profile press keeps Settings open")
	tab.button_down.emit()
	tab.pressed.emit()
	tab.button_up.emit()
	check(tab_caption.scale == Vector2.ONE and profile.selected_tab == "profile", "Profile caption resets on selection")
	check(!old_scroll.visible, "Profile hides settings body")
	profile.select_tab("settings")
	check(profile.settings_scroll == old_scroll, "Switching tabs reuses settings scroll")
	var old_language: String = GameState.word_language
	var next_language := "ru" if old_language == "en" else "en"
	main._set_settings_word_language(next_language)
	await settle()
	check(!get_tree().get_nodes_in_group("word_language_confirm_popup").is_empty(), "Language change retains confirmation")
	main._confirm_settings_word_language_change(next_language)
	await settle()
	check(GameState.word_language == next_language, "Language change applies")
	check(is_instance_valid(main._portrait_profile) and main._portrait_profile.selected_tab == "settings", "Language change stays on settings page")
	check(main.settings_word_language_buttons.has(next_language), "Language change rebuilds live selectors")
	main._toggle_settings_ad_consent()
	await settle()
	# If personalization was disabled, this action applies directly; when enabled,
	# its existing confirmation remains a modal over the settings page.
	check(is_instance_valid(main._portrait_profile), "Ad preference action preserves profile page")
	main._remove_user_consent_popup()
	var outgoing: Control = main.content
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	var closing_transition: CanvasLayer = main._home_transition
	check(main._tabbed_closing, "Back blocks navigation during whole-page fade")
	check(main.content != outgoing and main.content.find_child("HomeAvatarButton", true, false) != null, "Home is built beneath the outgoing page immediately")
	check(!main._home_logo_reveal.play_entrance and is_equal_approx(main._home_logo_reveal.get("_reveal_progress"), 1.0), "Returning Home skips paper entrance")
	check(main._home_logo_reveal.get("_entrance_tween") == null and main._home_logo_reveal.get("_buttons_tween") == null, "Returning Home starts no logo or button tweens")
	for button: Control in main._home_start_buttons:
		check(button.visible and is_equal_approx(button.modulate.a, 1.0) and button.get("visual_scale").is_equal_approx(Vector2.ONE), "Returning Home has settled visible buttons")
	check(is_equal_approx(closing_transition.OPEN_SECONDS, 0.24) and is_equal_approx(closing_transition.CLOSE_SECONDS, 0.24), "Opening and closing both take 0.24 seconds")
	var snapshot: TextureRect = closing_transition.get_node("ClosingPageSnapshot")
	check(main.captured_live_page and snapshot.texture == main.captured_texture, "Closing captures the complete old frame before rebuilding Home")
	check(snapshot.size.is_equal_approx(main.get_viewport().get_visible_rect().size), "One captured image covers the entire viewport")
	check(is_equal_approx(snapshot.modulate.a, 1.0), "Captured frame starts fully opaque")
	check(!outgoing.is_inside_tree(), "Old live page is removed beneath the captured frame")
	check(closing_transition.find_children("*", "CanvasGroup", true, false).is_empty(), "Closing uses no mixed-Z CanvasGroup")
	main._close_profile_screen()
	check(main._home_transition == closing_transition, "Repeated Back does not restart transition")
	closing_transition._tween.pause()
	closing_transition._tween.custom_step(closing_transition.CLOSE_SECONDS * 0.5)
	check(snapshot.modulate.a > 0.0 and snapshot.modulate.a < 1.0, "One opacity fades every pixel of the captured screen")
	check(snapshot.texture.get_image().get_data() == main.captured_texture.get_image().get_data(), "Header and background pixels remain intact throughout the fade")
	check(is_equal_approx(main.content.modulate.a, 1.0), "Ready Home remains opaque underneath the fading frame")
	await finish_animation(closing_transition._tween)
	check(!is_instance_valid(outgoing) and !is_instance_valid(closing_transition), "Completed transition frees the outgoing page")
	check(!main._tabbed_closing, "Completed fade releases navigation")
	check(!is_instance_valid(main._portrait_profile), "Back returns from profile to origin")
	check(main.content.find_child("HomeAvatarButton", true, false) != null, "Back returns Home with avatar")
	check(!is_instance_valid(main._portrait_header_fill), "Home has no header backdrop")
	main._open_tabbed_page(Callable(main, "_show_leaderboard_screen"))
	check(main._home_transition.opening and is_instance_valid(main._portrait_leaderboard), "Leaderboard opens immediately with a fade and no paper")
	await finish_animation(main._home_transition._tween)
	check(main.content.find_child("PatternMotion", true, false) == null, "Leaderboard has no animated pattern")
	check(main._portrait_leaderboard.get("_live"), "Opening preserves leaderboard live subscriptions")
	var leaderboard_background: Control = main.content.find_child("TabbedPageBackground", true, false)
	check(leaderboard_background != null and leaderboard_background.get("fill_color") == main.PORTRAIT_BLUE, "Leaderboard body joins active blue tab")
	var leaderboard_has_gear := false
	for control in main._portrait_top_bar_content.find_children("*", "Control", true, false):
		if control.get_script() == main.STAGE_ROUND_BUTTON_SCRIPT and control.get("icon_texture") == main.PORTRAIT_MENU_SETTINGS_ICON:
			leaderboard_has_gear = true
	check(!leaderboard_has_gear, "Leaderboard header has no settings button")
	await check_leaderboard_profile_return()
	check(main._portrait_header_fill.get("fill_color").is_equal_approx(main.PORTRAIT_DARK_BLUE), "Back between tabbed pages keeps dark header")
	main._close_leaderboard_screen()
	check(main._tabbed_closing, "Leaderboard close fades its whole page")
	check(main.content.find_child("HomeAvatarButton", true, false) != null, "Leaderboard return builds Home before fading")
	await finish_animation(main._home_transition._tween)
	check(main.content.find_child("HomeAvatarButton", true, false) != null, "Leaderboard animated close returns Home")
	# Cancelling an opening releases retained Home and the destination group.
	main.show_profile()
	var cancelled_opening: CanvasLayer = main._home_transition
	var cancelled_home: Control = cancelled_opening.get("_outgoing_page")
	var cancelled_surface: SubViewportContainer = main.content.get_parent().get_parent()
	GameSession.start_round(WordData.new("TEST", 0.2, -1, -1))
	main.show_game_screen()
	await get_tree().create_timer(0.4).timeout
	check(!is_instance_valid(cancelled_opening) and !is_instance_valid(cancelled_home) and !is_instance_valid(cancelled_surface), "Other navigation releases both opening layers")
	check(is_instance_valid(main._portrait_crossword), "Cancelled opening cannot replace the next screen")
	main.show_menu()
	# Independent navigation cancels the fade, with no delayed return callback.
	main._show_profile_screen("profile")
	await settle()
	main._close_profile_screen()
	var cancelled_transition: CanvasLayer = main._home_transition
	GameSession.start_round(WordData.new("TEST", 0.2, -1, -1))
	main.show_game_screen()
	await get_tree().create_timer(0.4).timeout
	check(!is_instance_valid(cancelled_transition) and !main._tabbed_closing, "Other navigation cancels the outgoing fade")
	check(is_instance_valid(main._portrait_crossword), "Cancelled fade cannot replace the new destination")
	await settle()
	var underlying: Control = main.content
	main.show_settings()
	await settle()
	check(!get_tree().get_nodes_in_group("settings_popup").is_empty(), "Crossword screen keeps compact settings popup")
	check(!is_instance_valid(main._portrait_profile), "Compact settings does not navigate to full page")
	check(main.settings_toggle_buttons.size() == 2 and main.settings_word_language_buttons.is_empty(), "Compact popup only contains sound and vibration")
	main._remove_settings_popup()
	await settle()
	check(main.content == underlying, "Compact close preserves the crossword")
	# Quiz and Hangman (including results) retain compact routing.
	main._clear()
	main._quiz_screen_active = true
	check(main._settings_popup_uses_compact_layout(), "Quiz retains compact settings")
	main._quiz_screen_active = false
	main.game_screen_visible = true
	check(main._settings_popup_uses_compact_layout(), "Hangman and result retain compact settings")
	main.game_screen_visible = false
	main.show_menu()
	await settle()
	var home_header: Control = main._portrait_top_bar_content
	var home_button: Control = main._home_start_buttons[0]
	main._leave_home(Callable(main, "_show_leaderboard_screen"), true)
	var blue_transition: CanvasLayer = main._home_transition
	var departure: Tween = blue_transition.get("_tween")
	departure.pause()
	departure.custom_step(0.1)
	check(!blue_transition.get("_navigated") and main.COMPOSITED_FADE.get_opacity(home_header) < 1.0, "Blue departure starts hiding HUD before destination navigation")
	check(is_equal_approx(main.COMPOSITED_FADE.get_opacity(home_header), main.COMPOSITED_FADE.get_opacity(home_button)), "Blue departure fades HUD alongside Home buttons")
	departure.custom_step(0.1)
	check(is_zero_approx(main.COMPOSITED_FADE.get_opacity(home_header)), "Blue departure hides the whole HUD by the end of the button fade")
	main._clear()
	main._show_profile_screen("profile")
	await settle()
	var stale_body: Control = main._portrait_profile.player_profile
	var stale_avatar: Button = stale_body.identity.get_node("ProfileAvatar")
	stale_avatar.pressed.emit()
	await settle()
	await finish_animation(stale_body._editor._stage._open_tween)
	var stale_editor: Node = stale_body._editor
	var stale_sync := ProfileSyncMock.new()
	add_child(stale_sync)
	stale_editor.profile_service = stale_sync
	var before_stale_save := GameState.get_player_profile()
	stale_editor._select_avatar(stale_editor.selected_character % 6 + 1)
	stale_editor.save_button.pressed.emit()
	check(stale_editor._saving, "Cancellation fixture starts an in-flight profile save")
	stale_editor.queue_free()
	await settle()
	stale_sync.answered.emit(true)
	await settle()
	check(!is_instance_valid(stale_editor) and stale_avatar.visible and GameState.get_player_profile() == before_stale_save, "Editor destruction rolls back identity and ignores late success")
	stale_sync.queue_free()
	profile_sync.queue_free()
	main.queue_free()
	await settle()
	print("PROFILE_UI checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)
