extends Node
signal finished
## Populate the two shared MSDF profiles while Home is idle, one glyph per frame.
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const FONT_SIZE: int = 32
const BUSY_FRAME_SECONDS: float = 0.05
const COMMON_KEYS: Array[StringName] = [
	&"COMMON_CONTINUE", &"SETTINGS", &"PROFILE_TITLE", &"LEADERBOARD_TITLE",
	&"REWARD_GET", &"YES", &"NO",
]
static var _completed: Dictionary = {}
var _profile: Array
static var _warmed: Dictionary = {}
static var _characters_by_translation: Dictionary = {}

var _language: String = ""
var _jobs: Array[Dictionary] = []
var _next_job: int = 0

func _ready() -> void:
	set_process(false)

func start() -> void:
	if is_queued_for_deletion():
		return
	_language = Database.interface_language
	var translation: Translation = TranslationServer.get_translation_object(_language)
	var fonts: Array[Font] = []
	_profile = [_language, translation]
	for font: Font in [FONTS.display_font(), FONTS.button_font()]:
		_profile.append(font.get_instance_id())
		if font is FontVariation and font.base_font is FontFile and font.base_font.multichannel_signed_distance_field:
			fonts.append(font)
	if _completed.has(_profile):
		finished.emit()
		queue_free()
		return
	for character: String in _characters_for(translation):
		for font: Font in fonts:
			var key: Array = [font.get_instance_id(), character]
			if !_warmed.has(key) and font.has_char(character.unicode_at(0)):
				_jobs.append({"font": font, "character": character, "key": key})
	set_process(true)

func _characters_for(translation: Translation) -> Dictionary:
	if translation != null and _characters_by_translation.has(translation):
		return _characters_by_translation[translation]
	var characters: Dictionary = {}
	_add_characters(characters, "0123456789 +−×%/.,:!?()")
	for key: StringName in COMMON_KEYS:
		var translated: String = tr(key)
		if translated != String(key):
			_add_characters(characters, translated.to_upper())
	if translation != null:
		for text: String in translation.get_translated_message_list():
			_add_characters(characters, text.to_upper())
			_add_characters(characters, text)
		_characters_by_translation[translation] = characters
	return characters

func _add_characters(characters: Dictionary, text: String) -> void:
	for index in text.length():
		var character: String = text.substr(index, 1)
		if character.unicode_at(0) > 32:
			characters[character] = true

func _process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	if Database.interface_language != _language:
		queue_free()
		return
	if !get_tree().get_nodes_in_group(&"portrait_modal_popup").is_empty():
		return
	# Do not add work to a frame already delayed by another subsystem.
	if delta > BUSY_FRAME_SECONDS * maxf(Engine.time_scale, 0.01):
		return
	while _next_job < _jobs.size():
		var job: Dictionary = _jobs[_next_job]
		_next_job += 1
		if _warmed.has(job.key):
			continue
		_prepare_glyph(job.font, job.character)
		_warmed[job.key] = true
		return
	_completed[_profile] = true
	finished.emit()
	queue_free()

func _prepare_glyph(font: Font, character: String) -> void:
	font.get_string_size(character, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)

func _exit_tree() -> void:
	# Reparenting Home into a transition viewport also ends idle preparation.
	set_process(false)
	queue_free()
