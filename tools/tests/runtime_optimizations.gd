extends Node

const MATRIX = preload("res://tools/tests/test_matrix.gd")

# Run through run_reward_tests.py --suite runtime_optimizations for save isolation.
var main: Node
var checks: int = 0
var failures: Array[String] = []
var balance_notifications: int = 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if !condition:
		failures.append(message)
		push_error(message)

func _process(_delta: float) -> void:
	# Home transitions await a GPU fence that the dummy renderer never emits.
	if DisplayServer.get_name() == "headless":
		RenderingServer.frame_post_draw.emit()
	elif OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)

func _ready() -> void:
	call_deferred("run")

func click_control(control: Control) -> void:
	var point: Vector2 = control.get_global_rect().get_center()
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		get_viewport().push_input(event, true)
		await get_tree().process_frame

func center_crossword_cell(grid: Control, index: int) -> void:
	var tile: Panel = grid._tiles[index]
	var center_y: float = (tile.position.y + tile.size.y * 0.5) * grid._grid.scale.y
	grid._set_grid_scroll(Vector2(grid._grid_scroll.x, center_y - grid._grid_clip.size.y * 0.5))

func check_crossword_comment_fit(grid: Control, language: String, fit: float) -> void:
	var label: Label = grid._comment_label
	var original: String = label.text
	var long_comment: String = (
		"Подсказка описывает ответ и помогает отгадать слово по его признакам. " if language == "ru"
		else "The clue describes the answer and helps the player identify the word from its features. "
	).repeat(4).strip_edges()
	grid._set_comment_text(long_comment)
	check(label.text == long_comment and label.get_line_count() <= 3
		and label.get_visible_line_count() == label.get_line_count(), "A long word comment fits in three visible lines")
	check(label.get_theme_font_size("font_size") < roundi(15.0 * fit), "A long comment can shrink below the previous minimum")
	grid._set_comment_text("Подсказка" if language == "ru" else "Clue")
	check(label.get_line_count() == 1 and label.get_theme_font_size("font_size") == roundi(22.0 * fit),
		"A short comment restores the standard font size")
	grid._set_comment_text(original)

func drag_crossword(start: Vector2, offset: Vector2) -> void:
	var press := InputEventScreenTouch.new()
	press.position = start
	press.pressed = true
	get_viewport().push_input(press, true)
	var drag := InputEventScreenDrag.new()
	drag.position = start + offset
	drag.relative = offset
	get_viewport().push_input(drag, true)
	var release := InputEventScreenTouch.new()
	release.position = drag.position
	get_viewport().push_input(release, true)
	await get_tree().process_frame

func swipe_comment(grid: Control, offset: Vector2, touch: bool = false, canceled: bool = false, start: Vector2 = Vector2.INF) -> void:
	if start == Vector2.INF:
		start = grid._comment_label.get_global_rect().get_center()
	for down: bool in [true, false]:
		var event: InputEvent
		if touch:
			var screen_touch := InputEventScreenTouch.new()
			screen_touch.index = 0
			event = screen_touch
		else:
			var mouse_button := InputEventMouseButton.new()
			mouse_button.button_index = MOUSE_BUTTON_LEFT
			event = mouse_button
		event.position = start if down else start + offset
		event.pressed = down
		event.canceled = canceled and !down
		get_viewport().push_input(event, true)
		await get_tree().process_frame

func crossword_key(letter: String) -> StageLetterButton:
	for entry: Dictionary in main._portrait_game_keyboard_buttons:
		if entry.letter == letter:
			return entry.button
	return null

func check_wrong_guess_feedback(key: StageLetterButton, tile: Panel, directory: String, suffix: String) -> void:
	var fade: Control = tile.get_node_or_null("WrongGuessFade")
	var glyph := tile.find_child("WrongGuess", true, false) as Label
	check(is_instance_valid(fade) and is_zero_approx(fade.opacity) and is_instance_valid(glyph) and glyph.text == key.letter_text and glyph.get_theme_color("font_color") == key.UI_PALETTE.ERROR, "A wrong key prepares a transparent red letter in the selected cell")
	if !is_instance_valid(fade) or !is_instance_valid(glyph):
		return
	key._start_feedback()
	var tween: Tween = key._letter_bounce_tween
	tween.pause()
	var grow: float = key.LETTER_MARK_BOUNCE_GROW_DURATION / key.WRONG_LETTER_FEEDBACK_SPEED
	var settle: float = key.LETTER_MARK_BOUNCE_SETTLE_DURATION / key.WRONG_LETTER_FEEDBACK_SPEED
	var step: float = key._wrong_shake_step
	tween.custom_step(grow * 0.5)
	check(key._label.scale.x > 1.0 and is_zero_approx(key._label.position.x) and is_zero_approx(fade.position.x) and is_equal_approx(fade.opacity, 0.5), "The cell glyph fades in while the key grows")
	if !directory.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join("crossword_wrong_fade_%s.png" % suffix))
	tween.custom_step(grow * 0.5 + step)
	check(key._label.scale == key.LETTER_MARK_BOUNCE_SCALE and is_equal_approx(key._label.position.x, -4.0) and is_equal_approx(fade.position.x, -4.0) and is_equal_approx(fade.opacity, 1.0), "Both glyphs shake four units left while the key holds peak scale")
	tween.custom_step(step)
	check(key._label.scale == key.LETTER_MARK_BOUNCE_SCALE and is_equal_approx(key._label.position.x, 4.0) and is_equal_approx(fade.position.x, 4.0) and is_equal_approx(fade.opacity, 1.0), "Both glyphs shake four units right without shrinking the key")
	if !directory.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join("crossword_wrong_%s.png" % suffix))
	tween.custom_step(step * (key.WRONG_GUESS_SHAKE_OFFSETS.size() - 2) + settle * 0.5)
	check(key._label.scale.x < key.LETTER_MARK_BOUNCE_SCALE.x and is_zero_approx(key._label.position.x) and is_zero_approx(fade.position.x) and is_equal_approx(fade.opacity, 0.5), "The cell glyph fades out while the key returns")
	tween.custom_step(settle)
	check(key._label.scale.is_equal_approx(Vector2.ONE) and is_zero_approx(fade.opacity) and fade.is_queued_for_deletion(), "The temporary letter disappears when the key finishes returning")

func test_crossword(selected: String) -> void:
	var design = GameSession.GAME_DESIGN
	var crossword = GameSession.WORD_CROSSWORD
	var candidates := [{"text": "AXAXA", "difficulty": 0.5}, {"text": "AYYYY", "difficulty": 0.5}]
	var compact: RefCounted = crossword.build("ABACA", 0.5, candidates, 3)
	check(compact.entries.size() == 3 and compact.bounds.size == Vector2i(5, 5)
		and compact.cells.has(Vector2i(4, -2)) and compact.cells.has(Vector2i(0, 2)),
		"Equal-size placements fill the corners instead of leaving a long isolated arm")
	# The centered X positions are too close to the primary word for ZZXZZ.
	candidates[1].text = "ZZXZZ"
	var retry: RefCounted = crossword.build("ABACA", 0.5, candidates, 3)
	check(retry.entries.size() == 3 and retry.entries[1].y == 0 and crossword.restore("ABACA", retry.entries) != null,
		"An off-center crossing is kept when it allows the last word to fit")
	for level: int in [2, 3, 4, 5, 10, 11, 15, 20, 21, 25, 30, 35, 55, 65]:
		check(design.level_stage_count(level) == {5: 3, 15: 3, 25: 3, 35: 4, 55: 4, 65: 5}.get(level, 1), "A level is one crossword or a scheduled quiz")
	for language: String in MATRIX.languages():
		GameState.set_word_language(language)
		Database.load_languages(language, language)
		for size: Vector2i in MATRIX.sizes():
			get_window().min_size = size
			get_window().size = size
			get_window().content_scale_size = size
			await get_tree().process_frame
			var level_index: int = 30 if size.x == 960 else 40
			var theme: int = Database.get_theme_index_by_id(9 if size.x == 960 else 2)
			main._clear()
			main._stage_home_pattern_background()
			await get_tree().process_frame
			var home_clip: Control = main.content.get_node("HomeBackgroundOverlay/HomeThemePattern")
			var home_motion: Control = home_clip.get_node("PatternMotion")
			var home_visible_positions: Array[Vector2] = []
			var clip_bounds := Rect2(Vector2.ZERO, home_clip.size)
			for icon: TextureRect in home_motion.get_children():
				var bounds: Rect2 = Transform2D(icon.rotation, icon.position) * Rect2(Vector2.ZERO, icon.size)
				if clip_bounds.intersects(bounds):
					home_visible_positions.append(home_clip.global_position + icon.position)
			var home_first: TextureRect = home_motion.get_child(0)
			var home_icon_size: Vector2 = home_first.size
			var home_icon_rotation: float = home_first.rotation
			var home_tween: Tween = home_motion.get_meta("pattern_move_tween", null)
			check(home_tween != null and home_tween.is_running(), "Home still animates its pattern")
			if RenderingServer.get_rendering_device() != null:
				await RenderingServer.frame_post_draw
				main._show_coin_refill_popup()
				var store := get_tree().get_first_node_in_group(&"coin_refill_popup")
				var frame := store.find_child("PopupBackdropSnapshot", true, false)
				check(frame != null and !home_tween.is_running(), "Store pauses Home's pattern under one GPU frame")
				var balance := GameState.get_soft_currency()
				GameState.soft_currency_changed.emit(balance + 25)
				var updated := false
				for label in get_tree().get_nodes_in_group(&"soft_currency_balance_label"):
					if store.is_ancestor_of(label):
						updated = label.text == main._soft_currency_balance_text(balance + 25)
				check(updated, "Store counter reflects a new balance while open")
				GameState.soft_currency_changed.emit(balance)
				check(home_tween.is_running() and is_instance_valid(store) and (frame == null or frame.texture == null), "Balance refresh restores Home behind the open store")
				main._close_coin_store()
				await get_tree().create_timer(0.3).timeout
			main._clear()
			GameState._single_player_bucket(language)["unlocked_level"] = level_index
			GameState.select_single_level_theme(language, level_index, theme, design.level_stage_count(level_index))
			main._invalidate_single_player_level_cache()
			main._start_single_player_word(level_index, 0)
			await get_tree().create_timer(1.6).timeout
			var root: Control = main._portrait_crossword
			var board: RefCounted = GameSession.crossword
			check(is_instance_valid(root) and root.is_visible_in_tree(), "Word level %d (%s, %s) must show the crossword without a character" % [level_index + 1, language, size])
			if !is_instance_valid(root) or board == null:
				return
			var number_fade: Node = root.find_child("NumberFade", true, false)
			var opaque_keys: Array = main._portrait_game_keyboard_buttons.filter(
				func(entry: Dictionary) -> bool: return entry.button.key_opacity() == 1.0
			)
			check(is_instance_valid(number_fade) and !number_fade._compositing and !opaque_keys.is_empty()
				and opaque_keys.all(func(entry: Dictionary) -> bool: return !entry.button._key_visual._compositing),
				"Fully opaque cell numbers and keys stop using the backbuffer after entrance")
			if selected != "visuals":
				await check_prepared_crossword_popups()
			if selected == "performance":
				main._clear()
				await get_tree().process_frame
				continue
			var paper_pattern := root.get_node_or_null("CrosswordPaperPattern") as Control
			var pattern_motion := root.get_node_or_null("CrosswordPaperPattern/PatternMotion") as Control
			check(!main.content.has_node("PortraitGameBackground/PortraitGameThemePattern"), "The blue crossword backdrop has no pattern")
			check(pattern_motion != null, "The crossword paper has its own pattern")
			if pattern_motion == null:
				return
			var theme_icon: Texture2D = main._theme_icon_mono_texture(theme)
			check(theme_icon != null and pattern_motion.get_child_count() > 0 and pattern_motion.get_child(0).texture == theme_icon, "Crossword pattern shows the active theme icon")
			check(pattern_motion.mouse_filter == Control.MOUSE_FILTER_IGNORE and paper_pattern.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Crossword pattern does not intercept input")
			check(!pattern_motion.has_meta("pattern_move_tween"), "The crossword never starts a pattern tween")
			var paper_positions: Array[Vector2] = []
			for icon: TextureRect in pattern_motion.get_children():
				paper_positions.append(paper_pattern.global_position + icon.position)
			check(paper_positions == home_visible_positions, "Static crossword keeps exactly the visible icons of the shared pattern at rest")
			if pattern_motion.get_child_count() > 1:
				var first: TextureRect = pattern_motion.get_child(0)
				check(first.size.is_equal_approx(home_icon_size) and is_equal_approx(first.rotation, home_icon_rotation), "Paper icons match Home size and rotation")
				var tint: Color = first.material.get_shader_parameter("pattern_color")
				check(is_equal_approx(tint.a, 0.08), "Paper pattern uses eight percent opacity")
				var previous_position: Vector2 = pattern_motion.position
				await get_tree().process_frame
				await get_tree().process_frame
				check(pattern_motion.position.is_equal_approx(previous_position), "The crossword pattern stays fixed across frames")
			check(board.entries.size() == design.level_crossword_word_count(level_index),
				"Bonus crossword at level %d reaches its configured word count" % level_index)
			var occupied: Dictionary = {}
			var longest_length: int = 0
			var longest_vertical_length: int = 0
			for entry: Dictionary in board.entries:
				var start := Vector2i(entry.x, entry.y)
				var direction := Vector2i.DOWN if entry.vertical else Vector2i.RIGHT
				var crosses: bool = false
				var word: String = entry.text
				check(!word.is_empty(), "Crossword entries contain an answer")
				var first_tile: Panel = root._tiles[board.cells[start]]
				var last_tile: Panel = root._tiles[board.cells[start + direction * (word.length() - 1)]]
				var delta: Vector2 = last_tile.position - first_tile.position
				var reads_down: bool = delta.x == 0.0 and delta.y > 0.0
				check(reads_down or (delta.y == 0.0 and delta.x > 0.0), "Crossword shows words in reading order")
				longest_length = maxi(longest_length, word.length())
				if reads_down:
					longest_vertical_length = maxi(longest_vertical_length, word.length())
				for i: int in range(word.length()):
					var point: Vector2i = start + direction * i
					if occupied.has(point):
						crosses = true
						check(occupied[point] == word[i], "Crossing letters differ")
					occupied[point] = word[i]
				check(crosses or entry == board.entries[0], "A crossword word is detached")
			check(longest_vertical_length == longest_length, "A longest word is displayed vertically")
			check(occupied.size() == root._tiles.size(), "Intersections share a single tile")
			var numbers: Dictionary = {}
			var glyphs: Array = root._glyphs.duplicate()
			var initial_revealed: Array = GameSession.revealed.duplicate()
			var starters: PackedStringArray = GameSession.crossword_starter_letters.duplicate()
			var starter_cells: PackedInt32Array = GameSession.crossword_starter_cells
			var anchor_length: int = board.entries[0].text.length()
			var anchor_starters: int = 0
			for index: int in starter_cells:
				anchor_starters += int(index < anchor_length)
			var known: int = 0
			var letters_in_grid: int = 0
			for letter: String in board.letters:
				letters_in_grid += int(!GameSession.WORD_CROSSWORD.is_separator(letter))
				known += int(starters.has(letter))
			var known_limit: int = floori(letters_in_grid * GameState.GAME_DESIGN.get_float("gameplay.crossword_starters.max_known_fraction"))
			var extra_starters: int = starter_cells.size() - anchor_starters
			check(anchor_starters >= 1 and anchor_starters <= 3 and extra_starters <= 2 and known <= known_limit, "Bonus starters respect the anchor, extra and known-letter budgets")
			if extra_starters < 2:
				var can_fit_extra: bool = false
				for index: int in range(anchor_length, board.letters.size()):
					var letter: String = board.letters[index]
					if !GameSession.WORD_CROSSWORD.is_separator(letter) and !starters.has(letter) and known + board.letters.count(letter) <= known_limit:
						can_fit_extra = true
				check(!can_fit_extra, "A bonus grid uses its extra clues when they fit the coverage cap")
			var level_title := main._portrait_top_bar_content.find_child("GameLevelTitle", true, false) as Label
			var theme_titles := ["ОБЩИЕ ЗНАНИЯ", "ГЕОГРАФИЯ"] if language == "ru" else ["GENERAL", "GEOGRAPHY"]
			var theme_title: String = theme_titles[0 if size.x == 960 else 1]
			var expected_title: String = ("УР %d · %s" if language == "ru" else "LV %d · %s") % [level_index, theme_title]
			check(is_instance_valid(level_title) and level_title.text == expected_title, "Crossword header shows the current localized level and theme")
			if !is_instance_valid(level_title):
				return
			var level_rect: Rect2 = level_title.get_global_rect()
			check(!is_instance_valid(main._portrait_header_fill) and !is_instance_valid(main._portrait_currency_counter_visual) and !is_instance_valid(main._portrait_star_counter_visual), "Word header has no backdrop or resource counters")
			var labels: Array[Node] = main.content.find_children("*", "Label", true, false)
			check(labels.all(func(label: Label) -> bool: return label.text.strip_edges().to_lower() not in ["попытки", "attempts"]), "Word screen has no attempts block")
			var card := root.get_node("CrosswordField") as FlashStagePanel
			var paper: ColorRect = root.get_node("CrosswordPaper")
			var comment: Label = root._comment_label
			var panel_rect: Rect2 = card.get_global_rect()
			var paper_rect: Rect2 = paper.get_global_rect()
			var fit: float = main.PORTRAIT_STAGE_LAYOUT.fit_scale(get_viewport().get_visible_rect().size)
			var comment_rect: Rect2 = comment.get_global_rect()
			var keyboard_font: Font = main.UI_FONTS.keyboard_font()
			var cipher_font: Font = main.UI_FONTS.gameplay_letter_font()
			check(root.find_child("GameThemeCaption", true, false) == null and root.find_child("GameThemeName", true, false) == null, "The crossword does not have theme labels")
			check(comment.visible and comment.text == GameSession.get_crossword_comments()[root._selected_word], "Initial selection shows the matching catalog comment")
			var comment_font := comment.get_theme_font("font") as FontVariation
			check(comment_font == keyboard_font and comment_font.base_font.multichannel_signed_distance_field
				and comment.mouse_filter == Control.MOUSE_FILTER_IGNORE, "The comment uses the 600-weight MSDF font and passes input through")
			var hint: Control = main._portrait_game_hint_button_for_key(GameState.HINT_OPEN_LETTER)
			var hint_rect: Rect2 = hint.get_global_rect()
			var stage_left: float = main.PORTRAIT_STAGE_LAYOUT.horizontal_offset(get_viewport().get_visible_rect().size)
			check(paper_rect.encloses(comment_rect) and comment.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER,
				"The comment is centered in its block on the paper")
			check(is_equal_approx(comment_rect.position.y - panel_rect.end.y, (root.COMMENT_GRID_GAP + root.COMMENT_LOWER_OFFSET) * fit), "The grid keeps clearance above the comment")
			check(comment.get_visible_line_count() == comment.get_line_count(), "The whole word comment fits")
			check_crossword_comment_fit(root, language, fit)
			var swipe_area: Control = root._comment_swipe_area
			var swipe_rect: Rect2 = swipe_area.get_global_rect()
			check(swipe_rect.encloses(comment_rect) and is_equal_approx(swipe_rect.position.y, panel_rect.end.y)
				and is_equal_approx(swipe_rect.end.y, paper_rect.end.y) and is_equal_approx(swipe_rect.end.x, comment_rect.end.x)
				and swipe_area.mouse_filter == Control.MOUSE_FILTER_STOP, "The comment and its vertical margins handle swipes up to the hint gap")
			check(is_equal_approx(comment_rect.position.x - stage_left, root.COMMENT_SIDE_MARGIN * fit)
				and is_equal_approx(hint_rect.position.x - comment_rect.end.x, root.COMMENT_HINT_GAP * fit),
				"The comment fills the space from the left inset to the hint")
			check(card.stage_rect.size.x == main.PORTRAIT_QUIZ_QUESTION_PANEL_RECT.size.x and card.stage_rect.size.y > main.PORTRAIT_QUIZ_QUESTION_PANEL_RECT.size.y, "Crossword card uses the quiz width and extends farther down")
			check(card.fill_color == Color.TRANSPARENT and root.find_child("StageQuestionCard", true, false) == null, "Crossword replaces the blue quiz card with paper")
			check(absf(paper.global_position.x) < 0.01 and is_equal_approx(paper.get_global_rect().size.x, get_viewport().get_visible_rect().size.x) and paper.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Paper spans the viewport without receiving input")
			var nav_rect: Rect2 = main._portrait_game_back_button.get_global_rect()
			check(level_rect.end.y < panel_rect.position.y and is_equal_approx(level_rect.get_center().x, panel_rect.get_center().x), "Level title is centered above the crossword")
			var attempts: Control = main._portrait_attempt_indicators
			var attempts_rect: Rect2 = attempts.get_global_rect()
			check(is_equal_approx(panel_rect.position.y - nav_rect.end.y, main.PORTRAIT_CROSSWORD_HEADER_GAP * fit) and attempts_rect.end.y < panel_rect.position.y, "Crossword uses the space directly below the header without overlapping the hearts")
			var clip_rect: Rect2 = root._grid_clip.get_global_rect()
			check(root._grid_clip.clip_contents and clip_rect.position.y >= panel_rect.position.y
				and clip_rect.end.y < comment_rect.position.y, "The playfield clips the grid between the header and comment")
			var columns: int = board.bounds.size.y if board.should_transpose() else board.bounds.size.x
			check(columns <= 9, "The campaign grid fits within nine columns")
			var header_center: Vector2 = level_rect.merge(attempts_rect).get_center()
			check(is_equal_approx(attempts_rect.position.y - level_rect.end.y, 5.0 * fit), "Five stage units separate the level title and hearts")
			check(is_equal_approx(header_center.y, nav_rect.get_center().y) and level_rect.position.x > nav_rect.end.x, "Level title and attempts sit centered as a group beside navigation")
			check(attempts.total == 3 and attempts.remaining == 3 and is_equal_approx(attempts_rect.get_center().x, level_rect.get_center().x), "Three available attempts are centered under the title at the start")
			for heart: Control in attempts.get_child(0).get_children():
				check(heart.get_global_rect().size.is_equal_approx(Vector2.ONE * 25.0 * fit), "Each attempt heart is 25 by 25 stage units")
			check(level_title.get_theme_font("font") == keyboard_font
				and level_title.get_theme_color("font_color") == comment.get_theme_color("font_color")
				and main._portrait_top_bar_content.z_index > root.z_index, "Level title matches the comment color and draws over the paper")
			check(level_title.get_theme_font_size("font_size") == 20, "Crossword level title uses size 20")
			check(level_title.get_line_count() == 1 and keyboard_font.get_string_size(level_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
				level_title.get_theme_font_size("font_size")).x * fit <= level_rect.size.x, "The complete level and theme title fits on one line")
			var hidden_counts: Dictionary = GameSession.get_hidden_letter_counts()
			var letter_width: float = ceilf(keyboard_font.get_string_size("Щ", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 30).x)
			for i: int in range(glyphs.size()):
				var tile: Control = root._tiles[i]
				var tile_rect: Rect2 = tile.get_global_rect()
				check(tile_rect.size.x <= 52.0 * fit + 0.01 and tile_rect.size.y >= 44.0 * fit - 0.01, "Bonus crossword cells stay within 44–52 stage units")
				var expansion: float = tile_rect.size.x * (root._cell_wave_scale.x - 1.0) * 0.5
				check(tile_rect.position.x - expansion >= clip_rect.position.x - 0.01
					and tile_rect.end.x + expansion <= clip_rect.end.x + 0.01,
					"Every tile fits horizontally inside the clipping area at the wave peak")
				if glyphs[i] == null:
					continue
				var number_label := tile.find_child("Number", true, false) as Label
				check(number_label.get_theme_font("font") == cipher_font and glyphs[i].get_theme_font("font") == keyboard_font, "Cipher numbers use the 550 font and crossword letters use the 600 font")
				check(number_label.position == Vector2(4.0, 2.0) and number_label.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT and number_label.get_theme_font_size("font_size") == 15, "Cipher numbers use the four-unit left and two-unit top inset at size 15")
				check(glyphs[i].get_theme_font_size("font_size") == 30, "Crossword letters use a 30-unit font")
				var tile_style := tile.get_theme_stylebox("panel") as StyleBoxFlat
				var inner_size: Vector2 = tile.size - Vector2.ONE * tile_style.get_border_width(SIDE_RIGHT)
				var letter_edge: Vector2 = inner_size - Vector2(7.0, 4.0)
				check(glyphs[i].position == Vector2(letter_edge.x - letter_width, 0.0) and glyphs[i].size == Vector2(letter_width, letter_edge.y), "All letters use the width of Щ at the right and bottom insets")
				check(glyphs[i].horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and glyphs[i].vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM, "Letters are centered inside their bottom-aligned block")
				check(number_label.get_theme_color("font_color") == glyphs[i].get_theme_color("font_color"), "Cipher numbers match the letter color")
				var letter: String = board.letters[i]
				var number: String = number_label.text
				check(glyphs[i].visible == initial_revealed[i] and number == numbers.get(letter, number), "Equal letters share a number and only starter cells are initially visible")
				check(number_label.visible == hidden_counts.has(letter), "Initial numbers mark only letters with empty cells")
				numbers[letter] = number
			var distinct_numbers: Dictionary = {}
			for number: String in numbers.values():
				distinct_numbers[number] = true
			check(numbers.size() == distinct_numbers.size(), "Different letters must have different numbers")
			var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				var frame: Image = get_viewport().get_texture().get_image()
				var field: Rect2i = Rect2i(paper_rect)
				var header := Rect2i(0, 0, field.size.x, ceili(attempts_rect.end.y))
				var blue_top: int = ceili(paper_rect.end.y)
				var blue := Rect2i(0, blue_top, frame.get_width(), frame.get_height() - blue_top)
				field.position.y = ceili(panel_rect.position.y)
				field.size.y = int(comment_rect.position.y) - field.position.y
				paper_pattern.hide()
				await RenderingServer.frame_post_draw
				var plain: Image = get_viewport().get_texture().get_image()
				paper_pattern.show()
				var comment_paper: Color = plain.get_pixel(3, int(comment_rect.get_center().y))
				var base_paper := Color("#F0EFF6")
				check(comment_paper.r < base_paper.r - 0.02 and absf(comment_paper.b - base_paper.b) < 0.08,
					"Blue comment backdrop tints the Whatman paper on GPU")
				check(frame.get_region(field).get_data() != plain.get_region(field).get_data(), "Blue theme pattern contributes visible pixels over the Whatman paper")
				check(frame.get_region(header).get_data() != plain.get_region(header).get_data(), "Blue theme pattern continues behind the upper bar")
				check(frame.get_region(blue).get_data() == plain.get_region(blue).get_data(), "The paper pattern contributes no pixels below the straight edge")
				if !directory.is_empty():
					frame.save_png(directory.path_join("crossword_%s_%d.png" % [language, size.x]))
			check(root._selected_word == 0 and root.selected_cell == initial_revealed.find(false), "A new campaign crossword focuses the first hidden cell of its primary word")
			var previous_word: int = root._selected_word
			var selected_other: bool = false
			var coins_before: int = GameState.get_soft_currency()
			var comment_hints_before: int = GameState.get_hint_count(GameState.HINT_COMMENT)
			for word_index: int in range(board.entries.size()):
				if word_index == previous_word:
					continue
				var reference: Dictionary = Database.resolve_saved_word(Database.get_theme_id(theme), board.entries[word_index].text)
				var expected_comment: String = str(reference.get("hint", "")).strip_edges()
				if expected_comment.is_empty() or expected_comment == comment.text:
					continue
				for cell: int in root._word_cells[word_index]:
					if !initial_revealed[cell] and !root._word_cells[previous_word].has(cell):
						center_crossword_cell(root, cell)
						await click_control(root._tiles[cell])
						selected_other = root._selected_word != previous_word and root._selected_word == word_index
						if selected_other:
							if root._comment_tween != null and root._comment_tween.is_valid():
								root._comment_tween.custom_step(1.0)
							check(comment.visible and comment.text == expected_comment, "Clicking another word switches to its own comment")
							check(comment.get_visible_line_count() == comment.get_line_count(), "The changed comment fits the whole text")
							break
				if selected_other:
					break
			check(selected_other, "A click changes the active word in the multiword fixture")
			check(GameState.get_soft_currency() == coins_before and GameState.get_hint_count(GameState.HINT_COMMENT) == comment_hints_before, "Reading comments does not spend currency or a hint")
			var lives: int = GameSession.get_remaining_attempts()
			var shared_letter: String = ""
			for letter: String in numbers:
				if !starters.has(letter) and board.letters.count(letter) >= 2:
					shared_letter = letter
					break
			check(!shared_letter.is_empty(), "The grid has a repeated unknown letter for keyboard tests")
			if shared_letter.is_empty():
				return
			var selected_index: int = board.letters.find(shared_letter)
			var matching_count: int = board.letters.count(shared_letter)
			var key := crossword_key(shared_letter)
			center_crossword_cell(root, selected_index)
			await click_control(root._tiles[selected_index])
			var selected_style := root._tiles[selected_index].get_theme_stylebox("panel") as StyleBoxFlat
			check(root.selected_cell == selected_index and selected_style.bg_color == main.PORTRAIT_UI_PALETTE.BUTTON_ORANGE and selected_style.border_color == main.PORTRAIT_UI_PALETTE.BUTTON_ORANGE_PRESSED, "Click highlights the selected cell in the standard orange")
			check(selected_style.get_border_width(SIDE_LEFT) == 2, "The focused cell keeps a two-unit border")
			var active_word: PackedInt32Array = root._word_cells[root._selected_word]
			for i: int in range(glyphs.size()):
				if i == selected_index or glyphs[i] == null:
					continue
				var style := root._tiles[i].get_theme_stylebox("panel") as StyleBoxFlat
				var in_active_word: bool = active_word.has(i)
				var fill: Color = main.PORTRAIT_UI_PALETTE.CROSSWORD_ACTIVE_WORD_FILL if in_active_word else Color.WHITE
				var border: Color = selected_style.border_color if in_active_word else main.PORTRAIT_UI_PALETTE.UI_BLUE_LIGHT_BORDER
				check(style.bg_color == fill and style.border_color == border, "Active word cells share the selected border and use a paler fill")
				check(style.get_border_width(SIDE_LEFT) == 1, "Every unfocused cell uses a one-unit border")
			var wrong_key: StageLetterButton
			for letter: String in Database.get_alphabet():
				if !GameSession.letters.has(letter):
					wrong_key = crossword_key(letter)
					main._press_letter(letter)
					main._press_letter(letter)
					break
			check(GameSession.get_remaining_attempts() == lives - 1, "A repeated wrong key consumed more than one attempt")
			check(attempts.remaining == 2, "A repeated wrong key spends only one heart")
			check(root.selected_cell == selected_index, "A wrong guess keeps the selected cell")
			await check_wrong_guess_feedback(wrong_key, root._tiles[selected_index], directory, "%s_%d" % [language, size.x])
			main._press_letter(shared_letter.to_lower())
			for i: int in range(glyphs.size()):
				if glyphs[i] == null:
					continue
				check(glyphs[i].visible == (initial_revealed[i] or i == selected_index), "A correct key reveals only the selected cell")
			check(!key.disabled and key._label.get_theme_color("font_color") == main.PORTRAIT_UI_PALETTE.SUCCESS_BORDER and !key._count_label.visible and is_zero_approx(key._face.material.get_shader_parameter("reveal")), "The first correct bounce begins in green on a white key before its counter is introduced")
			check(glyphs[selected_index].get_theme_color("font_color") == main.PORTRAIT_UI_PALETTE.SUCCESS_BORDER, "The newly revealed crossword letter turns green with its key")
			check(root._glyphs == glyphs and main._portrait_word_letter_bounce_active_count == 1, "Guess reuses cell nodes and animates only the selection")
			main._refresh_portrait_game_runtime_state()
			check(main._portrait_word_letter_bounce_active_count == 1, "Refresh interrupted an active letter animation")
			if !directory.is_empty() and DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(directory.path_join("crossword_counted_bounce_%s_%d.png" % [language, size.x]))
			await get_tree().create_timer(0.7).timeout
			check(main._portrait_word_letter_bounce_active_count == 0, "Letter animations did not complete")
			check(key._label.get_theme_color("font_color") == main.PORTRAIT_UI_PALETTE.TEXT_DARK and key._count_label.visible and key._count_label.text == str(matching_count - 1), "A reusable key restores dark text and shows its exact remaining count after the bounce")
			check(glyphs[selected_index].get_theme_color("font_color") == main.PORTRAIT_UI_PALETTE.TEXT_DARK, "The crossword letter returns to dark text when the key settles")
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				var frame: Image = get_viewport().get_texture().get_image()
				var hearts := attempts.get_child(0)
				var available := hearts.get_child(0).get_node("AttemptHeart") as TextureRect
				var spent := hearts.get_child(-1).get_node("AttemptHeart") as TextureRect
				var red: Color = frame.get_pixelv(Vector2i(available.get_global_rect().get_center()))
				var gray: Color = frame.get_pixelv(Vector2i(spent.get_global_rect().get_center()))
				check(red.r > red.g + 0.25 and absf(gray.r - gray.g) < 0.02 and absf(gray.g - gray.b) < 0.02 and gray.r < 0.85, "Available hearts are red and the spent heart is gray")
				var key_rect: Rect2 = key.get_global_rect()
				var upper_right: Color = frame.get_pixelv(Vector2i(key_rect.position + key_rect.size * Vector2(0.52, 0.16)))
				var upper_left: Color = frame.get_pixelv(Vector2i(key_rect.position + key_rect.size * Vector2(0.20, 0.16)))
				var lower_left: Color = frame.get_pixelv(Vector2i(key_rect.position + key_rect.size * Vector2(0.20, 0.83)))
				check(upper_right.r > 0.90 and upper_right.b + 0.035 < upper_left.b and upper_left.b + 0.10 < lower_left.b, "The key fades from orange near the upper right counter to white at the lower left")
				var badge_rect: Rect2 = key._count_badge.get_global_rect()
				check(key._count_badge.size.is_equal_approx(Vector2(19.0, 19.0)) and badge_rect.position.y < key_rect.position.y and badge_rect.end.x > key_rect.end.x, "The reusable key displays a 19-unit badge overlapping the top right corner")
				check(key._count_label.get_global_rect().get_center().is_equal_approx(badge_rect.get_center()) and key._count_label.get_theme_font_size("font_size") == 15 and key._count_label.get_theme_font("font") == key._label.get_theme_font("font") and key._count_label.has_node("DisplayTextShaderEffect"), "The badge centers a 15-unit digit with the keyboard font and hint text effects")
				var badge_tint: Color = main.PORTRAIT_UI_PALETTE.BUTTON_ORANGE_PRESSED
				var has_badge_tint: bool = false
				for offset: Vector2 in [Vector2(0.2, 0.5), Vector2(0.8, 0.5), Vector2(0.5, 0.8)]:
					var badge_pixel: Color = frame.get_pixelv(Vector2i(badge_rect.position + badge_rect.size * offset))
					has_badge_tint = has_badge_tint or badge_pixel.is_equal_approx(badge_tint)
				check(has_badge_tint, "The badge renders as a darker orange than the key face")
				if !directory.is_empty():
					frame.save_png(directory.path_join("crossword_revealed_%s_%d.png" % [language, size.x]))
			var misplaced_letter: String = ""
			var target_index: int = -1
			for i: int in range(glyphs.size()):
				if !GameSession.can_guess_cell(i) or crossword_key(board.letters[i]).letter_state != StageLetterButton.LetterState.NORMAL:
					continue
				if misplaced_letter.is_empty():
					misplaced_letter = board.letters[i]
				elif board.letters[i] != misplaced_letter:
					target_index = i
					break
			check(target_index >= 0, "The grid has two unknown codes for a misplaced guess")
			if target_index < 0:
				return
			var misplaced_count: int = board.letters.count(misplaced_letter)
			var misplaced_key := crossword_key(misplaced_letter)
			root.select_cell(target_index)
			await click_control(misplaced_key)
			check(!GameSession.revealed[target_index] and root.selected_cell == target_index and attempts.remaining == 1, "A misplaced guess spends an attempt and retains the selection")
			check(!misplaced_key.disabled and misplaced_key._label.get_theme_color("font_color") == main.PORTRAIT_UI_PALETTE.ERROR and is_zero_approx(misplaced_key._face.material.get_shader_parameter("reveal")) and !misplaced_key._count_label.visible and misplaced_key._count_label.text == str(misplaced_count), "A first misplaced letter turns red before its gradient and badge are introduced")
			var misplaced_glyph := root._tiles[target_index].find_child("WrongGuess", true, false) as Label
			check(is_instance_valid(misplaced_glyph) and misplaced_glyph.text == misplaced_letter, "A letter that belongs to another cell gets the same temporary glyph")
			if !directory.is_empty() and DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(directory.path_join("crossword_misplaced_orange_%s_%d.png" % [language, size.x]))
			var snapshot: Dictionary = GameSession.to_save_data()
			var tile_positions: Array = root._tiles.map(func(tile: Panel) -> Vector2: return tile.position)
			var stored: Dictionary = GameState._read_save_dictionary(GameState.SAVE_PATH)
			check(stored.active_single_player_session.data.has("crossword"), "Board entries were not written to the player save")
			main._clear()
			check(GameSession.restore_from_save_data(stored.active_single_player_session.data), "Saved board failed to restore")
			main.show_game_screen()
			await get_tree().process_frame
			check(GameSession.to_save_data() == snapshot and main._portrait_crossword != root, "Reopened stage lost its layout, reveal state or attempt count")
			check(!is_instance_valid(misplaced_glyph), "Leaving the grid discards the in-flight wrong guess glyph")
			check(main._portrait_attempt_indicators.remaining == 1, "Reopened stage restores the used markers")
			check(!is_instance_valid(pattern_motion) and !is_instance_valid(paper_pattern), "Reopening the stage removes both old pattern layers")
			var reopened_title := main._portrait_top_bar_content.find_child("GameLevelTitle", true, false) as Label
			check(is_instance_valid(reopened_title) and reopened_title != level_title and reopened_title.text == expected_title, "Reopened stage rebuilds the same level title")
			await get_tree().create_timer(1.6).timeout
			var reopened: Control = main._portrait_crossword
			check(reopened._tiles.map(func(tile: Panel) -> Vector2: return tile.position) == tile_positions, "Resume displays the same orientation")
			key = crossword_key(shared_letter)
			check(GameSession.revealed.count(true) == initial_revealed.count(true) + 1 and !key.disabled and key.remaining_count == matching_count - 1, "Resume restores starters, the guessed cell, and its counter")
			check(reopened._number_labels[selected_index].visible, "A restored open cell keeps its number until all matching cells are filled")
			check(reopened.selected_cell == GameSession.revealed.find(false), "Resume selects the first hidden cell")
			check(reopened._comment_label.text == GameSession.get_crossword_comments()[reopened._selected_word], "Resume restores the comment for the newly selected word")
			misplaced_key = crossword_key(misplaced_letter)
			check(!misplaced_key.disabled and misplaced_key._count_label.visible and misplaced_key.remaining_count == misplaced_count and misplaced_key._label.get_theme_color("font_color") == main.PORTRAIT_UI_PALETTE.TEXT_DARK and misplaced_key._face.material != null, "Resume restores the counted key with dark text and a gradient")
			for i: int in range(board.letters.size()):
				if board.letters[i] == shared_letter and !GameSession.revealed[i]:
					while reopened._waiting_for_next_word():
						await reopened.word_wave_finished
					reopened.select_cell(i)
					main._press_letter(shared_letter)
			check(key.disabled and key._count_label.visible and key._count_label.text == "1" and key._face.material != null, "The final occurrence holds the last counter and gradient during its bounce")
			key._start_feedback()
			if key._letter_bounce_tween != null:
				await key._letter_bounce_tween.finished
			check(key.disabled and !key._count_label.visible and key._face.material == null, "The last matching cell disables its key and clears its counter and gradient")
			for i: int in range(board.letters.size()):
				if board.letters[i] == shared_letter:
					check(!reopened._number_labels[i].visible, "Filling the last matching cell hides the number on every copy")
			var victory_wave: Tween
			if language == "en" and size.x == 690:
				for i: int in range(board.entries[0].text.length()):
					if !GameSession.revealed[i]:
						while reopened._waiting_for_next_word():
							await reopened.word_wave_finished
						reopened.select_cell(i)
						main._press_letter(board.letters[i])
				check(GameSession.is_active, "Solving only the original word finished the board")
				for _i: int in range(GameSession.revealed.count(false)):
					while reopened._waiting_for_next_word():
						await reopened.word_wave_finished
					if reopened.selected_cell < 0:
						break
					main._press_letter(board.letters[reopened.selected_cell])
				check(!GameSession.is_active and main.game_finished, "Solving the complete grid did not finish its stage")
				victory_wave = reopened._victory_wave
				check(victory_wave != null or main._portrait_crossword_victory_pending, "Solving the board starts or queues the victory wave")
				check(reopened.selected_cell == -1 and !reopened._comment_label.visible, "A completed grid clears the selection and comment")
			main._clear()
			await get_tree().process_frame
			check(!is_instance_valid(root), "Leaving the screen retained the previous crossword")
			check(!is_instance_valid(reopened), "Leaving the screen removes the active crossword")
			check(victory_wave == null or !victory_wave.is_valid(), "Leaving the screen cancels the active victory wave")
			check(!main._portrait_crossword_victory_pending, "Leaving the screen cancels the deferred victory animation")

	if selected != "visuals":
		await check_early_crossword_settings()
	if selected == "performance":
		return
	main.game_finished = false
	GameSession.start_round(WordData.new("GRID", 0.2, -1, -1))
	main.show_game_screen()
	await get_tree().process_frame
	check(main._portrait_game_entrance_active, "Close test must interrupt a running grid entrance")
	var closing_grid: Control = main._portrait_crossword
	main._clear()
	check(!main._portrait_game_entrance_active, "Closing the grid did not cancel its entrance")
	await get_tree().create_timer(1.6).timeout
	check(!is_instance_valid(closing_grid) and !main._portrait_game_entrance_active, "An old grid entrance survived screen closure")

func check_early_crossword_settings() -> void:
	main.game_finished = false
	GameSession.start_round(WordData.new("GRID", 0.2, -1, -1))
	main.show_game_screen()
	main._show_settings_popup()
	main._clear()
	main.show_game_screen()
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await get_tree().process_frame
	check(is_instance_valid(main._game_settings_popup) and !main._game_settings_popup.popup_root.visible
		and get_tree().get_first_node_in_group(&"settings_popup") == null, "An early request does not follow a replaced grid")
	main._clear()
	main.show_game_screen()
	main._show_settings_popup()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		check(!is_instance_valid(main._game_settings_popup), "Settings wait for the first crossword frame")
	await get_tree().process_frame
	await get_tree().process_frame
	check(is_instance_valid(main._game_settings_popup) and main._game_settings_popup.popup_root.visible
		and main._game_popup_request == &"", "The current grid opens its queued settings request")
	main._clear()
	await get_tree().process_frame
	check(!is_instance_valid(main._crossword_exit_popup), "Closing cancels remaining popup preparation")

func check_prepared_crossword_popups() -> void:
	var settings: CanvasLayer = main._game_settings_popup
	var exit_popup: CanvasLayer = main._crossword_exit_popup
	check(is_instance_valid(settings) and is_instance_valid(exit_popup), "The crossword prepares both popups before input")
	if !is_instance_valid(settings) or !is_instance_valid(exit_popup):
		return
	for popup: CanvasLayer in [settings, exit_popup]:
		check(!popup.popup_root.visible and !popup.is_in_group(main.PORTRAIT_MODAL_POPUP_GROUP), "Prepared popup is hidden and does not claim modal input")
	await RenderingServer.frame_post_draw
	var device := RenderingServer.get_rendering_device()
	var memory := device.get_memory_usage(RenderingDevice.MEMORY_TEXTURES) if device else 0
	main._show_settings_popup()
	if device != null:
		var frozen := settings.find_child("PopupBackdropSnapshot", true, false)
		check(frozen != null and frozen.texture is Texture2DRD, "Prepared settings use a GPU snapshot")
		if frozen != null:
			var frame_ref: WeakRef = weakref(frozen.texture)
			var peak := device.get_memory_usage(RenderingDevice.MEMORY_TEXTURES)
			print("POPUP_SNAPSHOT ", frozen.texture.get_size(), " texture_delta=", peak - memory)
			main._remove_settings_popup()
			check(frame_ref.get_ref() == null, "Closing releases the GPU frame immediately")
			await get_tree().create_timer(0.3).timeout
			main._show_settings_popup()
	check(get_tree().get_first_node_in_group(&"settings_popup") == settings, "Settings uses the prepared instance in the same frame")
	var guard: Control = main.POPUP_COMPONENT.opening_input_guard(settings.popup_root)
	check(guard.visible and guard.mouse_filter == Control.MOUSE_FILTER_STOP, "Reopening reinstates the input guard")
	main._remove_settings_popup()
	main._show_settings_popup()
	# Stage and close-button tweens finish on separate frames at low FPS.
	var opening_deadline := get_tree().create_timer(1.0)
	while guard.visible and opening_deadline.time_left > 0.0:
		await get_tree().process_frame
	check(get_tree().get_first_node_in_group(&"settings_popup") == settings and !guard.visible, "Closing during the entrance and reopening releases input")
	main._remove_settings_popup()
	await get_tree().create_timer(0.3).timeout
	main._request_crossword_exit()
	if RenderingServer.get_rendering_device() != null:
		var exit_frame := exit_popup.find_child("PopupBackdropSnapshot", true, false)
		check(exit_frame != null, "Exit covers the same crossword")
		await get_tree().create_timer(0.55).timeout
		var frozen_calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		get_viewport().size_changed.emit()
		check(!is_instance_valid(exit_frame) or exit_frame.texture == null, "Resize drops the old backdrop")
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		print("POPUP_SNAPSHOT exit frozen/live calls=", frozen_calls, "/", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	check(get_tree().get_first_node_in_group(&"exit_game_popup") == exit_popup, "Exit uses the prepared instance in the same frame")
	check(main._crossword_exit_counter.heart_count_label.text == "%d / %d" % [GameState.get_hearts(), GameState.MAX_HEARTS], "Prepared exit refreshes the live ticket ratio")
	main._on_timer_heart_recovered()
	var bounce: Tween = main._crossword_exit_counter_bounce
	main._cancel_exit_game_popup()
	check(bounce != null and !bounce.is_valid(), "Closing a prepared exit popup cancels the ticket animation")
	await get_tree().create_timer(0.2).timeout
	check(get_tree().get_first_node_in_group(&"exit_game_popup") == null and !exit_popup.popup_root.visible, "Cancelling exit returns the popup to its hidden state")

func grid_touch(index: int, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	get_viewport().push_input(event, true)

func grid_motion(index: int, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = point
	get_viewport().push_input(event, true)

func check_grid_gestures(board: RefCounted, size: Vector2i) -> void:
	var grid := preload("res://scripts/ui/portrait_crossword.gd").new()
	add_child(grid)
	var field := FlashStagePanel.new()
	field.fill_color = Color.TRANSPARENT
	field.stage_rect = Rect2(0, 120, 480, 300)
	grid.add_child(field)
	grid.build(board, field, 490, PackedStringArray())
	var hidden := []
	hidden.resize(board.letters.size())
	hidden.fill(false)
	grid.set_input_enabled(true)
	grid.refresh(hidden)
	await get_tree().process_frame
	var clip := grid._grid_clip.get_global_rect()
	check(absf(clip.position.x) < 0.1 and absf(clip.end.x - grid.get_viewport_rect().size.x) < 0.1,
		"Wide crossword reaches both screen edges")
	var center := clip.get_center()
	var selected := grid.selected_cell
	check(grid._grid_scroll_limit.x > 0 and is_equal_approx(grid._grid.scale.x * grid.TILE_SIZE, grid.MIN_TILE_SIZE),
		"A wide save scrolls horizontally without shrinking below the initial minimum")
	grid._set_grid_scroll(Vector2(grid._grid_scroll_limit.x * 0.5, 0.0))
	var fade: Vector2 = grid._edge_material.get_shader_parameter("fade_pixels")
	check(is_zero_approx(fade.x) and grid._edge_overlay.visible == (fade.y > 0.0),
		"Horizontal overflow alone does not activate the paper mask")
	grid._set_grid_scroll(grid._grid_scroll_limit * 0.5)
	var anchor := grid._grid.get_global_transform().affine_inverse() * center
	var span := Vector2(50, 0)
	grid_touch(2, center - span, true)
	grid_touch(5, center + span, true)
	grid_motion(2, center - span * 2)
	grid_motion(5, center + span * 2)
	check((grid._grid.get_global_transform() * anchor).distance_to(center) < 0.1,
		"Zoom keeps the grid point between both fingers")
	grid_motion(5, center + span * 4)
	check(is_equal_approx(grid._grid.scale.x, grid.GRID_MAX_SCALE), "Pinch stops at maximum zoom")
	grid_touch(2, center - span * 2, false)
	var before := grid._grid_scroll
	grid_motion(5, center + span * 4 - Vector2(35, 40))
	grid_touch(5, center + span * 4 - Vector2(35, 40), false)
	check(grid._grid_scroll.x > before.x and grid._grid_scroll.y > before.y and grid.selected_cell == selected,
		"One remaining finger pans diagonally without selecting a cell")
	await drag_crossword(center, -Vector2.ONE * 5000)
	check(grid._grid_scroll.is_equal_approx(grid._grid_scroll_limit), "Both axes clamp at the far corner")
	grid.show_selected_cell()
	check(clip.encloses(grid._tiles[selected].get_global_rect()), "Selection scrolls into view at maximum zoom")
	var directory := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !directory.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join("crossword_zoom_%d.png" % size.x))
	grid_touch(0, center - span, true)
	grid_touch(1, center + span, true)
	grid_motion(1, center - span + Vector2(5, 0))
	grid_touch(1, center - span + Vector2(5, 0), false)
	grid_touch(0, center - span, false)
	check(is_equal_approx(grid._grid.scale.x, grid.GRID_MIN_SCALE), "Pinch stops at minimum zoom")
	grid.queue_free()
	await get_tree().process_frame

func test_crossword_scroll() -> void:
	var crossword = GameSession.WORD_CROSSWORD
	var candidates: Array = [{"text": "AXXXXXXXX", "difficulty": 0.5}, {"text": "ZZZZZZZZH", "difficulty": 0.5}]
	var board: RefCounted = crossword.build("ABCDEFGHIJKL", 0.5, candidates, 3)
	check(board.should_transpose() and board.bounds.size.y == 9 and board.entries.size() == 2,
		"The generator accepts nine columns and rejects a crossing that would widen the whole grid")
	var saved: Array = board.entries.duplicate(true)
	saved.append({"text": "ZZZZZZZZH", "x": 7, "y": -8, "vertical": true})
	var legacy: RefCounted = crossword.restore("ABCDEFGHIJKL", saved)
	check(legacy != null and legacy.entries == saved and legacy.bounds.size.y == 17,
		"A wider saved layout still restores with all its cells")
	for size: Vector2i in MATRIX.sizes(Vector2i(720, 1280)):
		get_window().min_size = size
		get_window().size = size
		get_window().content_scale_size = Vector2i(960, 1600) if size.x == 690 else size
		await get_tree().process_frame
		main.game_finished = false
		GameSession.start_round(WordData.new("CROSSWORD PRACTICE", 0.5, -1, -1))
		main.show_game_screen()
		await get_tree().create_timer(1.6).timeout
		var grid: Control = main._portrait_crossword
		var clip: Rect2 = grid._grid_clip.get_global_rect()
		var fit: float = grid._grid_clip.get_global_transform().get_scale().y
		var selected: int = grid.selected_cell
		var last: int = GameSession.revealed.rfind(false)
		var grid_x: float = grid._grid.global_position.x
		var tile: Panel = grid._tiles[0]
		var y_offset: float = grid.GRID_VERTICAL_PADDING * fit + tile.get_global_rect().size.y * 0.5
		check(grid._grid_scroll_limit.y > y_offset / fit and clip.encloses(grid._tiles[selected].get_global_rect())
			and tile.get_global_rect().size.y >= 44.0 * fit - 0.01, "A tall grid keeps its minimum cell size and starts with the selection visible")
		await drag_crossword(clip.get_center(), Vector2(15.0, -y_offset))
		check(is_equal_approx(grid._grid_scroll.y, y_offset / fit) and is_equal_approx(grid._grid.global_position.x, grid_x)
			and grid.selected_cell == selected, "A finger drag moves only the grid vertically and leaves selection intact")
		if DisplayServer.get_name() != "headless":
			var edge_logical := Vector2(tile.get_global_rect().get_center().x, clip.position.y)
			var edge := Vector2i((get_viewport().get_stretch_transform() * edge_logical).round())
			# Simulate a clip rounded out beyond the fractional shader boundary.
			var bounds: Vector2 = grid._edge_material.get_shader_parameter("edges")
			# Sample one row inside the nominal last row so the GPU always draws it.
			var bottom := roundi(bounds.y) - 2
			grid._edge_material.set_shader_parameter("edges", Vector2(bounds.x, bottom + 0.25))
			await RenderingServer.frame_post_draw
			var masked: Image = get_viewport().get_texture().get_image()
			grid._edge_material.set_shader_parameter("edges", bounds)
			grid._edge_overlay.hide()
			await RenderingServer.frame_post_draw
			var unmasked: Image = get_viewport().get_texture().get_image()
			grid._grid.hide()
			await RenderingServer.frame_post_draw
			var paper: Image = get_viewport().get_texture().get_image()
			grid._grid.show()
			grid._set_grid_scroll(grid._grid_scroll)
			var inside: Vector2i = edge + Vector2i(0, 12)
			var faded: Color = masked.get_pixelv(inside)
			var full: Color = unmasked.get_pixelv(inside)
			var background: Color = paper.get_pixelv(inside)
			var seam := false
			for x in range(edge.x - 32, edge.x + 33):
				var point := Vector2i(x, bottom)
				if masked.get_pixelv(point) == unmasked.get_pixelv(point) and masked.get_pixelv(point) != paper.get_pixelv(point):
					seam = true
					break
			check(!seam, "The bottom fade covers the last clipped row at %s" % size)
			check(masked.get_pixelv(edge - Vector2i(0, 12)) == paper.get_pixelv(edge - Vector2i(0, 12))
				and faded != background and faded != full,
				"The GPU blends at the rendered grid edge and clips outside at %s" % size)
			var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
			if !directory.is_empty():
				masked.save_png(directory.path_join("crossword_scroll_mask_%d.png" % size.x))
		# A tall board can scroll farther than one viewport. Drag past the
		# bottom in screen units to exercise clamping at every aspect ratio.
		var to_bottom := Vector2(0.0, -(grid._grid_scroll_limit.y + grid.GRID_VERTICAL_PADDING) * fit)
		await drag_crossword(clip.get_center(), to_bottom)
		check(is_equal_approx(grid._grid_scroll.y, grid._grid_scroll_limit.y) and clip.encloses(grid._tiles[last].get_global_rect()),
			"The grid stops when the last cell is fully visible")
		main._press_letter(GameSession.letters[selected])
		check(GameSession.revealed[selected] and clip.encloses(grid._tiles[grid.selected_cell].get_global_rect()),
			"Typing after panning brings the current word back into view and advances selection")
		await drag_crossword(clip.get_center(), to_bottom)
		await click_control(grid._tiles[last])
		check(grid.selected_cell == last, "A tap selects the visible cell after the grid has scrolled")
		main._clear()
		await get_tree().process_frame
		await check_grid_gestures(legacy, size)

func test_crossword_selection() -> void:
	main.game_finished = false
	# These fixed English words need the English keyboard and starter rules even in a RU-only run.
	GameState.set_word_language("en")
	Database.load_languages(GameState.interface_language, "en")
	GameSession.start_round(WordData.new("C AT", 0.2, -1, -1))
	var board: RefCounted = GameSession.WORD_CROSSWORD.restore("C AT", [
		{"text": "C AT", "x": 0, "y": 0, "vertical": false},
		{"text": "ABLE", "x": 2, "y": 0, "vertical": true},
		{"text": "ELK", "x": 1, "y": 2, "vertical": false},
	])
	check(board != null, "Selection fixture must form a valid crossword")
	if board == null:
		return
	GameSession.crossword = board
	GameSession.letters = board.letters
	GameSession._set_crossword_starters([])
	GameSession.revealed.clear()
	for letter: String in board.letters:
		GameSession.revealed.append(GameSession.WORD_CROSSWORD.is_separator(letter))
	main.show_game_screen()
	await get_tree().create_timer(1.6).timeout
	var grid: Control = main._portrait_crossword
	check(is_instance_valid(grid) and grid._input_enabled, "The selection fixture accepts input after the entrance")
	var first: int = board.cells[Vector2i.ZERO]
	var space: Panel = grid._tiles[board.cells[Vector2i(1, 0)]]
	var space_style := space.get_theme_stylebox("panel") as StyleBoxFlat
	check(space_style != null and space_style.bg_color == main.PORTRAIT_UI_PALETTE.CROSSWORD_SPACE_FILL, "A space has the filled gray cell style")
	check(space.get_child_count() == 0 and space.mouse_filter == Control.MOUSE_FILTER_IGNORE, "A space has no number, letter, or input")
	var shared_start: int = board.cells[Vector2i(2, 0)]
	var last: int = board.cells[Vector2i(3, 0)]
	check(grid._tiles[first].position.y == grid._tiles[last].position.y, "A tied longest word already runs vertically, so the board keeps its orientation")
	check(grid.selected_cell == first and !grid._comment_label.visible, "The initial cell with no catalog comment shows no text")
	grid._comments = PackedStringArray(["First word comment", "Second word comment", ""])
	grid._sync_comment()
	check(grid._comment_label.text == "First word comment", "The first selected word displays its comment")
	await click_control(grid._tiles[first])
	check(grid._selected_word == 0 and grid.selected_cell == first, "Clicking a selected non-crossing cell keeps its word")
	await click_control(grid._tiles[shared_start])
	check(grid._selected_word == 0 and grid.selected_cell == shared_start, "Selecting a new crossing cell keeps the current word")
	grid.select_cell(shared_start)
	var comment_transition: Tween = grid._comment_tween
	check(comment_transition != null and grid._comment_label.text == "First word comment", "Changing focus keeps the old comment while it fades")
	if comment_transition != null:
		comment_transition.pause()
		comment_transition.custom_step(grid._comment_fade_duration * 0.5)
		check(grid._comment_fade.opacity > 0.0 and grid._comment_fade.opacity < 1.0, "The outgoing comment has intermediate opacity")
	grid.select_cell(shared_start)
	check(comment_transition != null and !comment_transition.is_valid(), "Rapid reselection cancels the pending comment swap")
	if grid._comment_tween != null:
		grid._comment_tween.custom_step(1.0)
	check(grid._comment_label.text == "First word comment" and is_equal_approx(grid._comment_fade.opacity, 1.0), "The latest selection restores its comment at full opacity")
	await click_control(grid._tiles[shared_start])
	check(grid._selected_word == 1 and grid.selected_cell == shared_start and grid._target_comment == "Second word comment", "Clicking the selected crossing cell switches word and comment")
	await click_control(grid._tiles[shared_start])
	check(grid._selected_word == 0 and grid.selected_cell == shared_start and grid._target_comment == "First word comment", "Clicking the crossing again switches back")
	await click_control(grid._tiles[first])
	await swipe_comment(grid, Vector2(5, 0))
	await swipe_comment(grid, Vector2(15, 100), true)
	await swipe_comment(grid, Vector2(-100, 0), true, true)
	check(grid._selected_word == 0, "A tap, vertical drag or canceled gesture does not switch words")
	await swipe_comment(grid, Vector2(-100, 0), true)
	check(grid._selected_word == 1 and grid.selected_cell == shared_start and grid._target_comment == "Second word comment", "A left swipe selects the next word even at a crossing")
	await swipe_comment(grid, Vector2(100, 0))
	check(grid._selected_word == 0 and grid.selected_cell == first, "A right drag returns to the previous word")
	await swipe_comment(grid, Vector2(100, 0), true)
	check(grid._selected_word == 2 and grid._target_comment.is_empty(), "A right swipe wraps to a word without a comment")
	await swipe_comment(grid, Vector2(-100, 0))
	check(grid._selected_word == 0 and grid.selected_cell == first, "A left drag on the empty comment area wraps to the first word")
	var comment_rect: Rect2 = grid._comment_label.get_global_rect()
	var swipe_rect: Rect2 = grid._comment_swipe_area.get_global_rect()
	var above := Vector2(comment_rect.get_center().x, (comment_rect.position.y + swipe_rect.position.y) * 0.5)
	await swipe_comment(grid, Vector2(-100, 0), true, false, above)
	check(grid._selected_word == 1, "A swipe starting above the text selects the next word")
	var below := Vector2(comment_rect.get_center().x, (comment_rect.end.y + swipe_rect.end.y) * 0.5)
	await swipe_comment(grid, Vector2(100, 0), true, false, below)
	check(grid._selected_word == 0 and grid.selected_cell == first, "A swipe starting below the text returns to the previous word")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_C
	key.unicode = "C".unicode_at(0)
	get_viewport().push_input(key)
	check(GameSession.revealed[first] and grid.selected_cell == shared_start, "Keyboard input works without a click and advances past the separator")
	await click_control(grid._tiles[last])
	main._press_letter("T")
	check(grid.selected_cell == shared_start, "Guessing the last cell wraps to the first hidden cell of the same word")
	await get_tree().create_timer(0.5).timeout
	main._press_letter("A")
	check(GameSession.is_active and main._portrait_word_letter_bounce_active_count == 1
		and grid._glyphs[shared_start].scale.x < 1.0 and grid._glyphs[first].scale.is_equal_approx(Vector2.ONE)
		and grid.has_pending_word_wave() and grid._word_wave == null, "The final guessed letter bounces alone while the word wave waits")
	var wave_deadline := get_tree().create_timer(2.0)
	while grid._word_wave == null and wave_deadline.time_left > 0.0:
		await get_tree().process_frame
	var wave: Tween = grid._word_wave
	check(wave != null and main._portrait_word_letter_bounce_active_count == 0 and grid._glyphs[shared_start].scale.is_equal_approx(Vector2.ONE), "The word wave starts when the final letter returns to its resting scale")
	if wave == null:
		main._clear()
		return
	wave.pause()
	var next_cell: int = board.cells[Vector2i(2, 1)]
	check(grid.selected_cell == shared_start and grid._comment_label.text == "First word comment", "The solved word keeps its focus and comment as the wave starts")
	await click_control(grid._tiles[next_cell])
	await swipe_comment(grid, Vector2(100, 0), true)
	main._press_letter("B")
	check(grid.selected_cell == shared_start and !GameSession.revealed[next_cell], "Click, swipe and guesses cannot move focus during a completed word's wave")
	var step: float = grid._wave_step
	wave.custom_step(step * 0.5)
	check(grid._tiles[first].scale.x > 1.0 and grid._glyphs[first].scale == Vector2.ONE
		and grid._tiles[first].z_index > grid._tiles[shared_start].z_index
		and grid._tiles[shared_start].scale == Vector2.ONE and grid._tiles[last].scale == Vector2.ONE, "The wave scales the first cell without scaling its letter again")
	wave.custom_step(step)
	check(grid._tiles[shared_start].z_index > grid._tiles[first].z_index, "The next cell draws above the previous bouncing cell")
	check(grid._tiles[shared_start].scale.x > 1.0 and grid._tiles[last].scale == Vector2.ONE, "The wave advances past the separator to the next cell")
	wave.custom_step(step)
	check(grid._tiles[last].scale.x > 1.0, "The last cell participates in the wave")
	main._refresh_portrait_game_runtime_state()
	check(grid._word_wave == wave and grid._word_wave_queue.is_empty(), "Refreshing a completed word does not replay its wave")
	check(grid.selected_cell == shared_start and grid._comment_label.text == "First word comment", "The old focus remains while the last letter is still bouncing")
	wave.custom_step(grid._bounce_grow - wave.get_total_elapsed_time())
	check(grid._tiles[first].scale.is_equal_approx(grid._cell_wave_scale), "The first cell reaches the full bounce peak")
	wave.custom_step(1.0)
	for cell: int in [first, shared_start, last]:
		check(grid._tiles[cell].z_index == 0, "The word wave restores the cell draw order")
	check(grid._tiles[first].scale == Vector2.ONE and grid._tiles[shared_start].scale == Vector2.ONE and grid._tiles[last].scale == Vector2.ONE, "The wave restores each cell to its resting size")
	check(grid.selected_cell == next_cell and grid._target_comment == "Second word comment", "The finished wave selects the first hidden cell of the next word and starts its comment transition")
	if grid._comment_tween != null:
		grid._comment_tween.custom_step(grid._comment_fade_duration * 1.5)
	check(grid._comment_label.text == "Second word comment" and grid._comment_fade.opacity > 0.0 and grid._comment_fade.opacity < 1.0, "The new comment appears after the previous text has faded out")
	check(grid._tiles[first].get_theme_stylebox("panel").bg_color == Color.WHITE, "A revealed cell outside the active word returns to white")
	check(grid._tiles[shared_start].get_theme_stylebox("panel").bg_color == main.PORTRAIT_UI_PALETTE.CROSSWORD_ACTIVE_WORD_FILL, "A revealed crossing uses only the active word's pale fill")
	await swipe_comment(grid, Vector2(100, 0), true)
	check(grid._selected_word == 2, "Word navigation skips completed words after the wave")
	await swipe_comment(grid, Vector2(-100, 0), true)
	check(grid._selected_word == 1 and grid.selected_cell == next_cell, "Word navigation selects the first remaining cell")
	main._press_letter("B")
	check(grid.selected_cell == board.cells[Vector2i(2, 2)], "Selection advances to the next vertical cell")
	main._press_letter("L")
	check(grid.selected_cell == board.cells[Vector2i(2, 3)], "Guessing a crossing cell continues in the current word")
	main._press_letter("E")
	check(grid._selected_word == 1 and grid.has_pending_word_wave(), "Finishing the vertical word defers focus again")
	await get_tree().create_timer(0.5).timeout
	var vertical_wave: Tween = grid._word_wave
	check(vertical_wave != null and vertical_wave != wave, "The vertical word starts its own wave after the previous feedback")
	main._clear()
	await get_tree().process_frame
	check(!is_instance_valid(grid) and (vertical_wave == null or !vertical_wave.is_valid()), "Leaving the screen cancels the remaining wave")
	main.show_game_screen()
	var restored: Control = main._portrait_crossword
	check(restored.primary_word_completed_in_grid() and !restored.has_pending_word_wave(), "Reopening a completed word does not replay its wave")
	main._clear()
	await get_tree().process_frame

func test_crossword_starters() -> void:
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	main.single_player_active_level_index = 0
	main.single_player_active_word_slot = -1
	for language: String in MATRIX.languages():
		GameState.interface_language = language
		GameState.set_word_language(language)
		Database.load_languages(language, language)
		var theme: int = Database.get_theme_index_by_id(1)
		var word_text: String = "ДРИБЛИНГ" if language == "ru" else "DRIBBLING"
		var word: WordData
		for entry: Dictionary in Database.get_words_by_index(theme):
			if entry.text == word_text:
				word = WordData.new(word_text, entry.difficulty, theme, entry.index, entry.id)
				break
		check(word != null, "The starter fragment test uses a real catalog word")
		if word == null:
			return
		for size: Vector2i in MATRIX.sizes():
			get_window().min_size = size
			get_window().size = size
			get_window().content_scale_size = size
			await get_tree().process_frame
			main.game_finished = false
			GameSession.start_round(word)
			var cells: PackedInt32Array = GameSession.crossword_starter_cells
			var suffix_start: int = word_text.length() - 3
			check(cells == PackedInt32Array(range(suffix_start, word_text.length())), "The recognizable %s suffix opens three adjacent cells" % language)
			if cells.size() != 3:
				return
			check(GameSession.revealed.count(true) == 3 and GameSession.get_remaining_attempts() == GameSession.attempt_limit and GameSession.correct_letters.is_empty() and !GameSession.open_hint_used, "Only the free starter cells are open")
			main.show_game_screen()
			await get_tree().create_timer(1.6).timeout
			var grid: Control = main._portrait_crossword
			var word_span: Vector2 = grid._tiles[word_text.length() - 1].position - grid._tiles[0].position
			check(word_span.x == 0.0 and word_span.y > 0.0, "A one-word grid is displayed vertically in reading order")
			check(grid.find_child("CrosswordStarterCodes", true, false) == null, "The theme title has no separate starter pairs")
			for cell: int in cells:
				check(grid._glyphs[cell].visible, "The given letter is visible directly in its cell")
			var first_letter: String = GameSession.letters[cells[0]]
			check(grid.selected_cell == 0, "A revealed suffix does not move the initial selection away from the first letter")
			check(grid._tiles[cells[0]].get_theme_stylebox("panel").border_color == main.PORTRAIT_UI_PALETTE.BUTTON_ORANGE_PRESSED, "A revealed cell in the active word uses its orange border")
			var target: int = word_text.find(first_letter)
			await click_control(grid._tiles[target])
			var repeated_key := crossword_key(first_letter)
			var given_key := crossword_key(GameSession.letters[cells[2]])
			check(repeated_key.remaining_count == 1 and !repeated_key.disabled and given_key.disabled, "Only the given letters with open positions can be entered")
			var wrong_key := crossword_key("А" if language == "ru" else "Z")
			await click_control(wrong_key)
			check(GameSession.mistakes == 1 and wrong_key.disabled and !GameSession.revealed[target] and grid.selected_cell == target, "A wrong letter on a given code spends an attempt and keeps the selection")
			var misplaced_key := crossword_key(word_text[0])
			await click_control(misplaced_key)
			check(GameSession.mistakes == 2 and !misplaced_key.disabled and misplaced_key.remaining_count > 0 and !GameSession.revealed[target], "A misplaced letter on a given code spends an attempt and stays available")
			await click_control(crossword_key(first_letter))
			check(GameSession.revealed[target], "A given code is copied through the keyboard")
			var snapshot: Dictionary = GameSession.to_save_data()
			main._clear()
			check(GameSession.restore_from_save_data(snapshot) and GameSession.to_save_data() == snapshot, "Resume uses the saved starters")
			await get_tree().process_frame
			if size.x == 960:
				var legacy: Dictionary = snapshot.duplicate(true)
				var legacy_cell: int = cells[2]
				legacy.crossword_starter_cells = [legacy_cell]
				legacy.revealed[legacy_cell] = false
				check(GameSession.restore_from_save_data(legacy) and GameSession.revealed == snapshot.revealed, "A legacy clue from the removed row is now visible on the board")
				legacy.revealed.fill(true)
				legacy.revealed[legacy_cell] = false
				check(GameSession.restore_from_save_data(legacy) and GameSession.can_guess_cell(legacy_cell), "Restoring a legacy clue leaves the final move playable")
	GameSession.start_round(WordData.new("QUART", 0.2, -1, -1))
	check(GameSession.revealed.count(true) == 2, "A word without a recognized fragment still opens two letters")
	# These fixed English words need the English keyboard and starter rules even in a RU-only run.
	GameState.set_word_language("en")
	Database.load_languages(GameState.interface_language, "en")
	GameSession.start_round(WordData.new("SHIP", 0.2, -1, -1))
	check(GameSession.revealed == [true, true, false, false], "A short word with a useful fragment keeps two cells for the player")
	main.show_game_screen()
	check(main._portrait_crossword.selected_cell == 2, "Initial selection skips a revealed prefix and stops at the first hidden cell")
	main._clear()
	GameSession.start_round(WordData.new("QUAD", 0.2, -1, -1))
	check(GameSession.revealed.count(true) == 1, "A short word without a fragment opens one letter")

func pattern(clip: Control, motion: Control, textures: Array, color: Color = Color.WHITE, speed: float = 1.0) -> void:
	main._layout_multi_theme_pattern(clip, motion, textures, color, 1.0, 1.0, speed, 0.05, 0.35)

func test_pattern_reuse() -> void:
	var clip := Control.new()
	add_child(clip)
	clip.size = Vector2(480, 800)
	var motion := Control.new()
	clip.add_child(motion)
	var texture := GradientTexture2D.new()
	var textures: Array = [texture]
	pattern(clip, motion, textures)
	var nodes: Array[Node] = motion.get_children()
	var tween: Tween = motion.get_meta("pattern_move_tween")
	await get_tree().create_timer(0.1).timeout
	var position_before: Vector2 = motion.position
	pattern(clip, motion, textures)
	check(motion.get_children() == nodes, "Identical pattern recreated nodes")
	check(motion.get_meta("pattern_move_tween") == tween and motion.position == position_before, "Identical pattern restarted movement")
	clip.size.y += 300.0
	pattern(clip, motion, textures)
	check(motion.get_child(0) == nodes[0] and motion.get_child_count() > nodes.size(), "Growing pattern failed to reuse prefix")
	check(motion.get_meta("pattern_move_tween") == tween and motion.position == position_before, "Resize reset movement")
	clip.size.y = 400.0
	pattern(clip, motion, textures, Color(0.2, 0.4, 0.6, 0.5))
	check(motion.get_child(0) == nodes[0] and motion.get_child_count() < nodes.size(), "Shrinking pattern failed to reuse prefix")
	check(is_equal_approx(motion.get_child(0).modulate.r, 0.2), "Pattern color cache stayed stale")
	var replacement := GradientTexture2D.new()
	textures[0] = replacement
	pattern(clip, motion, textures)
	check(motion.get_child(0).texture == replacement, "Texture change did not invalidate cache")
	pattern(clip, motion, textures, Color.WHITE, 2.0)
	check(motion.get_meta("pattern_move_tween") != tween and !tween.is_valid(), "Changed speed kept old movement")
	clip.free()

func receipt(target: String, granted: bool = false) -> Dictionary:
	return {"context":"final", "target":target, "amount":10, "granted":granted}

func on_balance_changed(_balance: int) -> void:
	balance_notifications += 1

func test_receipt_compaction() -> void:
	GameState.soft_currency_changed.connect(on_balance_changed)
	GameState.single_player_resume_states = {}
	GameState.active_single_player_session = {}
	GameState.pending_single_player_reward = {}
	GameState.soft_currency = 100
	var legacy: Dictionary = {}
	for i: int in range(1000):
		legacy["paid:%d" % i] = receipt("target:%d" % i, true)
	legacy["paid-retry"] = receipt("target:0")
	legacy["late"] = receipt("old-unresolved")
	legacy["late-retry"] = receipt("old-unresolved")
	legacy["other"] = receipt("other-unresolved")
	GameState._load_rewarded_double_requests(legacy)
	check(GameState.rewarded_double_requests.size() == 3, "Legacy paid targets or their retries survived compaction")
	check(GameState.claim_rewarded_double_request("paid-retry").is_empty(), "Compacted paid retry granted again")
	check(GameState.save_game(), "Could not persist compacted receipts")
	GameState.load_game()
	check(GameState.rewarded_double_requests.size() == 3, "Reload discarded unresolved receipts")
	var result: Dictionary = GameState.claim_rewarded_double_request("late")
	check(result.get("amount") == 10 and !result.get("is_current"), "Late migrated receipt lost original payout")
	check(GameState.rewarded_double_requests.size() == 1 and GameState.rewarded_double_requests.has("other"), "Completed target did not remove all retries")
	GameState.load_game()
	check(GameState.claim_rewarded_double_request("late-retry").is_empty(), "Reload allowed paid retry")
	check(GameState.get_soft_currency() == 110, "Paid retry changed balance")
	var notifications_before: int = balance_notifications
	GameState._save_blocked_by_future_version = true
	check(GameState.claim_rewarded_double_request("other").is_empty(), "Failed save reported successful payout")
	check(GameState.get_soft_currency() == 110 and GameState.rewarded_double_requests.has("other"), "Failed save lost balance or receipt")
	check(balance_notifications == notifications_before, "Failed save notified UI of uncommitted payout")
	GameState._save_blocked_by_future_version = false
	check(GameState.claim_rewarded_double_request("other").get("amount") == 10, "Receipt could not retry after save failure")
	check(GameState.rewarded_double_requests.is_empty(), "Completed history kept growing")
	# Current offers must retain their double-claimed flag after receipt removal.
	GameState.pending_single_player_reward = GameState._normalize_pending_single_player_reward({
		"language":"ru", "level_index":4, "word_count":3, "amount":35,
	})
	GameState.claim_pending_single_player_reward()
	var request_id: String = GameState.begin_rewarded_double_request("final")
	var retry_id: String = GameState.begin_rewarded_double_request("final")
	check(!request_id.is_empty() and !retry_id.is_empty(), "Current offer did not create receipts")
	GameState._save_blocked_by_future_version = true
	check(GameState.claim_rewarded_double_request(request_id).is_empty(), "Current offer committed failed save")
	check(!GameState.pending_single_player_reward.get("double_claimed", false), "Failed save left current offer claimed")
	GameState._save_blocked_by_future_version = false
	check(GameState.claim_rewarded_double_request(request_id).get("amount") == 35, "Current offer amount changed")
	GameState.load_game()
	check(GameState.begin_rewarded_double_request("final").is_empty(), "Compaction allowed a new show for paid offer")
	check(GameState.claim_rewarded_double_request(retry_id).is_empty(), "Current retry paid twice after restart")
	check(GameState.rewarded_double_requests.is_empty(), "Current completed target remained on disk")

func run() -> void:
	GameState.interface_language = "ru"
	GameState.word_language = "ru"
	GameState.guided_onboarding_completed = true
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	Database.load_languages("ru", "ru")
	var selected := OS.get_environment("HANGMAN_TEST_CASE")
	if selected != "saves":
		await test_runtime_ui(selected)
	if selected in ["", "saves"]:
		test_receipt_compaction()
	print("RUNTIME_OPTIMIZATIONS ", JSON.stringify({"checks": checks, "failures": failures}))
	get_tree().quit(0 if failures.is_empty() else 1)

func test_runtime_ui(selected: String) -> void:
	main = load("res://scenes/Main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	# Intermediate animation assertions need the game's normal frame/time ratio.
	Engine.time_scale = 1.0
	await test_crossword(selected)
	if selected != "performance":
		await test_crossword_scroll()
		await test_crossword_selection()
		await test_crossword_starters()
	if selected != "visuals":
		await test_pattern_reuse()
	# Let asynchronous scene/texture loads and deferred Home work finish.
	await get_tree().create_timer(8.0).timeout
	main.queue_free()
	await get_tree().process_frame
