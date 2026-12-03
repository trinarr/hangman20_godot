extends SceneTree
# Integration checks: real Home/Continue routing, isolated user://.
var main: Node
var state: Node
var session: Node
var database: Node
var checks: int = 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func _process(_delta: float) -> bool:
	# The dummy renderer never submits GPU frames. Advance only that fence;
	# navigation, saves, reward claims and scene construction run normally.
	if DisplayServer.get_name() == "headless":
		RenderingServer.frame_post_draw.emit()
	elif OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)
	return false

func check(value: bool, message: String) -> void:
	checks += 1
	if !value:
		failures.append(message)

func settle() -> void:
	await create_timer(5.0).timeout

func begin_level(level: int, legacy_quiz: bool = false) -> void:
	main.show_menu()
	state._single_player_bucket(database.current_language)["unlocked_level"] = level
	state.reset_single_level_attempt(database.current_language, level)
	if legacy_quiz:
		state.set_single_level_question_slots(database.current_language, level, [0])
	main._invalidate_single_player_level_cache()
	main._show_single_player_level_popup(level)
	await settle()
	var theme: int = int(main._single_player_level_theme_options(level)[0])
	main._select_single_player_popup_theme(level, theme)
	main._start_single_player_popup_level(level)
	await settle()

func resume() -> void:
	main.show_menu()
	state.load_game()
	await settle()
	main._open_single_player_from_home(Callable(main, "_resume_saved_single_player_level"))
	await settle()

func run() -> void:
	state = root.get_node("GameState")
	session = root.get_node("GameSession")
	database = root.get_node("Database")
	state.guided_onboarding_completed = true
	state.accepted_legal_documents_version = state.LEGAL_DOCUMENTS_VERSION
	database.load_languages("ru", "ru")
	Engine.time_scale = 8.0
	root.size = Vector2i(480, 1068)
	main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	await settle()
	await begin_level(1)
	check(session.is_active and main.game_screen_visible, "Word level opened")
	var text: String = session.word_data.text
	var wrongs: Array[String] = []
	for letter: String in ["А", "Б", "В", "Г", "Д", "Е", "Ж", "З", "И", "Й", "К", "Л", "М", "Н", "О", "П", "Р", "С", "Т", "У", "Ф", "Х", "Ц", "Ч", "Ш", "Щ", "Ъ", "Ы", "Ь", "Э", "Ю", "Я"]:
		if !text.contains(letter):
			wrongs.append(letter)
	session.guess(wrongs[0])
	var saved: Dictionary = session.to_save_data()
	var coins: int = state.get_soft_currency()
	var hearts: int = state.get_hearts()
	await resume()
	check(session.to_save_data() == saved, "Continue preserves word, guesses, attempts and hints")
	check(state.get_soft_currency() == coins and state.get_hearts() == hearts, "Resume does not charge currency or hearts")
	for index: int in range(1, 6):
		session.guess(wrongs[index], true)
		await settle()
	check(session.has_deferred_loss(), "Last-chance fixture created")
	saved = session.to_save_data()
	await resume()
	check(session.has_deferred_loss() and session.to_save_data() == saved, "Deferred last attempt survives reload")
	check(state.get_hearts() == hearts, "Pending last chance does not charge a heart")
	main._decline_single_player_extra_attempt()
	check(main._portrait_handle_modal_back_request() and session.has_deferred_loss() and !main.game_finished, "Second-level continuation cannot be declined or closed by Back after reload")
	var popup: Node = get_nodes_in_group(&"single_player_last_chance_popup")[0]
	var popup_stage: Control = popup.find_child("CenteredPopupStage", true, false)
	check(popup_stage.get_children().filter(func(node: Node) -> bool: return node is StageRoundButton).is_empty(), "Protected continuation has no close affordance")
	# Resolve loss and interrupt before result presentation can finish.
	session.resolve_deferred_loss()
	var lost_hearts: int = state.get_hearts()
	check(lost_hearts == hearts, "Protected onboarding loss preserves hearts")
	await resume()
	check(state.get_hearts() == lost_hearts, "Reloaded loss does not charge another heart")
	check(!state.is_single_level_completed(database.current_language, 1, 1), "One-stage defeat does not complete the level")
	check(session.is_active and session.mistakes == 0 and main.single_player_active_level_index == 1, "Continue restarts the defeated level")
	# The first ordinary level has the same durable last-chance flow, but charges
	# one heart only when the pending decision is resolved as a defeat.
	var ordinary_level: int = 3
	await begin_level(ordinary_level)
	check(session.is_active and main.game_screen_visible, "Ordinary word stage opened")
	hearts = state.get_hearts()
	for letter: String in database.get_alphabet():
		if !session.letters.has(letter):
			session.guess(letter, true)
			# This suite tests persistence between ordinary player actions. Let
			# the attempts-counter copies finish before submitting the next guess.
			await settle()
			if session.has_deferred_loss():
				break
	check(session.has_deferred_loss(), "Ordinary loss waits for the last-chance decision")
	await resume()
	check(session.has_deferred_loss() and state.get_hearts() == hearts, "Ordinary pending loss survives restart without charging a heart")
	session.resolve_deferred_loss()
	lost_hearts = state.get_hearts()
	check(lost_hearts == hearts - 1, "Ordinary defeat charges exactly one heart")
	await resume()
	check(state.get_hearts() == lost_hearts, "Restart after ordinary defeat never charges a second heart")
	await begin_level(4)
	check(main._quiz_screen_active and !main._quiz_hint_buttons[0].get("button_disabled"), "50/50 is available on the first quiz level")
	main._on_quiz_fifty_fifty_pressed()
	var hidden_indices: Array = main._quiz_fifty_fifty_hidden_indices.duplicate()
	check(hidden_indices.size() == 2, "50/50 hides two wrong answers")
	var quiz: Dictionary = state.get_active_single_player_session()
	await resume()
	check(main._quiz_screen_active, "Continue resumes quiz")
	check(main._quiz_current_question == quiz.data.question, "Quiz question and answer order survive reload")
	check(main._quiz_fifty_fifty_used and main._quiz_fifty_fifty_hidden_indices.map(func(value: Variant) -> int: return int(value)) == hidden_indices, "Used quiz hint stays used")
	check(main._quiz_question_ready_at_msec > 0, "Restored quiz timer starts after entrance")
	var stars_before_answer: int = state.get_stars()
	main._quiz_question_ready_at_msec = Time.get_ticks_msec()
	main._on_quiz_answer_selected(main._quiz_correct_answer_index())
	var stars_after_answer: int = state.get_stars()
	check(state.get_active_single_player_session().kind == "next", "Quiz result persists before animation")
	check(stars_after_answer == stars_before_answer + main._quiz_speed_reward_amount(main.PORTRAIT_QUIZ_SPEED_LIGHTNING), "Fast answer still credits stars without a star counter")
	await settle()
	check(main._quiz_screen_active and main.single_player_active_word_slot == 1, "Fast answer advances without a star counter as a flight target")
	check(!main._quiz_fifty_fifty_used and main._quiz_answer_buttons.all(func(button: Button) -> bool: return button.visible and !button.disabled), "The next question restores every answer and resets the paid hint state")
	await resume()
	check(state.get_stars() == stars_after_answer, "Continue does not repeat quiz speed stars")
	await begin_level(0, true)
	hearts = state.get_hearts()
	main._on_quiz_answer_selected((main._quiz_correct_answer_index() + 1) % main._quiz_answer_buttons.size())
	var excluded: Array = main._quiz_fifty_fifty_hidden_indices.duplicate()
	check(state.get_hearts() == hearts and !main.game_finished and state.get_active_single_player_session().kind == "quiz", "First quiz mistake preserves the active unanswered stage")
	await resume()
	check(state.get_hearts() == hearts, "Restart after mistake preserves hearts")
	check(main._quiz_fifty_fifty_hidden_indices == excluded, "Restart after mistake preserves excluded answers")
	check(main._quiz_retry_mistake and !main._quiz_answer_locked, "Restart after mistake allows another choice without a speed bonus")
	main.queue_free()
	await process_frame
	print("RESUME_FLOW " + JSON.stringify({"checks":checks,"failures":failures}))
	quit(0 if failures.is_empty() else 1)
