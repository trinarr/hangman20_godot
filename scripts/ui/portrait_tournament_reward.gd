extends "res://scripts/ui/portrait_stage_reward.gd"
## Presents an already persisted tournament award using campaign reward visuals.
var _host: Node
var _gift := false
var _amount := 0
var _balance_before := 0
var _collection_started := false
var _coin_count_tween: Tween
var _previous_frame: TextureRect
var _gift_payouts: Array[Control] = []

var _prepared_actions: Control

func prepare_actions() -> void:
	# Keep the disabled button off-tree until the award has been saved.
	_prepared_actions = _build_reward_actions(false, self)

func attach_to(parent: Control) -> void:
	if _prepared_actions != null:
		_prepared_actions.reparent(parent, false)
		_prepared_actions = null
	parent.add_child(self)

func stop() -> void:
	super.stop()
	if is_instance_valid(_previous_frame):
		_previous_frame.queue_free()
	if is_instance_valid(_host) and _host.is_inside_tree():
		_host._set_stage_reward_animated_balance(float(GameState.get_soft_currency()), GameState.STAGE_REWARD_COINS)

func present(host: Node, parent: Control, award: Dictionary) -> void:
	_host = host
	_gift = int(award.rank) == 1
	_amount = int(award.amount)
	_balance_before = GameState.get_soft_currency() - _amount
	content = parent
	_build_header(int(award.rank))
	_host._stage_coin_and_star_counters(Callable(), _host.PORTRAIT_GAME_CURRENCY_COUNTER_RECT, false, false)
	_host._set_stage_reward_animated_balance(float(_balance_before), GameState.STAGE_REWARD_COINS)
	var prize_size: Vector2 = host.PORTRAIT_LEVEL_COMPLETION_CHEST_SIZE if _gift else PORTRAIT_FINAL_REWARD_COIN_SIZE
	var rect := centered_prize_rect(get_viewport_rect().size, prize_size)
	var source_rect := rect
	if award.has("source_rect"):
		var viewport_size := get_viewport_rect().size
		var fit_scale: float = PORTRAIT_STAGE_LAYOUT.fit_scale(viewport_size)
		var source_global: Rect2 = award.source_rect
		source_rect = Rect2((source_global.position - Vector2(PORTRAIT_STAGE_LAYOUT.horizontal_offset(viewport_size), 0)) / fit_scale,
			source_global.size / fit_scale)
		source_rect.position.y -= PORTRAIT_STAGE_LAYOUT.safe_top_stage(viewport_size)
	base_amount = _amount
	if _gift:
		prize = stage_reward_chest(source_rect, host._reward_chest_closed_texture(), host._reward_chest_open_texture())
	else:
		_build_reward_prize(source_rect)
	prize.name = "TournamentGift" if _gift else "TournamentCoins"
	FADE.set_opacity(prize, 1.0)
	claim_peak.connect(_collect_coins)
	_crossfade_previous_frame(parent, award.get("previous_frame") as Texture2D)
	var flight := _tween(prize)
	flight.tween_property(prize, "stage_rect", rect, PORTRAIT_FINAL_REWARD_REPLACE_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	# The owned flight cancels pending work on exit and orders it before reveal.
	if _gift:
		flight.parallel().tween_callback(_prepare_gift.bind(rect)).set_delay(PORTRAIT_FINAL_REWARD_REPLACE_DURATION * 0.25)
	if action == null:
		flight.parallel().tween_callback(_build_reward_actions.bind(false, parent)).set_delay(PORTRAIT_FINAL_REWARD_REPLACE_DURATION * 0.75)
	flight.finished.connect(_finish_flight, CONNECT_ONE_SHOT)

func _prepare_gift(rect: Rect2) -> void:
	_gift_payouts = stage_chest_payout(rect.get_center() - Vector2(0.0, 24.0), _amount, 0)
	prize_amount = _gift_payouts[0].find_child("PayoutAmount", true, false) as Label

func _build_header(rank: int) -> void:
	var block_rect: Rect2 = _host.PORTRAIT_SINGLE_REWARD_TITLE_BLOCK_TOP_RECT
	_host._stage_horizontal_fill(0.0, block_rect.end.y, PORTRAIT_BLUE)
	var color: Color = PORTRAIT_UI_PALETTE.TOURNAMENT_PLACE_COLORS[clampi(rank, 1, 3) - 1]
	var subtitle: Label = _stage_label(Rect2(0, block_rect.position.y + _host.PORTRAIT_SINGLE_REWARD_SUBTITLE_TOP,
		480, _host.PORTRAIT_SINGLE_REWARD_SUBTITLE_HEIGHT), tr("TOURNAMENT_TITLE").to_upper(),
		_host.PORTRAIT_SINGLE_REWARD_SUBTITLE_FONT_SIZE, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, UI_FONTS.keyboard_font())
	subtitle.name = "TournamentRewardSubtitle"
	BUTTON_TEXT_STYLE_SCRIPT.apply_regular_display(subtitle)
	FADE.wrap(subtitle)
	var title: Label = _stage_label(Rect2(0, block_rect.position.y + 40, 480, _host.PORTRAIT_SINGLE_REWARD_TITLE_HEIGHT),
		tr("TOURNAMENT_PLACE_%d" % rank).to_upper(), _host.PORTRAIT_SINGLE_REWARD_TITLE_FONT_SIZE, color,
		HORIZONTAL_ALIGNMENT_CENTER, UI_DISPLAY_FONT)
	title.name = "TournamentRewardTitle"
	style_reward_heading(title, color)
	FADE.wrap(title)
	for label: Label in [subtitle, title]:
		FADE.set_opacity(label, 0.0)
		var reveal := _tween(label)
		reveal.tween_property(FADE.wrap(label), "opacity", 1.0, PORTRAIT_FINAL_REWARD_BACKGROUND_FADE_DURATION)
		reveal.tween_callback(HEADING_SNAPSHOT.capture.bind(label))

func _crossfade_previous_frame(parent: Control, frame_texture: Texture2D) -> void:
	if frame_texture == null:
		return
	_previous_frame = TextureRect.new()
	_previous_frame.name = "TournamentRewardPreviousFrame"
	_previous_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_previous_frame.texture = frame_texture
	_previous_frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_previous_frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_previous_frame.z_index = 18
	parent.add_child(_previous_frame)
	_previous_frame.size = get_viewport_rect().size
	var fade := _tween(_previous_frame)
	# Finish replacing the popup before the prize reaches the center.
	fade.tween_property(FADE.branch(_previous_frame), "opacity", 0.0,
		minf(PORTRAIT_FINAL_REWARD_ICON_CROSSFADE_DURATION, PORTRAIT_FINAL_REWARD_REPLACE_DURATION))
	fade.finished.connect(_previous_frame.queue_free, CONNECT_ONE_SHOT)

func _collect_coins(source: Control) -> void:
	if _stopped or _collection_started:
		return
	_collection_started = true
	if _amount <= 0:
		return
	_host._play_single_player_reward_coin_collection(source)
	_coin_count_tween = _tween(self)
	_coin_count_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_coin_count_tween.tween_method(Callable(_host, "_set_stage_reward_animated_balance").bind(GameState.STAGE_REWARD_COINS),
		float(_balance_before), float(_balance_before + _amount), _host._single_player_reward_collection_duration()).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _reveal_final_reward_actions(
	button: Control,
	collect_button: Control = null,
	on_collect_reveal: Callable = Callable()
) -> void:
	if _coin_count_tween != null and _coin_count_tween.is_running():
		await _coin_count_tween.finished
	if !_stopped and is_inside_tree() and is_instance_valid(button):
		super._reveal_final_reward_actions(button, collect_button, on_collect_reveal)

func _finish_flight() -> void:
	if _stopped or !is_inside_tree():
		return
	if _gift:
		await play_chest_burst(prize, _gift_payouts)
		if _stopped or !is_inside_tree() or !is_instance_valid(_gift_payouts[0]):
			return
		_on_claim_peak(_gift_payouts[0])
		_reveal_final_reward_actions(action, collect)
	else:
		_reveal_stage_reward(prize, prize_glow, prize_amount, action, collect)
