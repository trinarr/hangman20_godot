extends Node

var failures: Array[String] = []
var checks: int = 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if !condition:
		failures.append(message)
		push_error(message)

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	# Run with an isolated Godot profile; the fixture deliberately writes saves.
	GameState.single_player = {}
	Database.load_languages("en", "en")
	GameState.progress = {}
	GameState.single_player = {}
	GameState.interface_language = "ru"
	GameState.word_language = "ru"
	Database.load_languages("ru", "ru")
	GameState.set_single_level_question_slots("ru", 4, [0, 1, 2])
	var first: Dictionary = GameState.mark_single_level_word_played("ru", 4, 0, 3, true, true, -1, true, false)
	check(!first.completed and first.completion_bonus == 0, "There is no completion reward after the first question")
	var second: Dictionary = GameState.mark_single_level_word_played("ru", 4, 1, 3, false, true, -1, true, false)
	check(!second.retry_crossword and !second.completed, "A wrong quiz answer leaves the next question available")
	var third: Dictionary = GameState.mark_single_level_word_played("ru", 4, 2, 3, true, true, -1, true, false)
	check(third.completed and !third.perfect and third.completion_bonus > 0, "A mixed quiz sequence completes and earns its prize")
	var coins: int = GameState.get_soft_currency()
	var repeated: Dictionary = GameState.mark_single_level_word_played("ru", 4, 2, 3, false, true, -1, true, false)
	check(repeated.completion_bonus == 0 and GameState.get_soft_currency() == coins, "Duplicate result cannot award more coins")
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main._clear()
	var boundary_answer := WordData.new("ЭСТАФЕТНАЯ ПАЛОЧКА", .2, -1, -1)
	var oversized_word := "ПЕРЕТРЕНИРОВАННОСТЬ"
	GameSession.start_round(boundary_answer, 2, [], [{"text": oversized_word, "difficulty": .2}])
	check(GameSession.crossword.entries.size() == 1, "An oversized candidate is excluded from the new crossword")
	var retry_entries: Array = GameSession.to_save_data()["crossword"]
	retry_entries.append({"text": oversized_word, "x": 0, "y": 2, "vertical": false})
	check(GameSession.WORD_CROSSWORD.restore(boundary_answer.text, retry_entries) != null, "The saved board format can still read the fixture")
	GameSession.start_round(boundary_answer, 2, [], [], retry_entries)
	check(GameSession.crossword.entries.size() == 1, "Retry rebuilds the board when a saved entry exceeds the new limit")
	var round_id: String = GameSession.round_id
	GameSession.start_round(WordData.new(oversized_word, .2, -1, -1))
	check(GameSession.round_id == round_id, "An oversized primary answer cannot start a new round")
	check(GameSession.letters.size() == 18 and GameSession.revealed[10], "An eighteen-cell phrase includes its visible separator")
	main.game_finished = false
	main.show_game_screen()
	GameSession.revealed.fill(true)
	main._refresh_game_screen()
	await get_tree().process_frame
	var visible_letters: int = 0
	for glyph: Label in main._portrait_crossword._glyphs:
		if glyph == null or !glyph.visible:
			continue
		visible_letters += 1
		var tile: Control = glyph.get_parent()
		var font: Font = glyph.get_theme_font("font")
		var text_width: float = font.get_string_size(glyph.text, HORIZONTAL_ALIGNMENT_LEFT, -1, glyph.get_theme_font_size("font_size")).x
		check(text_width <= tile.size.x + 2.0, "Long answer glyph overflows its cell: %s %.2f / %.2f" % [glyph.text, text_width, tile.size.x])
	check(visible_letters == 17, "All letters in the boundary-length answer are displayed")
	# Completion rules are tested independently of result-screen animations.
	GameSession.round_won.disconnect(main._on_round_won)
	GameSession.revealed.fill(false)
	GameSession.revealed[10] = true
	for letter: String in GameSession.letters:
		if !GameSession._is_separator(letter) and GameSession.is_active:
			GameSession.guess(letter)
	check(GameSession.is_word_completed(), "A boundary-length phrase can be completed")
	GameSession.start_round(WordData.new("DIRECTOR'S CUT", .3, -1, -1))
	for letter: String in GameSession.letters:
		if !GameSession._is_separator(letter) and GameSession.is_active:
			GameSession.guess(letter)
	check(GameSession.is_word_completed(), "Possessive punctuation cannot be completed")
	check_separator_cells(main)
	GameSession.discard_current_round()
	main.show_menu()
	await get_tree().create_timer(2.0).timeout
	main.queue_free()
	await get_tree().process_frame
	print("STAGE_DIFFICULTY ", JSON.stringify({"checks": checks, "failures": failures}))
	get_tree().quit(0 if failures.is_empty() else 1)

func check_separator_cells(main: Node) -> void:
	GameSession.start_round(WordData.new("А Б-В—Г'Д", .3, -1, -1))
	main.show_game_screen()
	var grid = main._portrait_crossword
	var space_tile: Panel = grid._tiles[1]
	var space_style: StyleBox = space_tile.get_theme_stylebox("panel")
	for index: int in [1, 3, 5, 7]:
		var symbol: String = GameSession.letters[index]
		var tile: Panel = grid._tiles[index]
		check(tile.get_theme_stylebox("panel") == space_style, "Separator uses the same gray cell as a space: " + symbol)
		check(GameSession.revealed[index] and grid.letter_glyph(index) == null
			and tile.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Separator is visible without a guess and cannot be selected: " + symbol)
		if symbol != " ":
			var label := tile.find_child("Separator", true, false) as Label
			check(label != null and label.text == symbol, "Punctuation remains visible inside its cell: " + symbol)
			var glyph: Label = grid.letter_glyph(0)
			check(label.get_theme_font("font") == glyph.get_theme_font("font")
				and label.get_theme_font_size("font_size") == glyph.get_theme_font_size("font_size"),
				"Punctuation uses the same font as letters: " + symbol)
