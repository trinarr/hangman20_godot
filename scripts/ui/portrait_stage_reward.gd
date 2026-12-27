extends "res://scripts/ui/portrait_reward_prize.gd"
## Large currency rewards for a completed stage. Receives amounts and frame controls.
## Emits claim-peak and action intents; never grants or persists any reward.

const SCREEN_COVER_TRANSITION = preload("res://scripts/ui/screen_cover_transition.gd")

signal presentation_visible
signal claim_peak(source: Control)
signal double_requested
signal continue_requested

var on_collect_reveal: Callable

var prize: Control
var prize_glow: Control
var prize_amount: Label
var _additional_star_prize: Control
var _additional_star_glow: TextureRect
var _additional_star_amount: Label
var action: Control
var collect: Control
var _claim_emitted: bool = false
var _transition_started: bool = false
var _cover: Node
var multiplier_meter: Control
var _meter_enabled: bool = false
var _offer_double := false
var base_amount: int = 0
var reward_currency: String = "coins"
const STAR_TEXTURE: Texture2D = preload("res://flash_assets/star_currency_icon.png")
var coin_content_builder: Callable
var collect_rect_builder: Callable
var button_gap_stage: float = -1.0

func _portrait_final_reward_center_rect(size: Vector2) -> Rect2:
	# Keep the coin pack clear of the multiplier meter at the reference aspect.
	return centered_prize_rect(get_viewport_rect().size, size, -45.0 if _meter_enabled else 0.0)

func selected_multiplier() -> float:
	return multiplier_meter.selected_multiplier() if is_instance_valid(multiplier_meter) else 2.0

func reward_source(currency: String) -> Control:
	if currency == reward_currency:
		return prize
	return _additional_star_prize if currency == GameState.STAGE_REWARD_STARS else null

func _sync_final_reward_double_button_content(button: Control) -> void:
	super._sync_final_reward_double_button_content(button)
	if _meter_enabled:
		var captions := PackedStringArray()
		for multiplier in PORTRAIT_GAME_DESIGN.get_array("economy.rewards.stage_ad_multipliers"):
			captions.append(_reward_coin_caption(roundi(base_amount * float(multiplier))))
		button.reserve_centered_suffix(captions)
	_set_reward_coin_amount(button, roundi(base_amount * selected_multiplier()))

func stop() -> void:
	super.stop()
	if is_instance_valid(_cover):
		_cover.cancel()
	if is_instance_valid(multiplier_meter):
		multiplier_meter.running = false
	for reward: Control in [prize, _additional_star_prize]:
		PORTRAIT_REWARD_SPARKLES._stop_reward_coin_sparkles(reward, PORTRAIT_FINAL_REWARD_SPARKLE_BASE_SCALE)
	if is_instance_valid(action):
		action.set("attention_bounce_enabled", false)
		action.set("button_disabled", true)
		action.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_instance_valid(collect):
		collect.set("button_disabled", true)
		collect.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _request_double() -> void:
	if !_stopped:
		double_requested.emit()

func _request_continue() -> void:
	if !_stopped:
		continue_requested.emit()

func _on_claim_peak(source: Control) -> void:
	if _stopped or _claim_emitted or !is_inside_tree():
		return
	_claim_emitted = true
	claim_peak.emit(source)

func _primary_prize_rect() -> Rect2:
	if !is_instance_valid(_additional_star_prize):
		return _portrait_final_reward_center_rect(PORTRAIT_FINAL_REWARD_COIN_SIZE * prize_scale)
	var rect := _portrait_final_reward_center_rect(CHEST_PAYOUT_ICON_SIZE * prize_scale)
	rect.position.x -= CHEST_PAYOUT_HORIZONTAL_OFFSET
	if _meter_enabled:
		# Leave space for both amounts above the meter.
		rect.position.y -= 24.0
	return rect

func _stage_large_reward_transition(rect: Rect2, texture: Texture2D, reward_name: String) -> Control:
	var holder := _stage_main_reward_resource_transition(rect, texture)
	holder.name = reward_name
	_set_main_reward_icon_shadow_alpha(holder, 0.0)
	FADE.set_opacity(holder, 0.0)
	return holder

func _stage_large_reward_amount(rect: Rect2, amount: int, font_size: float, label_name: String) -> Label:
	var label := _stage_label(
		rect, _single_player_reward_chain_count_text(amount),
		roundi(font_size * prize_scale), Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, UI_DISPLAY_FONT
	)
	label.name = label_name
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = false
	BUTTON_TEXT_STYLE_SCRIPT.apply_display(label)
	label.modulate.a = 0.0
	label.z_index = 21
	FADE.wrap(label)
	return label

func build(parent: Control, reward_amount: int, source_rect: Rect2, ads_enabled: bool, level_number: int = 1, currency: String = "coins", additional_stars: int = 0, defer_actions: bool = false) -> void:
	if prize != null or _stopped:
		return
	content = parent
	base_amount = reward_amount
	reward_currency = currency
	ads_enabled = ads_enabled and reward_currency == "coins"
	_meter_enabled = ads_enabled and level_number >= PORTRAIT_GAME_DESIGN.get_int("economy.rewards.stage_ad_multipliers_from_level")
	_build_reward_prize(source_rect, additional_stars)
	_offer_double = ads_enabled
	if !defer_actions:
		prepare_actions()

func prepare_actions() -> void:
	if !_stopped and is_instance_valid(content) and !is_instance_valid(action):
		_build_reward_actions(_offer_double, content)

func _build_reward_prize(source_rect: Rect2, additional_stars: int = 0) -> void:
	if additional_stars > 0:
		var star_source := source_rect
		star_source.position.x += CHEST_PAYOUT_HORIZONTAL_OFFSET
		_additional_star_prize = _stage_large_reward_transition(star_source, reward_art.consume(CHEST_STARS_PATH), "StageStarLargeReward")
		source_rect.position.x -= CHEST_PAYOUT_HORIZONTAL_OFFSET
	var target_coin_rect := _primary_prize_rect()
	var reward_glow_size: Vector2 = CHEST_PAYOUT_GLOW_SIZE if additional_stars > 0 else PORTRAIT_FINAL_REWARD_GLOW_SIZE * 1.30
	var target_glow_rect: Rect2 = Rect2(
		target_coin_rect.get_center() - reward_glow_size * 0.5,
		reward_glow_size
	)
	var glow := _stage_final_reward_glow(target_glow_rect)
	FADE.set_opacity(glow, 0.0)
	var transition_pack := _stage_large_reward_transition(
		source_rect, STAR_TEXTURE if reward_currency == "stars" else reward_art.consume(COIN_PACK_PATH), "StageCoinLargeReward"
	)
	var amount_rect := prize_amount_rect(target_coin_rect)
	var amount_font_size := PORTRAIT_FINAL_REWARD_AMOUNT_FONT_SIZE
	if additional_stars > 0:
		amount_rect = payout_amount_rect(target_coin_rect)
		amount_font_size = CHEST_PAYOUT_AMOUNT_FONT_SIZE
		var star_offset := Vector2(2.0 * CHEST_PAYOUT_HORIZONTAL_OFFSET, 0.0)
		_additional_star_glow = _stage_final_reward_glow(Rect2(target_glow_rect.position + star_offset, target_glow_rect.size))
		FADE.set_opacity(_additional_star_glow, 0.0)
		_additional_star_amount = _stage_large_reward_amount(
			Rect2(amount_rect.position + star_offset, amount_rect.size), additional_stars, amount_font_size, "StageStarLargeRewardAmount"
		)
	var amount_label := _stage_large_reward_amount(amount_rect, base_amount, amount_font_size, "StageCoinLargeRewardAmount")
	amount_label.visible = !_meter_enabled or additional_stars > 0

	prize = transition_pack
	prize_glow = glow
	prize_amount = amount_label

func _build_reward_actions(ads_enabled: bool, parent: Node) -> Control:
	var reward_content: Control = content
	var bottom_group := Control.new()
	bottom_group.name = "PortraitBottomAttached"
	bottom_group.set_meta("portrait_bottom_attached", true)
	bottom_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	bottom_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bottom_group)
	content = bottom_group
	var action_rect: Rect2 = _portrait_primary_bottom_button_rect(PORTRAIT_FINAL_REWARD_DOUBLE_BUTTON_RECT)
	var action_button: Control
	var collect_holder: Control = null
	if ads_enabled:
		var collect_rect := coin_reward_collect_rect(PORTRAIT_FINAL_REWARD_COLLECT_RECT.position.y, collect_rect_builder)
		var action_group_shift: float = 0.0
		if button_gap_stage >= 0.0:
			action_group_shift = collect_rect.position.y - action_rect.end.y - button_gap_stage
			action_rect.position.y += action_group_shift
		action_button = stage_reward_action(bottom_group, action_rect, _request_double, "StageCoinRewardDoubleButton", true)
		if _meter_enabled:
			var meter_rect: Rect2 = _portrait_primary_bottom_button_rect(PORTRAIT_FINAL_REWARD_DOUBLE_BUTTON_RECT)
			meter_rect.position.x = 42.0
			meter_rect.position.y -= 121.0
			meter_rect.position.y += action_group_shift
			meter_rect.size = Vector2((PORTRAIT_STAGE_SIZE.x - 40.0) * 0.9, 94.6)
			var meter_holder: Control = _stage_holder(meter_rect, Control.MOUSE_FILTER_IGNORE)
			meter_holder.name = "StageRewardMultiplierHolder"
			meter_holder.z_index = 120
			multiplier_meter = preload("res://scripts/ui/stage_reward_multiplier.gd").new()
			multiplier_meter.name = "StageRewardMultiplier"
			meter_holder.add_child(multiplier_meter)
			multiplier_meter.size = meter_rect.size
			multiplier_meter.build(action_button)
			multiplier_meter.selection_changed.connect(_update_ad_amount)
			FADE.branch(meter_holder)
			FADE.set_opacity(meter_holder, 0.0)
		_configure_final_reward_double_button(action_button)
		collect_holder = _stage_coin_reward_collect_button(collect_rect, _request_continue,
			base_amount, "StageCoinRewardCollect", coin_content_builder)
	else:
		action_button = stage_reward_action(bottom_group, action_rect, _request_continue, "StageCoinRewardContinueButton", false)
	content = reward_content
	action = action_button
	collect = collect_holder
	return bottom_group

var UI_DISPLAY_FONT: Font = UI_FONTS.display_font()

const PORTRAIT_GAME_ACTION_Y_SCALE: float = 0.95

const PORTRAIT_SINGLE_REWARD_TITLE_BLOCK_COLOR := PORTRAIT_UI_PALETTE.REWARD_HEADER

const PORTRAIT_FINAL_REWARD_GLOW_SIZE := Vector2(316.0, 316.0)

const PORTRAIT_FINAL_REWARD_DOUBLE_BUTTON_RECT := Rect2(
	90.0,
	606.0 * PORTRAIT_GAME_ACTION_Y_SCALE,
	300.0,
	64.0
)

const PORTRAIT_FINAL_REWARD_COLLECT_RECT := Rect2(
	90.0,
	690.0 * PORTRAIT_GAME_ACTION_Y_SCALE,
	300.0,
	45.0
)

var PORTRAIT_FINAL_REWARD_CHAIN_HOLD_DURATION: float = PORTRAIT_GAME_DESIGN.get_float(
	"timings.animations.final_reward.chain_hold_seconds"
)

var PORTRAIT_FINAL_REWARD_ICON_CROSSFADE_DURATION: float = PORTRAIT_GAME_DESIGN.get_float(
	"timings.animations.final_reward.icon_crossfade_seconds"
)

var PORTRAIT_FINAL_REWARD_REPLACE_DURATION: float = PORTRAIT_GAME_DESIGN.get_float(
	"timings.animations.final_reward.replace_seconds"
)

var PORTRAIT_FINAL_REWARD_BACKGROUND_FADE_DURATION: float = PORTRAIT_GAME_DESIGN.get_float(
	"timings.animations.final_reward.background_fade_seconds"
)

const PORTRAIT_BLUE := PORTRAIT_UI_PALETTE.UI_BLUE

## One-stage levels reuse the same prize and claim sequence without a chain.
func begin_direct(title_panel: Panel) -> void:
	if _stopped or _transition_started or !is_instance_valid(prize) or !prize.is_inside_tree():
		return
	_transition_started = true
	if is_instance_valid(title_panel):
		_set_panel_fill_color(PORTRAIT_BLUE, title_panel)
	var target_rect := _primary_prize_rect()
	if is_instance_valid(_additional_star_prize):
		var star_target := target_rect
		star_target.position.x += 2.0 * CHEST_PAYOUT_HORIZONTAL_OFFSET
		play_prize_flight(_additional_star_prize, star_target, PORTRAIT_FINAL_REWARD_REPLACE_DURATION)
	await play_prize_flight(prize, target_rect, PORTRAIT_FINAL_REWARD_REPLACE_DURATION).finished
	if _stopped or !is_inside_tree() or !is_instance_valid(prize) or !prize.is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
	else:
		await RenderingServer.frame_post_draw
	if _stopped or !is_inside_tree() or !is_instance_valid(prize) or !prize.is_inside_tree():
		return
	presentation_visible.emit()
	_reveal_stage_reward(prize, prize_glow, prize_amount, action, collect)

func begin_transition(
	chain_holder: Control,
	hero_texture: TextureRect,
	source_coin: Control,
	source_count: Label,
	transition_pack: Control,
	background_overlay: Control,
	title_panel: Panel,
	glow: Control,
	amount_label: Label,
	double_button: Control,
	collect_holder: Control
) -> void:
	if _stopped or _transition_started:
		return
	_transition_started = true
	if transition_pack == null or !is_instance_valid(transition_pack) or !transition_pack.is_inside_tree():
		return
	var hold_tween := _tween(transition_pack)
	hold_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	hold_tween.tween_interval(PORTRAIT_FINAL_REWARD_CHAIN_HOLD_DURATION)
	hold_tween.finished.connect(Callable(self, "_replace_stage_reward").bind(chain_holder, hero_texture, source_coin, source_count, transition_pack, background_overlay, title_panel, glow, amount_label, double_button, collect_holder), CONNECT_ONE_SHOT)

func _replace_stage_reward(
	chain_holder: Control,
	hero_texture: TextureRect,
	source_coin: Control,
	source_count: Label,
	transition_pack: Control,
	background_overlay: Control,
	title_panel: Panel,
	glow: Control,
	amount_label: Label,
	double_button: Control,
	collect_holder: Control
) -> void:
	if _stopped or !is_inside_tree():
		return
	if (
		chain_holder == null
		or !is_instance_valid(chain_holder)
		or !chain_holder.is_inside_tree()
		or source_coin == null
		or !is_instance_valid(source_coin)
		or !source_coin.is_inside_tree()
	):
		return

	if is_instance_valid(background_overlay):
		_cover = SCREEN_COVER_TRANSITION.new()
		background_overlay.add_child(_cover)
		var sources: Array[Control] = [chain_holder]
		if is_instance_valid(hero_texture):
			sources.append(hero_texture)
		_cover.prepare_live(background_overlay, sources)
	var target_coin_rect: Rect2 = _primary_prize_rect()
	var replace_tween := _tween(transition_pack)
	replace_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	var move_pack := replace_tween.tween_property(
		transition_pack,
		"stage_rect",
		target_coin_rect,
		# Keep the prize moving until the background covers the live chain.
		maxf(PORTRAIT_FINAL_REWARD_REPLACE_DURATION, PORTRAIT_FINAL_REWARD_BACKGROUND_FADE_DURATION)
	)
	move_pack.set_trans(Tween.TRANS_LINEAR)
	# Keep the live chain under the incoming background; crossfade only the icon
	# that becomes the flying prize, so it does not remain duplicated in its tile.
	replace_tween.parallel().tween_property(FADE.branch(source_coin), "opacity", 0.0,
		PORTRAIT_FINAL_REWARD_ICON_CROSSFADE_DURATION)
	replace_tween.parallel().tween_property(
		FADE.branch(transition_pack),
		"opacity",
		1.0,
		PORTRAIT_FINAL_REWARD_ICON_CROSSFADE_DURATION
	)
	if is_instance_valid(title_panel):
		var title_tween := _tween(title_panel)
		title_tween.tween_method(
			Callable(self, "_set_panel_fill_color").bind(title_panel),
			PORTRAIT_SINGLE_REWARD_TITLE_BLOCK_COLOR, PORTRAIT_BLUE,
			PORTRAIT_FINAL_REWARD_BACKGROUND_FADE_DURATION)
	var backdrop_tween: Tween = null
	if is_instance_valid(_cover):
		backdrop_tween = _cover.reveal(PORTRAIT_FINAL_REWARD_BACKGROUND_FADE_DURATION)
	await replace_tween.finished
	# Either duration may be longer. Never await a signal that already fired.
	if backdrop_tween != null and backdrop_tween.is_valid() and backdrop_tween.is_running():
		await backdrop_tween.finished
	if _stopped or !is_inside_tree() or (is_instance_valid(_cover) and !_cover.complete):
		return
	_hide_replaced_reward_visuals(chain_holder, hero_texture)
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
	else:
		await RenderingServer.frame_post_draw
	if _stopped or !is_inside_tree() or !is_instance_valid(transition_pack) or !transition_pack.is_inside_tree():
		return
	presentation_visible.emit()
	_reveal_stage_reward(transition_pack, glow, amount_label, double_button, collect_holder)

func _hide_replaced_reward_visuals(chain_holder: Control, hero_texture: TextureRect) -> void:
	if _stopped or !is_inside_tree():
		return
	# Full background coverage has replaced the live source; stop its draw calls.
	if is_instance_valid(chain_holder):
		chain_holder.hide()
	if is_instance_valid(hero_texture):
		hero_texture.hide()

func _reveal_stage_reward(transition_pack: Control, glow: Control, amount_label: Label, double_button: Control, collect_holder: Control) -> void:
	if _stopped or !is_inside_tree():
		return

	if is_instance_valid(_additional_star_prize):
		reveal_prize_details(_additional_star_glow, _additional_star_amount)
		_create_final_reward_pack_bounce(_additional_star_prize)
	reveal_prize_details(glow, amount_label)
	var peak_callback := Callable(self, "_on_claim_peak").bind(transition_pack)
	await _play_final_reward_pack_bounce(transition_pack, peak_callback)
	if _stopped or !is_inside_tree():
		return
	for reward: Control in [transition_pack, _additional_star_prize]:
		if !is_instance_valid(reward):
			continue
		var shadow_fade := _fade_main_reward_icon_shadow_in(reward)
		if shadow_fade == null:
			_play_reward_coin_sparkles(reward)
		else:
			shadow_fade.finished.connect(_play_reward_coin_sparkles.bind(reward), CONNECT_ONE_SHOT)
	_reveal_final_reward_actions(double_button, collect_holder, on_collect_reveal)
	if is_instance_valid(multiplier_meter):
		multiplier_meter.running = true
		var meter_reveal := _tween(multiplier_meter)
		meter_reveal.tween_property(FADE.branch(multiplier_meter.get_parent()), "opacity", 1.0, PORTRAIT_FINAL_REWARD_ACTION_REVEAL_DURATION)

func _update_ad_amount() -> void:
	if is_instance_valid(action):
		# Icons, fonts and shadows are configured once when the offer is built.
		_set_reward_coin_amount(action, roundi(base_amount * selected_multiplier()))
