extends Node


const GAME_DESIGN: GDScript = preload("res://scripts/core/game_design_config.gd")
const WORD_CROSSWORD = preload("res://scripts/core/word_crossword.gd")
const CROSSWORD_STARTERS = preload("res://scripts/core/crossword_starters.gd")

signal changed
signal round_won
signal round_lost
signal hint_letters_selected(letters: PackedStringArray, is_correct: bool)
signal hint_activated(hint_type: String, source: String)

var WRONG_LETTER_VIBRATION_MS: int = GAME_DESIGN.get_int(
	"gameplay.vibration.wrong_letter_ms"
)
var MAX_MISTAKES: int = GAME_DESIGN.get_int_range("gameplay.max_mistakes", 1, 64)
var CROSSWORD_MAX_MISTAKES: int = GAME_DESIGN.get_int_range("gameplay.crossword_max_mistakes", 1, 64)

var round_id: String = ""
var word_index: int = -1
var theme_id: int = -1
var word_data: WordData = null
var crossword: RefCounted
var letters: PackedStringArray = []
var revealed: Array = []
var correct_letters: PackedStringArray = []
var wrong_letters: PackedStringArray = []
var misplaced_letters: PackedStringArray = []
var removed_wrong_letters: PackedStringArray = []
var mistakes: int = 0
var total_mistakes: int = 0
var continued: bool = false
var attempt_limit: int = MAX_MISTAKES
var unlimited_attempts: bool = false
var is_active: bool = false
var loss_deferred: bool = false
var mode: int = GameState.GameMode.SINGLE_PLAYER
var open_hint_used: bool = false
var tutorial_hints_remaining: int = 0
# Preserve consumed hints and their disabled letters in existing round snapshots.
var remove_wrong_hint_used: bool = false
var open_hint_ad_reuse_available: bool = false
var remove_wrong_hint_ad_reuse_available: bool = false
var comment_hint_unlocked: bool = false
var word_hint_text: String = ""
var crossword_starter_cells := PackedInt32Array()
var crossword_starter_letters := PackedStringArray()

func get_remaining_attempts() -> int:
	if loss_deferred:
		return 0
	return maxi(attempt_limit - mistakes, 0)

func get_reward_attempts() -> int:
	return 0 if continued else maxi(attempt_limit - total_mistakes, 0)

func start_round(
	word: WordData, word_count: int = 1,
	opening_words: Array = [], campaign_candidates: Variant = null, retry_entries: Array = [],
	theme_candidates: Variant = null, allow_unlimited_attempts: bool = false
) -> void:
	var max_answer_cells: int = GAME_DESIGN.get_int("gameplay.crossword_max_answer_cells")
	if word.text.length() > max_answer_cells:
		return
	round_id = "%d:%d" % [Time.get_ticks_usec(), randi()]
	word_data = word
	word_index = word.index
	theme_id = word.theme_index
	var reference: Dictionary = Database.resolve_saved_word(Database.get_theme_id(theme_id), word.text, word.id)
	if word_data.id.is_empty():
		word_data.id = str(reference.get("id", ""))
	mode = GameState.GameMode.SINGLE_PLAYER
	attempt_limit = CROSSWORD_MAX_MISTAKES
	unlimited_attempts = allow_unlimited_attempts
	var candidates: Array = []
	if theme_id >= 0:
		candidates = theme_candidates if theme_candidates is Array else Database.get_words_by_index(theme_id)
	var puzzle_candidates: Array = candidates
	var use_opening: bool = (
		!opening_words.is_empty()
		and opening_words.size() == word_count and opening_words[0] == word.text
	)
	if use_opening:
		puzzle_candidates = candidates.filter(func(candidate: Dictionary) -> bool: return opening_words.has(candidate.text))
		use_opening = puzzle_candidates.size() == word_count
		if !use_opening:
			puzzle_candidates = candidates
	if campaign_candidates is Array and !use_opening:
		puzzle_candidates = campaign_candidates
	crossword = WORD_CROSSWORD.restore(word.text, retry_entries, max_answer_cells) if !retry_entries.is_empty() else null
	if crossword == null:
		crossword = WORD_CROSSWORD.build(word.text, word.difficulty, puzzle_candidates, word_count)
	letters = crossword.letters
	word_hint_text = str(reference.get("hint", ""))
	is_active = word.text.length() > 0
	var starter_cells: Array = []
	if use_opening:
		starter_cells = Array(CROSSWORD_STARTERS.transfer_cells(crossword))
	else:
		starter_cells = Array(CROSSWORD_STARTERS.choose(crossword, candidates, Database.current_language))
	_reset_crossword_progress(starter_cells)
	emit_signal("changed")

func _reset_crossword_progress(starter_cells: Array) -> void:
	revealed.clear()
	correct_letters.clear()
	wrong_letters.clear()
	misplaced_letters.clear()
	removed_wrong_letters.clear()
	mistakes = 0
	total_mistakes = 0
	continued = false
	loss_deferred = false
	open_hint_used = false
	tutorial_hints_remaining = GAME_DESIGN.get_int_range("progression.guided_onboarding.tutorial_letter_hints", 0, 99)
	remove_wrong_hint_used = false
	open_hint_ad_reuse_available = false
	remove_wrong_hint_ad_reuse_available = false
	comment_hint_unlocked = false
	for i in range(letters.size()):
		revealed.append(_is_separator(letters[i]))
	_set_crossword_starters(starter_cells)
	for index: int in crossword_starter_cells:
		revealed[index] = true

func is_tutorial_crossword() -> bool:
	if crossword == null or theme_id < 0:
		return false
	var words: Array = GAME_DESIGN.opening_crossword_words(1, Database.current_language, Database.get_theme_id(theme_id))
	return words.size() == 2 and crossword.entries.map(func(entry: Dictionary): return entry.text) == words

func to_save_data() -> Dictionary:
	if word_data == null or mode != GameState.GameMode.SINGLE_PLAYER:
		return {}
	return {
		"round_id": round_id,
		"word": word_data.text,
		"crossword": crossword.entries.duplicate(true),
		"crossword_starter_cells": Array(crossword_starter_cells),
		"word_id": word_data.id,
		"content_version": Database.WORD_CONTENT.CONTENT_VERSION,
		"difficulty": word_data.difficulty,
		"theme_id": Database.get_theme_id(theme_id),
		"word_index": word_index,
		"revealed": revealed.duplicate(),
		"correct_letters": Array(correct_letters),
		"wrong_letters": Array(wrong_letters),
		"misplaced_letters": Array(misplaced_letters),
		"removed_wrong_letters": Array(removed_wrong_letters),
		"attempt_limit": attempt_limit,
		"mistakes": clampi(mistakes, 0, attempt_limit),
		"total_mistakes": total_mistakes,
		"continued": continued,
		"loss_deferred": loss_deferred,
		"open_hint_used": open_hint_used,
		"remove_wrong_hint_used": remove_wrong_hint_used,
		"open_hint_ad_reuse_available": open_hint_ad_reuse_available,
		"remove_wrong_hint_ad_reuse_available": remove_wrong_hint_ad_reuse_available,
		"comment_hint_unlocked": comment_hint_unlocked,
		"word_hint_text": word_hint_text,
	}

func _packed_string_array_from_save(source: Variant) -> PackedStringArray:
	var result := PackedStringArray()
	if source is Array:
		for value: Variant in source:
			var letter: String = str(value)
			if letter.length() == 1 and !result.has(letter):
				result.append(letter)
	return result

func restore_from_save_data(source: Dictionary, allow_unlimited_attempts: bool = false, restart_tutorial: bool = false) -> bool:
	if !_home_profile_restore_from_save_data(source, allow_unlimited_attempts):
		return false
	if restart_tutorial and is_tutorial_crossword():
		_reset_crossword_progress(Array(CROSSWORD_STARTERS.transfer_cells(crossword)))
	emit_signal("changed")
	return true

func get_saved_attempt_limit(source: Dictionary) -> int:
	return clampi(int(source.get("attempt_limit", MAX_MISTAKES)), 1, 64)

func _home_profile_restore_from_save_data(source: Dictionary, allow_unlimited_attempts: bool = false) -> bool:
	var text: String = WordManager.normalize_word(str(source.get("word", "")))
	var restored_theme_index: int = Database.get_theme_index_by_id(
		int(source.get("theme_id", -1))
	)
	var reference: Dictionary = Database.resolve_saved_word(int(source.get("theme_id", -1)), text, str(source.get("word_id", "")))
	var restored_word_index: int = int(reference.get("index", -1))
	if text.is_empty() or restored_theme_index < 0 or reference.is_empty():
		return false
	var restored_board: RefCounted
	if source.has("crossword"):
		restored_board = WORD_CROSSWORD.restore(text, source["crossword"])
		if restored_board == null:
			return false
	else:
		restored_board = WORD_CROSSWORD.build(text, 0.0, [], 1)
	var restored_letters: PackedStringArray = restored_board.letters
	var restored_revealed_variant: Variant = source.get("revealed", [])
	if !(restored_revealed_variant is Array):
		return false
	var restored_revealed: Array = Array(restored_revealed_variant)
	if restored_revealed.size() != restored_letters.size():
		return false
	for index: int in range(restored_revealed.size()):
		restored_revealed[index] = bool(restored_revealed[index]) or _is_separator(restored_letters[index])

	word_data = WordData.new(
		text,
		clampf(float(source.get("difficulty", 0.0)), 0.0, 1.0),
		restored_theme_index,
		restored_word_index,
		str(reference["id"])
	)
	word_index = restored_word_index
	theme_id = restored_theme_index
	mode = GameState.GameMode.SINGLE_PLAYER
	crossword = restored_board
	letters = restored_letters
	revealed = restored_revealed.duplicate()
	_set_crossword_starters(source.get("crossword_starter_cells", []))
	# Older rounds displayed some starter codes above the grid. Move those clues
	# onto their saved cells while leaving the last move to the player.
	var hidden_cells: int = revealed.count(false)
	for index: int in crossword_starter_cells:
		if !revealed[index] and hidden_cells > 1:
			revealed[index] = true
			hidden_cells -= 1
	correct_letters = _packed_string_array_from_save(source.get("correct_letters", []))
	wrong_letters = _packed_string_array_from_save(source.get("wrong_letters", []))
	misplaced_letters = _packed_string_array_from_save(source.get("misplaced_letters", []))
	removed_wrong_letters = _packed_string_array_from_save(source.get("removed_wrong_letters", []))
	attempt_limit = get_saved_attempt_limit(source)
	unlimited_attempts = allow_unlimited_attempts
	var saved_loss_deferred: bool = bool(source.get("loss_deferred", false))
	mistakes = clampi(int(source.get("mistakes", 0)), 0, attempt_limit)
	if unlimited_attempts:
		# The last wrong guess was already recorded in a legacy pending round.
		mistakes = mini(mistakes + int(saved_loss_deferred), attempt_limit)
	else:
		mistakes = mini(mistakes, attempt_limit - 1)
	loss_deferred = saved_loss_deferred and !unlimited_attempts
	continued = bool(source.get("continued", false))
	var minimum_errors := attempt_limit if continued or loss_deferred else mistakes
	total_mistakes = maxi(minimum_errors, int(source.get("total_mistakes", 0)))
	open_hint_used = bool(source.get("open_hint_used", false))
	if round_id != str(source.get("round_id", "")):
		tutorial_hints_remaining = maxi(0, GAME_DESIGN.get_int_range("progression.guided_onboarding.tutorial_letter_hints", 0, 99) - int(open_hint_used))
	remove_wrong_hint_used = bool(source.get("remove_wrong_hint_used", false))
	open_hint_ad_reuse_available = bool(source.get("open_hint_ad_reuse_available", false))
	remove_wrong_hint_ad_reuse_available = bool(source.get("remove_wrong_hint_ad_reuse_available", false))
	comment_hint_unlocked = bool(source.get("comment_hint_unlocked", false))
	word_hint_text = str(source.get("word_hint_text", reference.get("hint", "")))
	round_id = str(source.get("round_id", "%d:%d" % [Time.get_ticks_usec(), randi()]))
	is_active = true
	return true

func _is_separator(letter: String) -> bool:
	return WORD_CROSSWORD.is_separator(letter)

func _set_crossword_starters(indices: Variant) -> void:
	crossword_starter_cells.clear()
	crossword_starter_letters.clear()
	if !(indices is Array):
		return
	for raw_index: Variant in indices:
		if !(raw_index is int or raw_index is float) or raw_index < 0 or raw_index >= letters.size() or int(raw_index) != raw_index:
			continue
		var index: int = int(raw_index)
		var letter: String = letters[index]
		if !_is_separator(letter) and !crossword_starter_letters.has(letter):
			crossword_starter_cells.append(index)
			crossword_starter_letters.append(letter)

func guess(letter: String, defer_loss: bool = false) -> bool:
	letter = WordManager.normalize_word(letter)
	if !can_guess_letter(letter):
		return false
	if _reveal_letter(letter):
		_publish_correct_guess()
		return true
	return _record_wrong_guess(letter, defer_loss)

func can_guess_cell(index: int) -> bool:
	return is_active and !loss_deferred and index >= 0 and index < revealed.size() and !revealed[index]

func can_guess_letter(letter: String, cell_index: int = -1) -> bool:
	if !is_active or loss_deferred or letter.length() != 1 or wrong_letters.has(letter) or removed_wrong_letters.has(letter):
		return false
	if cell_index == -1:
		return !correct_letters.has(letter)
	return can_guess_cell(cell_index) and (
		(!correct_letters.has(letter) and !crossword_starter_letters.has(letter))
		or get_hidden_letter_counts().has(letter)
	)

func guess_cell(index: int, letter: String, defer_loss: bool = false) -> bool:
	letter = WordManager.normalize_word(letter)
	if index < 0 or !can_guess_letter(letter, index):
		return false
	if letters[index] != letter:
		return _record_wrong_guess(letter, defer_loss)
	_reveal_cell(index)
	_publish_correct_guess()
	return true

func _reveal_cell(index: int) -> void:
	revealed[index] = true
	var letter: String = letters[index]
	if !correct_letters.has(letter):
		correct_letters.append(letter)

func get_hidden_letter_counts() -> Dictionary:
	var counts: Dictionary = {}
	for index: int in range(letters.size()):
		if !revealed[index]:
			var letter: String = letters[index]
			counts[letter] = int(counts.get(letter, 0)) + 1
	return counts

func _publish_correct_guess() -> void:
	if is_word_completed():
		is_active = false
		changed.emit()
		round_won.emit()
	else:
		changed.emit()

func _record_wrong_guess(letter: String, defer_loss: bool) -> bool:
	# Count the last error before the offer, even when the player later continues.
	total_mistakes += 1
	# A wrong placement does not eliminate a letter that belongs to another cell.
	if !letters.has(letter):
		wrong_letters.append(letter)
	elif !misplaced_letters.has(letter):
		misplaced_letters.append(letter)
	var reaches_loss_limit: bool = !unlimited_attempts and mistakes + 1 >= attempt_limit
	if defer_loss and reaches_loss_limit:
		loss_deferred = true
	else:
		# Keep the remaining-attempt star calculation and the saved count bounded.
		mistakes = mini(mistakes + 1, attempt_limit)
	if int(GameState.settings[4]) == 2:
		# A short pulse gives subtle feedback without interrupting gameplay.
		Input.vibrate_handheld(WRONG_LETTER_VIBRATION_MS)
	if reaches_loss_limit and !loss_deferred:
		is_active = false
		emit_signal("changed")
		emit_signal("round_lost")
	else:
		emit_signal("changed")
	return false

func has_deferred_loss() -> bool:
	return loss_deferred

func grant_deferred_attempt(attempt_count: int = 1) -> bool:
	if !loss_deferred or !is_active:
		return false
	var granted_attempts: int = clampi(attempt_count, 1, attempt_limit)
	continued = true
	loss_deferred = false
	# The deferred final mistake was never committed. Clearing the deferred flag
	# already restores one attempt; roll back additional mistakes so the refill
	# leaves the requested number of real guesses on the gameplay counter.
	mistakes = maxi(mistakes - (granted_attempts - 1), 0)
	emit_signal("changed")
	return true

func resolve_deferred_loss() -> bool:
	if !loss_deferred:
		return false
	loss_deferred = false
	mistakes = attempt_limit
	is_active = false
	emit_signal("changed")
	emit_signal("round_lost")
	return true

func _reveal_letter(letter: String) -> bool:
	var found := false
	for i in range(letters.size()):
		if letters[i] == letter:
			revealed[i] = true
			found = true
	if found and !correct_letters.has(letter):
		correct_letters.append(letter)
	return found

func can_use_open_letter_hint(word_index: int = 0) -> bool:
	return (
		is_active
		and !loss_deferred
		and (mode != GameState.GameMode.SINGLE_PLAYER
			or GameState.is_single_player_hint_unlocked(Database.current_language, GameState.HINT_OPEN_LETTER))
		and !_open_letter_hint_candidates(word_index).is_empty()
		and _hints_allowed()
	)

func can_use_open_letter_hint_ad(word_index: int = 0) -> bool:
	# Only legacy rewarded requests are limited to one reuse per round.
	return open_hint_used and open_hint_ad_reuse_available and can_use_open_letter_hint(word_index)

func has_word_hint() -> bool:
	return word_hint_text.strip_edges() != ""

func can_unlock_comment_hint() -> bool:
	return (
		is_active
		and !comment_hint_unlocked
		and has_word_hint()
		and _hints_allowed()
	)

func can_view_comment_hint() -> bool:
	return is_active and comment_hint_unlocked and has_word_hint() and _hints_allowed()

func _hints_allowed() -> bool:
	# Hints belong to database-backed rounds.
	return theme_id >= 0

func _open_letter_hint_candidates(word_index: int) -> PackedInt32Array:
	var candidates := PackedInt32Array()
	if crossword != null:
		for index: int in crossword.word_cell_indices(word_index):
			if !revealed[index]:
				candidates.append(index)
	return candidates

func use_tutorial_letter_hint(word_index: int) -> bool:
	if tutorial_hints_remaining <= 0 or !can_use_open_letter_hint(word_index) or !is_tutorial_crossword():
		return false
	tutorial_hints_remaining -= 1
	open_hint_used = true
	_apply_open_letter_hint(_open_letter_hint_candidates(word_index), "tutorial")
	return true

func use_open_letter_hint(word_index: int = 0) -> bool:
	if !can_use_open_letter_hint(word_index):
		return false
	var candidates := _open_letter_hint_candidates(word_index)
	var payment: int = GameState.pay_for_hint(GameState.HINT_OPEN_LETTER, false)
	if payment == GameState.HintPayment.FAILED:
		return false
	open_hint_ad_reuse_available = !open_hint_used
	open_hint_used = true
	_apply_open_letter_hint(candidates, "inventory")
	return true

func use_open_letter_hint_ad(word_index: int = 0) -> bool:
	if !can_use_open_letter_hint_ad(word_index):
		return false
	open_hint_ad_reuse_available = false
	_apply_open_letter_hint(_open_letter_hint_candidates(word_index), "rewarded")
	return true

func _apply_open_letter_hint(candidates: PackedInt32Array, source: String) -> void:
	var index: int = candidates[randi_range(0, candidates.size() - 1)]
	_reveal_cell(index)
	if source != "rewarded" and mode != GameState.GameMode.SINGLE_PLAYER:
		GameState.save_game()
	hint_letters_selected.emit(PackedStringArray([letters[index]]), true)
	hint_activated.emit(GameState.HINT_OPEN_LETTER, source)
	_publish_correct_guess()

func unlock_comment_hint() -> bool:
	if comment_hint_unlocked:
		return can_view_comment_hint()
	if !can_unlock_comment_hint():
		return false
	var payment: int = GameState.pay_for_hint(
		GameState.HINT_COMMENT,
		false
	)
	if payment == GameState.HintPayment.FAILED:
		return false
	comment_hint_unlocked = true
	hint_activated.emit(GameState.HINT_COMMENT, "inventory" if payment == GameState.HintPayment.FREE_HINT else "coins")
	if mode != GameState.GameMode.SINGLE_PLAYER:
		GameState.save_game()
	emit_signal("changed")
	return true

func get_full_word() -> String:
	return "" if word_data == null else word_data.text

func get_word_hint() -> String:
	return word_hint_text

func get_crossword_comments() -> PackedStringArray:
	var comments := PackedStringArray()
	if crossword == null:
		return comments
	var catalog_theme_id: int = Database.get_theme_id(theme_id)
	for index: int in range(crossword.entries.size()):
		if index == 0:
			comments.append(get_word_hint().strip_edges())
		else:
			var word: String = crossword.entries[index]["text"]
			var reference: Dictionary = Database.resolve_saved_word(catalog_theme_id, word)
			comments.append(str(reference.get("hint", "")).strip_edges())
	return comments

func is_word_completed() -> bool:
	for i in range(letters.size()):
		if !_is_separator(letters[i]) and !bool(revealed[i]):
			return false
	return letters.size() > 0

func discard_current_round() -> void:
	word_index = -1
	theme_id = -1
	word_data = null
	crossword = null
	letters.clear()
	revealed.clear()
	correct_letters.clear()
	wrong_letters.clear()
	misplaced_letters.clear()
	removed_wrong_letters.clear()
	mistakes = 0
	total_mistakes = 0
	continued = false
	attempt_limit = MAX_MISTAKES
	unlimited_attempts = false
	loss_deferred = false
	is_active = false
	mode = GameState.GameMode.SINGLE_PLAYER
	open_hint_used = false
	tutorial_hints_remaining = 0
	remove_wrong_hint_used = false
	open_hint_ad_reuse_available = false
	remove_wrong_hint_ad_reuse_available = false
	comment_hint_unlocked = false
	word_hint_text = ""
	_set_crossword_starters([])
	GameState.reset_current_game()

func finish_result(is_win: bool) -> Dictionary:
	var result := {
		"title": Database.tr_text(33 if is_win else 34, "VICTORY" if is_win else "DEFEAT"),
		"lines": []
	}
	if word_data == null:
		return result

	if is_win and theme_id >= 0:
		GameState.mark_single_player_word_guessed(
			Database.current_language,
			theme_id,
			word_index,
			Database.get_words_by_index(theme_id, 0).size(),
			word_data.text,
			false
		)

	return result
