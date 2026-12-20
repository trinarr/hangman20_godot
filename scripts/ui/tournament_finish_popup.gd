extends Node
## Home owns this watcher and its mandatory, unclaimed tournament reward modal.
const GROUP: StringName = &"tournament_finish_popup"
const ROW = preload("res://scripts/ui/leaderboard_row.gd")
const PORTRAITS = preload("res://scripts/ui/leaderboard_portraits.gd")
const TOURNAMENT = preload("res://scripts/ui/portrait_tournament.gd")
const COUNTDOWN = preload("res://scripts/ui/tournament_countdown.gd")
var host: Node
var popup: CanvasLayer
var claim_button: Control
var _tournament_id := ""
var _claiming := false
var _prepared_reward: Node

func _ready() -> void:
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.timeout.connect(present_if_needed)
	add_child(timer)
	timer.start()
	GameState.tournament_changed.connect(_refresh)

func _refresh() -> void:
	# A score or claim signal may fire during another screen's construction.
	present_if_needed.call_deferred()

func present_if_needed() -> bool:
	if !is_inside_tree() or is_queued_for_deletion() or !is_instance_valid(host):
		return false
	if is_instance_valid(popup):
		return true
	var startup: Node = host.get_node_or_null("StartupPreparation")
	if startup != null and bool(startup.get("entrance_pending")):
		return false
	if host.content != get_parent() or is_instance_valid(host._home_transition) or !GameState.has_accepted_legal_documents():
		return false
	if !get_tree().get_nodes_in_group(host.PORTRAIT_MODAL_POPUP_GROUP).is_empty():
		return false
	var snapshot := GameState.get_tournament_snapshot()
	if str(snapshot.phase) != "finished" or int(snapshot.reward) <= 0:
		return false
	_tournament_id = str(GameState.tournament_state.id)
	_build(snapshot)
	return true

func _build(snapshot: Dictionary) -> void:
	var results_rect := Rect2(48, 405, 384, 200)
	var action_gap := 25.0
	var button_rect: Rect2 = host._portrait_popup_button_rect(Rect2(90, 0, 300, 56))
	var button_bottom: float = results_rect.end.y + action_gap + button_rect.size.y
	var rect := Rect2(28, 145, 424, button_bottom + host.PORTRAIT_POPUP_BOTTOM_BUTTON_GAP - 145.0)
	var previous: Control = host._portrait_popup_begin("TournamentFinishPopup", str(GROUP), 140,
		Callable(), rect.position.y, rect.end.y, false, Callable(), false)
	var stage: Control = host.content
	popup = stage.get_parent().get_parent() as CanvasLayer
	stage.z_index = 10
	var title := tr("TOURNAMENT_END_TITLE")
	var title_size := 30
	var style: Dictionary = host._portrait_popup_style()
	while title_size > 16:
		var resolved_size := int(round(round(title_size * float(style.title_scale)) * float(style.heading_scale)))
		if host.UI_DISPLAY_FONT.get_string_size(title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, resolved_size).x <= rect.size.x - 32.0:
			break
		title_size -= 1
	host._portrait_popup_shell(rect, title, Callable(), title_size,
		host.PORTRAIT_BLUE, host.PORTRAIT_DARK_BLUE, host.PORTRAIT_ORANGE, "", false)
	var panel_rect: Rect2 = host.PORTRAIT_REFILL_STATUS_RECT
	var panel: Control = host._stage_panel(panel_rect, host.PORTRAIT_UI_PALETTE.THEME_CARD,
		host.PORTRAIT_REFILL_STATUS_CORNER_RADIUS)
	panel.name = "TournamentFinishDescriptionPanel"
	panel.z_index = 8
	var timer_size: Vector2 = COUNTDOWN.PILL_SIZE
	var timer_rect := Rect2(Vector2(panel_rect.get_center().x, panel_rect.position.y) - timer_size * 0.5, timer_size)
	var timer_holder: Control = host._stage_holder(timer_rect, Control.MOUSE_FILTER_IGNORE)
	timer_holder.z_index = 14
	var timer_pill: Control = COUNTDOWN.new()
	timer_pill.name = "TournamentFinishTimerPlate"
	timer_holder.add_child(timer_pill)
	timer_pill.set_remaining(0)
	var gift := int(snapshot.rank) == 1
	var reward_texture: Texture2D = TOURNAMENT.GIFT if gift else TOURNAMENT.COIN_PACK
	var reward_size := Vector2.ONE * (115.2 * 0.95 if gift else 108.0 * 0.97)
	var reward_bounds := Rect2(Vector2(139, panel_rect.get_center().y) - reward_size * 0.5, reward_size)
	var reward_rect: Rect2 = host._fit_stage_rect_keep_aspect(reward_bounds, reward_texture.get_size())
	# Raise the reward-chain counter slightly into the coin art, then center the
	# complete art/counter composition rather than the coin texture alone.
	var amount_height := 40.0
	var amount_overlap: float = 26.0 * reward_rect.size.y / host.PORTRAIT_FINAL_REWARD_COIN_SIZE.y + 12.0
	if !gift:
		var block_height := reward_rect.size.y - amount_overlap + amount_height
		reward_rect.position.y = panel_rect.get_center().y - block_height * 0.5
	host._stage_refill_status_glow(panel, panel_rect, reward_rect, &"TournamentFinishRewardGlow")
	var reward: Control = host._stage_texture(reward_rect, reward_texture)
	if gift:
		# Draw with the flight shader now so its first use does not stall the claim.
		var face: ShaderMaterial = host.REWARD_PRIZE_COMPONENT.chest_material()
		reward.material = face
		var materials: Array[ShaderMaterial] = [face]
		host.UI_MATERIALS.OUTLINE.bind_stage_width(reward, host.UI_MATERIALS.OUTLINE.POPUP_UNITS, materials)
	else:
		host.UI_MATERIALS.OUTLINE.apply(reward, reward_texture, host.UI_MATERIALS.OUTLINE.POPUP_UNITS)
	reward.name = "TournamentFinishReward"
	reward.z_index = 11
	if !gift:
		var amount: Label = host._stage_label(
			Rect2(67, reward_rect.end.y - amount_overlap, 144, amount_height), "x%d" % int(snapshot.reward), 32,
			Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, host.UI_FONTS.heavy_display_font()
		)
		amount.name = "TournamentFinishAmount"
		amount.autowrap_mode = TextServer.AUTOWRAP_OFF
		amount.clip_text = false
		host.BUTTON_TEXT_STYLE_SCRIPT.apply_display(amount)
		amount.z_index = 11
	var description: Label = host._stage_popup_body_label(Rect2(211, 247, 207, 126), tr("TOURNAMENT_FINISH_PROMPT"))
	description.name = "TournamentFinishDescription"
	description.clip_text = false
	description.z_index = 11
	var portraits := PORTRAITS.new()
	stage.add_child(portraits)
	for index in range(3):
		var entry: Dictionary = snapshot.rows[index].duplicate(true)
		var mine := bool(entry.mine)
		if mine:
			entry.merge(GameState.get_player_profile(), true)
		var holder: Control = host._stage_holder(Rect2(results_rect.position + Vector2(0, index * 68), Vector2(results_rect.size.x, 64)), Control.MOUSE_FILTER_IGNORE)
		holder.name = "TournamentFinishPlayerResult" if mine else "TournamentFinishPlace%d" % (index + 1)
		holder.set_meta("rank", index + 1)
		holder.z_index = 11
		var row := Control.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.scale = Vector2.ONE * (384.0 / ROW.CARD_WIDTH)
		holder.add_child(row)
		ROW.populate(row, entry, mine, portraits, Callable(host, "_grouped_counter_text"), Vector2.ZERO)
	claim_button = host._stage_portrait_popup_main_button(Rect2(90, host._portrait_popup_bottom_button_y(rect.end.y, 56.0), 300, 56), _claim,
		tr("TOURNAMENT_CLAIM_REWARD"), 18, false, 0.32, false, false, false, host.LONG_BUTTON_COLOR_ORANGE)
	claim_button.name = "TournamentFinishClaim"
	claim_button.z_index = 16
	claim_button.set("drop_shadow_enabled", true)
	if stage.open_bounce_complete:
		claim_button.set("attention_bounce_enabled", true)
	else:
		stage.open_bounce_finished.connect(claim_button.set.bind("attention_bounce_enabled", true), CONNECT_ONE_SHOT)
	host.content = previous
	_prepare_reward(popup)

func _prepare_reward(target: CanvasLayer) -> void:
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	if !is_inside_tree():
		return
	await get_tree().process_frame
	if !is_inside_tree() or _claiming or !is_instance_valid(target) or popup != target:
		return
	_prepared_reward = host.TOURNAMENT_REWARD_COMPONENT.new()
	_prepared_reward.prepare_actions()

func _claim() -> void:
	if _claiming or !is_instance_valid(popup) or str(GameState.tournament_state.get("id", "")) != _tournament_id:
		return
	_claiming = true
	var award := GameState.claim_tournament_reward()
	if !bool(award.get("ok", false)):
		_claiming = false
		host._show_portrait_status_toast(tr("TOURNAMENT_SAVE_ERROR"))
		return
	# The existing reward screen only presents this durable payment.
	var reward_art: Control = popup.find_child("TournamentFinishReward", true, false)
	award["source_rect"] = reward_art.get_global_rect()
	if is_instance_valid(host._portrait_ad_toast):
		host._portrait_ad_toast.hide_message()
	if DisplayServer.get_name() != "headless":
		# Capture the departing page without the art that is about to fly, its
		# amount, or the old HUD. Redraw before reading back the viewport texture.
		reward_art.hide()
		var amount: Label = popup.find_child("TournamentFinishAmount", true, false)
		if amount != null:
			amount.hide()
		if is_instance_valid(host._portrait_top_bar_content):
			host._portrait_top_bar_content.hide()
		RenderingServer.force_draw(false)
		award["previous_frame"] = host._capture_tabbed_page_texture()
	var prepared := _prepared_reward
	_prepared_reward = null
	_remove_popup()
	host._show_tournament_reward(award, prepared)

func _remove_popup() -> void:
	if is_instance_valid(_prepared_reward):
		_prepared_reward.free()
		_prepared_reward = null
	if is_instance_valid(popup) and popup.get_parent() != null:
		popup.hide()
		popup.remove_from_group(GROUP)
		popup.remove_from_group(host.PORTRAIT_MODAL_POPUP_GROUP)
		popup.queue_free()
	popup = null

func _exit_tree() -> void:
	if GameState.tournament_changed.is_connected(_refresh):
		GameState.tournament_changed.disconnect(_refresh)
	_remove_popup()
