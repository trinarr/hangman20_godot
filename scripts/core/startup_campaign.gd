extends RefCounted
## Optional assets shared with the normal load()/ResourceLoader consumers.
const DESIGN = preload("res://scripts/core/game_design_config.gd")
const CHEST_CLOSED := "res://flash_assets/reward_chest_closed.png"
const CHEST_OPEN := "res://flash_assets/reward_chest_open.png"
const COINS := "res://flash_assets/coin_pack_04.png"
const STARS := "res://flash_assets/chest_stars_reward.png"
const ATTEMPTS := "res://flash_assets/extra_attempts_icon.png"
const CAT := "res://assets/tutorial_cat.png"
const PAW := "res://assets/tutorial_cat_paw.png"
const POINTER := "res://assets/tutorial_pointer.png"

var textures: Dictionary = {}
var level := -1
var through_level := -1
var quiz := false
var reward_only := false
var language: String
var warmed := false
var _next_effect := 0
const MOBILE_EFFECTS_PER_DRAW := 3

# One plan per transition. The queues keep the reservations alive for the
# destination. Retry only reissues missing requests, never the navigation.
const TIMEOUT_MS := 15000
var _rewards: Array
var _intro: Array
var _reward_art: RefCounted
var _intro_art: RefCounted
var _deadline: int
var error: Error = OK

func configure(rewards: Array, intro: Array, reward_art: RefCounted, intro_art: RefCounted) -> bool:
	_rewards = rewards
	_intro = intro
	_reward_art = reward_art
	_intro_art = intro_art
	var chest := [CHEST_CLOSED, CHEST_OPEN]
	if rewards.has(CHEST_CLOSED) and reward_art.ready_count(chest) != chest.size():
		return true
	if _content_status() != OK or intro_art.ready_count(intro) != intro.size():
		return true
	# Small payout icons alone do not warrant a loading screen.
	begin()
	return false

func _content_status() -> Error:
	if level < 0 or reward_only:
		return OK
	return Database.get_quiz_load_status() if quiz else Database.get_word_language_load_status()

func begin() -> void:
	error = OK
	_deadline = Time.get_ticks_msec() + TIMEOUT_MS
	_reward_art.prepare(_rewards)
	_intro_art.prepare(_intro)
	if level >= 0:
		ThemeAssetCache.prewarm()
	if _content_status() != OK:
		if quiz:
			Database.prewarm_quiz()
		else:
			Database.load_word_language(language)

func progress(host: Node) -> float:
	if error != OK:
		return -1.0
	var status := _content_status()
	var ready: int = _reward_art.ready_count(_rewards) + _intro_art.ready_count(_intro)
	var total := _rewards.size() + _intro.size()
	if level >= 0:
		total += 1
		ready += int(!ThemeAssetCache.is_prewarm_pending())
		if !reward_only:
			total += 1
			ready += int(status == OK)
	if ready < total:
		if Time.get_ticks_msec() >= _deadline:
			error = ERR_TIMEOUT
		elif status != OK and status != ERR_BUSY:
			error = status
		elif status == OK and _reward_art.pending_count() == 0 and _intro_art.pending_count() == 0 \
				and (level < 0 or !ThemeAssetCache.is_prewarm_pending()):
			error = ERR_CANT_OPEN
		return float(ready) / total if error == OK else -1.0
	if level >= 0 and !warmed:
		for path: String in _rewards:
			textures[path] = ResourceLoader.get_cached_ref(path)
		warm_up(host)
		if !warmed:
			return 0.95
	return 1.0

func select_progress(startup: bool = false, selected_level: int = -1, selected_quiz: bool = false) -> void:
	language = GameState.word_language
	if GameState._save_blocked_by_future_version:
		return
	var saved := GameState.get_resumable_single_player_level_index()
	var next := saved if saved >= 0 else GameState.get_single_player_unlocked_level(language)
	var guided_count := DESIGN.get_int("progression.guided_onboarding.required_start_level")
	if startup:
		# Match FirstWordStartup. Only a mandatory route bypasses Home.
		if next >= guided_count or (saved < 0 and GameState.is_single_player_guided_onboarding_completed()):
			return
		for snapshot: Dictionary in [GameState.active_single_player_session, GameState.pending_single_player_reward]:
			if !snapshot.is_empty() and str(snapshot.get("language", "")) != language:
				return
	level = selected_level if selected_level >= 0 else next
	var pending := GameState.pending_single_player_reward
	var stage := GameState.get_active_single_player_stage_reward()
	if selected_level >= 0:
		pending = {}
		stage = {}
	reward_only = !pending.is_empty() or !stage.is_empty()
	var tutorial := level == 0 and !reward_only and !GameState.is_single_player_guided_onboarding_completed()
	var fresh := tutorial and saved < 0 and GameState.starting_reward_pending
	through_level = guided_count - 1 if fresh else level
	var kind := str(GameState.active_single_player_session.get("kind", ""))
	quiz = !reward_only and (kind == "quiz" or (kind != "word" and DESIGN.is_quiz_level(level)))
	if selected_level >= 0:
		quiz = selected_quiz
	if pending.is_empty() and !stage.is_empty():
		# A standalone star uses Main's ordinary currency icon.
		if stage.currency == GameState.STAGE_REWARD_COINS:
			textures[COINS] = null
		return
	if tutorial:
		for path: String in [CAT, PAW, POINTER]:
			textures[path] = null
	if !tutorial or GameState.starting_reward_pending:
		textures[COINS] = null
		if pending.is_empty() or int(pending.get("stars_amount", 0)) > 0 or pending.get("tutorial_reward", false):
			textures[STARS] = null
		if tutorial or DESIGN.is_quiz_level(level) or DESIGN.is_bonus_level(level) or pending.get("tutorial_reward", false):
			textures[CHEST_CLOSED] = null
			textures[CHEST_OPEN] = null
	if fresh or (!tutorial and !reward_only):
		textures[ATTEMPTS] = null

func enter_level(index: int) -> void:
	if language != Database.current_language or index < level or index > through_level:
		textures.clear()
	elif index > level:
		for path: String in [CAT, PAW, POINTER, CHEST_CLOSED, CHEST_OPEN]:
			textures.erase(path)

func warm_up(host: Node) -> void:
	if level < 0:
		return
	if warmed:
		return
	if _next_effect == 0 and through_level > level:
		# Level two permits every opening theme. Populate the database's own
		# language-scoped indexes without choosing a theme or advancing progress.
		for theme_id: int in GameState.get_unlocked_theme_ids(language):
			var index := Database.get_theme_index_by_id(theme_id)
			if index >= 0:
				Database.get_words_by_index(index)
	var viewport := SubViewport.new()
	viewport.name = "CampaignWarmup"
	viewport.size = Vector2i(64, 64)
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	host.add_child(viewport)
	if _next_effect == 0:
		for texture: Texture2D in textures.values():
			_draw(viewport, texture)
	var effects := ["colored_icon_outline", "combined_icon_shadow", "hint_icon_extrusion_shadow",
		"display_text_outline_shadow", "procedural_button", "button_attention_shine"]
	if textures.has(CHEST_CLOSED):
		effects.append("reward_chest_flash")
	if textures.has(COINS) or reward_only:
		effects.append("stage_reward_track")
	if !reward_only:
		if quiz:
			effects.append("hint_icon_grayscale")
			if _next_effect == 0:
				_draw(viewport, textures[COINS], load("res://scripts/ui/quiz_statistics_fill.gdshader"))
		else:
			effects.append_array(["crossword_edge_fade", "crossword_key_gradient", "crossword_paper",
				"crossword_paper_pattern", "crossword_spent_heart", "hint_icon_grayscale"])
		if !textures.has(CAT) or through_level > level:
			effects.append_array(["theme_new_badge", "theme_unlock_icon_grayscale"])
	# Main already holds these shader resources. Submit actual canvas draws before reveal.
	var source: Texture2D = textures.get(CHEST_CLOSED, textures.get(COINS, textures.get(CAT)))
	if source == null:
		source = load("res://flash_assets/star_currency_icon.png")
	# A cold mobile driver may compile every new pipeline on the render thread.
	# Submit a bounded batch per draw and keep ownership on the loading host.
	var end := effects.size()
	if OS.has_feature("mobile"):
		end = mini(end, _next_effect + MOBILE_EFFECTS_PER_DRAW)
	for i in range(_next_effect, end):
		var shader := load("res://shaders/%s.gdshader" % effects[i]) as Shader
		_draw(viewport, source, shader)
	_next_effect = end
	warmed = end == effects.size()
	RenderingServer.frame_post_draw.connect(viewport.queue_free, CONNECT_ONE_SHOT)

func _draw(viewport: SubViewport, texture: Texture2D, shader: Shader = null) -> void:
	var sample := TextureRect.new()
	sample.texture = texture
	sample.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sample.size = Vector2(viewport.size)
	sample.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if shader != null:
		var material := ShaderMaterial.new()
		material.shader = shader
		sample.material = material
	viewport.add_child(sample)
