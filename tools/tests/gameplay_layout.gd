extends Node

const MATRIX = preload("res://tools/tests/test_matrix.gd")

class TestUI:
	extends "res://scripts/main_portrait.gd"
	func _ready() -> void:
		_build_root()
		_clear()
	func _prepare_portrait_game_entrance() -> void:
		pass
var main: TestUI
var checks: int = 0
var failures: Array[String] = []

func check(value: bool, label: String) -> void:
	checks += 1
	if !value:
		failures.append(label)

func build(word: String, mistakes: int = 0, theme_index: int = -1) -> void:
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	GameSession.start_round(WordData.new(word, 0.2, theme_index, -1))
	GameSession.mistakes = mistakes
	main.show_game_screen()
	main._portrait_game_entrance_active = false
	main.last_result_data = {}
	GameSession.is_active = false

func _ready() -> void:
	call_deferred("run")

func check_text_fit(label: Label, context: String) -> void:
	var font := label.get_theme_font("font")
	var ink := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size"))
	check(!label.text.is_empty() and ink.x <= label.size.x + 1.0 and label.get_visible_line_count() == label.get_line_count(),
		"%s: text fits (%s, width %.1f / %.1f)" % [context, label.text, ink.x, label.size.x])

func check_keyboard_layout(language: String, size: Vector2i) -> void:
	var is_russian: bool = language == "ru"
	build("АБВА" if is_russian else "ABBA")
	GameSession.is_active = true
	GameSession.correct_letters.append("А" if is_russian else "A")
	GameSession.revealed[0] = true
	GameSession.wrong_letters.append("Й" if is_russian else "Q")
	main._refresh_portrait_game_keyboard()
	var background: Control = main.content.get_node("PortraitGameBackground")
	var background_rect: Rect2 = background.get_global_rect()
	check(background.has_node("PortraitGameBackgroundGradient") and !background.has_node("PortraitGameThemePattern"), "A theme-less fixture has the shared gradient without a theme icon")
	check(main.content.find_child("PortraitPaperBackground", true, false) == null and main.content.find_child("PortraitGameKeyboardPanel", true, false) == null, "keyboard stays on the blue gradient")
	var key_top: float = INF
	var key_bottom: float = -INF
	var context := "%s %s" % [language, size]
	var previous := Rect2()
	var stage_scale: float = main.PORTRAIT_STAGE_LAYOUT.fit_scale(main.get_viewport_rect().size)
	var keyboard_font := main.UI_FONTS.gameplay_letter_font() as FontVariation
	var baked_font := keyboard_font.base_font as FontFile
	var weight_axis: int = TextServerManager.get_primary_interface().name_to_tag("wght")
	check(baked_font.multichannel_signed_distance_field and int(keyboard_font.variation_opentype[weight_axis]) == 550, "keyboard letters use a baked MSDF profile at weight 550")
	var cyrillic_e: StageLetterButton
	var rows: Dictionary = {}
	for entry: Dictionary in main._portrait_game_keyboard_buttons:
		var button: StageLetterButton = entry.button
		var key_rect: Rect2 = button.get_global_rect()
		if button.letter_text == "Э":
			cyrillic_e = button
		key_top = minf(key_top, key_rect.position.y)
		key_bottom = maxf(key_bottom, key_rect.end.y)
		rows[key_rect.position.y] = rows.get(key_rect.position.y, "") + entry.letter
		check(background_rect.encloses(key_rect), "keyboard key stays on the playfield")
		check(button._face.get_theme_stylebox("panel").corner_radius_top_left == 8, "key uses the crossword cell corner radius")
		check(button._label.get_theme_font("font") == keyboard_font, "letter uses the keyboard font profile")
		check_text_fit(button._label, context + " key " + entry.letter)
		check(key_rect.has_area() and button.is_visible_in_tree() and (button.disabled or button.mouse_filter != Control.MOUSE_FILTER_IGNORE),
			context + " key has a visible input area: " + entry.letter)
		if previous.has_area():
			var separation := key_rect.position.x - previous.end.x if is_equal_approx(previous.position.y, key_rect.position.y) else key_rect.position.y - previous.end.y
			check(separation >= 3.0 * stage_scale - 0.01, context + " gap before " + entry.letter)
		previous = key_rect
		check(button.disabled == (button.letter_state != StageLetterButton.LetterState.NORMAL and button.remaining_count == 0), "a used key stays active only while its letter has hidden cells")
	check(rows.values() == (["ЙЦУКЕНГШЩЗХ", "ФЫВАПРОЛДЖЭ", "ЯЧСМИТЬЪБЮ"] if is_russian else ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]), "keyboard uses the expected rows with the complete game alphabet")
	check(is_equal_approx(background_rect.end.y, main.get_viewport_rect().size.y), "shared background covers the screen to the bottom")
	check(background_rect.end.y - key_bottom >= 25.0 * stage_scale - 0.01, context + " keyboard clears the lower edge")
	check(main._portrait_game_hint_buttons.size() == 1, "Only the reveal-letter hint is present")
	var open_hint: Control = main._portrait_game_hint_buttons[0]
	var open_rect: Rect2 = open_hint.get_global_rect()
	var stage_right: float = main.PORTRAIT_STAGE_LAYOUT.horizontal_offset(main.get_viewport_rect().size) + 480.0 * stage_scale
	check(stage_right - open_rect.end.x >= 20.0 * stage_scale - 0.01, "Letter hint keeps the twenty-unit right margin")
	var comment: Label = main._portrait_crossword._comment_label
	main._portrait_crossword._set_comment_text("Комментарий к слову" if is_russian else "A clue for the current word")
	var comment_rect: Rect2 = comment.get_global_rect()
	check(open_rect.position.x - comment_rect.end.x >= 12.0 * stage_scale - 0.01, "Reveal-letter hint sits to the right of the comment with a twelve-unit gap")
	check(is_equal_approx(open_rect.get_center().y, comment_rect.get_center().y) and open_rect.end.y < key_top,
		"Reveal-letter hint shares the comment center and stays above the keyboard")
	main._portrait_game_entrance_active = true
	main._prepare_portrait_game_hint_entrance()
	var hint_entrance: Tween = main._create_portrait_game_entrance_tween(main._portrait_crossword.get_instance_id())
	main._append_portrait_game_hint_entrance(hint_entrance)
	hint_entrance.custom_step(2.0)
	check(open_hint.is_visible_in_tree(), "Only the reveal-letter hint is visible next to the clue")
	var expected_size := Vector2.ONE * 60.0 * stage_scale
	check(open_hint.get_global_rect().size.is_equal_approx(expected_size), "Letter hint visual and input size are both sixty units")
	var icon: Control = open_hint.get_node("HintArtHolder")
	var expected_icon_size: Vector2 = main.PORTRAIT_GAME_HINT_ART_SIZE * (60.0 / main.PORTRAIT_GAME_HINT_BUTTON_SIZE.x) * stage_scale
	check(icon.get_global_rect().size.is_equal_approx(expected_icon_size), "Hint icon scales with its button")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var frame: Image = get_viewport().get_texture().get_image()
		var used_key: Control = main._portrait_game_keyboard_buttons[0].button
		var available_key: Control = main._portrait_game_keyboard_buttons[1].button
		var used_sample := Vector2i(used_key.get_global_rect().get_center().x, used_key.global_position.y + 7.0)
		var available_sample := Vector2i(available_key.get_global_rect().get_center().x, available_key.global_position.y + 7.0)
		var used_color: Color = frame.get_pixelv(used_sample)
		var white: Color = frame.get_pixelv(available_sample)
		var blue: Color = frame.get_pixel(2, used_sample.y)
		check(white.r > 0.95 and used_color.r < white.r - 0.1 and used_color.r > blue.r + 0.1, "used key blends between the white face and the gradient on GPU")
		var former_bar_edge: int = int(main.PORTRAIT_HEADER_HEIGHT * stage_scale)
		var upper: Color = frame.get_pixel(2, former_bar_edge - 4)
		var lower: Color = frame.get_pixel(2, former_bar_edge + 4)
		check(has_whatman_paper_color(upper) and has_whatman_paper_color(lower), "Whatman paper continues through the former header edge")
		var field_y: int = int(key_top - 11.0 * stage_scale)
		var field_color: Color = frame.get_pixel(2, field_y)
		check(lower.r > field_color.r + 0.04 and field_color.r >= blue.r and field_color.r - blue.r < 0.025, "playfield gradient continues smoothly behind the keyboard")
		check(frame.get_pixel(frame.get_width() - 3, used_sample.y) == blue, "keyboard background is a uniform gradient across the screen")
		await check_crossword_paper(frame, stage_scale, key_top)
		if is_instance_valid(cyrillic_e):
			var bounds: Rect2 = cyrillic_e.get_global_rect()
			var left_gap := Rect2i(Rect2(bounds.position + bounds.size * Vector2(0.08, 0.34), bounds.size * Vector2(0.13, 0.30)))
			var clear_left_gap: bool = true
			for y in range(left_gap.position.y, left_gap.end.y):
				for x in range(left_gap.position.x, left_gap.end.x):
					clear_left_gap = clear_left_gap and frame.get_pixel(x, y).r > 0.9
			check(clear_left_gap, "Cyrillic Э has no stray MSDF pixels to the left of its outline")
		var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
		if !directory.is_empty():
			frame.save_png(directory.path_join("game_keyboard_%s_%d.png" % [language, size.x]))
	main._clear()

func check_reveal_letter_hint(language: String, size: Vector2i) -> void:
	var bucket: Dictionary = GameState._single_player_bucket(language)
	var previous_level: int = bucket["unlocked_level"]
	var previous_hints: int = GameState.get_hint_count(GameState.HINT_OPEN_LETTER)
	bucket["unlocked_level"] = GameState.GAME_DESIGN.get_int("progression.hints.all_unlocked_from_level") - 1
	GameState.hint_counts[GameState.HINT_OPEN_LETTER] = 2
	GameState.current_mode = GameState.GameMode.SINGLE_PLAYER
	main.game_finished = false
	var entries: Array = [
		{"text": "BABA", "x": 0, "y": 0, "vertical": false},
		{"text": "ABBA", "x": 1, "y": 0, "vertical": true},
	]
	GameSession.start_round(WordData.new("BABA", 0.2, 0, -1), 2, [], null, entries)
	var selected_word: PackedInt32Array = GameSession.crossword.word_cell_indices(1)
	var primary_word: PackedInt32Array = GameSession.crossword.word_cell_indices(0)
	GameSession.revealed.fill(true)
	for index: int in [primary_word[0], selected_word[1], selected_word[2], selected_word[3]]:
		GameSession.revealed[index] = false
	main.show_game_screen()
	main._portrait_crossword.select_cell(selected_word[1])
	check(main._portrait_crossword.selected_word_index() == 1, "The test selects the secondary word")
	var button := main._portrait_game_hint_button_for_key(GameState.HINT_OPEN_LETTER) as StageRoundButton
	var revealed_before: int = GameSession.revealed.count(true)
	check(button.is_visible_in_tree() and !button.disabled, "Unlocked letter hint is available beside the comment")
	var badge := button.get_meta(&"portrait_hint_counter_badge", null) as Control
	var stage_scale: float = main.PORTRAIT_STAGE_LAYOUT.fit_scale(main.get_viewport_rect().size)
	check(badge != null and badge.get_global_rect().size.is_equal_approx(Vector2.ONE * 28.0 * 0.88 * stage_scale),
		"The inventory badge retains its original size on the smaller button")
	var badge_text := button.get_meta(&"portrait_hint_counter_label") as Label
	var counter_font: Font = main.UI_FONTS.button_font()
	var effect := badge_text.get_node_or_null("DisplayTextShaderEffect")
	check(badge_text.get_theme_font("font") == counter_font and is_instance_valid(effect)
		and badge_text.get_theme_font_size("font_size") == 17
		and effect.get("_shadow_color") == main.PORTRAIT_UI_PALETTE.NAV_TEXT_SHADOW
		and is_equal_approx(effect.get("_shadow_offset_scale"), 1.0) and is_equal_approx(effect.get("_outline_scale"), 1.0),
		"The letter hint uses the 680-weight MSDF font with the currency counter outline and shadow")
	button.pressed.emit()
	var holder := button.get_meta(&"portrait_hint_counter_holder") as Control
	var rolling_text := holder.get_children().back() as Label
	var rolling_effect := rolling_text.get_node_or_null("DisplayTextShaderEffect") if rolling_text != null else null
	check(rolling_text != null and rolling_text != badge_text and rolling_text.get_theme_font("font") == counter_font
		and rolling_text.get_theme_font_size("font_size") == 17
		and is_instance_valid(rolling_effect) and rolling_effect.get("_shadow_color") == main.PORTRAIT_UI_PALETTE.NAV_TEXT_SHADOW
		and is_equal_approx(rolling_effect.get("_shadow_offset_scale"), 1.0) and is_equal_approx(rolling_effect.get("_outline_scale"), 1.0),
		"The rolling count keeps the 680-weight font and currency counter styling")
	check(GameSession.open_hint_used and GameSession.revealed.count(true) == revealed_before + 1
		and GameState.get_hint_count(GameState.HINT_OPEN_LETTER) == 1, "The button uses one hint and reveals exactly one cell")
	check(!GameSession.revealed[primary_word[0]], "The hint leaves the hidden cell outside the selected word unchanged")
	await get_tree().create_timer(main.PORTRAIT_HINT_COUNTER_ROLL_DURATION + 0.05).timeout
	button = main._portrait_game_hint_button_for_key(GameState.HINT_OPEN_LETTER) as StageRoundButton
	button.pressed.emit()
	check(GameSession.revealed.count(true) == revealed_before + 2
		and GameState.get_hint_count(GameState.HINT_OPEN_LETTER) == 0, "The second hint empties the starting stock")
	await check_hint_refill(GameState.HINT_OPEN_LETTER, main._use_open_hint, language, size)
	GameState.hint_counts[GameState.HINT_OPEN_LETTER] = previous_hints
	bucket["unlocked_level"] = previous_level
	main._clear()

func check_hint_refill(hint_key: String, open_hint: Callable, language: String, size: Vector2i) -> void:
	var previous_stock: int = GameState.get_hint_count(hint_key)
	var previous_balance: int = GameState.get_soft_currency()
	var cost: int = GameState.get_hint_refill_cost(hint_key)
	GameState.hint_counts[hint_key] = 0
	GameState.soft_currency = cost
	var hint_button: Control
	if hint_key == GameState.HINT_OPEN_LETTER:
		main._refresh_portrait_game_hints_if_needed()
		hint_button = main._portrait_game_hint_button_for_key(hint_key)
	else:
		main._refresh_quiz_hint_stock()
		hint_button = main._quiz_hint_buttons[0 if hint_key == GameState.HINT_QUIZ_FIFTY_FIFTY else 1]
	var stock: Dictionary = hint_button.get_meta(&"portrait_button_badge_component", {})
	check(!stock.is_empty(), "An applicable hint with empty stock retains its badge")
	if stock.is_empty():
		GameState.hint_counts[hint_key] = previous_stock
		GameState.soft_currency = previous_balance
		return
	var stock_badge: Control = stock["badge"]
	var plus := (stock["holder"] as Control).get_node_or_null("AddHintPlus") as Control
	check(plus != null and plus.is_visible_in_tree() and !stock["label"].visible
		and stock_badge.get_theme_stylebox("panel").bg_color == Color("#55C5FF")
		and is_equal_approx(stock_badge.position.x, hint_button.size.x - stock_badge.size.x * 0.82)
		and is_equal_approx(stock_badge.position.y, -stock_badge.size.y * 0.18),
		"Zero stock shows a plus in the top right corner for " + hint_key)
	var question := main._quiz_current_question
	var revealed_before: int = GameSession.revealed.count(true)
	open_hint.call()
	var popup := get_tree().get_first_node_in_group(&"hint_refill_popup")
	check(popup != null, "Empty hint opens the refill popup for " + hint_key)
	if popup != null:
		var copy := popup.find_child("HintRefillDescription", true, false) as Label
		var art := popup.find_child("HintRefillVisual", true, false) as TextureRect
		var ad_button := popup.find_child("HintRefillAdButton", true, false) as Control
		var purchase := popup.find_child("HintRefillPurchaseButton", true, false) as Control
		check(copy != null and art != null and ad_button != null and purchase != null,
			"Refill shows its description, icon and both offers")
		if ad_button != null and purchase != null:
			var badge: Dictionary = ad_button.get_meta(&"portrait_button_badge_component")
			var ad_rect: Rect2 = ad_button.get_global_rect()
			var purchase_rect: Rect2 = purchase.get_global_rect()
			check(badge["label"].text == "5" and ad_rect.end.x < purchase_rect.position.x
				and is_equal_approx(ad_rect.position.y, purchase_rect.position.y) and ad_rect.size.is_equal_approx(purchase_rect.size),
				"Five remaining views appear on the left of two matching offers")
			var count_effect := (badge["label"] as Label).get_node_or_null("DisplayTextShaderEffect")
			check(is_instance_valid(count_effect) and is_equal_approx(count_effect.get("_outline_scale"), 1.0)
				and is_equal_approx(count_effect.get("_shadow_offset_scale"), 1.0),
				"Remaining ad views use the currency counter outline and shadow")
			var ad_caption := popup.find_child("HintRefillAdCaption", true, false) as Label
			var purchase_caption := popup.find_child("HintRefillPurchaseCaption", true, false) as Label
			check(ad_caption != null and purchase_caption != null
				and ad_caption.text == (main.tr("REFILL_BUY_AMOUNT") % GameState.HINT_REFILL_AD_COUNT)
				and purchase_caption.text == (main.tr("REFILL_BUY_AMOUNT") % GameState.HINT_REFILL_PURCHASE_COUNT)
				and ad_caption.get_global_rect().end.y < ad_rect.position.y
				and purchase_caption.get_global_rect().end.y < purchase_rect.position.y,
				"Both localized quantities sit above their buttons")
			for caption: Label in [ad_caption, purchase_caption]:
				check(caption != null
					and caption.get_theme_font_size("font_size") == 22
					and caption.get_theme_color("font_color") == preload("res://scripts/ui/application_version.gd").FONT_COLOR
					and caption.get_theme_color("font_shadow_color").a == 0.0
					and caption.get_theme_constant("outline_size") == 0
					and !caption.has_node("DisplayTextShaderEffect"), "Hint offers use the plain version text color")
			var ad_icon := ad_button.get_node("Icon") as TextureRect
			var ad_text := ad_button.get_node("Text") as Label
			var price := purchase.get_node("Price") as Label
			var coin := purchase.get_node("PriceCoin") as TextureRect
			check(ad_icon.texture != null and ad_button.get("button_text") == main.tr("COMMON_AD").to_upper()
				and price.text == str(cost) and coin.texture == main.SOFT_CURRENCY_COIN_TEXTURE
				and !purchase.has_node("PurchaseCaption"),
				"The buttons show Free with the ad icon and the price with the coin")
			check(ad_icon.position.x >= 8.0 and ad_text.position.x + ad_text.size.x <= ad_button.size.x - 8.0,
				"The localized Free label and icon fit inside the rounded ends")
			var previous_views: int = GameState.hint_refill_ad_views_remaining
			var previous_cooldown: int = GameState.hint_refill_ad_cooldown_until
			GameState.hint_refill_ad_views_remaining = 0
			GameState.hint_refill_ad_cooldown_until = int(Time.get_unix_time_from_system()) + 60
			main._refresh_hint_refill_ad_button(ad_button)
			check(ad_button.get("button_disabled") and !ad_icon.is_visible_in_tree()
				and str(ad_button.get("button_text")).contains(":") and !badge["label"].visible,
				"Cooldown replaces the Free label and icon on the ad button")
			GameState.hint_refill_ad_views_remaining = previous_views
			GameState.hint_refill_ad_cooldown_until = previous_cooldown
			main._refresh_hint_refill_ad_button(ad_button)
			check(!ad_button.get("button_disabled") and ad_icon.is_visible_in_tree()
				and ad_button.get("button_text") == main.tr("COMMON_AD").to_upper(),
				"Restoring the quota restores the Free label and ad icon")
		check(main._quiz_current_question == question and GameSession.revealed.count(true) == revealed_before
			and GameState.get_soft_currency() == cost, "Opening the refill popup has no gameplay effect")
		var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
		if !directory.is_empty() and DisplayServer.get_name() != "headless":
			await get_tree().create_timer(0.55).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(directory.path_join("hint_%s_%s_%d.png" % [hint_key, language, size.x]))
		check(main._portrait_handle_modal_back_request() and get_tree().get_first_node_in_group(&"hint_refill_popup") == null,
			"Back closes the refill popup")
		var ads_were_unlocked: bool = GameState.ads_unlocked
		if hint_key == GameState.HINT_OPEN_LETTER:
			GameState.ads_unlocked = false
		open_hint.call()
		var reopened := get_tree().get_first_node_in_group(&"hint_refill_popup")
		var reopened_purchase := reopened.find_child("HintRefillPurchaseButton", true, false) as FlashStageTextureButton
		if hint_key == GameState.HINT_OPEN_LETTER:
			check(reopened.find_child("HintRefillAdButton", true, false) == null
				and is_equal_approx(reopened_purchase.get_global_rect().get_center().x, main.get_viewport_rect().size.x * 0.5),
				"Without ads the purchase offer stays centered")
		reopened_purchase.pressed.emit()
		GameState.ads_unlocked = ads_were_unlocked
		check(GameState.get_hint_count(hint_key) == 5 and GameState.get_soft_currency() == 0
			and get_tree().get_first_node_in_group(&"hint_refill_popup") == null,
			"Buying a pack grants five uses and closes the popup")
		check(main._quiz_current_question == question and GameSession.revealed.count(true) == revealed_before,
			"Buying a pack leaves the current puzzle unchanged")
		if hint_key == GameState.HINT_OPEN_LETTER:
			var refilled_button := main._portrait_game_hint_button_for_key(hint_key) as StageRoundButton
			check(!refilled_button.disabled, "A refilled hint stays enabled in the same crossword")
			refilled_button.pressed.emit()
			check(GameSession.revealed.count(true) == revealed_before + 1 and GameState.get_hint_count(hint_key) == 4,
				"The third hint in the crossword reveals one cell and spends one from the pack")
	GameState.hint_counts[hint_key] = previous_stock
	GameState.soft_currency = previous_balance

func has_whatman_paper_color(color: Color) -> bool:
	var expected := Color("#F0EFF6")
	return absf(color.r - expected.r) < 0.08 and absf(color.g - expected.g) < 0.08 and absf(color.b - expected.b) < 0.08

func check_crossword_paper(frame: Image, stage_scale: float, key_top: float) -> void:
	var grid: Control = main._portrait_crossword
	var paper := grid.find_child("CrosswordPaper", true, false) as ColorRect
	check(is_instance_valid(paper), "crossword has a dedicated paper sheet")
	if paper == null:
		return
	var rect: Rect2 = paper.get_global_rect()
	check(grid._tiles[0].get_global_rect().size.is_equal_approx(Vector2.ONE * 52.0 * stage_scale), "Short crosswords use the maximum 52-unit cells")
	check(is_equal_approx((key_top - rect.end.y) / stage_scale, 18.0), "Paper ends 18 stage units above the first key row")
	var hint := main._portrait_game_hint_button_for_key(GameState.HINT_OPEN_LETTER) as Control
	check(rect.encloses(hint.get_global_rect()), "The letter hint fits on the paper beside the comment")
	check(is_equal_approx((rect.end.y - hint.get_global_rect().end.y) / stage_scale, 16.0),
		"The hint is sixteen units above the straight paper edge")
	var backdrop := grid.get_node("CrosswordCommentBackdrop") as TextureRect
	check(backdrop.get_global_rect().encloses(grid._comment_label.get_global_rect())
		and backdrop.get_global_rect().encloses(hint.get_global_rect()), "The shared backdrop is under the comment and hint")
	var middle := Vector2i(3, int(rect.get_center().y))
	var body: Color = frame.get_pixelv(middle)
	check(has_whatman_paper_color(body) and has_whatman_paper_color(frame.get_pixel(3, 0)), "Whatman paper covers the playfield and reaches the top")
	check(frame.get_pixel(frame.get_width() - 4, middle.y).r > 0.90, "paper reaches the opposite screen edge")
	var plain: bool = true
	var grain_values: Dictionary = {}
	var field_bottom: float = grid._field.get_global_rect().end.y
	var clear_row: int = int((field_bottom + grid._comment_label.position.y) * 0.5)
	for x: int in range(8, frame.get_width() - 8):
		var pixel: Color = frame.get_pixel(x, clear_row)
		plain = plain and has_whatman_paper_color(pixel)
		grain_values[pixel.r8] = true
	check(plain, "the paper face has no graph ruling")
	check(grain_values.size() > 4, "Whatman grain produces visible tonal variation on GPU")
	var bottom_rows: Dictionary = {}
	for x: int in range(8, frame.get_width() - 8, 7):
		for band: int in range(ceili(10.0 * stage_scale)):
			var y: int = ceili(rect.end.y) - band
			if frame.get_pixel(x, y).r > 0.67:
				bottom_rows[y] = true
				break
	check(bottom_rows.size() == 1, "The paper ends at one straight horizontal line")
	var band_top: int = ceili(backdrop.get_global_rect().position.y) + 1
	var band_bottom: int = floori(rect.end.y) - 2
	var faint_blue: Color = frame.get_pixel(3, band_top)
	var deeper_blue: Color = frame.get_pixel(3, band_bottom)
	check(has_whatman_paper_color(faint_blue) and deeper_blue.r < faint_blue.r - 0.075
		and deeper_blue.b > deeper_blue.r + 0.08, "The paper backdrop fades from blue at the edge to transparent above")
	var cell_rect: Rect2 = grid._tiles[0].get_global_rect()
	var shadow_pixel := Vector2i(int(cell_rect.get_center().x), ceili(cell_rect.end.y))
	var shadow_layer := grid._tiles[0].get_node("CellShadow") as Node2D
	shadow_layer.hide()
	await RenderingServer.frame_post_draw
	var bare_paper: Color = get_viewport().get_texture().get_image().get_pixelv(shadow_pixel)
	shadow_layer.show()
	check(bare_paper.r > frame.get_pixelv(shadow_pixel).r + 0.03, "Cell shadow darkens the paper just below the tile")
	for index in range(8):
		await RenderingServer.frame_post_draw
	var cached := get_viewport().get_texture().get_image()
	check(grid._paper_material.get_shader_parameter("use_grain_cache") == true
		and grid._edge_paper.material == paper.material, "Stable paper and scroll edges share native grain")
	# Compare both scroll edges and the full width of the clear grain band.
	var difference := 0.0
	for x in range(3, frame.get_width() - 3, 3):
		var delta := cached.get_pixel(x, clear_row) - frame.get_pixel(x, clear_row)
		difference = maxf(difference, maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b))))
	for x in [3, frame.get_width() - 4]:
		for y in range(ceili(main.PORTRAIT_HEADER_HEIGHT * stage_scale) + 8, band_top - 10, 3):
			difference = maxf(difference, absf(cached.get_pixel(x, y).r - frame.get_pixel(x, y).r))
	check(difference <= 1.01 / 255.0, "Cached grain matches live paper, max error %s" % difference)
	grid.set_keyboard_offset(20.0)
	await RenderingServer.frame_post_draw
	check(grid._paper_material.get_shader_parameter("use_grain_cache") == false, "Moving edge restores live grain")
	grid.set_keyboard_offset(0.0)
	main.COMPOSITED_FADE.set_opacity(grid, 0.5)
	await RenderingServer.frame_post_draw
	var half: Color = get_viewport().get_texture().get_image().get_pixelv(middle)
	main.COMPOSITED_FADE.set_opacity(grid, 0.0)
	await RenderingServer.frame_post_draw
	var background: Color = get_viewport().get_texture().get_image().get_pixelv(middle)
	check(background.r < 0.7 and half.r > background.r + 0.08 and half.r < body.r - 0.08, "paper fades into the live blue gradient")
	main.COMPOSITED_FADE.set_opacity(grid, 1.0)
	await RenderingServer.frame_post_draw
	check(get_viewport().get_texture().get_image().get_pixelv(middle) == body, "paper restores its texture after the fade")

func build_quiz() -> void:
	main._quiz_mode_active = true
	main._quiz_single_player_embedded = false
	main._quiz_selected_theme_index = 0
	main._quiz_current_question = Database.get_quiz_questions_by_theme_index(0)[0]
	main._home_profile_show_quiz_game_screen()

func check_quiz_layout(language: String, size: Vector2i) -> void:
	await open_ready_quiz()
	var question := main.content.find_child("StageQuestionCard", true, false) as Control
	var viewport_size: Vector2 = main.get_viewport_rect().size
	var scale_factor: float = main.PORTRAIT_STAGE_LAYOUT.fit_scale(viewport_size)
	var safe_top: float = main.PORTRAIT_STAGE_LAYOUT.safe_top_stage(viewport_size)
	var question_rect := question.get_global_rect()
	var continue_rect: Rect2 = main._quiz_continue_button.get_global_rect()
	var safe_area := Rect2(Vector2.ZERO, viewport_size)
	var label := "%s %s: " % [language, size]
	check(safe_area.encloses(question_rect) and question_rect.position.y >= safe_top * scale_factor, label + "Question fits below the safe inset")
	var text: Label = main._quiz_question_label
	check(question_rect.grow(1.0).encloses(text.get_global_rect()) and text.get_visible_line_count() == text.get_line_count(),
		label + "Question text %s fits card %s, visible lines %s/%s" % [text.get_global_rect(), question_rect, text.get_visible_line_count(), text.get_line_count()])
	check(main._quiz_answer_buttons.size() == 4 and main._quiz_hint_buttons.size() == 2, label + "All answers and hints exist")
	var answer_end := question_rect.end.y
	var gap := 12.0 * scale_factor
	for button: Button in main._quiz_answer_buttons:
		var rect := button.get_global_rect()
		check(safe_area.encloses(rect) and rect.has_area() and rect.position.y >= answer_end + gap - 0.01,
			label + "Answer %s clears y=%s and fits the screen" % [rect, answer_end + gap])
		check(button.is_visible_in_tree() and !button.disabled and button.mouse_filter != Control.MOUSE_FILTER_IGNORE,
			label + "Answer accepts input")
		check_text_fit(main._quiz_answer_label(button), label + "Answer")
		answer_end = rect.end.y
		gap = 0.0
	var previous_hint := Rect2()
	for hint: Control in main._quiz_hint_buttons:
		var rect := hint.get_global_rect()
		check(safe_area.encloses(rect) and rect.has_area() and rect.position.y - answer_end >= 16.0 * scale_factor - 0.01,
			label + "Hint clears the answers and fits the screen")
		check(!previous_hint.intersects(rect), label + "Hints do not overlap")
		previous_hint = rect
	# Continue replaces the hints after an answer. Its own baseline may differ.
	check(safe_area.encloses(continue_rect) and continue_rect.has_area() and continue_rect.position.y >= answer_end - 0.01,
		label + "Continue clears the answers and fits the screen")
	var directory: String = OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if !directory.is_empty() and DisplayServer.get_name() != "headless":
		await get_tree().create_timer(0.5).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join("quiz_%s_%d.png" % [language, size.x]))
	main._quiz_mode_active = false
	main._clear()

func open_ready_quiz() -> void:
	build_quiz()
	var deadline: int = Time.get_ticks_msec() + 5000
	while main._quiz_question_ready_at_msec == 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check(main._quiz_question_ready_at_msec > 0, "Quiz accepts input after the introduction")

func check_quiz_refills(language: String, size: Vector2i) -> void:
	await open_ready_quiz()
	var bucket: Dictionary = GameState._single_player_bucket(language)
	var previous_level: int = bucket["unlocked_level"]
	bucket["unlocked_level"] = GameState.GAME_DESIGN.get_int("progression.hints.all_unlocked_from_level") - 1
	await check_hint_refill(GameState.HINT_QUIZ_FIFTY_FIFTY, main._on_quiz_fifty_fifty_pressed, language, size)
	await check_hint_refill(GameState.HINT_QUIZ_REPLACE_QUESTION, main._on_quiz_replace_question_pressed, language, size)
	bucket["unlocked_level"] = previous_level
	main._quiz_mode_active = false
	main._clear()

func run() -> void:
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	GameState.ad_personalization_choice = GameState.AdPersonalizationChoice.ACCEPTED
	main = TestUI.new()
	add_child(main)
	var selected := OS.get_environment("HANGMAN_TEST_CASE")
	if selected != "refills":
		await check_matrix(selected, false)
	if selected in ["", "refills"]:
		GameState.ads_unlocked = true
		await check_matrix(selected, true)
	main.queue_free()
	print("GAMEPLAY_LAYOUT " + JSON.stringify({"checks": checks, "failures": failures}))
	await get_tree().process_frame
	get_tree().quit(0 if failures.is_empty() else 1)

func check_matrix(selected: String, refills: bool) -> void:
	var sizes := MATRIX.sizes(Vector2i(1080, 1920))
	for size: Vector2i in sizes:
		get_window().min_size = size
		get_window().size = size
		get_window().content_scale_size = size
		await get_tree().process_frame
		for language: String in MATRIX.languages():
			Database.load_languages(language, language)
			if refills:
				await check_quiz_refills(language, size)
				await check_reveal_letter_hint(language, size)
			else:
				if selected in ["", "keyboard"]:
					await check_keyboard_layout(language, size)
				if selected in ["", "quiz"]:
					await check_quiz_layout(language, size)
