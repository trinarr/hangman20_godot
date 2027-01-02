extends Node


const GAME_DESIGN: GDScript = preload("res://scripts/core/game_design_config.gd")
const TOURNAMENT_MODEL = preload("res://scripts/core/tournament_model.gd")

signal ads_became_available
signal ad_personalization_choice_changed

signal soft_currency_changed(balance: int)
signal stars_changed(balance: int)
signal tournament_changed
signal hearts_changed(hearts: int, recovery_seconds: int)
signal profile_changed
signal guided_onboarding_finished
signal legal_documents_accepted
signal single_level_attempt_reset(language: String, level: int)
signal stage_completed(language: String, level: int, slot: int, won: bool, completed: bool, quiz: bool, perfect: bool, outcome: String)
signal save_committed
signal save_loaded

const SAVE_PATH := "user://save_hangman.json"
const SAVE_TMP_PATH := "user://save_hangman.tmp"
const SAVE_BACKUP_PATH := "user://save_hangman.bak"
const WORD_CONTENT: GDScript = preload("res://scripts/core/word_content_migration.gd")
const LEVEL_HISTORY_FIELDS := [
	"levels",
	"stage_coin_rewards",
	"selected_themes",
	"level_seeds",
	"theme_reroll_states",
	"level_question_slots",
	"level_question_ids",
	"level_word_assignments",
]
const SAVE_FORMAT_VERSION: int = 12
const MAX_VALIDATED_SAVE_CHARS: int = 192 * 1024
const PLAYER_PROFILE = preload("res://scripts/core/player_profile.gd")
const PROFILE_NICKNAMES = preload("res://scripts/core/profile_nicknames.gd")
const SAVE_MIGRATION_BASE_VERSION: int = 2
const LEGAL_DOCUMENTS_VERSION: int = 3
const SINGLE_PLAYER_LEVEL_HISTORY_LIMIT: int = 64
const SINGLE_PLAYER_MAX_SAVED_LEVEL_SLOTS: int = 16
const HINT_OPEN_LETTER: String = "open_letter"
const HINT_COMMENT: String = "comment"
const HINT_QUIZ_FIFTY_FIFTY: String = "quiz_fifty_fifty"
const HINT_QUIZ_REPLACE_QUESTION: String = "quiz_replace_question"
var DEFAULT_HINT_COUNT: int = GAME_DESIGN.get_int("economy.hints.starting_count")
var STARTING_COINS: int = GAME_DESIGN.get_int_range("economy.starting_coins", 1, GAME_DESIGN.get_int("economy.maximum_single_reward"))
var STARTING_STARS: int = GAME_DESIGN.get_int("economy.starting_stars")
var MAX_CURRENCY_BALANCE: int = GAME_DESIGN.get_int_range(
	"economy.maximum_balance",
	1,
	2_000_000_000
)
var MAX_SINGLE_REWARD: int = GAME_DESIGN.get_int_range(
	"economy.maximum_single_reward",
	1,
	MAX_CURRENCY_BALANCE
)
var MAX_HEARTS: int = GAME_DESIGN.get_int_range("economy.hearts.maximum", 1, 1000)
var HEART_RECOVERY_SECONDS: int = GAME_DESIGN.get_int_range(
	"economy.hearts.recovery_seconds",
	1,
	31536000
)
const HEART_STATE_POLL_SECONDS: float = 1.0
var WORD_REWARD_COINS: int = GAME_DESIGN.get_int("economy.rewards.word_coins")
var QUIZ_STAGE_REWARD_COIN_MULTIPLIER: float = GAME_DESIGN.get_float_range(
	"economy.rewards.quiz_stage_coin_multiplier",
	0.0,
	100.0
)
const STAGE_REWARD_COINS: String = "coins"
const STAGE_REWARD_STARS: String = "stars"
var COIN_REFILL_AD_MAX_VIEWS: int = GAME_DESIGN.get_int_range(
	"economy.coin_refill_ad.maximum_views",
	1,
	1000
)
var COIN_REFILL_AD_COOLDOWN_SECONDS: int = GAME_DESIGN.get_int(
	"economy.coin_refill_ad.cooldown_seconds"
)
var HEART_REFILL_AD_MAX_VIEWS: int = GAME_DESIGN.get_int_range(
	"economy.heart_refill_ad.maximum_views",
	1,
	1000
)
var HEART_REFILL_AD_COOLDOWN_SECONDS: int = GAME_DESIGN.get_int(
	"economy.heart_refill_ad.cooldown_seconds"
)
var EXTRA_ATTEMPT_AD_MAX_VIEWS: int = GAME_DESIGN.get_int_range(
	"economy.extra_attempt_ad.maximum_views",
	1,
	1000
)
var EXTRA_ATTEMPT_AD_COOLDOWN_SECONDS: int = GAME_DESIGN.get_int(
	"economy.extra_attempt_ad.cooldown_seconds"
)
var ADS_UNLOCK_LEVEL: int = GAME_DESIGN.get_int_range(
	"advertising.unlock_level",
	1,
	1_000_000
)
var INTERSTITIAL_INTERVAL_SECONDS: float = GAME_DESIGN.get_float_range(
	"advertising.interstitial_interval_seconds",
	1.0,
	86_400.0
)
var SINGLE_PLAYER_DIFFICULTY_DEFAULT: float = GAME_DESIGN.get_float_range(
	"difficulty.default",
	0.0,
	1.0
)
var SINGLE_PLAYER_DIFFICULTY_MIN: float = GAME_DESIGN.get_float_range(
	"difficulty.minimum",
	0.0,
	1.0
)
var SINGLE_PLAYER_DIFFICULTY_MAX: float = GAME_DESIGN.get_float_range(
	"difficulty.maximum",
	0.0,
	1.0
)
var SINGLE_PLAYER_LEVEL_COMPLETION_BASE_COINS: int = GAME_DESIGN.get_int(
	"economy.rewards.level_completion_base_coins"
)
var SINGLE_PLAYER_LEVEL_COMPLETION_PER_WIN_COINS: int = GAME_DESIGN.get_int(
	"economy.rewards.level_completion_per_win_coins"
)
var SINGLE_PLAYER_CHALLENGE_LEVEL_COMPLETION_BASE_COINS: int = GAME_DESIGN.get_int(
	"economy.rewards.challenge_level_completion_base_coins"
)
var SINGLE_PLAYER_CHALLENGE_LEVEL_COMPLETION_PER_WIN_COINS: int = GAME_DESIGN.get_int(
	"economy.rewards.challenge_level_completion_per_win_coins"
)
var SINGLE_PLAYER_LEVEL_COMPLETION_BASE_STARS: int = GAME_DESIGN.get_int(
	"economy.rewards.level_completion_base_stars"
)
var SINGLE_PLAYER_LEVEL_COMPLETION_PER_WIN_STARS: int = GAME_DESIGN.get_int(
	"economy.rewards.level_completion_per_win_stars"
)
var SINGLE_PLAYER_CHALLENGE_LEVEL_COMPLETION_BASE_STARS: int = GAME_DESIGN.get_int(
	"economy.rewards.challenge_level_completion_base_stars"
)
var SINGLE_PLAYER_CHALLENGE_LEVEL_COMPLETION_PER_WIN_STARS: int = GAME_DESIGN.get_int(
	"economy.rewards.challenge_level_completion_per_win_stars"
)
const SINGLE_LEVEL_THEME_REROLL_AVAILABLE: int = 0
const SINGLE_LEVEL_THEME_REROLL_COIN_USED: int = 1
const SINGLE_LEVEL_THEME_REROLL_AD_USED: int = 2
var HINT_COSTS: Dictionary = {
	HINT_OPEN_LETTER: GAME_DESIGN.get_int("economy.hints.costs.open_letter"),
	HINT_COMMENT: GAME_DESIGN.get_int("economy.hints.costs.comment"),
	HINT_QUIZ_FIFTY_FIFTY: GAME_DESIGN.get_int("economy.hints.costs.quiz_fifty_fifty"),
	HINT_QUIZ_REPLACE_QUESTION: GAME_DESIGN.get_int("economy.hints.costs.quiz_replace_question"),
}
var HINT_REFILL_PURCHASE_COUNT: int = GAME_DESIGN.get_int_range("economy.hints.refill_purchase_count", 1, 100)
var HINT_REFILL_AD_COUNT: int = GAME_DESIGN.get_int_range("economy.hints.refill_ad_count", 1, 100)
var HINT_REFILL_AD_MAX_VIEWS: int = GAME_DESIGN.get_int_range("economy.hint_refill_ad.maximum_views", 1, 100)
var HINT_REFILL_AD_COOLDOWN_SECONDS: int = GAME_DESIGN.get_int("economy.hint_refill_ad.cooldown_seconds")
var hint_refill_ad_views_remaining: int = HINT_REFILL_AD_MAX_VIEWS
var hint_refill_ad_cooldown_until: int = 0

# Keep published numeric values stable for saved references.
enum GameMode {
	# Value 1 belongs to the retired mode.
	SINGLE_PLAYER = 2,
}

enum HintPayment {
	FAILED,
	FREE_HINT,
	SOFT_CURRENCY,
}

enum AdPersonalizationChoice {
	UNKNOWN,
	ACCEPTED,
	DENIED,
}

var interface_language: String = "ru"
var word_language: String = "ru"
const PROFILE_STATISTICS = preload("res://scripts/core/profile_statistics.gd")
var profile_statistics: Dictionary = {}
var player_name: String = ""
var player_frame_id: int = PLAYER_PROFILE.DEFAULT_FRAME_ID
var player_name_is_custom := false
var player_name_free_change_used := false
var _pending_profile_update: Dictionary = {}
var player_name_base := ""
var player_name_server_id := ""
var soft_currency: int = 0
var stars: int = 0
var starting_reward_pending: bool = true
var hearts: int = MAX_HEARTS
var heart_recovery_at: int = 0
var coin_refill_ad_views_remaining: int = COIN_REFILL_AD_MAX_VIEWS
var coin_refill_ad_cooldown_until: int = 0
var heart_refill_ad_views_remaining: int = HEART_REFILL_AD_MAX_VIEWS
var heart_refill_ad_cooldown_until: int = 0
var extra_attempt_ad_views_remaining: int = EXTRA_ATTEMPT_AD_MAX_VIEWS
var extra_attempt_ad_cooldown_until: int = 0
var ads_unlocked: bool = false
var guided_onboarding_completed: bool = false
var interstitial_active_elapsed_seconds: float = 0.0
var accepted_legal_documents_version: int = 0
var ad_personalization_choice: int = AdPersonalizationChoice.UNKNOWN
# Explicit choice is persistent; region permission is valid only for this lookup.
var ad_personalization_choice_at: int = 0
var ad_personalization_choice_source: String = ""
var ad_region_country: String = ""
var ad_region_rule: String = "unknown"
var ad_region_policy_version: String = ""
var ad_region_checked_at: int = 0
var _heart_tick_timer: Timer = null
var _last_emitted_hearts: int = -1
var _last_emitted_heart_seconds: int = -1
var _app_in_foreground: bool = true
var _fullscreen_ad_active: bool = false

# Settings:
# 0 - reserved
# 1 - reserved
# 2 - reserved; retained for released-save compatibility
# 3 - sound/music: 1 off, 2 on
# 4 - vibration: 1 off, 2 on
# 5 - profile avatar ID (1..6)
const DEFAULT_SETTINGS := [1, 1, 2, 2, 2, PLAYER_PROFILE.DEFAULT_AVATAR_ID]
var settings: Array = DEFAULT_SETTINGS.duplicate()

# Records:
# 0 - archived counters; retained for released-save compatibility
# 1 archived local match records: wins, defeats
var records: Array = [[0, 0, 0, 0], [0, 0]]

# Archived word flags are carried through save/load only.
var progress: Dictionary = {}
# Process-local invalidation only. The save format is unchanged.
var campaign_history_revision := 0
var single_player: Dictionary = {}
# Resumable level UI/state is independent for each word-base language. The two
# legacy current-state fields below remain the working slot used by gameplay;
# `single_player_resume_states` preserves the inactive language while the player
# switches between RU and EN from Settings.
var single_player_resume_states: Dictionary = {}
var active_single_player_session: Dictionary = {}
var pending_single_player_reward: Dictionary = {}
var tournament_state: Dictionary = {}
var tournament_intro_completed := false
var tournament_time_source: Callable
var _tournament_clock_utc := 0
var _tournament_clock_ticks := 0
var rewarded_double_requests: Dictionary = {}
var rewarded_action_requests: Dictionary = {}
var _save_batch_depth: int = 0
var _save_retry_pending: bool = false
var hint_counts: Dictionary = {
	HINT_OPEN_LETTER: GAME_DESIGN.get_int("economy.hints.starting_open_letter_count"),
	HINT_COMMENT: DEFAULT_HINT_COUNT,
	HINT_QUIZ_FIFTY_FIFTY: DEFAULT_HINT_COUNT,
	HINT_QUIZ_REPLACE_QUESTION: DEFAULT_HINT_COUNT,
}
var current_mode: int = GameMode.SINGLE_PLAYER
# Only ordinary letter checkpoints are asynchronous. A later write or read
# joins the sole writer first, so no older snapshot can replace a newer save.
var _checkpoint_writer: Thread
# Only the serialized writer accesses this single validated current-version file.
static var _validated_primary_text: String = ""
var _queued_checkpoint: Dictionary = {}
var _save_write_in_progress: bool = false
var _save_blocked_by_future_version: bool = false

func _ready() -> void:
	_normalize_game_design_values()
	load_game()
	# Preserve repair/recovery for existing saves. A clean install creates its
	# nickname and first save on the loading screen, after native splash dismissal.
	if FileAccess.file_exists(SAVE_PATH) or FileAccess.file_exists(SAVE_TMP_PATH) or FileAccess.file_exists(SAVE_BACKUP_PATH):
		ensure_initial_player_profile()
	_heart_tick_timer = Timer.new()
	_heart_tick_timer.name = "HeartRecoveryTick"
	_heart_tick_timer.wait_time = HEART_STATE_POLL_SECONDS
	_heart_tick_timer.one_shot = false
	_heart_tick_timer.timeout.connect(_on_heart_tick)
	add_child(_heart_tick_timer)
	_heart_tick_timer.start()
	_emit_heart_status_if_changed(true)
	_sync_interstitial_process_state()

func _process(delta: float) -> void:
	interstitial_active_elapsed_seconds = minf(
		interstitial_active_elapsed_seconds + maxf(delta, 0.0),
		INTERSTITIAL_INTERVAL_SECONDS
	)
	if interstitial_active_elapsed_seconds >= INTERSTITIAL_INTERVAL_SECONDS:
		set_process(false)

func _sync_interstitial_process_state() -> void:
	# The interstitial cooldown is the only state that needs an idle callback.
	# Stop dispatching `_process` while ads are locked, the application is paused,
	# a fullscreen ad is visible, or the cooldown has already completed.
	set_process(
		ads_unlocked
		and _app_in_foreground
		and !_fullscreen_ad_active
		and interstitial_active_elapsed_seconds < INTERSTITIAL_INTERVAL_SECONDS
	)

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_app_in_foreground = false
			_sync_interstitial_process_state()
			save_game()
		NOTIFICATION_APPLICATION_RESUMED:
			_app_in_foreground = true
			_sync_interstitial_process_state()

func activate_ads_for_level(level_index: int, persist: bool = true) -> bool:
	if ads_unlocked or level_index + 1 < ADS_UNLOCK_LEVEL:
		return ads_unlocked
	ads_unlocked = true
	# Arm the very first interstitial immediately. The interval applies only
	# after a fullscreen ad has actually been shown (or a rewarded ad resets it).
	interstitial_active_elapsed_seconds = INTERSTITIAL_INTERVAL_SECONDS
	_sync_interstitial_process_state()
	if persist:
		save_game()
	ads_became_available.emit()
	return true

func is_single_player_guided_onboarding_completed() -> bool:
	return guided_onboarding_completed

func complete_single_player_guided_onboarding(persist: bool = true) -> bool:
	# Onboarding is profile-wide: once completed in either language, starting
	# level 3 in the other campaign must not mutate that campaign's resume state.
	if guided_onboarding_completed:
		return false
	if persist and _save_batch_depth > 0:
		return false
	var previous_active := active_single_player_session.duplicate(true)
	var previous_resume := single_player_resume_states.duplicate(true)
	guided_onboarding_completed = true
	# Clear only the transient guided theme snapshot of the language that is
	# completing onboarding. The other language is an independent campaign and
	# may legitimately have its own unfinished theme-selection state.
	_clear_guided_theme_resume_state_for_language(word_language)
	if persist and !save_game():
		guided_onboarding_completed = false
		active_single_player_session = previous_active
		single_player_resume_states = previous_resume
		return false
	guided_onboarding_finished.emit()
	return true

func can_use_online_services() -> bool:
	return guided_onboarding_completed and has_accepted_legal_documents() and !_save_blocked_by_future_version

func are_ads_enabled() -> bool:
	return ads_unlocked

func is_interstitial_ready() -> bool:
	return (
		ads_unlocked
		and !_fullscreen_ad_active
		and interstitial_active_elapsed_seconds >= INTERSTITIAL_INTERVAL_SECONDS
	)

func reset_interstitial_timer(persist: bool = true) -> void:
	if !ads_unlocked:
		return
	interstitial_active_elapsed_seconds = 0.0
	_sync_interstitial_process_state()
	if persist:
		save_game()

func set_fullscreen_ad_active(active: bool) -> void:
	_fullscreen_ad_active = active
	_sync_interstitial_process_state()

func is_fullscreen_ad_active() -> bool:
	return _fullscreen_ad_active

func _normalize_game_design_values() -> void:
	SINGLE_PLAYER_DIFFICULTY_MAX = maxf(
		SINGLE_PLAYER_DIFFICULTY_MAX,
		SINGLE_PLAYER_DIFFICULTY_MIN
	)
	SINGLE_PLAYER_DIFFICULTY_DEFAULT = clampf(
		SINGLE_PLAYER_DIFFICULTY_DEFAULT,
		SINGLE_PLAYER_DIFFICULTY_MIN,
		SINGLE_PLAYER_DIFFICULTY_MAX
	)
	soft_currency = clampi(soft_currency, 0, MAX_CURRENCY_BALANCE)
	stars = clampi(stars, 0, MAX_CURRENCY_BALANCE)
	hearts = maxi(hearts, 0)
	coin_refill_ad_views_remaining = clampi(
		coin_refill_ad_views_remaining,
		0,
		COIN_REFILL_AD_MAX_VIEWS
	)
	heart_refill_ad_views_remaining = clampi(
		heart_refill_ad_views_remaining,
		0,
		HEART_REFILL_AD_MAX_VIEWS
	)
	extra_attempt_ad_views_remaining = clampi(
		extra_attempt_ad_views_remaining,
		0,
		EXTRA_ATTEMPT_AD_MAX_VIEWS
	)

func _on_heart_tick() -> void:
	if _checkpoint_writer != null and _queued_checkpoint.is_empty() and !_checkpoint_writer.is_alive():
		_finish_checkpoint()
	if _save_retry_pending and _save_batch_depth == 0:
		save_game()
	_apply_elapsed_heart_recovery(true)
	_emit_heart_status_if_changed()

func load_game() -> void:
	campaign_history_revision += 1
	_finish_checkpoint()
	save_loaded.emit()
	_set_interface_language_from_locale()
	word_language = interface_language
	var primary_payload: Dictionary = _read_save_dictionary(SAVE_PATH)
	var primary_version: int = _save_payload_version(primary_payload)
	if primary_version > SAVE_FORMAT_VERSION:
		_save_blocked_by_future_version = true
		push_warning("Ignoring incompatible save format: %d" % primary_version)
		return

	var parsed: Dictionary = _migrate_save_payload(primary_payload)
	var loaded_from_recovery: bool = false
	var save_needs_rewrite: bool = !parsed.is_empty() and primary_version < SAVE_FORMAT_VERSION
	if parsed.is_empty():
		# A crash between removal and rename can leave the newest complete save
		# in .tmp. Prefer it to the older backup, but never to a valid primary.
		for recovery_path: String in [SAVE_TMP_PATH, SAVE_BACKUP_PATH]:
			var recovered_payload: Dictionary = _read_save_dictionary(recovery_path)
			var recovered_version: int = _save_payload_version(recovered_payload)
			if recovered_version > SAVE_FORMAT_VERSION:
				continue
			var recovered: Dictionary = _migrate_save_payload(recovered_payload)
			if recovered.is_empty():
				continue
			parsed = recovered
			loaded_from_recovery = true
			save_needs_rewrite = true
			break
		if !loaded_from_recovery:
			return

	if _recover_pending_profile_update(parsed):
		save_needs_rewrite = true
	_pending_profile_update = {}

	word_language = _normalize_language(str(parsed.get("word_language", word_language)))
	accepted_legal_documents_version = maxi(
		int(parsed.get("accepted_legal_documents_version", 0)),
		0
	)
	ad_personalization_choice = clampi(
		int(parsed.get("ad_personalization_choice", AdPersonalizationChoice.UNKNOWN)),
		AdPersonalizationChoice.UNKNOWN,
		AdPersonalizationChoice.DENIED
	)

	ad_personalization_choice_at = maxi(int(parsed.get("ad_personalization_choice_at", 0)), 0)
	ad_personalization_choice_source = (
		str(parsed.get("ad_personalization_choice_source", "legacy_user"))
		if has_answered_ad_personalization_choice() else ""
	)
	# Never restore a previous IP lookup as permission on a new launch.

	# Every section is normalized independently. One malformed optional field must
	# never discard an otherwise valid profile or restore economy defaults.
	player_name = str(parsed.get("player_name", "")).strip_edges().left(PLAYER_PROFILE.STORED_NAME_MAX_LENGTH)
	player_frame_id = clampi(int(parsed.get("player_frame_id", PLAYER_PROFILE.DEFAULT_FRAME_ID)), 1, PLAYER_PROFILE.FRAME_COLORS.size())
	player_name_is_custom = bool(parsed.get("player_name_is_custom", !player_name.is_empty()))
	player_name_free_change_used = bool(parsed.get("player_name_free_change_used", false))
	player_name_base = str(parsed.get("player_name_base", ""))
	player_name_server_id = str(parsed.get("player_name_server_id", ""))
	profile_statistics = PROFILE_STATISTICS.normalize(parsed["profile_statistics"]) if parsed.get("profile_statistics") is Dictionary else {}
	tournament_state = TOURNAMENT_MODEL.normalize(parsed.get("tournament", {}))
	tournament_intro_completed = bool(parsed.get("tournament_intro_completed", false))
	_tournament_clock_utc = 0
	starting_reward_pending = bool(parsed.get("starting_reward_pending", false))
	soft_currency = clampi(int(parsed.get("soft_currency", 0 if starting_reward_pending else STARTING_COINS)), 0, MAX_CURRENCY_BALANCE)
	stars = clampi(int(parsed.get("stars", 0)), 0, MAX_CURRENCY_BALANCE)
	settings = _normalize_settings(parsed.get("settings", settings))
	records = _normalize_records(parsed.get("records", records))
	progress = (
		Dictionary(parsed.get("progress", {})).duplicate(true)
		if parsed.get("progress", {}) is Dictionary
		else {}
	)
	single_player = (
		Dictionary(parsed.get("single_player", {})).duplicate(true)
		if parsed.get("single_player", {}) is Dictionary
		else {}
	)
	var legacy_active_session: Dictionary = _normalize_active_single_player_session(
		parsed.get("active_single_player_session", {})
	)
	var legacy_pending_reward: Dictionary = _normalize_pending_single_player_reward(
		parsed.get("pending_single_player_reward", {})
	)
	single_player_resume_states = _normalize_single_player_resume_states(
		parsed.get("single_player_resume_states", {})
	)
	_merge_legacy_single_player_resume_state(legacy_active_session, legacy_pending_reward)
	_restore_single_player_resume_state(word_language)
	_load_rewarded_double_requests(parsed.get("rewarded_double_requests", {}))
	rewarded_action_requests = {}
	var action_requests: Variant = parsed.get("rewarded_action_requests", {})
	if action_requests is Dictionary:
		for request_id: Variant in action_requests:
			var request: Variant = action_requests[request_id]
			if request is Dictionary and request.get("context") is Dictionary:
				# Preserve identity across reload; only an earned receipt is replayed.
				if str(request.get("action", "")) in ["coin_refill", "heart_refill", "hint_refill", "hint_open", "extra_attempt", "theme_reroll"]:
					rewarded_action_requests[str(request_id)] = request.duplicate(true)
	_load_hint_counts_from_save(parsed)
	_load_hearts_from_save(parsed)
	_load_coin_refill_ad_state_from_save(parsed)
	_load_heart_refill_ad_state_from_save(parsed)
	hint_refill_ad_views_remaining = clampi(
		int(parsed.get("hint_refill_ad_views_remaining", HINT_REFILL_AD_MAX_VIEWS)),
		0, HINT_REFILL_AD_MAX_VIEWS
	)
	hint_refill_ad_cooldown_until = maxi(int(parsed.get("hint_refill_ad_cooldown_until", 0)), 0)
	_refresh_hint_refill_ad_cooldown(false)
	_load_extra_attempt_ad_state_from_save(parsed)
	ads_unlocked = bool(parsed.get("ads_unlocked", false))
	var guided_state_was_missing: bool = !parsed.has("guided_onboarding_completed")
	# Existing development saves already record the real start of level 3 by
	# unlocking ads. Reuse that durable fact to repair the old forced-popup state.
	guided_onboarding_completed = bool(parsed.get(
		"guided_onboarding_completed",
		ads_unlocked
	))
	interstitial_active_elapsed_seconds = clampf(
		float(parsed.get("interstitial_active_elapsed_seconds", 0.0)),
		0.0,
		INTERSTITIAL_INTERVAL_SECONDS
	)
	_normalize_single_player_buckets()

	if loaded_from_recovery or save_needs_rewrite or guided_state_was_missing:
		save_game()

static func _save_payload_version(payload: Dictionary) -> int:
	if payload.is_empty():
		return -1
	var raw_version: Variant = payload.get("save_version", -1)
	if !(raw_version is int or raw_version is float):
		return -1
	var numeric_version: float = float(raw_version)
	if numeric_version != floor(numeric_version):
		return -1
	return int(numeric_version)

func _migrate_save_payload(source: Dictionary) -> Dictionary:
	if source.is_empty():
		return {}
	var migrated: Dictionary = source.duplicate(true)
	var version: int = _save_payload_version(migrated)
	if version < SAVE_MIGRATION_BASE_VERSION or version > SAVE_FORMAT_VERSION:
		return {}
	while version < SAVE_FORMAT_VERSION:
		if !_apply_save_migration_step(migrated, version):
			return {}
		var next_version: int = _save_payload_version(migrated)
		if next_version != version + 1:
			push_error(
				"Save migration %d must advance exactly one version, got %d"
				% [version, next_version]
			)
			return {}
		version = next_version
	return migrated

func _apply_save_migration_step(_payload: Dictionary, from_version: int) -> bool:
	# Add one explicit case for every released save-format transition. Each step
	# mutates _payload in place and must set save_version = from_version + 1.
	match from_version:
		2:
			return WORD_CONTENT.migrate_v2_to_v3(_payload)
		3:
			_payload["player_frame_id"] = PLAYER_PROFILE.DEFAULT_FRAME_ID
			_payload["player_name"] = str(_payload.get("player_name", "")).strip_edges().left(PLAYER_PROFILE.STORED_NAME_MAX_LENGTH)
			_payload["save_version"] = 4
			return true
		4:
			_payload["player_name_is_custom"] = !str(_payload.get("player_name", "")).is_empty()
			_payload["player_name_base"] = ""
			_payload["player_name_server_id"] = ""
			_payload["save_version"] = 5
			return true
		5:
			_payload["tournament"] = TOURNAMENT_MODEL.normalize(_payload.get("tournament", {}))
			_payload["save_version"] = 6
			return true
		6:
			_payload["player_name_free_change_used"] = bool(_payload.get("player_name_is_custom", false))
			_payload["save_version"] = 7
			return true
		7:
			# Older saves have no per-stage credit history; keep their base fallback.
			var campaigns: Variant = _payload.get("single_player", {})
			if campaigns is Dictionary:
				for bucket: Variant in campaigns.values():
					if bucket is Dictionary:
						bucket["stage_coin_rewards"] = {}
			_payload["save_version"] = 8
			return true
		8:
			_payload["pending_profile_update"] = {}
			_payload["save_version"] = 9
			return true
		9:
			# Roll back an interrupted nickname purchase in the old currency first.
			_recover_pending_profile_update(_payload)
			if _payload.has("soft_currency"):
				var coins := clampi(int(_payload.soft_currency), 0, MAX_CURRENCY_BALANCE)
				var multiplier: float = GAME_DESIGN.get_float_range("economy.v9_coin_multiplier", 1.0, 10.0)
				_payload.soft_currency = mini(roundi(coins * multiplier), MAX_CURRENCY_BALANCE)
			# Outstanding prizes keep their recorded face value.
			_reset_legacy_campaign_attempts(_payload)
			_shift_legacy_campaign_levels(_payload)
			if _payload.get("hint_counts") is Dictionary:
				_payload["hint_counts"].erase("remove_wrong")
			_payload["hint_refill_ad_views_remaining"] = HINT_REFILL_AD_MAX_VIEWS
			_payload["hint_refill_ad_cooldown_until"] = 0
			_payload["starting_reward_pending"] = false
			_payload["save_version"] = 10
			return true
		10:
			# IDs 1 and 2 keep their slots. Older clients cannot read avatars 3–6.
			_payload["save_version"] = 11
			return true
		11:
			# Existing tournaments predate mandatory first-entry onboarding.
			_payload["tournament_intro_completed"] = !TOURNAMENT_MODEL.normalize(_payload.get("tournament", {})).is_empty()
			_payload["save_version"] = 12
			return true
		_:
			push_error("Missing save migration step from version %d" % from_version)
			return false

func _reset_legacy_campaign_attempts(payload: Dictionary) -> void:
	var campaigns: Variant = payload.get("single_player")
	var resumes: Variant = payload.get("single_player_resume_states")
	var global_session := _normalize_active_single_player_session(payload.get("active_single_player_session"))
	payload["active_single_player_session"] = {}
	for language: String in ["ru", "en"]:
		var bucket: Variant = campaigns.get(language) if campaigns is Dictionary else null
		var unlocked := 0
		if bucket is Dictionary:
			unlocked = maxi(int(bucket.get("unlocked_level", 0)), 0)
			for field: String in LEVEL_HISTORY_FIELDS:
				if bucket.get(field) is Dictionary:
					bucket[field].erase(str(unlocked))

		# The global slot mirrors the selected language. Settle each stage only once.
		var resume: Variant = resumes.get(language) if resumes is Dictionary else null
		var session := _normalize_active_single_player_session(resume.get("active_session")) if resume is Dictionary else {}
		if resume is Dictionary:
			resume["active_session"] = {}
		if session.get("language") != language:
			session = global_session if global_session.get("language") == language else {}
		if session.get("kind") != "next":
			continue
		if session.level_index < unlocked:
			# The global and language slots below share this one completed result.
			session.level_index += 1
			var result: Variant = session.get("data", {}).get("result")
			if result is Dictionary and result.has("single_player_level_index"):
				result.single_player_level_index = session.level_index
			if resume is Dictionary:
				resume["active_session"] = session
			if global_session.get("language") == language:
				payload["active_single_player_session"] = session
			continue
		var reward := _stage_reward_from_session(session)
		if reward.is_empty() or reward.claimed:
			continue
		var field := "stars" if reward.currency == STAGE_REWARD_STARS else "soft_currency"
		var balance := int(payload.get(field, 0 if field == "stars" else STARTING_COINS))
		payload[field] = clampi(balance + int(reward.amount), 0, MAX_CURRENCY_BALANCE)

func _shift_legacy_campaign_levels(payload: Dictionary) -> void:
	var campaigns: Variant = payload.get("single_player")
	if campaigns is Dictionary:
		# Derive missing lifetime totals before reserving index zero for the tutorial.
		if !(payload.get("profile_statistics") is Dictionary):
			payload.profile_statistics = PROFILE_STATISTICS.migrate(campaigns, int(payload.get("stars", 0)), GAME_DESIGN)
		for language: String in ["ru", "en"]:
			var bucket: Variant = campaigns.get(language)
			if !(bucket is Dictionary):
				continue
			if bucket.has("unlocked_level"):
				bucket.unlocked_level = maxi(0, int(bucket.unlocked_level)) + 1
			for field: String in LEVEL_HISTORY_FIELDS:
				if !(bucket.get(field) is Dictionary):
					continue
				var shifted := {}
				for key: Variant in bucket[field]:
					if str(key).is_valid_int() and int(key) >= 0:
						shifted[str(int(key) + 1)] = bucket[field][key]
				bucket[field] = shifted
			if bucket.get("stage_coin_rewards") is Dictionary:
				for slots: Variant in bucket.stage_coin_rewards.values():
					if slots is Dictionary:
						_shift_legacy_reward_targets(slots)

	_shift_legacy_level_reference(payload.get("pending_single_player_reward"))
	if payload.get("single_player_resume_states") is Dictionary:
		for resume: Variant in payload.single_player_resume_states.values():
			if resume is Dictionary:
				_shift_legacy_level_reference(resume.get("pending_reward"))
	if payload.get("rewarded_action_requests") is Dictionary:
		for request: Variant in payload.rewarded_action_requests.values():
			if request is Dictionary:
				_shift_legacy_level_reference(request.get("context"))
	if payload.get("rewarded_double_requests") is Dictionary:
		_shift_legacy_reward_targets(payload.rewarded_double_requests)

func _shift_legacy_level_reference(record: Variant) -> void:
	if record is Dictionary and int(record.get("level_index", -1)) >= 0:
		record.level_index = int(record.level_index) + 1

func _shift_legacy_reward_targets(records: Dictionary) -> void:
	# Keep the receipt and stage history in sync with _rewarded_double_target_from_snapshots.
	for record: Variant in records.values():
		if !(record is Dictionary) or !(record.get("target") is String):
			continue
		var parts: PackedStringArray = record.target.split(":", true, 4)
		if parts.size() == 5 and parts[0] in ["stage_coin", "final"] and parts[1] in ["ru", "en"] \
			and parts[2].is_valid_int() and int(parts[2]) >= 0:
			parts[2] = str(int(parts[2]) + 1)
			record.target = ":".join(parts)

func _read_save_dictionary(path: String) -> Dictionary:
	_finish_checkpoint()
	return _read_save_file(path)

static func _read_save_file(path: String) -> Dictionary:
	return _parse_save_text(_read_save_text(path))

static func _read_save_text(path: String) -> String:
	if !FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var text: String = file.get_as_text()
	file.close()
	return text

static func _parse_save_text(text: String) -> Dictionary:
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if !(parsed is Dictionary):
		return {}
	# JSON.parse_string already owns a fresh tree. The load normalizers copy the
	# sections they retain; validation of temporary/backup saves needs no copy.
	return parsed

func _normalize_settings(source: Variant) -> Array:
	var result: Array = DEFAULT_SETTINGS.duplicate()
	if source is Array:
		for index: int in range(mini((source as Array).size(), result.size())):
			var value: int = int((source as Array)[index])
			var maximum := PLAYER_PROFILE.AVATARS.size() if index == 5 else 2
			if value >= 1 and value <= maximum:
				result[index] = value
	return result

func _normalize_records(source: Variant) -> Array:
	var result: Array = [[0, 0, 0, 0], [0, 0]]
	if !(source is Array):
		return result
	for group_index: int in range(result.size()):
		if group_index >= (source as Array).size() or !((source as Array)[group_index] is Array):
			continue
		var source_group: Array = (source as Array)[group_index]
		var target_group: Array = result[group_index]
		for value_index: int in range(mini(source_group.size(), target_group.size())):
			target_group[value_index] = maxi(int(source_group[value_index]), 0)
		result[group_index] = target_group
	return result

func _load_hint_counts_from_save(parsed: Dictionary) -> void:
	var stored_counts = parsed.get("hint_counts")
	if !(stored_counts is Dictionary):
		# A malformed save must not refill a spent inventory. A genuinely new player
		# keeps the configured starting inventory when no save exists.
		for hint_key in hint_counts.keys():
			hint_counts[hint_key] = 0
		return

	for hint_key in hint_counts.keys():
		hint_counts[hint_key] = maxi(int(stored_counts.get(hint_key, 0)), 0)

func _load_hearts_from_save(parsed: Dictionary) -> void:
	# Restore the absolute recovery deadline so regeneration continues while the
	# app is closed.
	hearts = maxi(int(parsed.get("hearts", MAX_HEARTS)), 0)
	heart_recovery_at = maxi(int(parsed.get("heart_recovery_at", 0)), 0)
	_apply_elapsed_heart_recovery(false)

func _load_coin_refill_ad_state_from_save(parsed: Dictionary) -> void:
	coin_refill_ad_views_remaining = clampi(
		int(parsed.get("coin_refill_ad_views_remaining", COIN_REFILL_AD_MAX_VIEWS)),
		0,
		COIN_REFILL_AD_MAX_VIEWS
	)
	coin_refill_ad_cooldown_until = maxi(
		int(parsed.get("coin_refill_ad_cooldown_until", 0)),
		0
	)
	_refresh_coin_refill_ad_cooldown(false)

func _load_heart_refill_ad_state_from_save(parsed: Dictionary) -> void:
	heart_refill_ad_views_remaining = clampi(
		int(parsed.get("heart_refill_ad_views_remaining", HEART_REFILL_AD_MAX_VIEWS)),
		0,
		HEART_REFILL_AD_MAX_VIEWS
	)
	heart_refill_ad_cooldown_until = maxi(
		int(parsed.get("heart_refill_ad_cooldown_until", 0)),
		0
	)
	_refresh_heart_refill_ad_cooldown(false)

func _load_extra_attempt_ad_state_from_save(parsed: Dictionary) -> void:
	extra_attempt_ad_views_remaining = clampi(
		int(parsed.get("extra_attempt_ad_views_remaining", EXTRA_ATTEMPT_AD_MAX_VIEWS)),
		0,
		EXTRA_ATTEMPT_AD_MAX_VIEWS
	)
	extra_attempt_ad_cooldown_until = maxi(
		int(parsed.get("extra_attempt_ad_cooldown_until", 0)),
		0
	)
	_refresh_extra_attempt_ad_cooldown(false)

func _set_interface_language_from_locale() -> void:
	# The interface follows the device on every launch: Russian only for a
	# Russian locale, English for Ukrainian and every other locale.
	var locale: String = OS.get_locale().to_lower()
	interface_language = "ru" if locale.begins_with("ru") else "en"

func _normalize_language(lang: String) -> String:
	return "ru" if lang.to_lower().begins_with("ru") else "en"

# Batches contain no await: all mutations and receipt removal reach one file.
func begin_save_batch() -> void:
	_save_batch_depth += 1

func end_save_batch() -> bool:
	_save_batch_depth = maxi(_save_batch_depth - 1, 0)
	return save_game() if _save_batch_depth == 0 else true

func begin_rewarded_action_request(action: String, context: Dictionary) -> String:
	var request_id: String = "action:%d:%d" % [Time.get_ticks_usec(), randi()]
	rewarded_action_requests[request_id] = {
		"action": action, "context": context.duplicate(true), "earned": false,
	}
	if !save_game():
		rewarded_action_requests.erase(request_id)
		return ""
	return request_id

func cancel_rewarded_action_request(request_id: String) -> void:
	var request: Dictionary = rewarded_action_requests.get(request_id, {})
	if !request.is_empty() and !bool(request.get("earned", false)):
		rewarded_action_requests.erase(request_id)
		save_game()

func save_game() -> bool:
	if _save_batch_depth > 0:
		return true
	# The synchronous payload already includes the latest ordinary letters.
	_queued_checkpoint = {}
	_finish_checkpoint()
	var profile_result: bool = _home_profile_save_game()
	_save_retry_pending = !profile_result
	if profile_result:
		save_committed.emit()
	return profile_result

func _exit_tree() -> void:
	_finish_checkpoint()

func _finish_checkpoint() -> void:
	if _checkpoint_writer == null:
		return
	var success: bool = _checkpoint_writer.wait_to_finish()
	_checkpoint_writer = null
	# Reads, reload and exit must also observe the last queued letter.
	if !_queued_checkpoint.is_empty():
		success = _write_save_file(_queued_checkpoint)
		_queued_checkpoint = {}
	# No economy receipt belongs to a plain letter. Only a synchronous
	# commit may acknowledge purchases/rewards made after this snapshot.
	if !success:
		_save_retry_pending = true

func save_letter_checkpoint() -> void:
	if _save_batch_depth > 0:
		return
	if _save_blocked_by_future_version or _save_write_in_progress or _save_retry_pending:
		save_game()
		return
	# Transfer exclusive ownership of the deep copy. Never let a worker
	# traverse live dictionaries or touch gameplay nodes and signals.
	_queued_checkpoint = _save_payload().duplicate(true)
	_submit_checkpoint()

func _submit_checkpoint() -> void:
	if _queued_checkpoint.is_empty():
		return
	if _checkpoint_writer != null and _checkpoint_writer.is_alive():
		# Coalesce rapid guesses without waiting for disk I/O on the input frame.
		if !get_tree().process_frame.is_connected(_submit_checkpoint):
			get_tree().process_frame.connect(_submit_checkpoint, CONNECT_ONE_SHOT)
		return
	var snapshot := _queued_checkpoint
	_queued_checkpoint = {}
	_finish_checkpoint()
	if _save_retry_pending:
		save_game()
		return
	var writer := Thread.new()
	if writer.start(_write_save_file.bind(snapshot), Thread.PRIORITY_LOW) == OK:
		_checkpoint_writer = writer
	else:
		save_game()

func _home_profile_save_game() -> bool:
	if _save_blocked_by_future_version or _save_write_in_progress:
		return false
	_save_write_in_progress = true
	var success := _write_save_file(_save_payload())
	_save_write_in_progress = false
	return success

func _save_payload() -> Dictionary:
	_ensure_profile_statistics()
	_compact_single_player_history()
	_store_current_single_player_resume_state()
	if !tournament_state.is_empty():
		TOURNAMENT_MODEL.advance(tournament_state, _tournament_now())
	return {
		"save_version": SAVE_FORMAT_VERSION,
		"word_content_version": WORD_CONTENT.CONTENT_VERSION,
		"word_language": word_language,
		"player_name": player_name,
		"player_frame_id": player_frame_id,
		"player_name_is_custom": player_name_is_custom,
		"player_name_free_change_used": player_name_free_change_used,
		"pending_profile_update": _pending_profile_update,
		"player_name_base": player_name_base,
		"player_name_server_id": player_name_server_id,
		"profile_statistics": profile_statistics,
		"settings": settings,
		"records": records,
		"progress": progress,
		"single_player": single_player,
		"single_player_resume_states": single_player_resume_states,
		"active_single_player_session": active_single_player_session,
		"pending_single_player_reward": pending_single_player_reward,
		"rewarded_double_requests": rewarded_double_requests,
		"rewarded_action_requests": rewarded_action_requests,
		"hint_counts": hint_counts,
		"soft_currency": soft_currency,
		"stars": stars,
		"starting_reward_pending": starting_reward_pending,
		"tournament": tournament_state,
		"tournament_intro_completed": tournament_intro_completed,
		"hearts": hearts,
		"heart_recovery_at": heart_recovery_at,
		"coin_refill_ad_views_remaining": coin_refill_ad_views_remaining,
		"coin_refill_ad_cooldown_until": coin_refill_ad_cooldown_until,
		"heart_refill_ad_views_remaining": heart_refill_ad_views_remaining,
		"heart_refill_ad_cooldown_until": heart_refill_ad_cooldown_until,
		"hint_refill_ad_views_remaining": hint_refill_ad_views_remaining,
		"hint_refill_ad_cooldown_until": hint_refill_ad_cooldown_until,
		"extra_attempt_ad_views_remaining": extra_attempt_ad_views_remaining,
		"extra_attempt_ad_cooldown_until": extra_attempt_ad_cooldown_until,
		"ads_unlocked": ads_unlocked,
		"guided_onboarding_completed": guided_onboarding_completed,
		"interstitial_active_elapsed_seconds": interstitial_active_elapsed_seconds,
		"accepted_legal_documents_version": accepted_legal_documents_version,
		"ad_personalization_choice": ad_personalization_choice,
		"ad_personalization_choice_at": ad_personalization_choice_at,
		"ad_personalization_choice_source": ad_personalization_choice_source,
		"ad_region_last_observation": {
			"country": ad_region_country,
			"rule": ad_region_rule,
			"policy_version": ad_region_policy_version,
			"checked_at": ad_region_checked_at,
		},
	}

static func _write_save_file(payload: Dictionary) -> bool:
	var file := FileAccess.open(SAVE_TMP_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Can not write temporary save: " + SAVE_TMP_PATH)
		return false
	# Key order carries no save semantics. Avoid recursively sorting every
	# dictionary on both synchronous commits and letter checkpoints.
	file.store_string(JSON.stringify(payload, "", false))
	file.flush()
	var write_error: Error = file.get_error()
	file.close()
	var temp_text := _read_save_text(SAVE_TMP_PATH) if write_error == OK else ""
	var validated := _parse_save_text(temp_text)
	if validated.is_empty():
		push_error("Temporary save validation failed")
		return false
	var cacheable := temp_text.length() <= MAX_VALIDATED_SAVE_CHARS \
		and _save_payload_version(validated) == SAVE_FORMAT_VERSION
	validated = {}

	var save_absolute: String = ProjectSettings.globalize_path(SAVE_PATH)
	var temp_absolute: String = ProjectSettings.globalize_path(SAVE_TMP_PATH)
	var backup_absolute: String = ProjectSettings.globalize_path(SAVE_BACKUP_PATH)
	# Always reread the primary. A restore or external edit can preserve size and timestamp.
	var primary_text := _read_save_text(SAVE_PATH)
	var existing_version := SAVE_FORMAT_VERSION
	if primary_text.is_empty() or primary_text != _validated_primary_text:
		existing_version = _save_payload_version(_parse_save_text(primary_text))
	if existing_version > SAVE_FORMAT_VERSION:
		return false
	if existing_version >= SAVE_MIGRATION_BASE_VERSION:
		var backup_error: Error = DirAccess.copy_absolute(save_absolute, backup_absolute)
		if backup_error != OK:
			push_error("Can not create save backup")
			return false

	var replace_error: Error = DirAccess.rename_absolute(temp_absolute, save_absolute)
	if replace_error != OK and FileAccess.file_exists(SAVE_PATH):
		# Some platforms do not replace an existing destination during rename. The
		# validated backup is already durable, so remove only the old primary and retry.
		var remove_error: Error = DirAccess.remove_absolute(save_absolute)
		if remove_error == OK:
			replace_error = DirAccess.rename_absolute(temp_absolute, save_absolute)
	if replace_error != OK:
		if !FileAccess.file_exists(SAVE_PATH) and FileAccess.file_exists(SAVE_BACKUP_PATH):
			DirAccess.copy_absolute(backup_absolute, save_absolute)
		push_error("Can not replace primary save")
		return false

	_validated_primary_text = temp_text if cacheable else ""
	return true

func ensure_initial_player_profile() -> bool:
	if _save_blocked_by_future_version or !player_name.is_empty():
		return false
	player_name = PROFILE_NICKNAMES.random_name(interface_language)
	player_name_base = player_name
	player_name_server_id = ""
	player_name_is_custom = false
	settings[5] = PLAYER_PROFILE.DEFAULT_AVATAR_ID
	player_frame_id = 3
	return save_game()

func apply_server_player_id(identifier: String) -> bool:
	if !can_use_online_services() or player_name_is_custom or player_name_base.is_empty() or identifier == player_name_server_id:
		return false
	if !identifier.is_valid_int() or identifier.to_int() <= 0 or str(identifier.to_int()) != identifier:
		return false
	if player_name != player_name_base + player_name_server_id:
		return false
	if player_name_base.length() + identifier.length() > PLAYER_PROFILE.NAME_MAX_LENGTH:
		# A replacement account must never inherit the previous account's suffix.
		if player_name_server_id.is_empty():
			return false
		identifier = ""
	var candidate := player_name_base + identifier
	if !PLAYER_PROFILE.valid_name(candidate) or _save_batch_depth > 0:
		return false
	var previous_name := player_name
	var previous_id := player_name_server_id
	player_name = candidate
	player_name_server_id = identifier
	if !save_game():
		player_name = previous_name
		player_name_server_id = previous_id
		return false
	profile_changed.emit()
	return true

func get_player_profile() -> Dictionary:
	return {
		"nickname": player_name if PLAYER_PROFILE.valid_name(player_name) else tr("PROFILE_DEFAULT_NAME"),
		"character_id": clampi(int(settings[5]), 1, PLAYER_PROFILE.AVATARS.size()),
		"frame_id": player_frame_id,
	}

func get_player_name_change_cost(nickname: String) -> int:
	if PLAYER_PROFILE.trim_name_spaces(nickname) == player_name or !player_name_free_change_used:
		return 0
	return GAME_DESIGN.get_int("economy.profile_name_change_cost")

# Capture only identity fields; unrelated progress must survive an editor rollback.
func capture_player_profile_state() -> Dictionary:
	return {
		"nickname": player_name, "character_id": int(settings[5]), "frame_id": player_frame_id,
		"custom": player_name_is_custom, "free_change_used": player_name_free_change_used,
		"base_name": player_name_base, "server_id": player_name_server_id,
	}

func restore_player_profile_state(previous: Dictionary, refund: int) -> void:
	player_name = previous.nickname
	settings[5] = int(previous.character_id)
	player_frame_id = int(previous.frame_id)
	player_name_is_custom = bool(previous.custom)
	player_name_free_change_used = bool(previous.free_change_used)
	player_name_base = str(previous.get("base_name", player_name_base))
	player_name_server_id = str(previous.get("server_id", player_name_server_id))
	soft_currency = clampi(soft_currency + refund, 0, MAX_CURRENCY_BALANCE)
	save_game()
	if refund > 0:
		soft_currency_changed.emit(soft_currency)
		_analytics_economy(refund, "coins", "coins", "profile_name_refund", false)
	profile_changed.emit()

# Owns the durable operation, payment and owner lifetime; UI only supplies a draft.
func begin_player_profile_update(nickname: String, character_id: int, frame_id: int,
	nickname_changed: bool = true, first_tournament_name: bool = false) -> String:
	if !_pending_profile_update.is_empty():
		return ""
	if first_tournament_name and (tournament_intro_completed or tournament_state.is_empty()):
		return ""
	var identifier := "%d_%d" % [Time.get_ticks_usec(), randi()]
	_pending_profile_update = {"version": 1, "id": identifier,
		"previous": capture_player_profile_state(), "refund": 0 if first_tournament_name else get_player_name_change_cost(nickname)}
	if !_commit_player_profile(nickname, character_id, frame_id, nickname_changed, first_tournament_name):
		_pending_profile_update = {}
		return ""
	return identifier

func cancel_player_profile_update(identifier: String) -> void:
	if _pending_profile_update.get("id", "") != identifier or identifier.is_empty():
		return
	var operation := _pending_profile_update
	_pending_profile_update = {}
	restore_player_profile_state(operation.previous, int(operation.refund))

func complete_player_profile_update(identifier: String, success: bool, first_tournament_name: bool = false) -> bool:
	if _pending_profile_update.get("id", "") != identifier or identifier.is_empty():
		return false
	if success:
		var operation := _pending_profile_update
		_pending_profile_update = {}
		if first_tournament_name:
			tournament_intro_completed = true
		if save_game():
			return true
		if first_tournament_name:
			tournament_intro_completed = false
		_pending_profile_update = operation
	cancel_player_profile_update(identifier)
	return false

func save_player_profile_and_wait(nickname: String, character_id: int, frame_id: int,
	nickname_changed: bool, service: Node, owner: Node, first_tournament_name: bool = false) -> bool:
	var current := get_player_profile()
	var unchanged: bool = PLAYER_PROFILE.trim_name_spaces(nickname) == current.nickname \
		and character_id == int(current.character_id) and frame_id == int(current.frame_id)
	if unchanged and !first_tournament_name:
		return await service.sync_profile_and_wait()
	if unchanged:
		# Accept the suggested identity locally in a single durable write.
		if tournament_intro_completed or tournament_state.is_empty() or !_pending_profile_update.is_empty():
			return false
		tournament_intro_completed = true
		if _commit_player_profile(nickname, character_id, frame_id, true, true):
			return true
		tournament_intro_completed = false
		return false
	var identifier := begin_player_profile_update(nickname, character_id, frame_id, nickname_changed, first_tournament_name)
	if identifier.is_empty():
		return false
	var owner_ref: WeakRef = weakref(owner)
	var cancel: Callable = cancel_player_profile_update.bind(identifier)
	owner.tree_exiting.connect(cancel, CONNECT_ONE_SHOT)
	var success: bool = await service.sync_profile_and_wait()
	# A bootstrap acknowledgement may append the automatic server suffix. Wait
	# for that resulting profile too, rather than committing an unconfirmed name.
	while success and _pending_profile_update.get("id", "") == identifier and service.has_pending_profile_sync():
		success = await service.sync_profile_and_wait()
	var surviving_owner: Node = owner_ref.get_ref()
	if is_instance_valid(surviving_owner) and surviving_owner.tree_exiting.is_connected(cancel):
		surviving_owner.tree_exiting.disconnect(cancel)
	return complete_player_profile_update(identifier, success, first_tournament_name)

func _recover_pending_profile_update(payload: Dictionary) -> bool:
	var raw: Variant = payload.get("pending_profile_update", {})
	if !(raw is Dictionary) or raw.is_empty():
		return false
	# A malformed optional checkpoint must not invent a refund or discard progress.
	payload["pending_profile_update"] = {}
	var previous: Variant = raw.get("previous")
	var refund: Variant = raw.get("refund")
	if raw.get("version") != 1 or !(raw.get("id") is String) or str(raw.id).is_empty() \
		or !(previous is Dictionary) or !(refund is int or refund is float):
		return true
	if !_profile_checkpoint_integer(refund, 0, MAX_CURRENCY_BALANCE):
		return true
	# This is a rollback snapshot, not new nickname input: retain legacy/empty names.
	if !(previous.get("nickname") is String) or str(previous.nickname).length() > PLAYER_PROFILE.STORED_NAME_MAX_LENGTH \
		or !_profile_checkpoint_integer(previous.get("character_id"), 1, PLAYER_PROFILE.AVATARS.size()) \
		or !_profile_checkpoint_integer(previous.get("frame_id"), 1, PLAYER_PROFILE.FRAME_COLORS.size()) \
		or !(previous.get("custom") is bool) or !(previous.get("free_change_used") is bool):
		return true
	payload["player_name"] = previous.nickname
	payload["player_frame_id"] = int(previous.frame_id)
	payload["player_name_is_custom"] = previous.custom
	payload["player_name_free_change_used"] = previous.free_change_used
	payload["player_name_base"] = str(previous.get("base_name", payload.get("player_name_base", "")))
	payload["player_name_server_id"] = str(previous.get("server_id", payload.get("player_name_server_id", "")))
	var recovered_settings: Array = _normalize_settings(payload.get("settings", settings))
	recovered_settings[5] = int(previous.character_id)
	payload["settings"] = recovered_settings
	var fallback_coins: int = 0 if bool(payload.get("starting_reward_pending", false)) else STARTING_COINS
	payload["soft_currency"] = clampi(int(payload.get("soft_currency", fallback_coins)) + int(refund), 0, MAX_CURRENCY_BALANCE)
	return true

func _profile_checkpoint_integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and float(value) == floorf(float(value)) and float(value) >= minimum and float(value) <= maximum

func update_player_profile(nickname: String, character_id: int, frame_id: int, nickname_changed: bool = true) -> bool:
	if !_pending_profile_update.is_empty():
		return false
	return _commit_player_profile(nickname, character_id, frame_id, nickname_changed)

func _commit_player_profile(nickname: String, character_id: int, frame_id: int,
	nickname_changed: bool = true, first_tournament_name: bool = false) -> bool:
	nickname = PLAYER_PROFILE.trim_name_spaces(nickname)
	var name_valid := PLAYER_PROFILE.valid_name(nickname) if nickname == player_name else PLAYER_PROFILE.valid_custom_name(nickname)
	if !name_valid or character_id < 1 or character_id > PLAYER_PROFILE.AVATARS.size() or frame_id < 1 or frame_id > PLAYER_PROFILE.FRAME_COLORS.size() or _save_batch_depth > 0:
		return false
	var cost := 0 if first_tournament_name else get_player_name_change_cost(nickname)
	if get_soft_currency() < cost:
		return false
	var previous_name := player_name
	var previous_character: int = settings[5]
	var previous_frame := player_frame_id
	var previous_custom := player_name_is_custom
	var previous_free_change_used := player_name_free_change_used
	var previous_balance := soft_currency
	player_name_free_change_used = first_tournament_name or player_name_free_change_used or nickname != player_name
	soft_currency -= cost
	player_name = nickname
	settings[5] = character_id
	player_frame_id = frame_id
	player_name_is_custom = player_name_is_custom or nickname_changed
	if !save_game():
		player_name = previous_name
		settings[5] = previous_character
		player_frame_id = previous_frame
		player_name_is_custom = previous_custom
		player_name_free_change_used = previous_free_change_used
		soft_currency = previous_balance
		return false
	if cost > 0:
		soft_currency_changed.emit(soft_currency)
		_analytics_economy(-cost, "coins", "coins", "profile_name", false)
	profile_changed.emit()
	return true

func has_accepted_legal_documents() -> bool:
	return accepted_legal_documents_version >= LEGAL_DOCUMENTS_VERSION

func accept_legal_documents() -> bool:
	if has_accepted_legal_documents():
		return true
	var previous_version: int = accepted_legal_documents_version
	var previous_choice: int = ad_personalization_choice
	var previous_choice_at: int = ad_personalization_choice_at
	var previous_choice_source: String = ad_personalization_choice_source
	# Revision 3 adds mediated networks. Do not extend an earlier positive
	# personalization choice to them; keep an explicit refusal in effect.
	var reset_choice: bool = previous_version < 3 and previous_choice == AdPersonalizationChoice.ACCEPTED
	if reset_choice:
		ad_personalization_choice = AdPersonalizationChoice.UNKNOWN
		ad_personalization_choice_at = 0
		ad_personalization_choice_source = ""
	accepted_legal_documents_version = LEGAL_DOCUMENTS_VERSION
	if save_game():
		legal_documents_accepted.emit()
		if reset_choice:
			ad_personalization_choice_changed.emit()
		return true
	accepted_legal_documents_version = previous_version
	ad_personalization_choice = previous_choice
	ad_personalization_choice_at = previous_choice_at
	ad_personalization_choice_source = previous_choice_source
	return false

func has_answered_ad_personalization_choice() -> bool:
	return ad_personalization_choice != AdPersonalizationChoice.UNKNOWN

func allows_ad_personalization() -> bool:
	if has_answered_ad_personalization_choice():
		return ad_personalization_choice == AdPersonalizationChoice.ACCEPTED
	return ad_region_rule == "automatic"

func has_ad_personalization_decision() -> bool:
	return has_answered_ad_personalization_choice() or ad_region_rule == "automatic"

func needs_ad_personalization_consent() -> bool:
	return !has_answered_ad_personalization_choice() and ad_region_rule == "required"

func get_ad_personalization_source() -> String:
	if has_answered_ad_personalization_choice():
		return ad_personalization_choice_source
	return "region" if ad_region_rule == "automatic" else "unknown"

func set_ad_region(country: String, rule: String, policy_version: String) -> void:
	ad_region_country = country
	ad_region_rule = rule if rule in ["required", "automatic"] else "unknown"
	ad_region_policy_version = policy_version
	ad_region_checked_at = int(Time.get_unix_time_from_system())
	# A failed diagnostic save must not restore an expired regional permission.
	save_game()

func set_ad_personalization_choice(accepted: bool, source: String = "user_popup") -> bool:
	var next_choice: int = (
		AdPersonalizationChoice.ACCEPTED if accepted else AdPersonalizationChoice.DENIED
	)
	if ad_personalization_choice == next_choice:
		return true
	var previous_choice: int = ad_personalization_choice
	var previous_at: int = ad_personalization_choice_at
	var previous_source: String = ad_personalization_choice_source
	ad_personalization_choice = next_choice
	ad_personalization_choice_at = int(Time.get_unix_time_from_system())
	ad_personalization_choice_source = source
	if save_game():
		ad_personalization_choice_changed.emit()
		return true
	ad_personalization_choice = previous_choice
	ad_personalization_choice_at = previous_at
	ad_personalization_choice_source = previous_source
	return false

func _normalize_active_single_player_session(source: Variant) -> Dictionary:
	if !(source is Dictionary):
		return {}
	var session: Dictionary = Dictionary(source).duplicate(true)
	var kind: String = str(session.get("kind", ""))
	var level_index: int = int(session.get("level_index", -1))
	var word_slot: int = int(session.get("word_slot", -1))
	if !["theme", "word", "quiz", "next"].has(kind) or level_index < 0 or word_slot < 0:
		return {}
	session["kind"] = kind
	session["language"] = _normalize_language(str(session.get("language", word_language)))
	session["level_index"] = level_index
	session["word_slot"] = word_slot
	session["theme_id"] = maxi(int(session.get("theme_id", 0)), 0)
	if !(session.get("data", {}) is Dictionary):
		session["data"] = {}
	return session

func _normalize_single_player_resume_states(source: Variant) -> Dictionary:
	var result: Dictionary = {}
	if !(source is Dictionary):
		return result
	for language: String in ["ru", "en"]:
		var state_variant: Variant = Dictionary(source).get(language, {})
		if !(state_variant is Dictionary):
			continue
		var state: Dictionary = state_variant
		var active: Dictionary = _normalize_active_single_player_session(
			state.get("active_session", {})
		)
		var pending: Dictionary = _normalize_pending_single_player_reward(
			state.get("pending_reward", {})
		)
		if !active.is_empty() and str(active.get("language", "")) != language:
			active = {}
		if !pending.is_empty() and str(pending.get("language", "")) != language:
			pending = {}
		if !active.is_empty() or !pending.is_empty():
			result[language] = {
				"active_session": active,
				"pending_reward": pending,
			}
	return result

func _merge_legacy_single_player_resume_state(
	legacy_active: Dictionary,
	legacy_pending: Dictionary
) -> void:
	# Save v2 originally had only one global resume slot. Preserve it during the
	# first launch with per-language slots, without replacing newer keyed state.
	for source: Dictionary in [legacy_active, legacy_pending]:
		if source.is_empty():
			continue
		var language: String = _normalize_language(str(source.get("language", word_language)))
		var state: Dictionary = Dictionary(single_player_resume_states.get(language, {})).duplicate(true)
		var field_name: String = (
			"active_session" if source == legacy_active else "pending_reward"
		)
		if !(state.get(field_name, {}) is Dictionary) or Dictionary(state.get(field_name, {})).is_empty():
			state[field_name] = source.duplicate(true)
		single_player_resume_states[language] = state

func _store_current_single_player_resume_state() -> void:
	_home_profile_store_current_single_player_resume_state()

func _home_profile_store_current_single_player_resume_state() -> void:
	var language: String = _normalize_language(word_language)
	if active_single_player_session.is_empty() and pending_single_player_reward.is_empty():
		single_player_resume_states.erase(language)
		return
	single_player_resume_states[language] = {
		"active_session": active_single_player_session.duplicate(true),
		"pending_reward": pending_single_player_reward.duplicate(true),
	}

func _restore_single_player_resume_state(lang: String) -> void:
	var language: String = _normalize_language(lang)
	var state_variant: Variant = single_player_resume_states.get(language, {})
	var state: Dictionary = state_variant if state_variant is Dictionary else {}
	active_single_player_session = _normalize_active_single_player_session(
		state.get("active_session", {})
	)
	pending_single_player_reward = _normalize_pending_single_player_reward(
		state.get("pending_reward", {})
	)
	if (
		!active_single_player_session.is_empty()
		and str(active_single_player_session.get("language", "")) != language
	):
		active_single_player_session = {}
	if (
		!pending_single_player_reward.is_empty()
		and str(pending_single_player_reward.get("language", "")) != language
	):
		pending_single_player_reward = {}

func _clear_guided_theme_resume_state_for_language(lang: String) -> bool:
	var language: String = _normalize_language(lang)
	var removed: bool = false
	# The working fields always belong to word_language. Never touch them while
	# cleaning the inactive campaign's keyed slot.
	if language == _normalize_language(word_language):
		if str(active_single_player_session.get("kind", "")) == "theme":
			active_single_player_session = {}
			removed = true
	var state_variant: Variant = single_player_resume_states.get(language, {})
	if !(state_variant is Dictionary):
		return removed
	var state: Dictionary = Dictionary(state_variant).duplicate(true)
	var active_variant: Variant = state.get("active_session", {})
	if !(active_variant is Dictionary):
		return removed
	if str(Dictionary(active_variant).get("kind", "")) != "theme":
		return removed
	state["active_session"] = {}
	var pending_variant: Variant = state.get("pending_reward", {})
	if !(pending_variant is Dictionary) or Dictionary(pending_variant).is_empty():
		single_player_resume_states.erase(language)
	else:
		single_player_resume_states[language] = state
	return true

func _normalize_pending_single_player_reward(source: Variant) -> Dictionary:
	if !(source is Dictionary):
		return {}
	var pending: Dictionary = Dictionary(source).duplicate(true)
	var level_index: int = int(pending.get("level_index", -1))
	var word_count: int = int(pending.get("word_count", 0))
	var word_slot: int = int(pending.get("word_slot", word_count - 1))
	var amount: int = clampi(int(pending.get("amount", 0)), 0, MAX_SINGLE_REWARD)
	if level_index < 0 or word_count <= 0 or word_slot < 0 or amount <= 0:
		return {}
	var language: String = _normalize_language(str(pending.get("language", word_language)))
	var stars_amount: int = clampi(int(pending.get("stars_amount", -1)), -1, MAX_SINGLE_REWARD)
	if stars_amount < 0:
		var guessed_count: int = get_single_level_guessed_count(language, level_index, word_count)
		stars_amount = (
			_single_player_level_completion_stars(level_index, guessed_count)
			if word_count > 1
			else 0
		)
	return {
		"claim_id": str(pending.get("claim_id", "%s:%d" % [language, level_index])),
		"ad_reward_id": str(pending.get("ad_reward_id", "")),
		"language": language,
		"level_index": level_index,
		"word_count": word_count,
		"word_slot": clampi(word_slot, 0, word_count - 1),
		"theme_id": maxi(int(pending.get("theme_id", 0)), 0),
		"amount": amount,
		"claimed": bool(pending.get("claimed", false)),
		"stars_amount": maxi(stars_amount, 0),
		"stars_claimed": bool(pending.get("stars_claimed", false)),
		"double_resolved": bool(pending.get("double_resolved", false)),
		"double_claimed": bool(pending.get("double_claimed", false)),
		"presentation_started": bool(pending.get("presentation_started", false)),
		"tutorial_reward": level_index == 0 and bool(pending.get("tutorial_reward", false)),
	}

func set_active_single_player_session(session: Dictionary, persist: bool = true) -> bool:
	var normalized: Dictionary = _normalize_active_single_player_session(session)
	if normalized.is_empty():
		return false
	active_single_player_session = normalized
	if persist:
		save_game()
	return true

func clear_active_single_player_session(persist: bool = true) -> void:
	if active_single_player_session.is_empty():
		return
	active_single_player_session = {}
	if persist:
		save_game()

func get_active_single_player_session() -> Dictionary:
	return active_single_player_session.duplicate(true)

func repair_legacy_single_stage_loss_reward() -> bool:
	# Old one-stage defeats persisted a completed result with no prize. Repair
	# only this still-active receipt; never reopen completed campaign history.
	var session: Dictionary = get_active_single_player_session()
	if str(session.get("kind", "")) != "next" or !pending_single_player_reward.is_empty():
		return true
	var source_data: Variant = session.get("data", {})
	if !(source_data is Dictionary) or !(source_data.get("result", {}) is Dictionary):
		return true
	var data: Dictionary = source_data.duplicate(true)
	var result: Dictionary = data.get("result", {}).duplicate(true)
	if (
		int(result.get("single_player_total_count", 0)) != 1
		or !bool(result.get("single_player_level_completed", false))
		or bool(result.get("single_player_stage_won", true))
		or int(data.get("reward_amount", 0)) > 0
		or int(result.get("single_player_deferred_reward_amount", 0)) > 0
	):
		return true
	var language: String = str(session.get("language", word_language))
	var level_index: int = int(session.get("level_index", -1))
	var statuses: Variant = _single_player_bucket(language)["levels"].get(str(level_index), [])
	if (
		level_index < 0 or int(session.get("word_slot", -1)) != 0
		or !(statuses is Array) or statuses.size() != 1
		or _single_level_status(statuses[0]) != 2
		or get_single_level_coin_reward(language, level_index, 0, 0) > 0
	):
		return true
	var policy: Dictionary = GAME_DESIGN.single_stage_reward(1)
	if policy.is_empty():
		return true
	data["reward_currency"] = str(policy.currency)
	data["reward_amount"] = int(policy.amount)
	data["reward_claimed"] = false
	data["reward_double_resolved"] = str(policy.currency) != STAGE_REWARD_COINS
	data["reward_double_claimed"] = false
	data["reward_presentation_started"] = false
	data.erase("reward_ad_id")
	result["single_player_stage_reward_currency"] = str(policy.currency)
	result["single_player_stage_reward_amount"] = int(policy.amount)
	data["result"] = result
	var previous: Dictionary = active_single_player_session.duplicate(true)
	session["data"] = data
	active_single_player_session = session
	if save_game():
		return true
	active_single_player_session = previous
	return false

func get_active_single_player_stage_reward() -> Dictionary:
	return _stage_reward_from_session(active_single_player_session)

func _stage_reward_from_session(session: Dictionary) -> Dictionary:
	if str(session.get("kind", "")) != "next":
		return {}
	var data_variant: Variant = session.get("data", {})
	if !(data_variant is Dictionary):
		return {}
	var data: Dictionary = data_variant
	var currency: String = str(data.get("reward_currency", ""))
	var amount: int = clampi(int(data.get("reward_amount", 0)), 0, MAX_SINGLE_REWARD)
	if ![STAGE_REWARD_COINS, STAGE_REWARD_STARS].has(currency) or amount <= 0:
		return {}
	var claimed: bool = bool(data.get("reward_claimed", false))
	return {
		"currency": currency,
		"amount": amount,
		"claimed": claimed,
		# Older saves predate the intermediate coin x2 offer. Treat an already
		# claimed legacy reward as resolved unless the new flag was persisted
		# explicitly. New coin-stage snapshots store false until the player chooses.
		"double_resolved": bool(data.get("reward_double_resolved", claimed)),
		"double_claimed": bool(data.get("reward_double_claimed", false)),
		"presentation_started": bool(data.get("reward_presentation_started", false)),
	}

func mark_active_single_player_stage_reward_presented(persist: bool = true) -> bool:
	var reward: Dictionary = get_active_single_player_stage_reward()
	if reward.is_empty():
		return false
	if bool(reward.get("presentation_started", false)):
		return true
	var session: Dictionary = active_single_player_session.duplicate(true)
	var data: Dictionary = Dictionary(session.get("data", {})).duplicate(true)
	data["reward_presentation_started"] = true
	session["data"] = data
	active_single_player_session = session
	if persist:
		save_game()
	return true

func settle_presented_active_single_player_stage_reward(persist: bool = true) -> Dictionary:
	var reward := get_active_single_player_stage_reward()
	if !bool(reward.get("presentation_started", false)):
		return {}
	return _commit_active_stage_reward(reward, true, persist)

func settle_presented_completed_single_stage_reward() -> Dictionary:
	var reward := get_active_single_player_stage_reward()
	if !bool(reward.get("presentation_started", false)) or !_stage_reward_finishes_level():
		return {}
	return _commit_active_stage_reward(reward, true, true, true)

func _stage_reward_finishes_level() -> bool:
	# Only a completed one-stage receipt without a separate level prize can
	# retire its resume snapshot in the same commit as the base payout.
	var result: Variant = active_single_player_session["data"].get("result")
	return pending_single_player_reward.is_empty() and result is Dictionary \
		and bool(result.get("single_player_level_completed", false)) \
		and int(result.get("single_player_total_count", 0)) == 1

func settle_active_single_player_stage_reward() -> Dictionary:
	var reward := get_active_single_player_stage_reward()
	if reward.is_empty():
		return {}
	return _commit_active_stage_reward(reward, true, true, _stage_reward_finishes_level())

func claim_active_single_player_stage_reward(persist: bool = true) -> Dictionary:
	var reward := get_active_single_player_stage_reward()
	if reward.is_empty():
		return {}
	if bool(reward.get("claimed", false)):
		return {"currency": reward.currency, "amount": 0, "already_claimed": true}
	return _commit_active_stage_reward(reward, false, persist)

func _commit_active_stage_reward(reward: Dictionary, settle: bool, persist: bool,
	finish_level: bool = false) -> Dictionary:
	var previous_session := active_single_player_session
	var session := previous_session.duplicate(true)
	var data: Dictionary = session["data"]
	var currency: String = reward.currency
	var already_claimed: bool = reward.claimed
	var before := Vector2i(soft_currency, stars)
	var credited_amount: int = 0
	var coin_history: Dictionary
	var previous_level_receipts: Variant
	var level_key := str(session.get("level_index", -1))
	if !already_claimed:
		data["reward_claimed"] = true
		var requested_amount: int = reward.amount
		if currency == STAGE_REWARD_STARS:
			stars = mini(stars + requested_amount, MAX_CURRENCY_BALANCE)
			credited_amount = stars - before.y
		else:
			soft_currency = mini(soft_currency + requested_amount, MAX_CURRENCY_BALANCE)
			credited_amount = soft_currency - before.x
			var bucket := _single_player_bucket(str(session.get("language", word_language)))
			coin_history = bucket["stage_coin_rewards"]
			previous_level_receipts = coin_history.get(level_key)
			if previous_level_receipts is Dictionary:
				previous_level_receipts = previous_level_receipts.duplicate()
			_record_stage_coin_credit(session, credited_amount)
	# Resuming a prize that already appeared skips the remaining ad offer.
	if settle and currency == STAGE_REWARD_COINS and !bool(reward.double_resolved):
		data["reward_double_resolved"] = true
		data["reward_double_claimed"] = false
	active_single_player_session = {} if finish_level else session
	if !_save_campaign_reward_balances(before, "stage_reward", persist):
		active_single_player_session = previous_session
		if currency == STAGE_REWARD_COINS and !already_claimed:
			if previous_level_receipts == null:
				coin_history.erase(level_key)
			else:
				coin_history[level_key] = previous_level_receipts
		_store_current_single_player_resume_state()
		return {"ok": false}
	return {
		"ok": true,
		"currency": currency,
		"amount": credited_amount,
		"already_claimed": already_claimed,
		"double_resolved": bool(data.get("reward_double_resolved", true)),
		"double_claimed": bool(data.get("reward_double_claimed", false)),
	}

func resolve_active_single_player_stage_reward_double(
	grant_bonus: bool,
	persist: bool = true
) -> Dictionary:
	var reward: Dictionary = get_active_single_player_stage_reward()
	if reward.is_empty():
		return {}
	var currency: String = str(reward.get("currency", ""))
	if currency != STAGE_REWARD_COINS:
		return {
			"currency": currency,
			"amount": 0,
			"resolved": true,
			"granted": false,
		}
	if bool(reward.get("double_resolved", false)):
		return {
			"currency": currency,
			"amount": 0,
			"resolved": true,
			"granted": bool(reward.get("double_claimed", false)),
		}
	# The x2 option is a bonus on top of a base reward that has already been
	# credited at the peak of the large-reward bounce. Never create the bonus if
	# the base claim did not complete.
	if !bool(reward.get("claimed", false)):
		return {
			"currency": currency,
			"amount": 0,
			"resolved": false,
			"granted": false,
		}
	var session: Dictionary = active_single_player_session.duplicate(true)
	var data: Dictionary = Dictionary(session.get("data", {})).duplicate(true)
	data["reward_double_resolved"] = true
	data["reward_double_claimed"] = grant_bonus
	session["data"] = data
	active_single_player_session = session
	var credited_amount: int = 0
	if grant_bonus:
		var previous_balance: int = get_soft_currency()
		var final_balance: int = add_soft_currency(int(reward.get("amount", 0)), false, "rewarded", "stage_coin")
		credited_amount = maxi(final_balance - previous_balance, 0)
		_add_stage_coin_bonus(_rewarded_double_target("stage_coin").get("target", ""), credited_amount)
	if persist:
		save_game()
	return {
		"currency": currency,
		"amount": credited_amount,
		"resolved": true,
		"granted": grant_bonus,
	}

func get_single_level_coin_reward(lang: String, level_index: int, word_slot: int, fallback: int) -> int:
	var bucket: Dictionary = _single_player_bucket(lang)
	var slots: Variant = bucket["stage_coin_rewards"].get(str(level_index), {})
	if slots is Dictionary:
		var record: Variant = slots.get(str(word_slot), {})
		if record is Dictionary and record.has("amount"):
			return clampi(int(record["amount"]), 0, MAX_CURRENCY_BALANCE)
	return fallback

func _record_stage_coin_credit(session: Dictionary, amount: int) -> void:
	var level_index: int = int(session.get("level_index", -1))
	var word_slot: int = int(session.get("word_slot", -1))
	if level_index < 0 or word_slot < 0:
		return
	var data: Dictionary = session["data"]
	if str(data.get("reward_ad_id", "")).is_empty():
		data["reward_ad_id"] = "stage:%d:%d" % [Time.get_ticks_usec(), randi()]
	var target: Dictionary = _rewarded_double_target_from_snapshots("stage_coin", session, {})
	if target.is_empty():
		return
	var bucket: Dictionary = _single_player_bucket(str(session.get("language", word_language)))
	var history: Dictionary = bucket["stage_coin_rewards"]
	var level_key: String = str(level_index)
	if !(history.get(level_key) is Dictionary):
		history[level_key] = {}
	history[level_key][str(word_slot)] = {"amount": amount, "target": target["target"]}

func _add_stage_coin_bonus(target: String, amount: int) -> void:
	var parts: PackedStringArray = target.split(":", true, 4)
	if parts.size() != 5 or parts[0] != "stage_coin":
		return
	var bucket: Dictionary = _single_player_bucket(parts[1])
	var slots: Variant = bucket["stage_coin_rewards"].get(parts[2], {})
	if !(slots is Dictionary):
		return
	var record: Variant = slots.get(parts[3], {})
	# A late receipt may credit an old attempt, but must not relabel a replay.
	if record is Dictionary and record.get("target", "") == target:
		record["amount"] = clampi(int(record.get("amount", 0)) + amount, 0, MAX_CURRENCY_BALANCE)

func get_pending_single_player_reward() -> Dictionary:
	return pending_single_player_reward.duplicate(true)

func prepare_tutorial_starting_reward(language: String, theme_id: int) -> int:
	if !starting_reward_pending:
		return 0
	_create_pending_single_player_reward(language, 0, 0, 1, theme_id, STARTING_COINS, STARTING_STARS)
	pending_single_player_reward["tutorial_reward"] = true
	starting_reward_pending = false
	return STARTING_COINS

func clear_pending_single_player_reward(persist: bool = true) -> void:
	if pending_single_player_reward.is_empty():
		return
	pending_single_player_reward = {}
	if persist:
		save_game()

func mark_pending_single_player_reward_presented(persist: bool = true) -> bool:
	if pending_single_player_reward.is_empty():
		return false
	if bool(pending_single_player_reward.get("presentation_started", false)):
		return true
	pending_single_player_reward["presentation_started"] = true
	if persist:
		save_game()
	return true

func is_pending_single_player_reward_presented() -> bool:
	return (
		!pending_single_player_reward.is_empty()
		and bool(pending_single_player_reward.get("presentation_started", false))
	)

func settle_presented_pending_single_player_reward(persist: bool = true) -> Dictionary:
	if !is_pending_single_player_reward_presented():
		return {}
	return settle_pending_single_player_reward(persist)

func settle_pending_single_player_reward(persist: bool = true) -> Dictionary:
	return _commit_pending_base_reward(true, persist)

# Pay both currencies together, retaining the pending offer for a later x2.
func claim_pending_chest_reward() -> Dictionary:
	return _commit_pending_base_reward(false, true)

func _commit_pending_base_reward(settle: bool, persist: bool) -> Dictionary:
	if pending_single_player_reward.is_empty():
		return {}
	if !settle and pending_single_player_reward.get("claimed", false) and pending_single_player_reward.get("stars_claimed", false):
		return {}
	var reward := pending_single_player_reward.duplicate(true)
	var session := active_single_player_session
	var before := Vector2i(soft_currency, stars)
	_credit_pending_reward_coins()
	_credit_pending_reward_stars()
	var credited := Vector2i(soft_currency, stars) - before
	if settle:
		pending_single_player_reward = {}
		active_single_player_session = {}
	if !_save_campaign_reward_balances(before, "level_reward", persist):
		pending_single_player_reward = reward
		active_single_player_session = session
		_store_current_single_player_resume_state()
		return {"ok": false}
	return {"ok": true, "level_index": int(reward.get("level_index", -1)), "coins": credited.x, "stars": credited.y}

func has_resumable_single_player_level() -> bool:
	return !pending_single_player_reward.is_empty() or !active_single_player_session.is_empty()

func has_saved_crossword_retry() -> bool:
	if str(active_single_player_session.get("kind", "")) != "next":
		return false
	var data: Dictionary = active_single_player_session.get("data", {})
	var result: Variant = data.get("result")
	return result is Dictionary and bool(result.get("single_player_retry_crossword", false))

func get_resumable_single_player_level_index() -> int:
	if !pending_single_player_reward.is_empty():
		return int(pending_single_player_reward.get("level_index", -1))
	return int(active_single_player_session.get("level_index", -1))

func get_resumable_single_player_level_index_for_language(lang: String) -> int:
	var language: String = _normalize_language(lang)
	if language == word_language:
		return get_resumable_single_player_level_index()
	var state_variant: Variant = single_player_resume_states.get(language, {})
	if !(state_variant is Dictionary):
		return -1
	var state: Dictionary = state_variant
	var pending_variant: Variant = state.get("pending_reward", {})
	if pending_variant is Dictionary and !Dictionary(pending_variant).is_empty():
		return int(Dictionary(pending_variant).get("level_index", -1))
	var active_variant: Variant = state.get("active_session", {})
	if active_variant is Dictionary and !Dictionary(active_variant).is_empty():
		return int(Dictionary(active_variant).get("level_index", -1))
	return -1

func _create_pending_single_player_reward(
	lang: String,
	level_index: int,
	word_slot: int,
	word_count: int,
	theme_id: int,
	amount: int,
	stars_amount: int = 0
) -> void:
	if level_index < 0 or word_count <= 0 or amount <= 0:
		return
	var language: String = _normalize_language(lang)
	pending_single_player_reward = {
		"claim_id": "%s:%d:%d" % [language, level_index, word_slot],
		"language": language,
		"level_index": level_index,
		"word_slot": clampi(word_slot, 0, word_count - 1),
		"word_count": word_count,
		"theme_id": maxi(theme_id, 0),
		"amount": amount,
		"stars_amount": stars_amount,
		"stars_claimed": stars_amount <= 0,
		"presentation_started": false,
	}
	active_single_player_session = {}

# Returns the credited amount, or -1 if the reward could not be saved.
func claim_pending_single_player_reward(multiplier: int = 1) -> int:
	if pending_single_player_reward.is_empty():
		return 0
	var before := Vector2i(soft_currency, stars)
	var reward := pending_single_player_reward.duplicate(true)
	_credit_pending_reward_coins()
	var bonus: int = 0
	if multiplier >= 2 and !bool(reward.get("double_resolved", false)):
		pending_single_player_reward["double_resolved"] = true
		pending_single_player_reward["double_claimed"] = true
		bonus = mini(int(reward["amount"]), MAX_CURRENCY_BALANCE - soft_currency)
		soft_currency += bonus
	if pending_single_player_reward == reward:
		return 0
	if !_save_campaign_reward_balances(before, "level_reward", true, bonus):
		pending_single_player_reward = reward
		_store_current_single_player_resume_state()
		return -1
	return soft_currency - before.x

# Returns the credited amount, or -1 if the reward could not be saved.
func claim_pending_single_player_level_stars(persist: bool = true) -> int:
	if pending_single_player_reward.is_empty() or bool(pending_single_player_reward.get("stars_claimed", false)):
		return 0
	var before := Vector2i(soft_currency, stars)
	var reward := pending_single_player_reward.duplicate(true)
	_credit_pending_reward_stars()
	if !_save_campaign_reward_balances(before, "level_reward", persist):
		pending_single_player_reward = reward
		_store_current_single_player_resume_state()
		return -1
	return stars - before.y

func _credit_pending_reward_coins() -> void:
	if !bool(pending_single_player_reward.get("claimed", false)):
		pending_single_player_reward["claimed"] = true
		soft_currency = mini(soft_currency + int(pending_single_player_reward["amount"]), MAX_CURRENCY_BALANCE)

func _credit_pending_reward_stars() -> void:
	if !bool(pending_single_player_reward.get("stars_claimed", false)):
		pending_single_player_reward["stars_claimed"] = true
		var amount := clampi(int(pending_single_player_reward.get("stars_amount", 0)), 0, MAX_SINGLE_REWARD)
		stars = mini(stars + amount, MAX_CURRENCY_BALANCE)

func _save_campaign_reward_balances(before: Vector2i, purpose: String, persist: bool, bonus: int = 0) -> bool:
	if persist and (_save_batch_depth > 0 or !save_game()):
		soft_currency = before.x
		stars = before.y
		return false
	if soft_currency != before.x:
		var base_amount: int = soft_currency - before.x - bonus
		if base_amount > 0:
			_analytics_economy(base_amount, "coins", "gameplay", purpose, !persist)
		if bonus > 0:
			_analytics_economy(bonus, "coins", "rewarded", "final", !persist)
		soft_currency_changed.emit(soft_currency)
	if stars != before.y:
		_analytics_economy(stars - before.y, "stars", "gameplay", purpose, !persist)
		stars_changed.emit(stars)
	return true

# Each native show carries a durable request id. The receipt captures the amount
# and target before showing, so a delayed callback cannot credit the next level.

func _rewarded_double_target(context: String) -> Dictionary:
	return _rewarded_double_target_from_snapshots(
		context, active_single_player_session, pending_single_player_reward
	)

func _rewarded_double_target_from_snapshots(
	context: String, active: Dictionary, pending: Dictionary
) -> Dictionary:
	var source: Dictionary = {}
	var amount: int = 0
	var claimed: bool = false
	var resolved: bool = true
	var granted: bool = false
	var reward_id: String = ""
	if context == "final":
		source = pending
		reward_id = str(source.get("ad_reward_id", ""))
		amount = int(source.get("amount", 0))
		claimed = bool(source.get("claimed", false))
		resolved = bool(source.get("double_resolved", false))
		granted = bool(source.get("double_claimed", false))
	elif context == "stage_coin":
		source = active
		reward_id = str(Dictionary(source.get("data", {})).get("reward_ad_id", ""))
		var data: Dictionary = Dictionary(source.get("data", {}))
		if str(source.get("kind", "")) != "next" or str(data.get("reward_currency", "")) != STAGE_REWARD_COINS:
			return {}
		amount = clampi(int(data.get("reward_amount", 0)), 0, MAX_SINGLE_REWARD)
		claimed = bool(data.get("reward_claimed", false))
		resolved = bool(data.get("reward_double_resolved", claimed))
		granted = bool(data.get("reward_double_claimed", false))
	if source.is_empty() or amount <= 0 or !claimed:
		return {}
	return {
		"target": "%s:%s:%d:%d:%s" % [context, str(source.get("language", word_language)),
			int(source.get("level_index", -1)), int(source.get("word_slot", -1)), reward_id],
		"context": context, "amount": amount, "resolved": resolved, "granted": granted,
	}

func begin_rewarded_double_request(context: String, stage_multiplier: float = 2.0) -> String:
	var target: Dictionary = _rewarded_double_target(context)
	if target.is_empty() or bool(target.get("resolved", true)):
		return ""
	if context == "stage_coin" and !GAME_DESIGN.get_array("economy.rewards.stage_ad_multipliers").has(stage_multiplier):
		return ""
	var request_id: String = "double:%s:%d:%d" % [str(Time.get_unix_time_from_system()), Time.get_ticks_usec(), randi()]
	# The same level/slot can be replayed. Give each actual payout its own id.
	if context == "final":
		if str(pending_single_player_reward.get("ad_reward_id", "")).is_empty():
			pending_single_player_reward["ad_reward_id"] = request_id
	else:
		var data: Dictionary = active_single_player_session["data"]
		if str(data.get("reward_ad_id", "")).is_empty():
			data["reward_ad_id"] = request_id
	target = _rewarded_double_target(context)
	if context == "stage_coin":
		# The base is already paid; persist the captured bonus in the existing receipt.
		target["amount"] = roundi(float(target["amount"]) * stage_multiplier) - int(target["amount"])
	rewarded_double_requests[request_id] = target
	if !save_game():
		rewarded_double_requests.erase(request_id)
		return ""
	return request_id

func cancel_rewarded_double_request(request_id: String) -> void:
	if rewarded_double_requests.has(request_id) and !bool(rewarded_double_requests[request_id].get("granted", false)):
		rewarded_double_requests.erase(request_id)
		save_game()

func claim_rewarded_double_request(request_id: String) -> Dictionary:
	var request: Dictionary = rewarded_double_requests.get(request_id, {})
	if request.is_empty() or bool(request.get("granted", false)):
		return {}
	var context: String = str(request.get("context", ""))
	var current: Dictionary = _rewarded_double_target(context)
	var is_current: bool = !current.is_empty() and current.get("target") == request.get("target")
	var already_granted: bool = is_current and bool(current.get("granted", false))
	# A late callback can belong to the other language's saved campaign.
	# Its offer flags must commit together with the shared coin balance.
	var inactive_state: Dictionary = {}
	if !is_current:
		for language: String in single_player_resume_states:
			if language == word_language:
				continue
			var candidate: Dictionary = single_player_resume_states[language]
			var target: Dictionary = _rewarded_double_target_from_snapshots(
				context, candidate.get("active_session", {}), candidate.get("pending_reward", {})
			)
			if !target.is_empty() and target.get("target") == request.get("target"):
				inactive_state = candidate
				already_granted = bool(target.get("granted", false))
				break
	# Keep only unresolved receipts. Unknown ids cannot create a payout, so
	# removing ALL retries of a paid target is its compact, idempotent state.
	var completed_requests: Dictionary = {}
	for other_id: Variant in rewarded_double_requests:
		var other: Dictionary = rewarded_double_requests[other_id]
		if other.get("target") == request.get("target"):
			already_granted = already_granted or bool(other.get("granted", false))
			completed_requests[other_id] = other
	for other_id: Variant in completed_requests:
		rewarded_double_requests.erase(other_id)
	var previous_pending: Dictionary = pending_single_player_reward.duplicate(true)
	var previous_resume_states: Dictionary = single_player_resume_states.duplicate(true)
	var previous_session: Dictionary = active_single_player_session.duplicate(true)
	var previous_single_player: Dictionary = single_player.duplicate(true)
	if is_current:
		if context == "final":
			pending_single_player_reward["double_resolved"] = true
			pending_single_player_reward["double_claimed"] = true
		else:
			var data: Dictionary = active_single_player_session["data"]
			data["reward_double_resolved"] = true
			data["reward_double_claimed"] = true
	elif !inactive_state.is_empty():
		if context == "final":
			var pending: Dictionary = inactive_state["pending_reward"]
			pending["double_resolved"] = true
			pending["double_claimed"] = true
		else:
			var data: Dictionary = inactive_state["active_session"]["data"]
			data["reward_double_resolved"] = true
			data["reward_double_claimed"] = true
	var before: int = get_soft_currency()
	if !already_granted:
		soft_currency = clampi(before + int(request["amount"]), 0, MAX_CURRENCY_BALANCE)
		if context == "stage_coin":
			_add_stage_coin_bonus(str(request["target"]), soft_currency - before)
	var previous_elapsed := interstitial_active_elapsed_seconds
	reset_interstitial_timer(false)
	if !save_game():
		# Balance, offer flags and receipt removal must commit together. Keep the
		# receipt retryable if the durable write fails.
		soft_currency = before
		interstitial_active_elapsed_seconds = previous_elapsed
		_sync_interstitial_process_state()
		pending_single_player_reward = previous_pending
		active_single_player_session = previous_session
		single_player = previous_single_player
		single_player_resume_states = previous_resume_states
		rewarded_double_requests.merge(completed_requests)
		_store_current_single_player_resume_state()
		return {}
	# Notify UI only after the balance and receipt removal are durable.
	if !already_granted:
		soft_currency_changed.emit(soft_currency)
	if !already_granted:
		var analytics: Node = get_node_or_null("/root/Analytics")
		if analytics != null:
			analytics.economy(get_soft_currency() - before, "coins", "rewarded", context, false)
	return {"context": context, "is_current": is_current, "amount": get_soft_currency() - before}

func _load_rewarded_double_requests(source: Variant) -> void:
	rewarded_double_requests = {}
	if !(source is Dictionary):
		return
	for request_id: Variant in source:
		var item: Variant = source[request_id]
		if !(item is Dictionary):
			continue
		var context: String = str(item.get("context", ""))
		var target: String = str(item.get("target", ""))
		var amount_limit: int = MAX_CURRENCY_BALANCE if context == "stage_coin" else MAX_SINGLE_REWARD
		var amount: int = clampi(int(item.get("amount", 0)), 0, amount_limit)
		if str(request_id).is_empty() or target.is_empty() or amount <= 0 or !["final", "stage_coin"].has(context):
			continue
		rewarded_double_requests[str(request_id)] = {
			"context": context, "target": target, "amount": amount,
			"granted": bool(item.get("granted", false)),
		}

	# Migrate older saves, including mixed granted/ungranted retries for one
	# target. Never discard an unrelated unresolved receipt, regardless of age.
	var completed_targets: Dictionary = {}
	for item: Dictionary in rewarded_double_requests.values():
		if bool(item.get("granted", false)):
			completed_targets[item["target"]] = true
	for request_id: Variant in rewarded_double_requests.keys():
		if completed_targets.has(rewarded_double_requests[request_id]["target"]):
			rewarded_double_requests.erase(request_id)

func _normalize_single_player_buckets() -> void:
	if !(single_player is Dictionary):
		single_player = {}
		return
	for language_variant: Variant in single_player.keys():
		var language: String = _normalize_language(str(language_variant))
		var source_bucket: Variant = single_player.get(language_variant, {})
		if language_variant != language:
			single_player.erase(language_variant)
		if source_bucket is Dictionary:
			single_player[language] = Dictionary(source_bucket).duplicate(true)
		else:
			single_player[language] = {}
		_single_player_bucket(language)

func _compact_single_player_history() -> void:
	_home_profile_compact_single_player_history()

func _home_profile_compact_single_player_history() -> void:
	for language_variant: Variant in single_player.keys():
		if !(single_player.get(language_variant) is Dictionary):
			continue
		var bucket: Dictionary = single_player[language_variant]
		var unlocked_level: int = maxi(int(bucket.get("unlocked_level", 0)), 0)
		var oldest_kept_level: int = maxi(unlocked_level - SINGLE_PLAYER_LEVEL_HISTORY_LIMIT, 0)
		for field_name: String in LEVEL_HISTORY_FIELDS:
			var values_variant: Variant = bucket.get(field_name, {})
			if !(values_variant is Dictionary):
				continue
			var values: Dictionary = values_variant
			for level_key_variant: Variant in values.keys():
				var level_key: String = str(level_key_variant)
				if (
					!level_key.is_valid_int()
					or int(level_key) < oldest_kept_level
					or int(level_key) > unlocked_level + 1
				):
					values.erase(level_key_variant)
				elif field_name == "levels" and values[level_key_variant] is Array:
					var statuses: Array = values[level_key_variant]
					if statuses.size() > SINGLE_PLAYER_MAX_SAVED_LEVEL_SLOTS:
						statuses.resize(SINGLE_PLAYER_MAX_SAVED_LEVEL_SLOTS)
			bucket[field_name] = values
		single_player[language_variant] = bucket

func get_hint_count(hint_key: String) -> int:
	return maxi(int(hint_counts.get(hint_key, 0)), 0)

func get_hint_refill_ad_views_remaining() -> int:
	_refresh_hint_refill_ad_cooldown(true)
	return hint_refill_ad_views_remaining

func get_hint_refill_ad_cooldown_seconds() -> int:
	_refresh_hint_refill_ad_cooldown(true)
	return maxi(hint_refill_ad_cooldown_until - _coin_refill_ad_now(), 0)

func _refresh_hint_refill_ad_cooldown(persist: bool) -> void:
	if hint_refill_ad_views_remaining > 0:
		hint_refill_ad_cooldown_until = 0
		return
	var now: int = _coin_refill_ad_now()
	if hint_refill_ad_cooldown_until <= 0:
		hint_refill_ad_cooldown_until = now + HINT_REFILL_AD_COOLDOWN_SECONDS
	elif now >= hint_refill_ad_cooldown_until:
		hint_refill_ad_views_remaining = HINT_REFILL_AD_MAX_VIEWS
		hint_refill_ad_cooldown_until = 0
	else:
		return
	if persist:
		save_game()

# Called inside the earned receipt's save batch, alongside receipt removal.
func grant_hint_refill_ad_reward(hint_key: String) -> void:
	if !is_refillable_hint(hint_key):
		return
	_refresh_hint_refill_ad_cooldown(false)
	if hint_refill_ad_views_remaining > 0:
		hint_refill_ad_views_remaining -= 1
		if hint_refill_ad_views_remaining == 0:
			hint_refill_ad_cooldown_until = _coin_refill_ad_now() + HINT_REFILL_AD_COOLDOWN_SECONDS
	hint_counts[hint_key] = get_hint_count(hint_key) + HINT_REFILL_AD_COUNT

func get_coin_refill_ad_views_remaining() -> int:
	_refresh_coin_refill_ad_cooldown(true)
	return clampi(coin_refill_ad_views_remaining, 0, COIN_REFILL_AD_MAX_VIEWS)

func get_coin_refill_ad_cooldown_seconds() -> int:
	_refresh_coin_refill_ad_cooldown(true)
	if coin_refill_ad_views_remaining > 0 or coin_refill_ad_cooldown_until <= 0:
		return 0
	return maxi(coin_refill_ad_cooldown_until - _coin_refill_ad_now(), 0)

func can_watch_coin_refill_ad() -> bool:
	_refresh_coin_refill_ad_cooldown(true)
	return coin_refill_ad_views_remaining > 0

func grant_coin_refill_ad_reward(amount: int, earned_receipt: bool = false) -> int:
	# Balance and the consumed ad view must reach the same save snapshot.
	_refresh_coin_refill_ad_cooldown(true)
	if amount <= 0 or (coin_refill_ad_views_remaining <= 0 and !earned_receipt):
		return -1
	var previous_balance: int = soft_currency
	var previous_views: int = coin_refill_ad_views_remaining
	var previous_cooldown: int = coin_refill_ad_cooldown_until
	soft_currency = clampi(soft_currency + amount, 0, MAX_CURRENCY_BALANCE)
	if coin_refill_ad_views_remaining > 0:
		coin_refill_ad_views_remaining -= 1
		if coin_refill_ad_views_remaining == 0:
			coin_refill_ad_cooldown_until = _coin_refill_ad_now() + COIN_REFILL_AD_COOLDOWN_SECONDS
	if !save_game():
		soft_currency = previous_balance
		coin_refill_ad_views_remaining = previous_views
		coin_refill_ad_cooldown_until = previous_cooldown
		return -1
	soft_currency_changed.emit(soft_currency)
	return soft_currency - previous_balance

func _coin_refill_ad_now() -> int:
	return int(floor(Time.get_unix_time_from_system()))

func _refresh_coin_refill_ad_cooldown(persist: bool) -> bool:
	coin_refill_ad_views_remaining = clampi(
		coin_refill_ad_views_remaining,
		0,
		COIN_REFILL_AD_MAX_VIEWS
	)
	if coin_refill_ad_views_remaining > 0:
		if coin_refill_ad_cooldown_until != 0:
			coin_refill_ad_cooldown_until = 0
			if persist:
				save_game()
			return true
		return false
	if coin_refill_ad_cooldown_until <= 0:
		coin_refill_ad_cooldown_until = _coin_refill_ad_now() + COIN_REFILL_AD_COOLDOWN_SECONDS
		if persist:
			save_game()
		return true
	if _coin_refill_ad_now() < coin_refill_ad_cooldown_until:
		return false
	coin_refill_ad_views_remaining = COIN_REFILL_AD_MAX_VIEWS
	coin_refill_ad_cooldown_until = 0
	if persist:
		save_game()
	return true

func get_heart_refill_ad_views_remaining() -> int:
	_refresh_heart_refill_ad_cooldown(true)
	return clampi(heart_refill_ad_views_remaining, 0, HEART_REFILL_AD_MAX_VIEWS)

func get_heart_refill_ad_cooldown_seconds() -> int:
	_refresh_heart_refill_ad_cooldown(true)
	if heart_refill_ad_views_remaining > 0 or heart_refill_ad_cooldown_until <= 0:
		return 0
	return maxi(heart_refill_ad_cooldown_until - _coin_refill_ad_now(), 0)

func can_watch_heart_refill_ad() -> bool:
	_refresh_heart_refill_ad_cooldown(true)
	return heart_refill_ad_views_remaining > 0

func grant_heart_refill_ad_reward(earned_receipt: bool = false) -> bool:
	_apply_elapsed_heart_recovery(true)
	if hearts >= MAX_HEARTS:
		return true
	_refresh_heart_refill_ad_cooldown(true)
	if heart_refill_ad_views_remaining <= 0 and !earned_receipt:
		return false
	var previous_hearts: int = hearts
	var previous_recovery_at: int = heart_recovery_at
	var previous_views: int = heart_refill_ad_views_remaining
	var previous_cooldown: int = heart_refill_ad_cooldown_until
	hearts = mini(hearts + 1, MAX_HEARTS)
	if hearts >= MAX_HEARTS:
		heart_recovery_at = 0
	if heart_refill_ad_views_remaining > 0:
		heart_refill_ad_views_remaining -= 1
		if heart_refill_ad_views_remaining == 0:
			heart_refill_ad_cooldown_until = _coin_refill_ad_now() + HEART_REFILL_AD_COOLDOWN_SECONDS
	if !save_game():
		hearts = previous_hearts
		heart_recovery_at = previous_recovery_at
		heart_refill_ad_views_remaining = previous_views
		heart_refill_ad_cooldown_until = previous_cooldown
		return false
	_emit_heart_status_if_changed(true)
	return true

func _refresh_heart_refill_ad_cooldown(persist: bool) -> bool:
	heart_refill_ad_views_remaining = clampi(
		heart_refill_ad_views_remaining,
		0,
		HEART_REFILL_AD_MAX_VIEWS
	)
	if heart_refill_ad_views_remaining > 0:
		if heart_refill_ad_cooldown_until != 0:
			heart_refill_ad_cooldown_until = 0
			if persist:
				save_game()
			return true
		return false
	if heart_refill_ad_cooldown_until <= 0:
		heart_refill_ad_cooldown_until = _coin_refill_ad_now() + HEART_REFILL_AD_COOLDOWN_SECONDS
		if persist:
			save_game()
		return true
	if _coin_refill_ad_now() < heart_refill_ad_cooldown_until:
		return false
	heart_refill_ad_views_remaining = HEART_REFILL_AD_MAX_VIEWS
	heart_refill_ad_cooldown_until = 0
	if persist:
		save_game()
	return true

func get_extra_attempt_ad_views_remaining() -> int:
	_refresh_extra_attempt_ad_cooldown(true)
	return clampi(extra_attempt_ad_views_remaining, 0, EXTRA_ATTEMPT_AD_MAX_VIEWS)

func get_extra_attempt_ad_cooldown_seconds() -> int:
	_refresh_extra_attempt_ad_cooldown(true)
	if extra_attempt_ad_views_remaining > 0 or extra_attempt_ad_cooldown_until <= 0:
		return 0
	return maxi(extra_attempt_ad_cooldown_until - _coin_refill_ad_now(), 0)

func can_watch_extra_attempt_ad() -> bool:
	_refresh_extra_attempt_ad_cooldown(true)
	return extra_attempt_ad_views_remaining > 0

func consume_extra_attempt_ad_view(persist: bool = true) -> int:
	_refresh_extra_attempt_ad_cooldown(false)
	if extra_attempt_ad_views_remaining <= 0:
		return 0
	extra_attempt_ad_views_remaining -= 1
	if extra_attempt_ad_views_remaining <= 0:
		extra_attempt_ad_views_remaining = 0
		extra_attempt_ad_cooldown_until = (
			_coin_refill_ad_now() + EXTRA_ATTEMPT_AD_COOLDOWN_SECONDS
		)
	if persist:
		save_game()
	return extra_attempt_ad_views_remaining

func _refresh_extra_attempt_ad_cooldown(persist: bool) -> bool:
	extra_attempt_ad_views_remaining = clampi(
		extra_attempt_ad_views_remaining,
		0,
		EXTRA_ATTEMPT_AD_MAX_VIEWS
	)
	if extra_attempt_ad_views_remaining > 0:
		if extra_attempt_ad_cooldown_until != 0:
			extra_attempt_ad_cooldown_until = 0
			if persist:
				save_game()
			return true
		return false
	if extra_attempt_ad_cooldown_until <= 0:
		extra_attempt_ad_cooldown_until = _coin_refill_ad_now() + EXTRA_ATTEMPT_AD_COOLDOWN_SECONDS
		if persist:
			save_game()
		return true
	if _coin_refill_ad_now() < extra_attempt_ad_cooldown_until:
		return false
	extra_attempt_ad_views_remaining = EXTRA_ATTEMPT_AD_MAX_VIEWS
	extra_attempt_ad_cooldown_until = 0
	if persist:
		save_game()
	return true

func get_soft_currency() -> int:
	soft_currency = maxi(soft_currency, 0)
	return soft_currency

func get_stars() -> int:
	stars = clampi(stars, 0, MAX_CURRENCY_BALANCE)
	return stars

func get_hearts() -> int:
	_apply_elapsed_heart_recovery(true)
	return hearts

func get_heart_recovery_seconds() -> int:
	_apply_elapsed_heart_recovery(true)
	if hearts >= MAX_HEARTS or heart_recovery_at <= 0:
		return 0
	return mini(maxi(heart_recovery_at - _heart_now(), 0), HEART_RECOVERY_SECONDS)

func lose_heart(persist: bool = true) -> bool:
	_apply_elapsed_heart_recovery(false)
	if hearts <= 0:
		_emit_heart_status_if_changed(true)
		return false
	var was_full: bool = hearts >= MAX_HEARTS
	hearts = maxi(hearts - 1, 0)
	_analytics_economy(-1, "hearts", "gameplay", "stage_failure")
	if hearts < MAX_HEARTS and (was_full or heart_recovery_at <= 0):
		heart_recovery_at = _heart_now() + HEART_RECOVERY_SECONDS
	if persist:
		save_game()
	_emit_heart_status_if_changed(true)
	return true

func refill_hearts(persist: bool = true) -> int:
	# Refill up to the recovery limit while preserving any reward tickets above it.
	var before: int = hearts
	hearts = maxi(hearts, MAX_HEARTS)
	_analytics_economy(hearts - before, "hearts", "coins", "heart_refill")
	heart_recovery_at = 0
	if persist:
		save_game()
	_emit_heart_status_if_changed(true)
	return hearts

func purchase_heart_refill(cost: int) -> bool:
	_apply_elapsed_heart_recovery(true)
	if cost <= 0 or hearts >= MAX_HEARTS or get_soft_currency() < cost:
		return false
	var previous_balance: int = soft_currency
	var previous_hearts: int = hearts
	var previous_recovery_at: int = heart_recovery_at
	soft_currency -= cost
	hearts = MAX_HEARTS
	heart_recovery_at = 0
	if !save_game():
		soft_currency = previous_balance
		hearts = previous_hearts
		heart_recovery_at = previous_recovery_at
		return false
	soft_currency_changed.emit(soft_currency)
	_emit_heart_status_if_changed(true)
	_analytics_economy(-cost, "coins", "coins", "heart_refill", false)
	_analytics_economy(hearts - previous_hearts, "hearts", "coins", "heart_refill", false)
	return true

func _heart_now() -> int:
	return int(floor(Time.get_unix_time_from_system()))

func _apply_elapsed_heart_recovery(persist: bool) -> bool:
	var now: int = _heart_now()
	var changed: bool = false
	hearts = maxi(hearts, 0)
	if hearts >= MAX_HEARTS:
		if heart_recovery_at != 0:
			heart_recovery_at = 0
			changed = true
	elif heart_recovery_at <= 0:
		heart_recovery_at = now + HEART_RECOVERY_SECONDS
		changed = true
	elif now >= heart_recovery_at:
		var restored_count: int = 1 + int((now - heart_recovery_at) / HEART_RECOVERY_SECONDS)
		hearts = mini(hearts + restored_count, MAX_HEARTS)
		if hearts >= MAX_HEARTS:
			heart_recovery_at = 0
		else:
			heart_recovery_at += restored_count * HEART_RECOVERY_SECONDS
		changed = true
	if changed and persist:
		save_game()
	return changed

func _emit_heart_status_if_changed(force: bool = false) -> void:
	var recovery_seconds: int = 0
	if hearts < MAX_HEARTS and heart_recovery_at > 0:
		recovery_seconds = mini(maxi(heart_recovery_at - _heart_now(), 0), HEART_RECOVERY_SECONDS)
	if (
		force
		or hearts != _last_emitted_hearts
		or recovery_seconds != _last_emitted_heart_seconds
	):
		_last_emitted_hearts = hearts
		_last_emitted_heart_seconds = recovery_seconds
		hearts_changed.emit(hearts, recovery_seconds)

func _analytics_economy(amount: int, currency: String, source: String, purpose: String, wait_for_save: bool = true) -> void:
	if !is_inside_tree():
		return
	var analytics: Node = get_node_or_null("/root/Analytics")
	if analytics != null:
		analytics.economy(amount, currency, source, purpose, wait_for_save)

func add_soft_currency(amount: int, persist: bool = true, source: String = "gameplay", purpose: String = "reward") -> int:
	if amount <= 0:
		return get_soft_currency()
	var before: int = soft_currency
	soft_currency = clampi(soft_currency + amount, 0, MAX_CURRENCY_BALANCE)
	_analytics_economy(soft_currency - before, "coins", source, purpose)
	soft_currency_changed.emit(soft_currency)
	if persist:
		save_game()
	return soft_currency

func spend_soft_currency(amount: int, persist: bool = true, purpose: String = "purchase") -> bool:
	if amount <= 0 or get_soft_currency() < amount:
		return false
	var previous_balance: int = soft_currency
	soft_currency -= amount
	if persist and !save_game():
		soft_currency = previous_balance
		return false
	_analytics_economy(-amount, "coins", "coins", purpose, !persist or _save_batch_depth > 0)
	soft_currency_changed.emit(soft_currency)
	return true

func add_stars(amount: int, persist: bool = true, source: String = "gameplay", purpose: String = "reward") -> int:
	if amount <= 0:
		return get_stars()
	var before: int = stars
	stars = clampi(stars + amount, 0, MAX_CURRENCY_BALANCE)
	_analytics_economy(stars - before, "stars", source, purpose)
	stars_changed.emit(stars)
	if persist:
		save_game()
	return stars

func spend_stars(amount: int, persist: bool = true, purpose: String = "purchase") -> bool:
	if amount <= 0 or get_stars() < amount:
		return false
	stars -= amount
	_analytics_economy(-amount, "stars", "stars", purpose)
	stars_changed.emit(stars)
	if persist:
		save_game()
	return true

func is_single_player_hint_unlocked(lang: String, hint_key: String) -> bool:
	if !HINT_COSTS.has(hint_key):
		return false
	if hint_key == HINT_QUIZ_FIFTY_FIFTY:
		return get_single_player_unlocked_level(lang) + 1 >= GAME_DESIGN.get_int_range("progression.hints.quiz_fifty_fifty_unlocked_from_level", 1, 1000000)
	if hint_key == HINT_OPEN_LETTER:
		return get_single_player_unlocked_level(lang) + 1 >= GAME_DESIGN.get_int_range("progression.hints.open_letter_unlocked_from_level", 1, 1000000)
	if hint_key != HINT_QUIZ_REPLACE_QUESTION:
		return true
	var unlock_level: int = GAME_DESIGN.get_int_range("progression.hints.all_unlocked_from_level", 1, 1000000)
	return get_single_player_unlocked_level(lang) + 1 >= unlock_level

func get_hint_cost(hint_key: String) -> int:
	return maxi(int(HINT_COSTS.get(hint_key, 0)), 0)

func is_refillable_hint(hint_key: String) -> bool:
	return hint_key in [HINT_OPEN_LETTER, HINT_QUIZ_FIFTY_FIFTY, HINT_QUIZ_REPLACE_QUESTION]

func get_hint_refill_cost(hint_key: String) -> int:
	return get_hint_cost(hint_key) * HINT_REFILL_PURCHASE_COUNT

func purchase_hint_refill(hint_key: String) -> bool:
	if !is_refillable_hint(hint_key) or get_hint_count(hint_key) > 0:
		return false
	var cost: int = get_hint_refill_cost(hint_key)
	var previous_balance: int = get_soft_currency()
	if cost <= 0 or previous_balance < cost:
		return false
	soft_currency = previous_balance - cost
	hint_counts[hint_key] = HINT_REFILL_PURCHASE_COUNT
	if !save_game():
		soft_currency = previous_balance
		hint_counts[hint_key] = 0
		return false
	soft_currency_changed.emit(soft_currency)
	_analytics_economy(-cost, "coins", "coins", "hint_refill", false)
	_analytics_economy(HINT_REFILL_PURCHASE_COUNT, hint_key, "coins", "hint_refill", false)
	return true

func can_pay_for_hint(hint_key: String) -> bool:
	if !HINT_COSTS.has(hint_key):
		return false
	if get_hint_count(hint_key) > 0:
		return true
	if is_refillable_hint(hint_key):
		return false
	var cost: int = get_hint_cost(hint_key)
	return cost > 0 and get_soft_currency() >= cost

func pay_for_hint(hint_key: String, persist: bool = true) -> int:
	if !HINT_COSTS.has(hint_key):
		return HintPayment.FAILED
	var free_count: int = get_hint_count(hint_key)
	if free_count > 0:
		hint_counts[hint_key] = free_count - 1
		if persist and !save_game():
			hint_counts[hint_key] = free_count
			return HintPayment.FAILED
		_analytics_economy(-1, hint_key, "inventory", hint_key, !persist or _save_batch_depth > 0)
		return HintPayment.FREE_HINT
	if is_refillable_hint(hint_key):
		return HintPayment.FAILED

	var cost: int = get_hint_cost(hint_key)
	if cost <= 0 or !spend_soft_currency(cost, persist, hint_key):
		return HintPayment.FAILED
	return HintPayment.SOFT_CURRENCY

func reset_current_game() -> void:
	current_mode = GameMode.SINGLE_PLAYER

func set_word_language(lang: String) -> void:
	var normalized_language: String = _normalize_language(lang)
	if normalized_language == word_language:
		save_game()
		return
	# Keep the unfinished campaign of the language we are leaving, then expose
	# only the resume state that belongs to the newly selected word base.
	_store_current_single_player_resume_state()
	word_language = normalized_language
	_restore_single_player_resume_state(word_language)
	save_game()

func _theme_progress_key(theme_index: int) -> String:
	var theme_id: int = Database.get_theme_id(theme_index)
	return str(theme_id) if theme_id > 0 else ""

func _word_progress_key(theme_index: int, word_index: int, word_text: String = "") -> String:
	var database_key: String = Database.get_word_progress_key(theme_index, word_index)
	var text_key: String = Database.word_progress_key_from_text(word_text)
	if (
		!database_key.is_empty()
		and (
			text_key.is_empty()
			or database_key == text_key
			or database_key.begins_with(text_key + "::")
		)
	):
		return database_key
	# A resumable round may refer to an index from the previous database revision.
	# Prefer its saved word text when cleanup/removal shifted later array entries.
	return text_key

func _normalize_word_flag_dictionary(source: Variant) -> Dictionary:
	var result: Dictionary = {}
	if source is Dictionary:
		for key_variant: Variant in (source as Dictionary).keys():
			if bool((source as Dictionary).get(key_variant, false)):
				var key: String = Database.word_progress_key_from_text(str(key_variant).strip_edges())
				if !key.is_empty():
					result[key] = true
	return result

func _prune_word_flag_dictionary(source: Variant, theme_index: int) -> Dictionary:
	var normalized := _normalize_word_flag_dictionary(source)
	var allowed_keys: Dictionary = Database.get_word_progress_key_set(theme_index)
	for key_variant: Variant in normalized.keys():
		if !allowed_keys.has(str(key_variant)):
			normalized.erase(key_variant)
	return normalized


func _new_single_player_bucket() -> Dictionary:
	return {
		"unlocked_level": 0,
		"completed_attempts": 0,
		"failed_attempts": 0,
		"forfeited_attempts": 0,
		"levels": {},
		"stage_coin_rewards": {},
		"selected_themes": {},
		"level_seeds": {},
		"theme_reroll_states": {},
		"word_stats": {},
		"level_question_slots": {},
		"level_question_ids": {},
		"level_word_assignments": {},
		"question_stats": {},
	}

func _single_player_bucket(lang: String) -> Dictionary:
	var lang_key := _normalize_language(lang)
	if !single_player.has(lang_key) or !(single_player[lang_key] is Dictionary):
		single_player[lang_key] = _new_single_player_bucket()
	var bucket: Dictionary = single_player[lang_key]
	for dictionary_key in [
		"levels",
		"stage_coin_rewards",
		"selected_themes",
		"level_seeds",
		"theme_reroll_states",
		"word_stats",
		"level_question_slots",
		"level_question_ids",
		"level_word_assignments",
		"question_stats",
	]:
		if !bucket.has(dictionary_key) or !(bucket[dictionary_key] is Dictionary):
			bucket[dictionary_key] = {}
	if !bucket.has("unlocked_level"):
		bucket["unlocked_level"] = 0
	# Legacy saves already encode completed level count as the next level index.
	bucket["theme_unlock_completed_levels"] = maxi(
		maxi(int(bucket.get("theme_unlock_completed_levels", 0)), 0),
		maxi(int(bucket.get("unlocked_level", 0)), 0)
	)
	for counter_key in [
		"completed_attempts",
		"failed_attempts",
		"forfeited_attempts",
	]:
		bucket[counter_key] = maxi(int(bucket.get(counter_key, 0)), 0)
	single_player[lang_key] = bucket
	return bucket

func _single_player_progress_bucket(lang: String, _difficulty: int = -1) -> Dictionary:
	return _single_player_bucket(lang)

func ensure_single_player_theme_progress(lang: String, theme_index: int, _word_count: int) -> Dictionary:
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var word_stats: Dictionary = bucket["word_stats"]
	var theme_key := _theme_progress_key(theme_index)
	if theme_key.is_empty():
		return {"played": {}, "guessed": {}}
	if !word_stats.has(theme_key) or !(word_stats[theme_key] is Dictionary):
		word_stats[theme_key] = {"played": {}, "guessed": {}}
	var item: Dictionary = word_stats[theme_key]
	item["played"] = _prune_word_flag_dictionary(item.get("played", {}), theme_index)
	item["guessed"] = _prune_word_flag_dictionary(item.get("guessed", {}), theme_index)
	# Counts survive level-history compaction.
	for field: String in ["seen_count", "last_seen"]:
		if not (item.get(field) is Dictionary):
			item[field] = {}
	var counts: Dictionary = item["seen_count"]
	var last: Dictionary = item["last_seen"]
	var sequence: int = maxi(int(item.get("seen_sequence", 0)), 0)
	for key: Variant in counts.keys():
		counts[key] = maxi(int(counts[key]), 1)
	for key: Variant in last.keys():
		last[key] = maxi(int(last[key]), 0)
		sequence = maxi(sequence, int(last[key]))
	var recent: Array = []
	if item.get("recent_words") is Array:
		for value: Variant in item["recent_words"]:
			var key: String = Database.word_progress_key_from_text(str(value))
			if not key.is_empty():
				recent.erase(key)
				recent.append(key)
	var limit: int = GAME_DESIGN.get_int_range("difficulty.content_selection.recent_count", 0, 100)
	item["recent_words"] = recent.slice(maxi(0, recent.size() - limit)) if limit > 0 else []
	item["seen_sequence"] = sequence
	word_stats[theme_key] = item
	bucket["word_stats"] = word_stats
	single_player[lang_key] = bucket
	return item

func get_campaign_seen_words(lang: String) -> Dictionary:
	var seen: Dictionary = {}
	for theme_history: Variant in _single_player_bucket(lang)["word_stats"].values():
		if !(theme_history is Dictionary):
			continue
		for field: String in ["seen_count", "played", "guessed"]:
			var entries: Variant = theme_history.get(field, {})
			if entries is Dictionary:
				for key: String in entries:
					seen[Database.normalize_loaded_word(key.split("::", true, 1)[0])] = true
	return seen

func prepare_crossword_retry(lang: String, level_index: int) -> void:
	# Preserve the selected theme, fixed assignments and reward credit history.
	_single_player_bucket(lang)["levels"].erase(str(level_index))
	single_level_attempt_reset.emit(_normalize_language(lang), level_index)

func mark_single_player_word_shown(lang: String, theme_index: int, word_index: int, word_count: int, word_text: String = "", persist: bool = true) -> void:
	if theme_index < 0 or (word_index < 0 and word_text.is_empty()):
		return
	var redirected: Dictionary = WORD_CONTENT.canonical_word(lang, Database.get_theme_id(theme_index), word_text)
	if !redirected.is_empty():
		theme_index = Database.get_theme_index_by_id(int(redirected["theme_id"]))
		word_text = str(redirected["text"])
		word_index = -1
	var key := _word_progress_key(theme_index, word_index, word_text)
	if key.is_empty():
		return
	var item := ensure_single_player_theme_progress(lang, theme_index, word_count)
	var sequence: int = int(item["seen_sequence"]) + 1
	item["seen_sequence"] = sequence
	item["seen_count"][key] = int(item["seen_count"].get(key, 0)) + 1
	item["last_seen"][key] = sequence
	var recent: Array = item["recent_words"]
	recent.erase(key)
	recent.append(key)
	var limit: int = GAME_DESIGN.get_int_range("difficulty.content_selection.recent_count", 0, 100)
	while recent.size() > limit:
		recent.pop_front()
	campaign_history_revision += 1
	(item["played"] as Dictionary)[key] = true
	if persist:
		save_game()

func mark_single_player_word_guessed(lang: String, theme_index: int, word_index: int, word_count: int, word_text: String = "", persist: bool = true) -> void:
	_ensure_profile_statistics()
	if theme_index < 0 or (word_index < 0 and word_text.is_empty()):
		return
	var redirected: Dictionary = WORD_CONTENT.canonical_word(lang, Database.get_theme_id(theme_index), word_text)
	if !redirected.is_empty():
		theme_index = Database.get_theme_index_by_id(int(redirected["theme_id"]))
		word_text = str(redirected["text"])
		word_index = -1
	var key := _word_progress_key(theme_index, word_index, word_text)
	if key.is_empty():
		return
	var item := ensure_single_player_theme_progress(lang, theme_index, word_count)
	campaign_history_revision += 1
	(item["guessed"] as Dictionary)[key] = true
	if persist:
		save_game()

func has_single_level_question_slots_assignment(lang: String, level_index: int) -> bool:
	if level_index < 0:
		return false
	var slots_by_level: Dictionary = _single_player_bucket(lang)["level_question_slots"]
	return slots_by_level.has(str(level_index))

func get_single_level_question_slots(lang: String, level_index: int) -> Array:
	var slots: Array = _single_player_bucket(lang)["level_question_slots"].get(str(level_index), [])
	return slots.map(func(slot: Variant) -> int: return int(slot))

func set_single_level_question_slots(lang: String, level_index: int, slots: Array, persist: bool = true) -> void:
	_single_player_bucket(lang)["level_question_slots"][str(level_index)] = slots.duplicate()
	if persist:
		save_game()

func convert_single_level_question_slot_to_word(
	lang: String,
	level_index: int,
	word_slot: int,
	persist: bool = true
) -> bool:
	if level_index < 0 or word_slot < 0:
		return false
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var level_key := str(level_index)
	var slots_by_level: Dictionary = bucket["level_question_slots"]
	if !slots_by_level.has(level_key):
		return false
	var source_variant: Variant = slots_by_level.get(level_key, [])
	var source_slots: Array = Array(source_variant) if source_variant is Array else []
	var resolved_slots: Array = []
	var changed: bool = false
	for slot_variant: Variant in source_slots:
		var slot: int = int(slot_variant)
		if slot == word_slot:
			changed = true
			continue
		resolved_slots.append(slot)
	if !changed:
		return false
	# Keep an explicit empty assignment. The campaign uses presence of this key to
	# distinguish a deliberately downgraded no-quiz level from a level whose quiz
	# positions have not been generated yet.
	slots_by_level[level_key] = resolved_slots
	var question_ids: Dictionary = bucket["level_question_ids"]
	var per_level_variant: Variant = question_ids.get(level_key, {})
	if per_level_variant is Dictionary:
		var per_level: Dictionary = per_level_variant
		per_level.erase(str(word_slot))
		if per_level.is_empty():
			question_ids.erase(level_key)
		else:
			question_ids[level_key] = per_level
	bucket["level_question_slots"] = slots_by_level
	bucket["level_question_ids"] = question_ids
	single_player[lang_key] = bucket
	# If the downgrade repairs a resumable quiz that can no longer restore its
	# content, remove that obsolete quiz snapshot in the same save transaction.
	# The caller immediately starts/persists the replacement Hangman stage.
	if (
		str(active_single_player_session.get("kind", "")) == "quiz"
		and _normalize_language(str(active_single_player_session.get("language", lang_key))) == lang_key
		and int(active_single_player_session.get("level_index", -1)) == level_index
		and int(active_single_player_session.get("word_slot", -1)) == word_slot
	):
		active_single_player_session = {}
	if persist:
		save_game()
	return true

# Word assignments are indexed by stage; quiz positions can be null.
func get_single_level_word_assignments(lang: String, level_index: int) -> Array:
	var bucket := _single_player_bucket(lang)
	var source: Variant = bucket["level_word_assignments"].get(str(level_index), [])
	return Array(source).duplicate(true) if source is Array else []

func set_single_level_word_assignments(lang: String, level_index: int, words: Array, persist: bool = true) -> void:
	var bucket := _single_player_bucket(lang)
	bucket["level_word_assignments"][str(level_index)] = words.duplicate(true)
	if persist:
		save_game()

func get_single_level_question_id(lang: String, level_index: int, word_slot: int = -1) -> int:
	if level_index < 0:
		return -1
	var bucket := _single_player_bucket(lang)
	var question_ids: Dictionary = bucket["level_question_ids"]
	if word_slot < 0:
		var slots: Array = get_single_level_question_slots(lang, level_index)
		word_slot = int(slots[0]) if not slots.is_empty() else -1
	return int(Dictionary(question_ids.get(str(level_index), {})).get(str(word_slot), -1))

func set_single_level_question_id(lang: String, level_index: int, question_id: int, persist: bool = true, word_slot: int = -1) -> void:
	if level_index < 0 or question_id < 0:
		return
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var question_ids: Dictionary = bucket["level_question_ids"]
	if word_slot < 0:
		var slots: Array = get_single_level_question_slots(lang, level_index)
		word_slot = int(slots[0]) if not slots.is_empty() else -1
	if word_slot < 0:
		return
	if not question_ids.has(str(level_index)):
		question_ids[str(level_index)] = {}
	question_ids[str(level_index)][str(word_slot)] = question_id
	bucket["level_question_ids"] = question_ids
	single_player[lang_key] = bucket
	if persist:
		save_game()

func _single_player_question_theme_stats(lang: String, theme_index: int) -> Dictionary:
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var question_stats: Dictionary = bucket["question_stats"]
	var theme_key := _theme_progress_key(theme_index)
	if !question_stats.has(theme_key) or !(question_stats[theme_key] is Dictionary):
		question_stats[theme_key] = {"seen_count": {}, "last_seen": {}, "seen_sequence": 0, "recent": []}
	var theme_stats: Dictionary = question_stats[theme_key]
	question_stats[theme_key] = theme_stats
	bucket["question_stats"] = question_stats
	single_player[lang_key] = bucket
	return theme_stats

func get_single_player_question_history(lang: String, theme_index: int) -> Dictionary:
	return _single_player_question_theme_stats(lang, theme_index).duplicate(true)

func has_unseen_theme_questions(lang: String, theme_index: int, ids: Array, required: int) -> bool:
	var stats: Dictionary = _single_player_bucket(lang)["question_stats"].get(_theme_progress_key(theme_index), {})
	var seen: Dictionary = stats.get("seen_count", {})
	for id: Variant in ids:
		if int(seen.get(str(int(id)), 0)) == 0:
			required -= 1
			if required == 0:
				return true
	return false

func unseen_quiz_questions(lang: String, theme_index: int, pool: Array, excluded: Array, limit: int) -> Array:
	var seen: Dictionary = _single_player_question_theme_stats(lang, theme_index).get("seen_count", {})
	var result: Array = []
	for question: Dictionary in pool:
		var id := int(question.id)
		if int(seen.get(str(id), 0)) == 0 and !excluded.has(id):
			result.append(question)
			if result.size() == limit:
				break
	return result

func mark_single_player_question_seen(lang: String, theme_index: int, question_id: int, persist: bool = true) -> void:
	if theme_index < 0 or question_id < 0:
		return
	var lang_key := _normalize_language(lang)
	var theme_key := _theme_progress_key(theme_index)
	var theme_stats: Dictionary = _single_player_question_theme_stats(lang_key, theme_index)
	var key := str(question_id)
	var sequence: int = int(theme_stats["seen_sequence"]) + 1
	theme_stats["seen_sequence"] = sequence
	campaign_history_revision += 1
	theme_stats["seen_count"][key] = int(theme_stats["seen_count"].get(key, 0)) + 1
	theme_stats["last_seen"][key] = sequence
	var recent: Array = theme_stats["recent"]
	recent.erase(key)
	recent.append(key)
	var limit: int = GAME_DESIGN.get_int_range("difficulty.content_selection.recent_count", 0, 100)
	while recent.size() > limit:
		recent.pop_front()
	var bucket := _single_player_bucket(lang_key)
	var question_stats: Dictionary = bucket["question_stats"]
	question_stats[theme_key] = theme_stats
	bucket["question_stats"] = question_stats
	single_player[lang_key] = bucket
	if persist:
		save_game()

func _single_level_status(value: Variant) -> int:
	return clampi(int(value), 0, 2)

func _resize_single_level_status_array(statuses: Array, size: int) -> void:
	while statuses.size() < size:
		statuses.append(0)
	if statuses.size() > size:
		statuses.resize(size)
	for status_index in range(statuses.size()):
		statuses[status_index] = _single_level_status(statuses[status_index])

func has_single_level_seed(lang: String, level_index: int, _difficulty: int = -1) -> bool:
	if level_index < 0:
		return false
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var level_seeds: Dictionary = bucket["level_seeds"]
	return maxi(int(level_seeds.get(str(level_index), 0)), 0) > 0

func preview_level_seed(lang: String, level_index: int) -> int:
	var seeds: Dictionary = _single_player_bucket(lang)["level_seeds"]
	var saved := int(seeds.get(str(level_index), 0))
	return saved if saved > 0 else maxi(int(randi() & 0x7fffffff), 1)

func get_or_create_single_level_seed(lang: String, level_index: int, _difficulty: int = -1, proposed: int = 0) -> int:
	if level_index < 0:
		return 1
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var level_key := str(level_index)
	var level_seeds: Dictionary = bucket["level_seeds"]
	var seed: int = maxi(int(level_seeds.get(level_key, 0)), 0)
	if seed <= 0:
		seed = proposed if proposed > 0 else preview_level_seed(lang, level_index)
		level_seeds[level_key] = seed
		bucket["level_seeds"] = level_seeds
		single_player[lang_key] = bucket
		save_game()
	return seed

func is_single_player_quiz_chain(lang: String, level_index: int, count: int) -> bool:
	# Saved quiz slots preserve the chain across schedule and length changes.
	return count > 0 and get_single_level_question_slots(lang, level_index).size() == count

func get_started_single_level_stage_count(lang: String, level_index: int) -> int:
	# Selected themes and progress already persist the shape of a started attempt.
	# Do not resize it when a newer build changes the campaign's opening levels.
	var bucket: Dictionary = _single_player_bucket(lang)
	var key: String = str(level_index)
	if !bucket["selected_themes"].has(key):
		return 0
	var statuses: Variant = bucket["levels"].get(key, [])
	return statuses.size() if statuses is Array else 0

func get_single_level_selected_theme(lang: String, level_index: int, difficulty: int = -1) -> int:
	if level_index < 0:
		return -1
	var progress_bucket := _single_player_progress_bucket(lang, difficulty)
	var selected_themes: Dictionary = progress_bucket["selected_themes"]
	return Database.get_theme_index_by_id(int(selected_themes.get(str(level_index), -1)))

func get_single_level_theme_reroll_state(lang: String, level_index: int) -> int:
	if level_index < 0:
		return SINGLE_LEVEL_THEME_REROLL_AVAILABLE
	var bucket := _single_player_bucket(lang)
	var reroll_states: Dictionary = bucket["theme_reroll_states"]
	return clampi(
		int(reroll_states.get(str(level_index), SINGLE_LEVEL_THEME_REROLL_AVAILABLE)),
		SINGLE_LEVEL_THEME_REROLL_AVAILABLE,
		SINGLE_LEVEL_THEME_REROLL_AD_USED
	)

func set_single_level_theme_reroll_state(lang: String, level_index: int, state: int, persist: bool = true) -> void:
	if level_index < 0:
		return
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var reroll_states: Dictionary = bucket["theme_reroll_states"]
	var level_key := str(level_index)
	var resolved_state := clampi(
		state,
		SINGLE_LEVEL_THEME_REROLL_AVAILABLE,
		SINGLE_LEVEL_THEME_REROLL_AD_USED
	)
	if resolved_state == SINGLE_LEVEL_THEME_REROLL_AVAILABLE:
		reroll_states.erase(level_key)
	else:
		reroll_states[level_key] = resolved_state
	bucket["theme_reroll_states"] = reroll_states
	single_player[lang_key] = bucket
	if persist:
		save_game()

func select_single_level_theme(lang: String, level_index: int, theme_index: int, word_count: int, _difficulty: int = -1) -> void:
	if level_index < 0 or theme_index < 0:
		return
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var level_key := str(level_index)
	var selected_themes: Dictionary = bucket["selected_themes"]
	if Database.get_theme_index_by_id(int(selected_themes.get(level_key, -1))) >= 0:
		return
	selected_themes[level_key] = Database.get_theme_id(theme_index)
	bucket["selected_themes"] = selected_themes
	var levels: Dictionary = bucket["levels"]
	var statuses: Array = []
	_resize_single_level_status_array(statuses, word_count)
	levels[level_key] = statuses
	bucket["levels"] = levels
	single_player[lang_key] = bucket
	save_game()

func ensure_single_level_progress(lang: String, level_index: int, word_count: int, _difficulty: int = -1) -> Array:
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var levels: Dictionary = bucket["levels"]
	var level_key := str(level_index)
	if !levels.has(level_key) or !(levels[level_key] is Array):
		levels[level_key] = []
	var statuses: Array = levels[level_key]
	_resize_single_level_status_array(statuses, word_count)
	levels[level_key] = statuses
	bucket["levels"] = levels
	single_player[lang_key] = bucket
	return statuses

func get_single_level_word_status(lang: String, level_index: int, word_slot: int, word_count: int, difficulty: int = -1) -> int:
	if level_index < 0 or word_slot < 0:
		return 0
	var statuses := ensure_single_level_progress(lang, level_index, word_count, difficulty)
	if word_slot >= statuses.size():
		return 0
	return _single_level_status(statuses[word_slot])

func get_single_level_played_count(lang: String, level_index: int, word_count: int, difficulty: int = -1) -> int:
	var statuses := ensure_single_level_progress(lang, level_index, word_count, difficulty)
	var count := 0
	for status in statuses:
		if _single_level_status(status) != 0:
			count += 1
	return count

func get_single_level_guessed_count(lang: String, level_index: int, word_count: int, difficulty: int = -1) -> int:
	var statuses := ensure_single_level_progress(lang, level_index, word_count, difficulty)
	var count := 0
	for status in statuses:
		if _single_level_status(status) == 1:
			count += 1
	return count

func is_single_level_completed(lang: String, level_index: int, word_count: int, difficulty: int = -1) -> bool:
	if word_count <= 0:
		return false
	# Older completed levels retain their published unlocks and receipts.
	if _uses_current_campaign_shape(level_index, word_count) and level_index >= get_single_player_unlocked_level(lang, difficulty):
		var statuses: Array = ensure_single_level_progress(lang, level_index, word_count, difficulty)
		var quiz_slots: Array = get_single_level_question_slots(lang, level_index)
		for slot: int in range(statuses.size()):
			if _single_level_status(statuses[slot]) == 2 and !quiz_slots.has(slot):
				return false
	return get_single_level_played_count(lang, level_index, word_count, difficulty) >= word_count

func _uses_current_campaign_shape(level_index: int, stage_count: int) -> bool:
	# In-progress multi-stage levels from earlier releases keep their result rules.
	return stage_count == 1 or stage_count == GAME_DESIGN.level_stage_count(level_index)

func is_single_level_perfect(lang: String, level_index: int, word_count: int, difficulty: int = -1) -> bool:
	if word_count <= 0:
		return false
	return get_single_level_guessed_count(lang, level_index, word_count, difficulty) >= word_count

func is_single_level_failed(lang: String, level_index: int, word_count: int, difficulty: int = -1) -> bool:
	var statuses := ensure_single_level_progress(lang, level_index, word_count, difficulty)
	for status in statuses:
		if _single_level_status(status) == 2:
			return true
	return false

# Unlocks follow completed campaign levels, not stars, wins or paid rerolls.
# Keep a high-water mark so resetting an attempt never removes a theme.
func get_theme_unlock_completed_levels(lang: String) -> int:
	return int(_single_player_bucket(lang).get("theme_unlock_completed_levels", 0))

func get_unlocked_theme_ids(lang: String) -> Array[int]:
	var result: Array[int] = []
	for value: Variant in GAME_DESIGN.get_array("progression.theme_unlocks.initial_theme_ids"):
		var theme_id: int = int(value)
		if Database.THEME_IDS.has(theme_id) and !result.has(theme_id):
			result.append(theme_id)
	var completed: int = get_theme_unlock_completed_levels(lang)
	for entry: Dictionary in _theme_unlock_milestones():
		var theme_id: int = int(entry.get("theme_id", -1))
		if completed >= int(entry.get("after_level", 0)) and !result.has(theme_id):
			result.append(theme_id)
	return result

func _theme_unlock_milestones() -> Array:
	return GAME_DESIGN.get_array(
		"progression.theme_unlocks.milestones"
	)

func get_theme_unlock_reward_progress(before: int, after: int) -> Dictionary:
	before = maxi(before, 0)
	after = maxi(after, before)
	var previous_goal: int = 0
	for entry: Dictionary in _theme_unlock_milestones():
		var goal: int = int(entry["after_level"])
		if after < goal or (before < goal and after == goal):
			var span: int = maxi(goal - previous_goal, 1)
			return {
				"theme_id": int(entry["theme_id"]), "goal_level": goal,
				"from": clampi(before - previous_goal, 0, span),
				"to": clampi(after - previous_goal, 0, span), "total": span,
				"unlocked": before < goal and after >= goal,
			}
		previous_goal = goal
	return {}

func get_single_player_unlocked_level(lang: String, difficulty: int = -1) -> int:
	var progress_bucket := _single_player_progress_bucket(lang, difficulty)
	return maxi(int(progress_bucket.get("unlocked_level", 0)), 0)

func ensure_single_player_next_level_unlocked(lang: String, completed_level_index: int) -> void:
	if completed_level_index < 0:
		return
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	if completed_level_index < int(bucket.get("unlocked_level", 0)):
		return
	bucket["unlocked_level"] = completed_level_index + 1
	single_player[lang_key] = bucket
	save_game()

func relock_single_player_level_if_latest(
	lang: String,
	level_index: int,
	persist: bool = true
) -> bool:
	# Used only when the zero-heart popup is closed after the last failed stage.
	# Never relock if the following level has already acquired any durable state.
	if level_index < 0:
		return false
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	if int(bucket.get("unlocked_level", 0)) != level_index + 1:
		return false
	var next_level_key := str(level_index + 1)
	var levels: Dictionary = bucket["levels"]
	var selected_themes: Dictionary = bucket["selected_themes"]
	if levels.has(next_level_key) or selected_themes.has(next_level_key):
		return false
	bucket["unlocked_level"] = level_index
	single_player[lang_key] = bucket
	if persist:
		save_game()
	return true

func _single_player_level_completion_bonus(level_index: int, guessed_count: int, word_count: int) -> int:
	var count: int = maxi(word_count, 1)
	var wins: int = clampi(guessed_count, 0, count)
	var base: int = SINGLE_PLAYER_LEVEL_COMPLETION_BASE_COINS
	var per_win: int = SINGLE_PLAYER_LEVEL_COMPLETION_PER_WIN_COINS
	if GAME_DESIGN.is_bonus_level(level_index):
		base = SINGLE_PLAYER_CHALLENGE_LEVEL_COMPLETION_BASE_COINS
		per_win = SINGLE_PLAYER_CHALLENGE_LEVEL_COMPLETION_PER_WIN_COINS
	var strength: float = GAME_DESIGN.get_float_range("economy.rewards.completion_coin_curve_strength", 0.0, 1.0)
	# Round cumulative adjustments, then subtract neighbours: their sum over
	# 0..count wins stays exactly zero, including integer coin rounding.
	return base + wins * per_win \
		+ _completion_coin_curve_cumulative(wins, count, per_win, strength) \
		- _completion_coin_curve_cumulative(wins - 1, count, per_win, strength)

func _completion_coin_curve_cumulative(wins: int, count: int, per_win: int, strength: float) -> int:
	return roundi(strength * float(per_win) * float(wins) * float(wins + 1) * float(wins - count) / (3.0 * float(count)))

func _single_player_level_completion_stars(level_index: int, guessed_count: int) -> int:
	var wins: int = maxi(guessed_count, 0)
	if GAME_DESIGN.is_bonus_level(level_index):
		return (
			SINGLE_PLAYER_CHALLENGE_LEVEL_COMPLETION_BASE_STARS
			+ wins * SINGLE_PLAYER_CHALLENGE_LEVEL_COMPLETION_PER_WIN_STARS
		)
	return (
		SINGLE_PLAYER_LEVEL_COMPLETION_BASE_STARS
		+ wins * SINGLE_PLAYER_LEVEL_COMPLETION_PER_WIN_STARS
	)

func mark_single_level_word_played(
	lang: String,
	level_index: int,
	word_slot: int,
	word_count: int,
	is_win: bool,
	counts_as_loss: bool = true,
	difficulty: int = -1,
	award_completion_bonus: bool = true,
	persist: bool = true,
	_stage_theme_index: int = -1,
	stage_stars: int = 0,
	outcome: String = "",
	notify_completion: bool = true,
	crossword_completion_reward: Vector2i = Vector2i.ZERO
) -> Dictionary:
	_ensure_profile_statistics()
	var statuses := ensure_single_level_progress(lang, level_index, word_count, difficulty)
	var was_unplayed: bool = word_slot >= 0 and word_slot < statuses.size() and _single_level_status(statuses[word_slot]) == 0
	if was_unplayed:
		statuses[word_slot] = 1 if is_win else 2
	var is_quiz: bool = get_single_level_question_slots(lang, level_index).has(word_slot)
	var retry_crossword: bool = !is_win and !is_quiz and _uses_current_campaign_shape(level_index, word_count)
	var completed: bool = !retry_crossword and is_single_level_completed(lang, level_index, word_count, difficulty)
	var perfect: bool = is_single_level_perfect(lang, level_index, word_count, difficulty)
	var failed: bool = is_single_level_failed(lang, level_index, word_count, difficulty)
	var unlocked_next: bool = false
	var completion_bonus: int = 0
	var completion_stars: int = 0
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var unlocked_level: int = int(bucket.get("unlocked_level", 0))
	var theme_unlock_before: int = int(bucket.get("theme_unlock_completed_levels", 0))
	if was_unplayed and is_win:
		bucket["completed_attempts"] = int(bucket.get("completed_attempts", 0)) + 1
	elif was_unplayed and counts_as_loss:
		bucket["failed_attempts"] = int(bucket.get("failed_attempts", 0)) + 1
	elif was_unplayed:
		bucket["forfeited_attempts"] = int(bucket.get("forfeited_attempts", 0)) + 1
	var quiz_chain: bool = is_single_player_quiz_chain(lang_key, level_index, word_count)
	if was_unplayed and completed and (word_count > 1 or quiz_chain or GAME_DESIGN.is_bonus_level(level_index)):
		if crossword_completion_reward != Vector2i.ZERO:
			completion_bonus = crossword_completion_reward.x
			completion_stars = crossword_completion_reward.y
		else:
			var guessed_count: int = get_single_level_guessed_count(lang, level_index, word_count, difficulty)
			if quiz_chain:
				var rewards: Array = GAME_DESIGN.get_array("economy.rewards.quiz_coins_by_correct_answers")
				completion_bonus = int(rewards[mini(guessed_count, rewards.size() - 1)])
			else:
				# Preserve the curve for legacy and mixed stages.
				completion_bonus = _single_player_level_completion_bonus(level_index, guessed_count, word_count)
			completion_stars = _single_player_level_completion_stars(level_index, guessed_count)
		if award_completion_bonus:
			add_soft_currency(completion_bonus, false, "gameplay", "level_reward")
			add_stars(completion_stars, false, "gameplay", "level_reward")
	if was_unplayed and completed and level_index >= unlocked_level:
		bucket["unlocked_level"] = level_index + 1
		unlocked_next = true
	if was_unplayed and completed:
		bucket["theme_unlock_completed_levels"] = maxi(theme_unlock_before, level_index + 1)
	single_player[lang_key] = bucket
	# Score the committed result, before reward/HUD animations or later claims.
	if was_unplayed:
		var earned_stars: int = maxi(stage_stars, 0) if is_win else 0
		earned_stars += completion_stars
		PROFILE_STATISTICS.record(profile_statistics, is_win, get_single_level_question_slots(lang, level_index).has(word_slot), completed, GAME_DESIGN.is_bonus_level(level_index), earned_stars)
		record_tournament_stars(earned_stars)
	if was_unplayed and completed and !award_completion_bonus and completion_bonus > 0:
		var selected_theme_id: int = int(
			(bucket["selected_themes"] as Dictionary).get(str(level_index), 0)
		)
		_create_pending_single_player_reward(
			lang_key,
			level_index,
			word_slot,
			word_count,
			selected_theme_id,
			completion_bonus,
			completion_stars
		)
	if persist:
		save_game()
	if was_unplayed and notify_completion:
		stage_completed.emit(lang_key, level_index, word_slot, is_win, completed, get_single_level_question_slots(lang_key, level_index).has(word_slot), perfect, outcome if !outcome.is_empty() else ("win" if is_win else "loss"))
	return {
		"completed": completed,
		"theme_unlock_before": theme_unlock_before,
		"theme_unlock_after": int(bucket.get("theme_unlock_completed_levels", 0)),
		"perfect": perfect,
		"failed": failed,
		"chain_ended": completed or retry_crossword,
		"retry_crossword": retry_crossword,
		"played_count": get_single_level_played_count(lang, level_index, word_count, difficulty),
		"guessed_count": get_single_level_guessed_count(lang, level_index, word_count, difficulty),
		"unlocked_next": unlocked_next,
		"unlocked_level": get_single_player_unlocked_level(lang, difficulty),
		"completion_bonus": completion_bonus,
	}

func record_single_player_forfeit(lang: String, persist: bool = true) -> void:
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	bucket["forfeited_attempts"] = int(bucket.get("forfeited_attempts", 0)) + 1
	single_player[lang_key] = bucket
	if persist:
		save_game()

func reset_single_level_attempt(
	lang: String,
	level_index: int,
	reroll_seed: bool = true,
	clear_theme_reroll_state: bool = true,
	persist: bool = true
) -> void:
	if level_index < 0:
		return
	var lang_key := _normalize_language(lang)
	var bucket := _single_player_bucket(lang_key)
	var level_key := str(level_index)
	var levels: Dictionary = bucket["levels"]
	var selected_themes: Dictionary = bucket["selected_themes"]
	var level_seeds: Dictionary = bucket["level_seeds"]
	var theme_reroll_states: Dictionary = bucket["theme_reroll_states"]
	var level_question_slots: Dictionary = bucket["level_question_slots"]
	var level_question_ids: Dictionary = bucket["level_question_ids"]
	levels.erase(level_key)
	bucket["stage_coin_rewards"].erase(level_key)
	selected_themes.erase(level_key)
	level_question_slots.erase(level_key)
	level_question_ids.erase(level_key)
	bucket["level_word_assignments"].erase(level_key)
	if reroll_seed:
		level_seeds.erase(level_key)
	if clear_theme_reroll_state:
		theme_reroll_states.erase(level_key)
	bucket["levels"] = levels
	bucket["selected_themes"] = selected_themes
	bucket["level_seeds"] = level_seeds
	bucket["theme_reroll_states"] = theme_reroll_states
	bucket["level_question_slots"] = level_question_slots
	bucket["level_question_ids"] = level_question_ids
	single_player[lang_key] = bucket
	if (
		_normalize_language(str(active_single_player_session.get("language", lang_key))) == lang_key
		and int(active_single_player_session.get("level_index", -1)) == level_index
	):
		active_single_player_session = {}
	if persist:
		save_game()
	single_level_attempt_reset.emit(lang_key, level_index)


# Personal tournament state shares the progress/economy save transaction.
func _tournament_now() -> int:
	if tournament_time_source.is_valid():
		return int(tournament_time_source.call())
	if _tournament_clock_utc == 0:
		_tournament_clock_utc = maxi(int(Time.get_unix_time_from_system()), int(tournament_state.get("last_seen", 0)))
		_tournament_clock_ticks = Time.get_ticks_msec()
	return _tournament_clock_utc + int((Time.get_ticks_msec() - _tournament_clock_ticks) / 1000)

func is_tournament_unlocked() -> bool:
	var completed := maxi(get_theme_unlock_completed_levels("ru"), get_theme_unlock_completed_levels("en"))
	return completed >= GAME_DESIGN.get_int("tournament.unlock_completed_levels")

func _advance_tournament_clock() -> int:
	var now := _tournament_now()
	if TOURNAMENT_MODEL.advance(tournament_state, now):
		save_game()
		_tournament_log("finished")
	return now

func tournament_remaining_seconds() -> int:
	_advance_tournament_clock()
	if tournament_state.is_empty() or tournament_state.finished:
		return 0
	return maxi(0, int(tournament_state.ends_at) - int(tournament_state.last_seen))

func get_tournament_snapshot() -> Dictionary:
	var now := _advance_tournament_clock()
	var snapshot: Dictionary = TOURNAMENT_MODEL.snapshot(tournament_state, now)
	snapshot["unlocked"] = (is_tournament_unlocked() or snapshot.phase == "active"
		or (snapshot.phase == "finished" and int(snapshot.reward) > 0))
	snapshot["unlock_level"] = GAME_DESIGN.display_level_number(GAME_DESIGN.get_int("tournament.unlock_completed_levels") - 1)
	snapshot["duration"] = (int(tournament_state.ends_at) - int(tournament_state.started_at)
		if !tournament_state.is_empty() else TOURNAMENT_MODEL.duration_seconds(GAME_DESIGN.get_value("tournament"), OS.is_debug_build()))
	return snapshot

func start_tournament() -> bool:
	if _save_batch_depth > 0:
		return false
	return _start_tournament(true)

func _start_tournament(persist: bool) -> bool:
	if !is_tournament_unlocked():
		return false
	var previous := tournament_state.duplicate(true)
	if !tournament_state.is_empty() and !bool(tournament_state.claimed):
		TOURNAMENT_MODEL.advance(tournament_state, _tournament_now())
		if !bool(tournament_state.finished) or int(TOURNAMENT_MODEL.snapshot(tournament_state, _tournament_now()).reward) > 0:
			return false
	var config: Dictionary = GAME_DESIGN.get_value("tournament")
	tournament_state = TOURNAMENT_MODEL.create(_tournament_now(), Database.interface_language, config, randi(), Leaderboard.tournament_profiles(), OS.is_debug_build())
	if persist and !save_game():
		tournament_state = previous
		return false
	_tournament_log("joined")
	if persist:
		tournament_changed.emit()
	return true

func record_tournament_stars(amount: int) -> void:
	if amount <= 0:
		return
	var now := _tournament_now()
	if tournament_state.is_empty() or bool(tournament_state.claimed) or now >= int(tournament_state.ends_at):
		# Start from cached public profiles and
		# commit the first score in the caller's normal save/batch transaction.
		_start_tournament(false)
	if TOURNAMENT_MODEL.add_score(tournament_state, amount, now):
		_tournament_log("score +%d" % amount)
		tournament_changed.emit()

func add_gameplay_stars(amount: int, persist: bool = true, purpose: String = "stage_bonus") -> int:
	_ensure_profile_statistics()
	var before := get_stars()
	var result := add_stars(amount, false, "gameplay", purpose)
	PROFILE_STATISTICS.add_earned_stars(profile_statistics, maxi(0, result - before))
	record_tournament_stars(maxi(0, result - before))
	if persist:
		save_game()
	return result

func claim_tournament_reward() -> Dictionary:
	if _save_batch_depth > 0 or tournament_state.is_empty():
		return {"ok": false}
	var snapshot := get_tournament_snapshot()
	if snapshot.phase != "finished":
		return {"ok": false}
	var before := soft_currency
	var requested := int(snapshot.reward)
	tournament_state.claimed = true
	soft_currency = clampi(before + requested, 0, MAX_CURRENCY_BALANCE)
	if !save_game():
		soft_currency = before
		tournament_state.claimed = false
		return {"ok": false}
	if soft_currency != before:
		soft_currency_changed.emit(soft_currency)
	_tournament_log("claimed %d coins" % (soft_currency - before))
	_analytics_economy(soft_currency - before, "coins", "tournament", "tournament_reward", false)
	tournament_changed.emit()
	return {"ok": true, "amount": soft_currency - before, "rank": snapshot.rank}

func _tournament_log(action: String) -> void:
	if OS.is_debug_build():
		print("[Tournament] %s id=%s stars=%d" % [action, tournament_state.get("id", ""), int(tournament_state.get("player_stars", 0))])

func _ensure_profile_statistics() -> void:
	if profile_statistics.is_empty():
		profile_statistics = PROFILE_STATISTICS.migrate(single_player, get_stars(), GAME_DESIGN)

func get_profile_statistics() -> Dictionary:
	_ensure_profile_statistics()
	return profile_statistics.duplicate(true)
