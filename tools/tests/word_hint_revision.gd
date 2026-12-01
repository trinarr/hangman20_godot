extends SceneTree

const WORD = preload("res://scripts/models/word_data.gd")
var checks: int = 0
var failures: int = 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if !ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var database: Node = root.get_node("Database")
	var session: Node = root.get_node("GameSession")
	var revision: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/word_hint_revision_20261004.json"))
	var later_revision: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/word_hint_revision_20261027.json"))
	var audit_revision: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/word_hint_revision_20261027_audit.json"))
	var release_revision: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/word_hint_revision_20261116.json"))
	var latest_hints: Dictionary = {}
	var changes: Array = revision.changes + later_revision.changes + audit_revision.changes + release_revision.changes
	for row: Dictionary in changes:
		latest_hints[row.id] = row.new_hint
	var catalog_revision: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/word_catalog_merges_20261201.json"))
	for edit: Dictionary in catalog_revision["merges"] + catalog_revision["recalibrations"]:
		if edit.has("hint"):
			latest_hints[edit["canonical_before"]["id"]] = edit["hint"]
	var hint_tiers: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/word_hint_tiers_20261201.json"))
	for section: String in [
		"changes", "priority_changes", "softened_changes", "answer_leak_changes",
		"fact_check_changes", "readability_changes", "final_editorial_changes",
		"lower_difficulty_editorial_changes",
	]:
		for edit: Dictionary in hint_tiers[section]:
			latest_hints[edit["id"]] = edit["after"]
	var count: int = 0
	for language: String in ["ru", "en"]:
		database.load_languages(language, language)
		for row: Dictionary in changes:
			if row.language != language:
				continue
			count += 1
			var current_hint: String = str(latest_hints.get(row.id, row.new_hint)).trim_suffix(".")
			var text: String = database.normalize_loaded_word(row.answer)
			var ref: Dictionary = database.resolve_saved_word(int(row.theme_id), text, row.id)
			check(!ref.is_empty() and ref.id == row.id, "Stable identity did not resolve: " + row.id)
			check(ref.hint == current_hint, "Runtime hint differs: " + row.id)
			var word: RefCounted = WORD.new(text, database.get_word_difficulty(database.get_theme_index_by_id(int(row.theme_id)), int(ref.index)), database.get_theme_index_by_id(int(row.theme_id)), int(ref.index), row.id)
			session.start_round(word)
			check(session.get_word_hint() == current_hint, "New round uses old hint: " + row.id)
			# Existing paid/unlocked hints are snapshots of the current round.
			var saved: Dictionary = session.to_save_data()
			saved.word_hint_text = row.hint
			saved.comment_hint_unlocked = true
			saved.open_hint_used = true
			saved.mistakes = 1
			check(session.restore_from_save_data(saved), "Old round did not restore: " + row.id)
			check(session.word_data.id == row.id and session.mistakes == 1 and session.comment_hint_unlocked and session.open_hint_used,
				"Paid hint or progress lost: " + row.id)
			check(session.get_word_hint() == row.hint, "Existing round snapshot changed: " + row.id)
			saved.erase("word_hint_text")
			check(session.restore_from_save_data(saved) and session.get_word_hint() == current_hint,
				"Missing saved hint did not fall back to current database: " + row.id)
	check(count == 989, "Wrong hint revision quota")
	print("WORD_HINT_REVISION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
