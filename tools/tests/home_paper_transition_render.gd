extends Node

const TRANSITION = preload("res://scripts/ui/home_paper_transition.gd")

class TestUI extends "res://scripts/main_portrait.gd":
	func _ready() -> void:
		_build_root()
		_clear()
	func _portrait_ads_enabled() -> bool:
		return false

class Logo extends Control:
	var logo_anchor: Control
	func prepare_departure() -> void:
		pass
	func set_foreground_opacity(value: float) -> void:
		modulate.a = value
	func set_departure_inset(_value: float) -> void:
		pass

var failures := 0

func check(value: bool, message: String) -> void:
	if !value:
		failures += 1
		push_error(message)

func tap_at(position: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		get_viewport().push_input(event, true)

func _ready() -> void:
	run.call_deferred()

func _process(_delta: float) -> void:
	if OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)

func frame() -> Image:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("This pixel regression requires a real rendering display")
		get_tree().quit(1)
		return
	for height: int in [800, 1000]:
		get_window().size = Vector2i(480, height)
		await frame()
		var viewport_size := get_viewport().get_visible_rect().size
		var destination := ColorRect.new()
		destination.size = viewport_size
		destination.color = Color.MAGENTA
		add_child(destination)
		var ui := Control.new()
		add_child(ui)
		var home := Control.new()
		ui.add_child(home)
		# A vertical color ramp exposes any fixed band or wrong source offset.
		var image := Image.create(4, int(viewport_size.y), false, Image.FORMAT_RGBA8)
		for y: int in range(image.get_height()):
			for x: int in range(4):
				image.set_pixel(x, y, Color(float(y) / image.get_height(), 0.2, 0.6))
		var background := TextureRect.new()
		background.texture = ImageTexture.create_from_image(image)
		background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		background.size = viewport_size
		home.add_child(background)
		var header := Control.new()
		home.add_child(header)
		var counter := ColorRect.new()
		counter.position = viewport_size * Vector2(0.3, 0.06)
		counter.size = viewport_size * Vector2(0.1, 0.04)
		counter.color = Color.YELLOW
		header.add_child(counter)
		var logo := Logo.new()
		logo.logo_anchor = Control.new()
		logo.logo_anchor.position = viewport_size * Vector2(0.2, 0.2)
		logo.logo_anchor.size = viewport_size * Vector2(0.6, 0.3)
		home.add_child(logo.logo_anchor)
		home.add_child(logo)
		var transition := TRANSITION.new()
		add_child(transition)
		var buttons: Array[Control] = []
		transition.start(home, logo, buttons, Callable(), header)
		transition.get("_tween").kill()
		transition.get("_fade_tween").kill()
		transition.call("_fade_logo", 0.0)
		transition.call("_set_gather", 0.0)
		transition.call("_set_progress", 0.5)
		var material: ShaderMaterial = transition.get("_material")
		material.set_shader_parameter("destination_ready", true)
		await frame()
		var rendered: Image = await frame()
		var pixel_scale := Vector2(rendered.get_size()) / viewport_size
		var source_viewport: SubViewport = transition.get("_home_viewport")
		var source := source_viewport.get_texture().get_image()
		var rect: Vector4 = material.get_shader_parameter("logo_rect")
		var shift := (rect.y + rect.w * (490.0 / 1254.0) + 16.0 * rect.z / 304.128) * 0.5
		for y: int in [2, 20, 60]:
			var expected := source.get_pixel(10, int(round(y + shift)))
			var actual := rendered.get_pixelv(Vector2i(Vector2(10, y) * pixel_scale))
			check(absf(actual.r - expected.r) < 0.015, "Top/safe-area background moves with the upper half at y=" + str(y))
		var counter_point := Vector2i(counter.position + counter.size * 0.5)
		check(rendered.get_pixelv(Vector2i(Vector2(counter_point) * pixel_scale)).is_equal_approx(Color.YELLOW), "HUD stays fixed above the moving background")
		check(!source.get_pixelv(counter_point).is_equal_approx(Color.YELLOW), "HUD pixels are excluded from the moving blue texture")
		transition.call("_set_header_content_opacity", 0.0)
		material.set_shader_parameter("rim_opacity", 0.0)
		rendered = await frame()
		var max_green := 0.0
		for y: int in range(2, rendered.get_height(), 2):
			max_green = maxf(max_green, rendered.get_pixel(10, y).g)
		check(max_green < 0.21, "Separating halves draw no light paper rims over the destination")
		transition.call("_set_progress", 1.0)
		rendered = await frame()
		for y: int in [2, 20, 60, int(viewport_size.y * 0.5)]:
			check(rendered.get_pixelv(Vector2i(Vector2(10, y) * pixel_scale)).is_equal_approx(Color.MAGENTA), "Opening fully clears the upper half, including the physical top")
		transition.call("_start_opening")
		var opening_tween: Tween = transition.get("_tween")
		opening_tween.pause()
		opening_tween.custom_step(0.05)
		check(is_equal_approx(float(material.get_shader_parameter("rim_opacity")), 0.5), "Paper rims have half opacity after 0.05 seconds")
		opening_tween.custom_step(0.05)
		check(is_zero_approx(float(material.get_shader_parameter("rim_opacity"))), "Paper rims fade completely in 0.1 seconds")
		transition.queue_free()
		ui.queue_free()
		destination.queue_free()
		await frame()
	GameState.guided_onboarding_completed = true
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	for language: String in ["ru", "en"]:
		Database.load_languages(language, language)
		for size: Vector2i in [Vector2i(960, 1600), Vector2i(690, 1536)]:
			await check_crossword_opening(language, size)
	print("HOME_PAPER_TRANSITION_RENDER failures=", failures)
	get_tree().quit(1 if failures > 0 else 0)

func check_crossword_opening(language: String, size: Vector2i) -> void:
	get_window().min_size = size
	get_window().size = size
	var scenario := "%s_%dx%d" % [language, size.x, size.y]
	GameState.word_language = language
	GameState.clear_active_single_player_session(false)
	GameState.ensure_single_player_next_level_unlocked(language, 2)
	var free_hint: bool = size.x == 960
	var hint_cost: int = GameState.get_hint_refill_cost(GameState.HINT_OPEN_LETTER)
	GameState.hint_counts[GameState.HINT_OPEN_LETTER] = int(free_hint)
	GameState.soft_currency = hint_cost
	var main := TestUI.new()
	add_child(main)
	main.show_menu()
	await frame()
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	main.single_player_active_level_index = 3
	var theme_index := 0
	var words: Array = Database.get_words_by_index(theme_index)
	if words.is_empty():
		check(false, "Test theme has words in " + scenario)
		main.queue_free()
		await frame()
		return
	var word: Dictionary = words[0]
	var word_count: int = 3 if size.x == 960 else 1
	GameSession.start_round(WordData.new(word.text, word.difficulty, theme_index, word.index, word.id), word_count)
	var counts: Dictionary = GameSession.get_hidden_letter_counts()
	var hinted_letter: String = counts.keys()[0]
	GameSession.misplaced_letters.append(hinted_letter)
	var used_letter: String = Array(Database.get_alphabet()).filter(func(letter: String) -> bool:
		return !GameSession.letters.has(letter))[0]
	GameSession.wrong_letters.append(used_letter)
	var snapshot: Dictionary = GameSession.to_save_data()
	GameState.set_active_single_player_session({"kind": "word", "language": language,
		"level_index": 3, "word_slot": 0, "theme_id": Database.get_theme_id(theme_index), "data": snapshot}, false)
	var home_layer: Control = main._home_logo_reveal
	GameState.hearts = 0
	GameState.heart_recovery_at = int(Time.get_unix_time_from_system()) + GameState.HEART_RECOVERY_SECONDS
	main._play_single_player_from_home()
	var refill := get_tree().get_first_node_in_group(&"heart_refill_popup")
	check(is_instance_valid(refill) and !is_instance_valid(main._home_transition) and main._home_logo_reveal == home_layer,
		"A saved level with no tickets opens refill immediately over the same Home in " + scenario)
	check(GameState.get_active_single_player_session().get("data") == snapshot,
		"Opening the refill leaves the saved round intact in " + scenario)
	main._close_heart_refill_popup()
	await frame()
	check(get_tree().get_first_node_in_group(&"heart_refill_popup") == null and main._home_logo_reveal == home_layer
		and !is_instance_valid(main._home_transition), "Closing refill keeps Home in " + scenario)
	main._play_single_player_from_home()
	GameState.hearts = GameState.MAX_HEARTS
	main._sync_heart_refill_after_resume()
	await get_tree().process_frame
	var actual_transition: CanvasLayer = main._home_transition
	if !is_instance_valid(actual_transition):
		check(false, "Refill resumes the saved level through the Home transition in " + scenario)
		main.queue_free()
		await frame()
		return
	check(is_instance_valid(actual_transition.get("_header_overlay")), "Real Home extracts the entire HUD into a separate overlay")
	var fade: Tween = actual_transition.get("_fade_tween")
	fade.stop()
	fade.pause()
	fade.custom_step(actual_transition.GATHER_SECONDS * 0.5)
	var hud: TextureRect = actual_transition.get("_header_overlay")
	var home_buttons: Array[Control] = actual_transition.get("_buttons")
	check(is_equal_approx(hud.modulate.a, 0.5) and is_equal_approx(hud.modulate.a, main.COMPOSITED_FADE.get_opacity(home_buttons[0])), "HUD and Home buttons fade together from the start")
	fade.custom_step(actual_transition.GATHER_SECONDS)
	check(is_zero_approx(hud.modulate.a), "HUD is fully hidden before the halves separate")
	var material: ShaderMaterial = actual_transition.get("_material")
	var deadline := Time.get_ticks_msec() + 4000
	while material.get_shader_parameter("destination_ready") != true and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if !is_instance_valid(actual_transition) or material.get_shader_parameter("destination_ready") != true:
		check(false, "Opening starts for " + scenario)
		main.queue_free()
		await frame()
		return
	var opening: Tween = actual_transition.get("_tween")
	check(!is_instance_valid(hud) and !is_instance_valid(actual_transition.get("_header_viewport")), "Opening releases the faded HUD surface")
	# A process tick may already have advanced the tween before this coroutine
	# resumes. Sample absolute positions from the same origin on every GPU.
	opening.stop()
	opening.pause()
	var hint_key: StageLetterButton
	var used_key: StageLetterButton
	for entry: Dictionary in main._portrait_game_keyboard_buttons:
		var key: StageLetterButton = entry.button
		check(key.is_visible_in_tree() and key.letter_state == StageLetterButton.LetterState.NORMAL
			and key._count_badge == null and key.visual_scale.is_equal_approx(Vector2.ONE)
			and is_equal_approx(main.COMPOSITED_FADE.get_opacity(key), 1.0) and key.disabled,
			"Each key is white, unanimated and disabled at the start of the split in " + scenario)
		if entry.letter == hinted_letter:
			hint_key = key
		if entry.letter == used_letter:
			used_key = key
	main._refresh_game_screen()
	opening.custom_step(actual_transition.OPEN_SECONDS * 0.85)
	var rendered: Image = await frame()
	var grid = main._portrait_crossword
	var settings: Control = main._portrait_top_bar_content.get_node("CrosswordSettingsButton")
	var back: Control = main._portrait_game_back_button
	var title: Label = main._portrait_top_bar_content.find_child("GameLevelTitle", true, false)
	var foreground: Array[Control] = [grid._field, grid._comment_fade, grid._comment_backdrop]
	for control: Control in foreground:
		check(control != null and !control.is_visible_in_tree(), "Crossword foreground waits for the split in " + scenario)
	check(main._portrait_game_hint_buttons.is_empty() and hint_key != null and hint_key._count_badge == null,
		"Neither hint buttons nor orange keyboard markers appear during the split in " + scenario)
	check(grid._paper.is_visible_in_tree() and grid._pattern_clip.is_visible_in_tree(),
		"Paper and theme pattern are visible during the split in " + scenario)
	var center_x: int = rendered.get_width() / 2
	var paper := rendered.get_pixel(center_x, int(rendered.get_height() * 0.48))
	var keyboard_background := rendered.get_pixel(1, int(rendered.get_height() * 0.88))
	check(paper.r > 0.8 and keyboard_background.r < 0.65 and keyboard_background.b > keyboard_background.r,
		"The split reveals the rendered paper and keyboard background in %s (%s, %s)" % [scenario, paper, keyboard_background])
	var first_key: StageLetterButton = main._portrait_game_keyboard_buttons[0].button
	var key_rect: Rect2 = first_key.get_global_rect()
	var pixel_scale := Vector2(rendered.get_size()) / get_viewport().get_visible_rect().size
	check(title.is_visible_in_tree() and is_equal_approx(title.modulate.a, 1.0),
		"Title is already visible beneath the separating pieces in " + scenario)
	var attempts: Control = main._portrait_attempt_indicators
	var heart: Control = main._portrait_attempt_indicators._row.get_child(0)
	var heart_center := Vector2i(heart.get_global_rect().get_center() * pixel_scale)
	var heart_pixel := rendered.get_pixelv(heart_center)
	check(attempts.is_visible_in_tree() and is_equal_approx(attempts.modulate.a, 1.0)
		and heart_pixel.r > heart_pixel.g + 0.25,
		"A red heart is already rendered with the title during the split in " + scenario)
	for button: Control in [settings, back]:
		check(button.is_visible_in_tree() and is_equal_approx(button.modulate.a, 1.0)
			and button.get("visual_scale").is_equal_approx(Vector2.ONE),
			"Navigation is fully visible while the pieces are separating in " + scenario)
		var rect := button.get_global_rect()
		var sample := Vector2i((rect.position + rect.size * Vector2(0.22, 0.5)) * pixel_scale)
		var button_pixel := rendered.get_pixelv(sample)
		check(button_pixel.r < 0.75 and button_pixel.b > button_pixel.r + 0.10,
			"The exposed paper already contains the blue navigation button in " + scenario)
	var key_pixel := Vector2i((key_rect.position + key_rect.size * Vector2(0.18, 0.5)) * pixel_scale)
	var covered_key := rendered.get_pixelv(key_pixel)
	check(covered_key.r < 0.65, "The blue piece covers the keys while moving in " + scenario)
	var capture_dir := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !capture_dir.is_empty():
		rendered.save_png(capture_dir.path_join("opening_" + scenario + ".png"))
	opening.custom_step(actual_transition.OPEN_SECONDS * 0.15 + actual_transition.LOWER_FADE_SECONDS * 0.5)
	check(is_equal_approx(material.get_shader_parameter("lower_stop_y"), grid.paper_bottom_y())
		and is_equal_approx(material.get_shader_parameter("progress"), 1.0)
		and absf(material.get_shader_parameter("lower_opacity") - 0.5) < 0.02,
		"The lower piece stops at the paper edge and fades in place in " + scenario)
	rendered = await frame()
	var half_key := rendered.get_pixelv(key_pixel)
	check(half_key.r > covered_key.r + 0.10 and half_key.r < 0.95 and !grid._field.visible,
		"The keys become visible through the fading blue piece before the crossword starts in " + scenario)
	if !capture_dir.is_empty():
		rendered.save_png(capture_dir.path_join("lower_fade_" + scenario + ".png"))
	opening.custom_step(actual_transition.LOWER_FADE_SECONDS)
	var wave: Tween = grid._entrance_wave
	wave.pause()
	check(title.is_visible_in_tree() and is_equal_approx(title.modulate.a, 1.0)
		and back.is_visible_in_tree() and is_equal_approx(back.modulate.a, 1.0)
		and back.get("stage_rect") == main.PORTRAIT_PAGE_BACK_BUTTON_RECT
		and back.get("visual_scale").is_equal_approx(Vector2.ONE) and settings.visible,
		"The title and back button are fully visible as the screen opens in " + scenario)
	var expected_cell: int = -1
	for cell: int in GameSession.crossword.word_cell_indices(0):
		if !GameSession.revealed[cell]:
			expected_cell = cell
			break
	check(expected_cell >= 0 and grid.selected_cell == expected_cell and grid.selected_word_index() == 0,
		"The first hidden cell is selected when the grid starts opening in " + scenario)
	var expected_comment: String = GameSession.get_crossword_comments()[0]
	check(!expected_comment.is_empty() and grid._comment_label.text == expected_comment,
		"The opening grid already has the selected word's comment in " + scenario)
	var hint := main._portrait_game_hint_button_for_key(GameState.HINT_OPEN_LETTER) as StageRoundButton
	check(!is_instance_valid(hint) and !grid._comment_fade.visible and !grid._comment_backdrop.visible
		and hint_key != null and hint_key.remaining_count == 0 and hint_key.disabled,
		"Comment, hint and unmarked keys wait for the entire grid wave in " + scenario)
	var tiles: Array[Panel] = []
	for tile: Panel in grid._tiles:
		if tile != null:
			tiles.append(tile)
	var horizontal: bool = tiles.any(func(tile: Panel) -> bool: return tile.position.x != tiles[0].position.x)
	check(horizontal == (word_count > 1), "The matrix exercises both wide and single-column waves in " + scenario)
	tiles.sort_custom(func(a: Panel, b: Panel) -> bool:
		return a.position.x > b.position.x if horizontal else a.position.y < b.position.y)
	var first_tile: Panel = tiles.front()
	var last_tile: Panel = tiles.back()
	check(is_zero_approx(main.COMPOSITED_FADE.get_opacity(first_tile))
		and is_zero_approx(main.COMPOSITED_FADE.get_opacity(last_tile)) and !grid._input_enabled,
		"Tiles start hidden and input stays blocked in " + scenario)
	var speed: float = main.PORTRAIT_GAME_ENTRANCE_SPEED_MULTIPLIER
	wave.custom_step((main.PORTRAIT_GAME_ENTRANCE_START_DELAY + main.PORTRAIT_ROUND_END_KEY_FADE_DURATION * 0.6) / speed)
	check(main.COMPOSITED_FADE.get_opacity(first_tile) > 0.0 and first_tile.scale.x < main.PORTRAIT_ROUND_END_KEY_SCALE
		and is_zero_approx(main.COMPOSITED_FADE.get_opacity(last_tile)),
		"The former keyboard wave fades and shrinks leading cells before trailing cells in " + scenario)
	await frame()
	if is_instance_valid(hint):
		tap_at(hint.get_global_rect().get_center())
		check(!GameSession.open_hint_used and GameState.get_hint_count(GameState.HINT_OPEN_LETTER) == int(free_hint)
			and GameState.get_soft_currency() == hint_cost, "A tap during the entrance does not spend a hint in " + scenario)
	if !capture_dir.is_empty():
		rendered = await frame()
		rendered.save_png(capture_dir.path_join("wave_" + scenario + ".png"))
	wave.custom_step(1.0)
	var details: Tween = main._portrait_game_entrance_tween
	hint = main._portrait_game_hint_button_for_key(GameState.HINT_OPEN_LETTER) as StageRoundButton
	check(is_instance_valid(hint) and hint.mouse_filter == Control.MOUSE_FILTER_IGNORE and is_zero_approx(hint.modulate.a)
		and grid._comment_fade.visible and is_zero_approx(grid._comment_fade.opacity)
		and grid._comment_backdrop.visible and is_zero_approx(grid._comment_backdrop.modulate.a)
		and details.is_running(),
		"Comment and hint start alongside the keyboard markers in " + scenario)
	check(used_key != null and is_equal_approx(used_key._key_visual.opacity, 1.0),
		"A used key starts at full opacity in " + scenario)
	check(hint_key._count_label.text == str(counts[hinted_letter]) and !hint_key._count_badge.visible
		and is_zero_approx(hint_key._counted_face_material.get_shader_parameter("reveal")),
		"The orange marking starts at zero coverage after the wave in " + scenario)
	details.pause()
	details.custom_step(StageLetterButton.LETTER_MARK_BOUNCE_SETTLE_DURATION * 0.5)
	var used_color := used_key._label.get_theme_color("font_color")
	check(used_key._key_visual.opacity < 1.0 and used_key._key_visual.opacity > StageLetterButton.USED_OPACITY
		and used_color != main.PORTRAIT_UI_PALETTE.TEXT_DARK and used_color != main.PORTRAIT_UI_PALETTE.DISABLED,
		"The used key animates opacity and letter color in " + scenario)
	var coverage: float = hint_key._counted_face_material.get_shader_parameter("reveal")
	check(coverage > 0.0 and coverage < 1.0 and !hint_key._count_badge.visible,
		"The orange gradient animates before its count badge in " + scenario)
	details.custom_step(StageLetterButton.LETTER_MARK_BOUNCE_SETTLE_DURATION * 0.6)
	check(hint_key._count_badge.is_visible_in_tree() and hint_key._count_badge.scale.x > 0.0,
		"The existing count badge bounce follows the gradient in " + scenario)
	details.play()
	check(!is_instance_valid(actual_transition), "Real paper transition completes and frees both viewport textures")
	for control: Control in foreground:
		check(control != null and control.is_visible_in_tree(), "Crossword foreground opens after the split in " + scenario)
	deadline = Time.get_ticks_msec() + 4000
	while main._portrait_game_entrance_active and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check(!main._portrait_game_entrance_active and grid._input_enabled and !hint_key.disabled
		and is_equal_approx(main.COMPOSITED_FADE.get_opacity(last_tile), 1.0) and last_tile.scale.is_equal_approx(Vector2.ONE),
		"Gameplay entrance finishes after the split in " + scenario)
	check(is_equal_approx(used_key._key_visual.opacity, StageLetterButton.USED_OPACITY) and used_key.disabled
		and settings.mouse_filter == Control.MOUSE_FILTER_STOP and back.mouse_filter == Control.MOUSE_FILTER_STOP,
		"Navigation becomes interactive and the used key stays dimmed in " + scenario)
	hint = main._portrait_game_hint_button_for_key(GameState.HINT_OPEN_LETTER) as StageRoundButton
	check(grid.selected_cell == expected_cell and grid._comment_label.is_visible_in_tree()
		and is_equal_approx(grid._comment_fade.opacity, 1.0), "Selection and comment are visible without a tap in " + scenario)
	check(is_instance_valid(hint) and !hint.disabled and hint.mouse_filter == Control.MOUSE_FILTER_STOP,
		"The available letter hint is interactive without selecting a cell manually in " + scenario)
	if !capture_dir.is_empty():
		rendered = await frame()
		rendered.save_png(capture_dir.path_join("ready_" + scenario + ".png"))
	if is_instance_valid(hint) and !hint.disabled:
		var revealed_before: int = GameSession.revealed.count(true)
		tap_at(hint.get_global_rect().get_center())
		if free_hint:
			check(GameSession.revealed.count(true) == revealed_before + 1 and GameSession.open_hint_used
				and GameState.get_hint_count(GameState.HINT_OPEN_LETTER) == 0 and GameState.get_soft_currency() == hint_cost,
				"A stocked hint tap reveals one cell in " + scenario)
		else:
			check(GameSession.revealed.count(true) == revealed_before and !GameSession.open_hint_used
				and GameState.get_soft_currency() == hint_cost and get_tree().get_first_node_in_group(&"hint_refill_popup") != null,
				"An empty hint tap opens the refill offer in " + scenario)
	main.queue_free()
	await frame()
