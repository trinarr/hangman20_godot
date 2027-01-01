extends Node

var checks: int = 0
var failures: int = 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _process(_delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		RenderingServer.frame_post_draw.emit()

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	preload("res://tools/tests/mechanics_fixture.gd").apply(GameState)
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	for language: String in ["ru", "en"]:
		GameState.single_player = {}
		GameState.clear_active_single_player_session(false)
		GameState.pending_single_player_reward = {}
		GameState.word_language = language
		GameState.interface_language = language
		Database.load_languages(language, language)
		main._invalidate_single_player_level_cache()
		check_new_levels(main, language)
		for theme_id: int in Database.THEME_IDS:
			var theme := Database.get_theme_index_by_id(theme_id)
			var keys := Database.theme_word_keys(theme_id).map(func(value): return int(value))
			var ids := Database.theme_question_ids(theme_id).map(func(value): return int(value))
			check(keys == Database.get_words_by_index(theme).map(func(word): return word.text.hash()),
				"Picker keys match the playable answers for %s/%d" % [language, theme_id])
			check(ids == Database.quiz_pool(theme).map(func(question): return int(question.id)),
				"Picker IDs match the questions for %s/%d" % [language, theme_id])
		await check_queue_and_fallback(main, language)
		check_completed_quiz_reservations(main, language)
		await check_late_crossword_fallback(main, language, true)
		await check_late_crossword_fallback(main, language, false)
		check_legacy_level(main, language)
		check_quiz_lengths(main, language)
	main.queue_free()
	await get_tree().process_frame
	print("BONUS_QUIZ checks=", checks, " failures=", failures)
	get_tree().quit(1 if failures else 0)

func check_new_levels(main: Node, language: String) -> void:
	for index in range(66):
		check(main._single_player_is_bonus_level(index) == (index > 0 and index % 10 == 0), "Hard crossword at displayed level %d" % index)
		check(main._single_player_level_word_target(index) == {5: 3, 15: 3, 25: 3, 35: 4, 45: 4, 55: 4, 65: 5}.get(index, 1), "Stage count at displayed level %d" % index)
	for level: int in [0, 1, 2, 4, 9, 10, 14, 19, 20, 24, 29, 30]:
		check(main._single_player_level_word_target(level) == 1, "New crossword uses one stage: " + language)
		check(main._single_player_level_question_slots(level, 1).is_empty(), "Crossword has no quiz slots: " + language)

func check_queue_and_fallback(main: Node, language: String) -> void:
	var quiz_level: int = 5
	var fallback_level: int = 15
	var theme: int = Database.get_theme_index_by_id(1)
	var source: Array = Database.get_quiz_questions_by_theme_index(theme)
	var cache: Dictionary = Database._quiz_questions_by_theme_cache
	var original_pools: Dictionary = cache.duplicate()
	var original_sports_by_id: Dictionary = Database._quiz_questions_by_id[1]
	var fixture: Array = []
	var questions_by_id: Dictionary = {}
	for index: int in [6, 4, 2, 1, 5, 3]:
		var question: Dictionary = source[index].duplicate(true)
		question.id = 20000 + index
		question.difficulty = 0.06 if index == 1 else 0.12
		fixture.append(question)
		questions_by_id[int(question.id)] = question
	cache[1] = fixture
	Database._quiz_questions_by_id[1] = questions_by_id
	for theme_id: int in original_pools:
		if theme_id != 1:
			cache[theme_id] = Array(original_pools[theme_id]).slice(0, 1 + theme_id % 2)
	GameState.mark_single_player_question_seen(language, theme, 20003, false)
	GameState._single_player_bucket(language)["unlocked_level"] = quiz_level
	var initial_history: Dictionary = GameState.get_single_player_question_history(language, theme)
	check(main._single_player_level_theme_options(quiz_level) == [theme], "Only themes with full chains are offered: " + language)
	var pool: Array = main._eligible_themes
	var copy: Array = main._single_player_available_theme_indices(3, quiz_level)
	copy.clear()
	main._single_player_can_reroll_themes(quiz_level)
	check(is_same(pool, main._eligible_themes) and pool == [theme], "Picker reuses eligibility and shuffles a copy: " + language)
	check(GameState.get_single_player_question_history(language, theme) == initial_history, "Preview does not mark a question as seen: " + language)
	main._confirm_single_player_theme_selection(quiz_level, theme)
	check(int(main._quiz_current_question.get("id", -1)) == 20001, "The wave starts with its first unseen question: " + language)
	check(GameState.get_single_level_question_slots(language, quiz_level) == [0, 1, 2], "Full quiz chain assigned: " + language)
	check(reserved_quiz_ids(language, quiz_level) == [20001, 20005, 20002], "Wave runs before filtering seen IDs: " + language)
	check(int(main._quiz_replacement_question().get("id", -1)) == 20006, "Replacement skips all reserved IDs and follows the same queue: " + language)
	GameState.load_game()
	main._invalidate_single_player_level_cache()
	check(reserved_quiz_ids(language, quiz_level) == [20001, 20005, 20002], "Whole chain survives reload: " + language)
	main._ensure_theme_pool(fallback_level)
	var before_seen: Array = main._eligible_themes
	GameState.mark_single_player_question_seen(language, theme, 20006, false)
	main._ensure_theme_pool(fallback_level)
	check(!is_same(before_seen, main._eligible_themes), "New history invalidates cached eligibility: " + language)
	GameState.mark_single_player_question_seen(language, theme, 20004, false)
	check(main._quiz_replacement_question().is_empty(), "No replacement remains beyond the assigned chain: " + language)
	var hints_before: int = int(GameState.hint_counts.get(GameState.HINT_QUIZ_REPLACE_QUESTION, 0))
	var coins_before: int = GameState.get_soft_currency()
	await get_tree().process_frame
	main._on_quiz_replace_question_pressed()
	var expected_status: String = "Других вопросов пока нет" if language == "ru" else "No other questions available"
	check(is_instance_valid(main._portrait_ad_toast) and main._portrait_ad_toast._message_label.text == expected_status.to_upper(),
		"Unavailable replacement shows the localized status: " + language)
	check(GameState.get_soft_currency() == coins_before and int(GameState.hint_counts.get(GameState.HINT_QUIZ_REPLACE_QUESTION, 0)) == hints_before,
		"Unavailable replacement does not spend coins or inventory: " + language)

	GameState.clear_active_single_player_session(false)
	GameState._single_player_bucket(language)["unlocked_level"] = fallback_level
	main._invalidate_single_player_level_cache()
	check(main._single_player_level_word_count(fallback_level) == 1, "One or two questions in each theme yield a single stage: " + language)
	var fallback_options: Array = main._single_player_level_theme_options(fallback_level)
	check(!fallback_options.is_empty(), "Themes with words remain available for crossword fallback: " + language)
	if fallback_options.is_empty():
		return
	var fallback_theme: int = int(fallback_options[0])
	var before_fallback: Dictionary = GameState.get_single_player_question_history(language, fallback_theme)
	main._confirm_single_player_theme_selection(fallback_level, fallback_theme)
	await get_tree().process_frame
	check(str(GameState.get_active_single_player_session().get("kind", "")) == "word", "Fallback starts a crossword: " + language)
	check(GameSession.crossword != null and GameSession.is_active, "Fallback crossword is playable: " + language)
	check(GameState.has_single_level_question_slots_assignment(language, fallback_level)
		and GameState.get_single_level_question_slots(language, fallback_level).is_empty(),
		"Fallback persists an explicit crossword assignment: " + language)
	check(GameState.get_single_player_question_history(language, fallback_theme) == before_fallback,
		"Fallback leaves the remaining questions in the queue: " + language)
	for theme_id: int in original_pools:
		cache[theme_id] = original_pools[theme_id]
	Database._quiz_questions_by_id[1] = original_sports_by_id
	GameState.load_game()
	main._invalidate_single_player_level_cache()
	check(main._single_player_level_word_count(fallback_level) == 1 and !main._single_player_stage_is_quiz(fallback_level, 0),
		"Fallback remains one crossword after load: " + language)
	GameState.prepare_crossword_retry(language, fallback_level)
	check(main._single_player_level_word_count(fallback_level) == 1,
		"Crossword retry keeps its format even when new questions are available: " + language)
	var result: Dictionary = main._single_player_mark_current_word_finished({}, true)
	check(bool(result.get("single_player_level_completed", false))
		and int(result.get("single_player_total_count", 0)) == 1
		and int(result.get("single_player_stage_reward_amount", 0)) > 0,
		"Fallback finishes after one win and uses the ordinary crossword prize: " + language)
	GameSession.discard_current_round()
	main._clear()

func reserved_quiz_ids(language: String, level: int) -> Array:
	var ids: Array = []
	for slot: int in GameState.get_single_level_question_slots(language, level):
		ids.append(GameState.get_single_level_question_id(language, level, slot))
	return ids

func check_completed_quiz_reservations(main: Node, language: String) -> void:
	var level: int = 5
	var theme: int = Database.get_theme_index_by_id(8)
	GameState.single_player = {}
	var queue: Array = main._campaign_quiz_queue(theme)
	var available_id: int = int(queue[0].id)
	var next_id: int = int(queue[1].id)
	var final_id: int = int(queue[2].id)
	# Check both a once-valid retired ID and a question previously assigned by the bug.
	for completed_id: int in [262, available_id]:
		GameState.single_player = {}
		GameState.clear_active_single_player_session(false)
		GameState._single_player_bucket(language)["unlocked_level"] = level
		GameState.select_single_level_theme(language, level, theme, 3)
		GameState.set_single_level_question_slots(language, level, [0, 1, 2], false)
		GameState.set_single_level_question_id(language, level, completed_id, false, 0)
		GameState.set_single_level_question_id(language, level, next_id, false, 1)
		GameState.set_single_level_question_id(language, level, final_id, false, 2)
		GameState.mark_single_player_question_seen(language, theme, 262, false)
		GameState.ensure_single_level_progress(language, level, 3)[0] = 1
		GameState.save_game()
		GameState.load_game()
		main._invalidate_single_player_level_cache()
		main._start_single_player_question(level, 1)
		check(int(main._quiz_replacement_question().get("id", -1)) == available_id,
			"Completed slots do not use an unseen replacement: " + language)
		GameState.load_game()
		check(reserved_quiz_ids(language, level) == [completed_id, next_id, final_id]
			and GameState.get_single_level_word_status(language, level, 0, 3) == 1,
			"Completed slot keeps its saved ID and status on reload: " + language)

func check_late_crossword_fallback(main: Node, language: String, resume_quiz: bool) -> void:
	var level: int = 5
	var theme: int = Database.get_theme_index_by_id(8)
	var theme_id: int = Database.get_theme_id(theme)
	var scenario: String = language + (" resume" if resume_quiz else " continue")
	GameState.single_player = {}
	GameState.clear_active_single_player_session(false)
	GameSession.discard_current_round()
	GameState._single_player_bucket(language)["unlocked_level"] = level
	GameState.select_single_level_theme(language, level, theme, 3)
	GameState.set_single_level_question_slots(language, level, [0, 1, 2], false)
	var questions: Array = Database.get_quiz_questions_by_theme_index(theme)
	for slot: int in [0, 1]:
		GameState.set_single_level_question_id(language, level, int(questions[slot].id), false, slot)
		GameState.ensure_single_level_progress(language, level, 3)[slot] = 1
	GameState.set_single_level_question_id(language, level, 262, false, 2)
	for question: Dictionary in questions:
		GameState.mark_single_player_question_seen(language, theme, int(question.id), false)
	var words: Array = Database.get_words_by_index(theme, 0)
	for word: Dictionary in words:
		GameState.mark_single_player_word_shown(language, theme, int(word.index), 0, word.text, false)
	var old_session: Dictionary = {
		"kind": "quiz" if resume_quiz else "next", "language": language, "level_index": level,
		"word_slot": 2 if resume_quiz else 1, "theme_id": theme_id,
		"data": {"question": {"id": 262}} if resume_quiz else {},
	}
	GameState.set_active_single_player_session(old_session)
	GameState.load_game()
	var loaded_session: Dictionary = GameState.get_active_single_player_session()
	var advance: Callable = main._resume_saved_single_player_level
	if !resume_quiz:
		main.single_player_active_level_index = level
		main.single_player_active_word_slot = 1
		main._quiz_selected_theme_index = theme
		main._quiz_single_player_embedded = true
		main._quiz_mode_active = true
		main._quiz_current_question = main.QUIZ_SELECTION.shuffled(questions[1])
		main._show_quiz_game_screen()
		main.game_finished = true
		main.last_result_is_win = true
		main.last_result_data = {"single_player_level_index": level, "single_player_word_slot": 1}
		advance = main._on_quiz_continue_pressed
	main._invalidate_single_player_level_cache()
	advance.call()
	check(reserved_quiz_ids(language, level) == [int(questions[0].id), int(questions[1].id), 262]
		and !loaded_session.is_empty() and GameState.get_active_single_player_session() == loaded_session,
		"Exhausted fallback keeps the original quiz slot and resume snapshot: " + scenario)
	var expected_status: String = "Пока нет новых слов" if language == "ru" else "No new words available right now"
	check(is_instance_valid(main._portrait_ad_toast) and main._portrait_ad_toast._message_label.text == expected_status.to_upper(),
		"Exhausted fallback shows the localized status: " + scenario)

	var remaining: Dictionary = words[0]
	var history: Dictionary = GameState.ensure_single_player_theme_progress(language, theme, 0)
	var key: String = Database.word_progress_key_from_text(remaining.text)
	history.seen_count.erase(key)
	history.played.erase(key)
	GameState.save_game()
	GameState.load_game()
	main._invalidate_single_player_level_cache()
	advance.call()
	await get_tree().process_frame
	check(GameSession.is_active and GameSession.get_full_word() == remaining.text
		and main.single_player_active_word_slot == 2,
		"The only unseen word starts in the third stage: " + scenario)
	GameState.load_game()
	main._invalidate_single_player_level_cache()
	var assignments: Array = GameState.get_single_level_word_assignments(language, level)
	var session: Dictionary = GameState.get_active_single_player_session()
	check(assignments.size() == 3 and assignments[0] == null and assignments[1] == null
		and assignments[2].get("id", "") == remaining.id,
		"Fallback word and empty quiz positions survive reload: " + scenario)
	check(GameState.get_single_level_question_slots(language, level) == [0, 1]
		and GameState.get_single_level_played_count(language, level, 3) == 2
		and session.get("kind", "") == "word" and int(session.get("word_slot", -1)) == 2,
		"Reload preserves completed quizzes and resumes the converted slot as a word: " + scenario)
	GameSession.discard_current_round()
	main._resume_saved_single_player_level()
	check(GameSession.is_active and GameSession.get_full_word() == remaining.text,
		"Converted crossword can be resumed after reload: " + scenario)
	main.game_finished = true
	main.last_result_is_win = true
	main.last_result_data = main._single_player_mark_current_word_finished({}, true, true, true)
	main._show_single_player_reward_chain_screen()
	var prize: Node = main.content.find_child("LevelCompletionRewardPrize", true, false)
	check(prize != null and prize.has_node("ChestClosedVisual"),
		"A quiz level still awards its chest after a fallback crossword: " + scenario)
	GameState.clear_pending_single_player_reward(false)
	GameSession.discard_current_round()
	main._clear()

func check_quiz_lengths(main: Node, language: String) -> void:
	for wins: int in [3, 4, 5]:
		GameState.single_player = {}
		GameState._single_player_bucket(language)["unlocked_level"] = 25
		var count := wins
		GameState.select_single_level_theme(language, 25, 0, count)
		GameState.set_single_level_question_slots(language, 25, range(count))
		GameState.load_game()
		main._invalidate_single_player_level_cache()
		check(main._single_player_level_word_target(25) == count, "Reload preserves quiz length: " + language)
		for slot: int in range(count):
			var result := GameState.mark_single_level_word_played(language, 25, slot, count, slot < wins, true, -1, false, false)
			var expected: int = {3: 100, 4: 160, 5: 235}[wins] if slot == count - 1 else 0
			check(result.completion_bonus == expected, "Quiz bonus by correct answers: " + language)
		var repeat := GameState.mark_single_level_word_played(language, 25, count - 1, count, true, true, -1, false, false)
		check(repeat.completion_bonus == 0, "Repeated quiz result has no second bonus: " + language)

func check_legacy_level(main: Node, language: String) -> void:
	for legacy: Dictionary in [
		{"level": 0, "count": 1, "slots": []},
		{"level": 1, "count": 2, "slots": [0]},
		{"level": 2, "count": 3, "slots": [1]},
	]:
		GameState.single_player = {}
		GameState.clear_active_single_player_session(false)
		GameState._single_player_bucket(language)["unlocked_level"] = legacy.level
		GameState.select_single_level_theme(language, legacy.level, 0, legacy.count)
		GameState.set_single_level_question_slots(language, legacy.level, legacy.slots)
		GameState.load_game()
		main._invalidate_single_player_level_cache()
		var count: int = main._single_player_level_word_count(legacy.level)
		check(count == legacy.count, "Started legacy level retains its stage count: " + language)
		check(main._single_player_level_question_slots(legacy.level, count) == legacy.slots,
			"Started legacy level retains its quiz slots: " + language)
		GameState.reset_single_level_attempt(language, legacy.level)
		check(main._single_player_level_word_target(legacy.level) == 1, "New attempt uses the current crossword layout: " + language)
