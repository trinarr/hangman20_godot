extends SceneTree
# Run with an isolated Godot user:// because the test writes progression.
var checks: int = 0
var failures: Array[String] = []
func _initialize() -> void:
	call_deferred("run")
func _process(_delta: float) -> bool:
	RenderingServer.frame_post_draw.emit()
	return false
func check(ok: bool, message: String) -> void:
	checks += 1
	if !ok:
		failures.append(message)
func run() -> void:
	var state: Node = root.get_node("GameState")
	var session: Node = root.get_node("GameSession")
	var database: Node = root.get_node("Database")
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	database.load_languages("ru", "ru")
	state.word_language = "ru"
	state.interface_language = "ru"
	state.single_player = {}
	state.current_mode = state.GameMode.SINGLE_PLAYER
	var lock: Texture2D = load("res://flash_assets/hint_locked_doodle.png")
	for level: int in range(1, 5):
		state._single_player_bucket("ru")["unlocked_level"] = level - 1
		session.start_round(WordData.new("КОШКА", 0.1, 0, 0))
		session.word_hint_text = "Домашнее животное"
		var unlocked: bool = level >= 4
		check(session.can_use_open_letter_hint() == unlocked, "Reveal unlock level %d" % level)
		check(session.can_unlock_comment_hint(), "Comment available level %d" % level)
		main.show_game_screen()
		main._finish_portrait_game_entrance(main._portrait_crossword.get_instance_id())
		check(main._portrait_game_hint_buttons.size() == 1, "Only the reveal-letter button exists")
		var button: Control = main._portrait_game_hint_buttons[0]
		check(button.disabled == !unlocked, "Word button enabled state")
		var icon: TextureRect = button.get_node("HintArtHolder/HintArt")
		check((icon.texture == lock) == !unlocked, "Word locked icon")
		check(button.has_meta("portrait_button_badge_component") == unlocked, "Locked word has no price or stock badge")
		if !unlocked:
			var coins: int = state.get_soft_currency()
			var hints: Dictionary = state.hint_counts.duplicate(true)
			check(!session.use_open_letter_hint(), "Direct core hint activation blocked")
			main._use_open_hint()
			check(coins == state.get_soft_currency() and hints == state.hint_counts, "Locked hints do not spend resources")
			session.open_hint_used = true
			session.open_hint_ad_reuse_available = true
			check(!session.can_use_open_letter_hint_ad(), "Ad reuse cannot bypass unlock")
		main._clear()
		main._portrait_screen()
		main._quiz_single_player_embedded = true
		main._quiz_fifty_fifty_used = false
		main._quiz_replace_question_used = false
		main._quiz_question_replacing = false
		main._stage_portrait_quiz_hint_buttons()
		var fifty_unlocked: bool = level >= state.GAME_DESIGN.get_int("progression.hints.quiz_fifty_fifty_unlocked_from_level")
		var fifty: Control = main._quiz_hint_buttons[0]
		check(fifty.disabled == !fifty_unlocked, "50/50 unlocks from level 3")
		check((fifty.get_node("HintArtHolder/HintArt").texture == lock) == !fifty_unlocked, "Locked 50/50 uses the standard lock icon")
		check(fifty.has_meta("quiz_hint_badge_component") == fifty_unlocked, "Locked 50/50 has no stock badge")
		var replace: Control = main._quiz_hint_buttons[1]
		check(replace.disabled == !unlocked, "Quiz replacement unlock level %d" % level)
		check((replace.get_node("HintArtHolder/HintArt").texture == lock) == !unlocked, "Quiz replacement locked icon")
		check(replace.has_meta("quiz_hint_badge_component") == unlocked, "Locked replacement has no stock badge")
		if unlocked:
			var hint_key: String = state.HINT_QUIZ_REPLACE_QUESTION
			var balance: int = state.get_hint_count(hint_key)
			var badge: Dictionary = replace.get_meta(&"quiz_hint_badge_component")
			var label: Label = badge["label"]
			for count: int in [2, 0]:
				state.hint_counts[hint_key] = count
				main._refresh_portrait_quiz_hint_counter(replace, hint_key)
				var effect := label.get_node_or_null("DisplayTextShaderEffect") as CanvasItem
				if count > 0:
					check(label.visible and label.text == str(count) and label.get_theme_font("font") == main.UI_FONTS.button_font()
						and label.get_theme_font_size("font_size") == 17 and effect != null and effect.visible,
						"Quiz inventory uses the 680-weight MSDF font with shadow")
				else:
					var plus := (badge["holder"] as Control).get_node_or_null("AddHintPlus") as Control
					check(!label.visible and plus != null and plus.visible and !badge["coin"].visible,
						"An empty quiz inventory shows a plus in the counter position")
			state.hint_counts[hint_key] = balance
		main._set_quiz_hint_buttons_temporarily_disabled(true)
		main._set_quiz_hint_buttons_temporarily_disabled(false)
		check(replace.disabled == !unlocked, "Animation reset preserves quiz lock")
		check(fifty.disabled == !fifty_unlocked, "Animation reset preserves 50/50 lock")
		if !fifty_unlocked:
			check(!main._pay_for_quiz_hint(state.HINT_QUIZ_FIFTY_FIFTY, fifty), "Locked 50/50 cannot charge resources")
		if !unlocked:
			var coins: int = state.get_soft_currency()
			check(!main._pay_for_quiz_hint(state.HINT_QUIZ_REPLACE_QUESTION, replace), "Payment for locked quiz rejected")
			check(coins == state.get_soft_currency(), "Locked quiz preserves balance")
	# Unlock on completion of level 3, even after defeats, before level 4's first stage.
	state.single_player = {}
	for slot: int in range(3):
		state.mark_single_level_word_played("ru", 2, slot, 3, true, true, -1, false, false, 0)
	check(state.is_single_player_hint_unlocked("ru", state.HINT_OPEN_LETTER), "Level 3 completion unlocks level 4 hints")
	check(state.save_game(), "Save succeeds")
	state.single_player = {}
	state.load_game()
	check(state.is_single_player_hint_unlocked("ru", state.HINT_QUIZ_REPLACE_QUESTION), "Unlock survives restart")
	check(!state.is_single_player_hint_unlocked("en", state.HINT_QUIZ_REPLACE_QUESTION), "New language retains onboarding")
	state.hint_counts[state.HINT_REMOVE_WRONG] = 2
	check(state.save_game(), "Legacy hint inventory can be retained in the save")
	state.hint_counts[state.HINT_REMOVE_WRONG] = 0
	state.load_game()
	check(state.get_hint_count(state.HINT_REMOVE_WRONG) == 2 and !state.can_pay_for_hint(state.HINT_REMOVE_WRONG)
		and state.pay_for_hint(state.HINT_REMOVE_WRONG) == state.HintPayment.FAILED, "Retired inventory is preserved and cannot be spent")
	var entry: Dictionary = database.get_words_by_index(0, 0)[0]
	session.start_round(WordData.new(str(entry.text), float(entry.difficulty), 0, int(entry.index), str(entry.id)))
	var removed_letter: String = Array(database.get_alphabet()).filter(
		func(letter: String) -> bool: return !session.letters.has(letter)
	).front()
	var legacy_round: Dictionary = session.to_save_data()
	legacy_round["removed_wrong_letters"] = [removed_letter]
	legacy_round["remove_wrong_hint_used"] = true
	check(session.restore_from_save_data(legacy_round) and session.removed_wrong_letters.has(removed_letter),
		"A continued old round keeps its previously removed letters")
	state.single_player = {}
	main._quiz_single_player_embedded = false
	check(!main._portrait_hint_progression_locked(state.HINT_QUIZ_REPLACE_QUESTION), "Standalone quiz is unchanged")
	main.queue_free()
	await process_frame
	print("HINT_UNLOCKS " + JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)
