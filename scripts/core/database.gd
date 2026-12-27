extends Node

const GAME_DESIGN: GDScript = preload("res://scripts/core/game_design_config.gd")
const WORD_CONTENT: GDScript = preload("res://scripts/core/word_content_migration.gd")

var data: Dictionary = {}
var hints: Dictionary = {}
# `current_language` is kept as the word-database language because progress is
# keyed by it throughout the original game logic.
var current_language: String = "ru"
var interface_language: String = "ru"

# Normalized word lists are immutable after loading. Cache them per category and
# difficulty so screen rebuilds do not repeatedly normalize the whole database.
var _themes_cache: Array = []
var _themes_cache_ready: bool = false
var _words_by_index_cache: Dictionary = {}
var _words_by_text: Dictionary = {}
var _words_by_id: Dictionary = {}
var _word_progress_keys_cache: Dictionary = {}
var _word_progress_key_sets: Dictionary = {}
var _alphabet_cache := PackedStringArray()
# Parsed source files are immutable during a run. Keeping both language payloads
# avoids reparsing several hundred kilobytes of JSON whenever the player toggles
# the word database in Settings.
var _json_cache: Dictionary = {}
var _loaded_word_language: String = ""
var _word_bundle_cache: Dictionary = {}
var _word_load_thread: Thread = null
var _word_load_thread_language: String = ""
var _queued_word_load_language: String = ""

var DIFFICULTY_SPLIT: float = GAME_DESIGN.get_float_range(
	"gameplay.word_difficulty_split",
	0.0,
	1.0
)

# Stable numeric IDs are shared by data, icons, and runtime lookup. Semantic
# keys are kept separately for resource paths, diagnostics, and localization.
const THEME_IDS: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
const THEME_KEYS := {
	1: "sport",
	2: "geography",
	3: "nature",
	4: "technics",
	5: "people",
	6: "food",
	7: "science",
	8: "history",
	9: "general",
	10: "film_music",
}
const THEME_TRANSLATION_KEYS := {
	1: &"THEME_SPORT",
	2: &"THEME_GEOGRAPHY",
	3: &"THEME_NATURE",
	4: &"THEME_TECHNICS",
	5: &"THEME_PEOPLE",
	6: &"THEME_FOOD",
	7: &"THEME_SCIENCE",
	8: &"THEME_HISTORY",
	9: &"THEME_GENERAL",
	10: &"THEME_FILM_MUSIC",
}

const WORD_FILES := {
	"ru": "res://data/words_ru.json",
	"en": "res://data/words_en.json"
}

const TRANSLATION_KEYS := {
	3: &"COMMON_CONTINUE",
	12: &"WORD_DATABASE_LABEL",
	19: &"VERSION_LABEL",
	26: &"YES",
	27: &"NO",
	33: &"RESULT_VICTORY",
	34: &"RESULT_DEFEAT",
	61: &"VIBRATION",
	65: &"SOUND_MUSIC",
	71: &"LANGUAGE_RU_SHORT",
	72: &"LANGUAGE_EN_SHORT",
	73: &"ON",
	74: &"OFF",
}

const HINT_FILES := {
	"ru": "res://data/hints_ru.json",
	"en": "res://data/hints_en.json"
}

# Quiz content follows the same language selected for the Hangman word database.
# Theme and question IDs stay stable across locales so saved progress can use the
# existing per-language buckets without a second mapping table.
const QUIZ_FILES := {
	"ru": "res://data/quiz_questions_ru.json",
	"en": "res://data/quiz_questions_en.json",
}

var _quiz_questions_by_theme_cache: Dictionary = {}
var _quiz_questions_by_id: Dictionary = {}
var _quiz_workers: Dictionary = {}
var _loaded_quiz_language: String = ""
const QUIZ_EXPLANATION_FILES := {
	"ru": "res://data/quiz_explanations_ru.json",
	"en": "res://data/quiz_explanations_en.json",
}
# Load only when the first answered question needs its explanation.
var _quiz_explanations_by_language: Dictionary = {}
var _debug_summary_requested: bool = false

func _ready() -> void:
	set_process(false)

func request_debug_database_summary() -> void:
	if !OS.is_debug_build() or _debug_summary_requested:
		return
	_debug_summary_requested = true
	call_deferred("_print_debug_database_summary")


# Startup-only diagnostics. Read independently so reporting does not change the
# selected language, warm gameplay caches or interfere with background loading.
func _print_debug_database_summary() -> void:
	if not OS.is_debug_build():
		return
	for language: String in ["ru", "en"]:
		var words_source: Variant = JSON.parse_string(FileAccess.get_file_as_string(WORD_FILES[language]).trim_prefix("\ufeff"))
		var quiz_source: Variant = JSON.parse_string(FileAccess.get_file_as_string(QUIZ_FILES[language]).trim_prefix("\ufeff"))
		if not (words_source is Dictionary) or not (quiz_source is Dictionary):
			push_warning("[Database] %s | Could not read content totals" % language.to_upper())
			continue
		var words_value: Variant = words_source.get("words", {})
		var questions_value: Variant = quiz_source.get("questions", [])
		if not (words_value is Dictionary) or not (questions_value is Array):
			push_warning("[Database] %s | Invalid content structure" % language.to_upper())
			continue
		var words: Dictionary = words_value
		var questions: Array = questions_value
		var word_total: int = 0
		var quiz_counts: Dictionary = {}
		for entries: Variant in words.values():
			if entries is Array:
				word_total += entries.size()
		for question: Variant in questions:
			if question is Dictionary:
				var theme_id: int = int(question.get("theme_id", -1))
				quiz_counts[theme_id] = int(quiz_counts.get(theme_id, 0)) + 1
		print("[Database] %s | TOTAL | words=%d | quiz_questions=%d" % [language.to_upper(), word_total, questions.size()])
		for theme_id: int in THEME_IDS:
			var entries: Array = words.get(str(theme_id), [])
			print("[Database] %s | %d: %s | words=%d | quiz_questions=%d" % [
				language.to_upper(), theme_id, tr(THEME_TRANSLATION_KEYS[theme_id]),
				entries.size(), int(quiz_counts.get(theme_id, 0))
			])

func _process(_delta: float) -> void:
	for language: String in _quiz_workers.keys():
		if !_quiz_workers[language].is_alive():
			_finish_quiz_worker(language)
	if _word_load_thread != null and !_word_load_thread.is_alive():
		_finish_background_word_load(false)

func _exit_tree() -> void:
	for language: String in _quiz_workers.keys():
		_finish_quiz_worker(language)
	while _word_load_thread != null:
		_finish_background_word_load(true)

func select_languages(interface_lang: String, word_lang: String) -> void:
	interface_language = _normalize_language(interface_lang)
	current_language = _normalize_language(word_lang)
	TranslationServer.set_locale(interface_language)

func load_languages(interface_lang: String, word_lang: String) -> void:
	select_languages(interface_lang, word_lang)
	_request_word_language_load(current_language)

func get_word_language_load_status() -> Error:
	# Observe the existing worker without joining it from the loading screen.
	if _loaded_word_language == current_language:
		return OK if data.get("words") is Dictionary and !hints.is_empty() else ERR_CANT_OPEN
	if _word_load_thread != null or !_queued_word_load_language.is_empty():
		return ERR_BUSY
	return ERR_CANT_OPEN

func is_language_ready(interface_lang: String, word_lang: String) -> bool:
	return interface_language == _normalize_language(interface_lang) \
		and current_language == _normalize_language(word_lang) and get_word_language_load_status() == OK

func load_word_language(word_lang: String) -> void:
	current_language = _normalize_language(word_lang)
	_request_word_language_load(current_language)

func _ensure_word_language_loaded() -> void:
	if _loaded_word_language == current_language:
		return
	if _word_bundle_cache.has(current_language):
		_apply_word_bundle(current_language, _word_bundle_cache[current_language])
		return
	while _word_load_thread != null:
		_finish_background_word_load(true)
		if _loaded_word_language == current_language:
			return
		if _word_bundle_cache.has(current_language):
			_apply_word_bundle(current_language, _word_bundle_cache[current_language])
			return
	_load_words()
	_load_hints()
	_loaded_word_language = current_language

func _request_word_language_load(language: String) -> void:
	var normalized_language: String = _normalize_language(language)
	if _loaded_word_language == normalized_language:
		return
	if _word_bundle_cache.has(normalized_language):
		if current_language == normalized_language:
			_apply_word_bundle(normalized_language, _word_bundle_cache[normalized_language])
		return
	if _word_load_thread != null:
		if _word_load_thread_language == normalized_language:
			return
		_queued_word_load_language = normalized_language
		return

	_word_load_thread = Thread.new()
	_word_load_thread_language = normalized_language
	var start_error: int = _word_load_thread.start(
		Callable(self, "_read_word_bundle_background").bind(normalized_language)
	)
	if start_error != OK:
		_word_load_thread = null
		_word_load_thread_language = ""
		if current_language == normalized_language:
			_load_words()
			_load_hints()
			_loaded_word_language = current_language
		return
	set_process(true)

func _read_word_bundle_background(language: String) -> Dictionary:
	return {
		"words": _read_json_uncached(str(WORD_FILES.get(language, ""))),
		"hints": _read_json_uncached(str(HINT_FILES.get(language, ""))),
	}

static func _read_json_uncached(path: String) -> Variant:
	if path.is_empty() or !FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var text := file.get_as_text()
	file.close()
	if text.length() > 0 and text.unicode_at(0) == 0xFEFF:
		text = text.substr(1)
	return JSON.parse_string(text)

func _finish_background_word_load(wait_for_completion: bool) -> void:
	if _word_load_thread == null:
		return
	if !wait_for_completion and _word_load_thread.is_alive():
		return

	var loaded_language: String = _word_load_thread_language
	var result: Variant = _word_load_thread.wait_to_finish()
	_word_load_thread = null
	_word_load_thread_language = ""
	if result is Dictionary:
		var bundle: Dictionary = result
		var words_result: Variant = bundle.get("words")
		var hints_result: Variant = bundle.get("hints")
		if words_result is Dictionary and hints_result is Dictionary:
			_word_bundle_cache[loaded_language] = bundle
			_json_cache[WORD_FILES[loaded_language]] = words_result
			_json_cache[HINT_FILES[loaded_language]] = hints_result
			if current_language == loaded_language:
				_apply_word_bundle(loaded_language, bundle)

	var queued_language: String = _queued_word_load_language
	_queued_word_load_language = ""
	if !queued_language.is_empty() and !_word_bundle_cache.has(queued_language):
		_request_word_language_load(queued_language)
	elif _word_load_thread == null:
		set_process(!_quiz_workers.is_empty())

func _apply_word_bundle(language: String, bundle: Dictionary) -> void:
	var words_result: Variant = bundle.get("words")
	var hints_result: Variant = bundle.get("hints")
	if !(words_result is Dictionary) or !(hints_result is Dictionary):
		return
	_invalidate_word_runtime_cache()
	data = words_result
	hints = {}
	if hints_result.has("hints") and hints_result["hints"] is Dictionary:
		hints = hints_result["hints"]
	_loaded_word_language = language
	_validate_theme_data()
	_validate_hint_data()

func _normalize_language(lang: String) -> String:
	var normalized := lang.to_lower()
	if normalized.begins_with("ru"):
		return "ru"
	return "en"

func _load_json(path: String) -> Variant:
	if _json_cache.has(path):
		return _json_cache[path]
	if !FileAccess.file_exists(path):
		push_error("File not found: " + path)
		return null

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Can not open file: " + path)
		return null

	var text := file.get_as_text()
	file.close()

	# Several converted files have UTF-8 BOM. JSON.parse_string does not accept it.
	if text.length() > 0 and text.unicode_at(0) == 0xFEFF:
		text = text.substr(1)

	var result = JSON.parse_string(text)
	if result == null:
		push_error("JSON parse error: " + path)
	else:
		_json_cache[path] = result
	return result

func _load_words() -> void:
	_invalidate_word_runtime_cache()
	var result = _load_json(WORD_FILES[current_language])
	if result is Dictionary:
		data = result
		_validate_theme_data()
	else:
		data = {}

func _invalidate_word_runtime_cache() -> void:
	_themes_cache.clear()
	_themes_cache_ready = false
	_words_by_index_cache.clear()
	_words_by_text.clear()
	_words_by_id.clear()
	_word_progress_keys_cache.clear()
	_word_progress_key_sets.clear()
	_alphabet_cache.clear()

func _load_hints() -> void:
	# Do not clear the previous dictionary in place: it may be retained by
	# the parsed JSON cache for another language.
	hints = {}
	var result = _load_json(HINT_FILES[current_language])
	if result is Dictionary and result.has("hints") and result["hints"] is Dictionary:
		hints = result["hints"]
	_validate_hint_data()

func _validate_theme_data() -> void:
	var words_data: Variant = data.get("words", {})
	var difficulty_data: Variant = data.get("difficulty", {})
	if !(words_data is Dictionary) or !(difficulty_data is Dictionary):
		push_error("Theme data must contain ID-keyed 'words' and 'difficulty' objects")
		return
	for theme_id in THEME_IDS:
		var data_theme_id := str(theme_id)
		if !words_data.has(data_theme_id):
			push_error("Missing words for theme ID: " + data_theme_id)
			continue
		if !difficulty_data.has(data_theme_id):
			push_error("Missing difficulty for theme ID: " + data_theme_id)
			continue
		var theme_words: Variant = words_data[data_theme_id]
		var theme_difficulty: Variant = difficulty_data[data_theme_id]
		if !(theme_words is Array) or !(theme_difficulty is Array):
			push_error("Theme words and difficulty must be arrays for ID: " + data_theme_id)
			continue
		if theme_words.size() != theme_difficulty.size():
			push_error("Word/difficulty count mismatch for theme ID: " + data_theme_id)
	for raw_theme_id in words_data.keys():
		if !_is_valid_data_theme_id(raw_theme_id):
			push_error("Unknown theme ID in words: " + str(raw_theme_id))
	for raw_theme_id in difficulty_data.keys():
		if !_is_valid_data_theme_id(raw_theme_id):
			push_error("Unknown theme ID in difficulty: " + str(raw_theme_id))

func _validate_hint_data() -> void:
	var words_data: Variant = data.get("words", {})
	for theme_id in THEME_IDS:
		var data_theme_id := str(theme_id)
		if !hints.has(data_theme_id):
			push_error("Missing hints for theme ID: " + data_theme_id)
			continue
		var theme_hints: Variant = hints[data_theme_id]
		if !(theme_hints is Array):
			push_error("Hints must be an array for theme ID: " + data_theme_id)
			continue
		if words_data is Dictionary and words_data.has(data_theme_id):
			var theme_words: Variant = words_data[data_theme_id]
			if theme_words is Array and theme_words.size() != theme_hints.size():
				push_error("Word/hint count mismatch for theme ID: " + data_theme_id)
	for raw_theme_id in hints.keys():
		if !_is_valid_data_theme_id(raw_theme_id):
			push_error("Unknown theme ID in hints: " + str(raw_theme_id))

func _is_valid_data_theme_id(raw_theme_id: Variant) -> bool:
	var data_theme_id := str(raw_theme_id)
	if !data_theme_id.is_valid_int():
		return false
	var numeric_theme_id := int(data_theme_id)
	return data_theme_id == str(numeric_theme_id) and THEME_IDS.has(numeric_theme_id)

func tr_text(index: int, fallback: String = "") -> String:
	var key: StringName = TRANSLATION_KEYS.get(index, &"")
	if key == &"":
		return fallback
	var translated: String = str(TranslationServer.translate(key))
	if translated == "" or translated == str(key):
		return fallback
	return translated

func get_alphabet() -> PackedStringArray:
	_ensure_word_language_loaded()
	if !_alphabet_cache.is_empty():
		return _alphabet_cache
	var alphabet := str(data.get("alphabet", "ABCDEFGHIJKLMNOPQRSTUVWXYZ"))
	for i in range(alphabet.length()):
		_alphabet_cache.append(alphabet.substr(i, 1))
	return _alphabet_cache

func get_theme_count() -> int:
	return get_themes().size()

# Picker metadata contains only answer keys and question IDs, never gameplay text.
func theme_word_keys(theme_id: int) -> Array:
	var index: Dictionary = _load_json("res://data/theme_words_%s.json" % current_language)
	return index.get(str(theme_id), [])

func theme_question_ids(theme_id: int) -> Array:
	var index: Dictionary = _load_json("res://data/theme_questions_%s.json" % current_language)
	return index.get(str(theme_id), [])

func get_themes() -> Array:
	if _themes_cache_ready:
		return _themes_cache
	_themes_cache = THEME_IDS.duplicate()
	_themes_cache_ready = true
	return _themes_cache

func get_theme_id(theme_index: int) -> int:
	if theme_index >= 0 and theme_index < THEME_IDS.size():
		return THEME_IDS[theme_index]
	return 0

func get_theme_index_by_id(theme_id: int) -> int:
	return THEME_IDS.find(theme_id)

func get_theme_key(theme_id: int) -> String:
	return str(THEME_KEYS.get(theme_id, ""))

func get_theme_name(theme_index: int) -> String:
	var theme_id: int = get_theme_id(theme_index)
	if theme_id <= 0:
		return tr_text(40, "No category")
	var translation_key: StringName = THEME_TRANSLATION_KEYS.get(theme_id, &"")
	if translation_key == &"":
		push_error("Missing translation key for theme ID: " + str(theme_id))
		return get_theme_key(theme_id).replace("_", " ").capitalize()
	var translated: String = str(TranslationServer.translate(translation_key))
	if translated.is_empty() or translated == str(translation_key):
		push_error("Missing localized name for theme ID: " + str(theme_id))
		return get_theme_key(theme_id).replace("_", " ").capitalize()
	return translated

func prewarm_quiz() -> void:
	var language := _normalize_language(current_language)
	if _loaded_quiz_language == language or _quiz_workers.has(language):
		return
	var worker := Thread.new()
	if worker.start(_build_quiz_bundle.bind(language)) == OK:
		_quiz_workers[language] = worker
		set_process(true)

func get_quiz_load_status() -> Error:
	if _loaded_quiz_language == current_language:
		return OK
	return ERR_BUSY if _quiz_workers.has(current_language) else ERR_CANT_OPEN

func _finish_quiz_worker(language: String) -> void:
	var worker: Thread = _quiz_workers[language]
	var bundle: Dictionary = worker.wait_to_finish()
	_quiz_workers.erase(language)
	set_process(_word_load_thread != null or !_quiz_workers.is_empty())
	_publish_quiz_bundle(language, bundle)

func _publish_quiz_bundle(language: String, bundle: Dictionary) -> void:
	if language != current_language or bundle.is_empty():
		return
	_quiz_questions_by_theme_cache = bundle.by_theme
	_quiz_questions_by_id = bundle.ids
	_loaded_quiz_language = language

func _ensure_quiz_data_loaded() -> void:
	var language := _normalize_language(current_language)
	if _loaded_quiz_language == language:
		return
	# A direct resume can reach the question before the preceding screen.
	_quiz_questions_by_theme_cache = {}
	_quiz_questions_by_id = {}
	_loaded_quiz_language = ""
	if _quiz_workers.has(language):
		_finish_quiz_worker(language)
	else:
		_publish_quiz_bundle(language, _build_quiz_bundle(language))

static func _build_quiz_bundle(quiz_language: String) -> Dictionary:
	var quiz_path: String = str(QUIZ_FILES.get(quiz_language, ""))
	if quiz_path.is_empty():
		push_error("Missing quiz file for language: " + quiz_language)
		return {}
	var parsed: Variant = _read_json_uncached(quiz_path)
	if !(parsed is Dictionary):
		push_error("Quiz data must be a dictionary: " + quiz_path)
		return {}
	var declared_language: String = str(parsed.get("language", "")).to_lower()
	if declared_language != quiz_language:
		push_error("Quiz language does not match its file: " + quiz_path)
		return {}
	var questions_variant: Variant = parsed.get("questions", [])
	if !(questions_variant is Array):
		push_error("Quiz data must contain a 'questions' array: " + quiz_path)
		return {}
	var by_theme := {}
	var ids := {}

	for question_variant in questions_variant:
		if !(question_variant is Dictionary):
			continue
		var question: Dictionary = question_variant
		var theme_id: int = int(question.get("theme_id", 0))
		if !THEME_IDS.has(theme_id):
			continue
		var question_text: String = str(question.get("question", "")).strip_edges()
		var answers_variant: Variant = question.get("answers", [])
		if question_text.is_empty() or !(answers_variant is Array):
			continue
		var answers: Array = answers_variant
		if answers.size() != 4:
			continue
		var correct_index: int = int(question.get("correct_index", -1))
		if correct_index < 0 or correct_index >= answers.size():
			continue
		if !by_theme.has(theme_id):
			by_theme[theme_id] = []
		var theme_questions: Array = by_theme[theme_id]
		# Cache immutable source entries once. Runtime callers duplicate only the
		# selected question before shuffling/changing its answers.
		var cached_question: Dictionary = question
		(cached_question["answers"] as Array).make_read_only()
		cached_question.make_read_only()
		theme_questions.append(cached_question)
		if !ids.has(theme_id):
			ids[theme_id] = {}
		var by_id: Dictionary = ids[theme_id]
		var question_id: int = int(question.get("id", -1))
		if question_id >= 0 and !by_id.has(question_id):
			by_id[question_id] = cached_question
	for pool: Array in by_theme.values():
		pool.make_read_only()
	return {"by_theme": by_theme, "ids": ids}

func get_quiz_answer_explanation(question_id: int) -> String:
	if question_id < 0:
		return ""
	var language: String = _normalize_language(current_language)
	if !_quiz_explanations_by_language.has(language):
		var path: String = QUIZ_EXPLANATION_FILES[language]
		var payload: Variant = _load_json(path)
		var explanations: Dictionary = {}
		if (
			payload is Dictionary
			and payload.get("format_version", 0) == 1
			and payload.get("language", "") == language
			and payload.get("explanations") is Dictionary
		):
			explanations = payload["explanations"]
		else:
			push_error("Invalid quiz explanations: " + path)
		# Missing optional content must not block Continue or cause repeated I/O.
		explanations.make_read_only()
		_quiz_explanations_by_language[language] = explanations
	var entries: Dictionary = _quiz_explanations_by_language[language]
	var explanation: Variant = entries.get(str(question_id), "")
	return explanation.strip_edges() if explanation is String else ""

func get_quiz_questions_by_theme_index(theme_index: int) -> Array:
	return quiz_pool(theme_index).duplicate()

func quiz_pool(theme_index: int) -> Array:
	_ensure_quiz_data_loaded()
	var theme_id: int = get_theme_id(theme_index)
	if theme_id <= 0:
		return []
	var cached: Variant = _quiz_questions_by_theme_cache.get(theme_id, [])
	if !(cached is Array):
		return []
	return cached

func get_quiz_question_by_id(theme_index: int, question_id: int) -> Dictionary:
	if question_id < 0:
		return {}
	_ensure_quiz_data_loaded()
	var by_id: Dictionary = _quiz_questions_by_id.get(get_theme_id(theme_index), {})
	if by_id.has(question_id):
		var question: Dictionary = by_id[question_id]
		return question.duplicate(true)
	return {}

func get_words_by_index(theme_index: int, difficulty_filter: int = 0) -> Array:
	_ensure_word_language_loaded()
	var cache_key := "%d:%d" % [theme_index, difficulty_filter]
	var cached_words: Variant = _words_by_index_cache.get(cache_key)
	if cached_words is Array:
		return cached_words

	var filtered: Array = []
	if difficulty_filter != 0:
		for candidate: Dictionary in get_words_by_index(theme_index):
			var diff: float = candidate.difficulty
			# Scores up to and including the split are easy.
			if difficulty_filter == 1 and diff <= DIFFICULTY_SPLIT:
				continue
			if difficulty_filter == 2 and diff > DIFFICULTY_SPLIT:
				continue
			filtered.append(candidate)
		_words_by_index_cache[cache_key] = filtered
		return filtered

	var theme_id: int = get_theme_id(theme_index)
	var data_theme_id := str(theme_id)
	var words: Array = []
	if theme_id > 0 and data.has("words") and data["words"] is Dictionary:
		words = Array(data["words"].get(data_theme_id, []))
	var by_text: Dictionary = {}
	var by_id: Dictionary = {}
	var ids: Array = data.get("ids", {}).get(data_theme_id, [])
	var max_answer_cells: int = GAME_DESIGN.get_int("gameplay.crossword_max_answer_cells")
	for i in range(words.size()):
		var word := normalize_loaded_word(str(words[i]))
		if word == "" or word == "_" or word.length() > max_answer_cells:
			continue
		var id: String = str(ids[i]) if i < ids.size() else ""
		var candidate := {"text": word, "index": i, "difficulty": get_word_difficulty(theme_index, i), "id": id}
		filtered.append(candidate)
		if !by_text.has(word):
			by_text[word] = candidate
		if !id.is_empty():
			by_id[id] = candidate
	_words_by_index_cache[cache_key] = filtered
	_words_by_text[theme_index] = by_text
	_words_by_id[theme_index] = by_id
	return filtered

func normalize_loaded_word(word: String) -> String:
	var result := word.strip_edges().to_upper()
	result = result.replace("-", "—")
	result = result.replace("Ё", "Е")
	return result

func get_word_progress_key(theme_index: int, word_index: int) -> String:
	if theme_index < 0 or word_index < 0:
		return ""
	var keys: Array[String] = get_word_progress_keys(theme_index)
	if word_index < keys.size():
		return keys[word_index]
	return ""

func get_word_progress_keys(theme_index: int) -> Array[String]:
	_ensure_word_language_loaded()
	if _word_progress_keys_cache.has(theme_index):
		return _word_progress_keys_cache[theme_index]
	var keys: Array[String] = []
	var words: Array = get_words_by_index(theme_index, 0)
	var max_index: int = -1
	var totals: Dictionary = {}
	for item_variant: Variant in words:
		if item_variant is Dictionary:
			max_index = maxi(max_index, int((item_variant as Dictionary).get("index", -1)))
			var base: String = word_progress_key_from_text(
				str((item_variant as Dictionary).get("text", ""))
			)
			totals[base] = int(totals.get(base, 0)) + 1
	keys.resize(max_index + 1)
	var occurrences: Dictionary = {}
	for item_variant: Variant in words:
		if !(item_variant is Dictionary):
			continue
		var item: Dictionary = item_variant
		var word_index: int = int(item.get("index", -1))
		if word_index >= 0 and word_index < keys.size():
			var base: String = word_progress_key_from_text(str(item.get("text", "")))
			var occurrence: int = int(occurrences.get(base, 0)) + 1
			occurrences[base] = occurrence
			keys[word_index] = (
				"%s::%d" % [base, occurrence]
				if int(totals.get(base, 0)) > 1
				else base
			)
	var allowed_keys: Dictionary = {}
	for key: String in keys:
		if !key.is_empty():
			allowed_keys[key] = true
	keys.make_read_only()
	allowed_keys.make_read_only()
	_word_progress_keys_cache[theme_index] = keys
	_word_progress_key_sets[theme_index] = allowed_keys
	return keys

func get_word_progress_key_set(theme_index: int) -> Dictionary:
	# Both indexes are rebuilt together after a word-language change.
	get_word_progress_keys(theme_index)
	return _word_progress_key_sets[theme_index]


func word_progress_key_from_text(word: String) -> String:
	_ensure_word_language_loaded()
	return normalize_loaded_word(word)

# Resolve identity from the saved text, never from a shifted array index alone.
# Archived records are available for resume only; get_words_by_index stays active-only.
func resolve_saved_word(theme_id: int, text: String, word_id: String = "") -> Dictionary:
	var theme_index: int = get_theme_index_by_id(theme_id)
	if theme_index < 0:
		return {}
	var normalized: String = normalize_loaded_word(text)
	var archived: Dictionary = WORD_CONTENT.retired_record(current_language, word_id, text)
	if !archived.is_empty() and int(archived["theme_id"]) == theme_id and normalize_loaded_word(str(archived["answer"])) == normalized:
		return {"id": str(archived["id"]), "index": -1, "hint": str(archived["hint"]), "retired": true}
	get_words_by_index(theme_index)
	var candidate: Dictionary = (
		_words_by_text[theme_index].get(normalized, {}) if word_id.is_empty()
		else _words_by_id[theme_index].get(word_id, {})
	)
	if candidate.is_empty() or candidate.text != normalized:
		return {}
	return {"id": candidate.id, "index": candidate.index, "hint": get_hint(theme_index, candidate.index), "retired": false}

func get_word_difficulty(theme_index: int, word_index: int) -> float:
	_ensure_word_language_loaded()
	var theme_id: int = get_theme_id(theme_index)
	var difficulty_data = data.get("difficulty", {})
	var theme_difficulty: Variant = null
	if difficulty_data is Dictionary:
		theme_difficulty = difficulty_data.get(str(theme_id), [])

	if theme_difficulty == null:
		return 0.0
	if theme_difficulty is Array:
		var scores: Array = theme_difficulty
		if word_index >= 0 and word_index < scores.size():
			return clampf(float(scores[word_index]), 0.0, 1.0)
	else:
		# Backward compatibility for old databases containing strings of 0/1.
		var legacy_values := str(theme_difficulty)
		if word_index >= 0 and word_index < legacy_values.length():
			return clampf(float(legacy_values.substr(word_index, 1)), 0.0, 1.0)
	return 0.0

func get_hint(theme_index: int, word_index: int) -> String:
	_ensure_word_language_loaded()
	if theme_index < 0 or word_index < 0:
		return ""
	var theme_id: int = get_theme_id(theme_index)
	var data_theme_id := str(theme_id)
	if theme_id <= 0 or !hints.has(data_theme_id) or !(hints[data_theme_id] is Array):
		return ""
	var theme_hints: Array = hints[data_theme_id]
	if word_index >= 0 and word_index < theme_hints.size():
		return str(theme_hints[word_index]).strip_edges()
	return ""
