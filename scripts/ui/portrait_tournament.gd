extends Control
signal profile_requested
const PAGE_TRANSFER = preload("res://scripts/ui/tabbed_page_transfer.gd")
## Read-only standings for the tournament created by gameplay or its introduction.
const ROW = preload("res://scripts/ui/leaderboard_row.gd")
const PORTRAITS = preload("res://scripts/ui/leaderboard_portraits.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const TEXT_STYLE = preload("res://scripts/ui/button_text_style.gd")
const COIN_PACK_PATH := "res://flash_assets/coin_pack_04.png"
const GIFT_PATH := "res://flash_assets/reward_chest_closed.png"
const COUNTDOWN = preload("res://scripts/ui/tournament_countdown.gd")
const ICON_SHADOW = preload("res://scripts/ui/portrait_icon_extrusion.gd")
const LIST_TOP_GAP := 24.0
const PLAY_SIZE := Vector2(318, 56)
const PAGE_BOTTOM_MARGIN := 12.0
const PLAY_TOP_GAP := 15.0
const PLAY_SCREEN_BOTTOM_GAP := 25.0
const SCROLL = preload("res://scripts/ui/leaderboard_scroll.gd")
const ENTRANCE = preload("res://scripts/ui/list_entrance.gd")
var _list_entrance := ENTRANCE.new()
var _entrance_pending := true
var entrance_enabled := true
var portraits: Node
var score_formatter: Callable
var play_button_factory: Callable
var play_button: StageLongButton
var scroll: ScrollContainer
var rows: VBoxContainer
var own_row: Control
var countdown: Control
var reward_art := preload("res://scripts/core/event_texture_queue.gd").new()
var _snapshot: Dictionary = {}
# Keep only the last displayed standings across visits in this session.
static var _last_id := ""
static var _last_ranks: Dictionary = {}
var _visit_ranks: Dictionary = {}
var _live := true
var _building_rows := false
const ROWS_PER_FRAME := 3

func _tr(key: String, ru: String, en: String) -> String:
	var translated := TranslationServer.translate(key)
	return translated if translated != key else (ru if Database.interface_language == "ru" else en)

func _ready() -> void:
	name = "TournamentPage"
	add_child(_list_entrance)
	visibility_changed.connect(_on_visibility_changed)
	if !is_instance_valid(portraits):
		portraits = PORTRAITS.new()
		add_child(portraits)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	countdown = COUNTDOWN.new()
	countdown.name = "TournamentTabCountdown"
	countdown.scale = Vector2.ONE * 0.85
	add_child(countdown)
	scroll = SCROLL.new()
	scroll.name = "TournamentScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	add_child(scroll)
	rows = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 0)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.set_list(rows)
	GameState.tournament_changed.connect(refresh)
	resized.connect(_layout)
	refresh()

func refresh() -> void:
	if !_live:
		return
	if !visible:
		countdown.visible = !GameState.tournament_state.is_empty()
		if countdown.visible:
			countdown.set_remaining(GameState.tournament_remaining_seconds())
		return
	var previous := _snapshot
	_snapshot = GameState.get_tournament_snapshot()
	var has_standings: bool = _snapshot.phase != "idle"
	countdown.visible = has_standings
	scroll.visible = has_standings
	_sync_play_button(_snapshot.phase == "active")
	countdown.set_remaining(int(_snapshot.get("remaining", 0)))
	var changed_tournament: bool = previous.get("id") != _snapshot.get("id")
	if changed_tournament or previous.get("rows") != _snapshot.get("rows") or previous.get("rewards") != _snapshot.get("rewards"):
		_remember_ranks(changed_tournament)
		_sync_rows()
	elif !_building_rows and is_instance_valid(own_row):
		var entry: Dictionary = _display_entry(_snapshot.rows[int(own_row.get_meta("rank")) - 1])
		if entry != own_row.get_meta("leaderboard_entry"):
			ROW.update(own_row, entry, true, score_formatter, own_row.get_meta("rank_change"))

func _sync_play_button(active: bool) -> void:
	if active and play_button == null and play_button_factory.is_valid():
		play_button = play_button_factory.call()
		play_button.name = "TournamentPlay"
		play_button.use_stage_layout = false
		play_button.drop_shadow_enabled = true
		play_button.hide()
		add_child(play_button)
		play_button.visibility_changed.connect(_sync_play_attention)
		# The tab transition reparents the visible page. StageLongButton stops
		# its tween on exit, but the new viewport does not run _ready again.
		play_button.tree_exiting.connect(_stop_play_attention)
		play_button.tree_entered.connect(_sync_play_attention)
	if play_button == null:
		return
	if play_button.visible != active:
		play_button.visible = active
		_layout()
	if active:
		var resume := GameState.has_resumable_single_player_level() and !GameState.has_saved_crossword_retry()
		var caption := tr("COMMON_CONTINUE" if resume else "PLAY_GAME").to_upper()
		if play_button.button_text != caption:
			play_button.button_text = caption

func _sync_play_attention() -> void:
	play_button.attention_bounce_enabled = _live and play_button.is_visible_in_tree()

func _stop_play_attention() -> void:
	play_button.attention_bounce_enabled = false

func _remember_ranks(changed_tournament: bool) -> void:
	preload("res://scripts/ui/home_tournament_rank.gd").acknowledge(_snapshot)
	var current: Dictionary = {}
	for entry: Dictionary in _snapshot.get("rows", []):
		current[entry.id] = int(entry.rank)
	var tournament_id := str(_snapshot.get("id", ""))
	if changed_tournament:
		_visit_ranks = _last_ranks if _last_id == tournament_id else current
	_last_id = tournament_id
	_last_ranks = current

func _continue_rows() -> void:
	if _live and _building_rows and is_visible_in_tree():
		_sync_rows(rows.get_child_count())

func _sync_rows(first: int = 0) -> void:
	# The prize and rank belong to the slot. Only its occupant changes.
	var entries: Array = _snapshot.get("rows", [])
	var rewards: Array = _snapshot.get("rewards", [])
	var resized_list := entries.size() != rows.get_child_count()
	if resized_list:
		_list_entrance.stop()
		while rows.get_child_count() > entries.size():
			rows.get_child(-1).free()
	if first == 0:
		own_row = null
	# Keep the list hidden until the entrance can animate all rows together.
	var end := entries.size()
	if OS.has_feature("mobile") and entrance_enabled and _entrance_pending and resized_list:
		# The first draw only creates the page shell and transition surface.
		end = mini(end, rows.get_child_count() + ROWS_PER_FRAME) if _building_rows else 0
	_building_rows = end < entries.size()
	rows.visible = !_building_rows
	for index in range(first, end):
		var entry: Dictionary = entries[index]
		var change := int(_visit_ranks.get(entry.id, entry.rank)) - int(entry.rank)
		var reward := int(rewards[index]) if index < mini(3, rewards.size()) else 0
		var card := rows.get_child(index) as Control if index < rows.get_child_count() else null
		if card != null and card.get_meta("reward") != reward:
			card.free()
			card = null
		if card == null:
			card = _row_card(entry, reward, change)
			card.set_meta("reward", reward)
			rows.add_child(card)
			rows.move_child(card, index)
		else:
			var display := _display_entry(entry)
			if display != card.get_meta("leaderboard_entry") or change != card.get_meta("rank_change"):
				ROW.update(card, display, bool(entry.mine), score_formatter, change)
		if entry.mine:
			own_row = card
	if _building_rows:
		if !get_tree().process_frame.is_connected(_continue_rows):
			get_tree().process_frame.connect(_continue_rows, CONNECT_ONE_SHOT)
	elif resized_list:
		_layout()

func _name(entry: Dictionary) -> String:
	if bool(entry.mine):
		return GameState.player_name if !GameState.player_name.is_empty() else _tr("TOURNAMENT_YOU", "Вы", "You")
	return str(entry.nickname)

func _row_card(entry: Dictionary, reward: int, change: int) -> Control:
	var row := Control.new()
	row.custom_minimum_size = Vector2(ROW.ROW_WIDTH, ROW.ROW_HEIGHT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ROW.populate(row, _display_entry(entry), bool(entry.mine), portraits, score_formatter, Vector2(8, 0), change)
	row.get_node("PlayerPress").scroll_surface = scroll
	row.get_node("PlayerPress").pressed.connect(func(): profile_requested.emit(), CONNECT_DEFERRED)
	row.set_meta("rank", int(entry.rank))
	if reward > 0:
		var face: Control = row.get_node("CardFace")
		var counter: Control = face.get_node("PlayerScore")
		var reward_rect := Rect2(counter.position.x - 52, 10 if int(entry.rank) == 1 else 4, 48, 48)
		var reward_texture := reward_art.consume(GIFT_PATH if int(entry.rank) == 1 else COIN_PACK_PATH)
		var shadows := ICON_SHADOW._create_portrait_icon_extrusion_layers(face, reward_texture, "TournamentRewardShadow", 0, ROW.SCORE_PLATE.STYLE.ICON_SHADOW_ALPHA)
		ICON_SHADOW._layout_portrait_icon_extrusion_layers(shadows, reward_rect.position, reward_rect.size)
		var prize := _icon(face, reward_rect, reward_texture)
		prize.name = "TournamentRowReward"
		prize.z_index = 1
		if int(entry.rank) != 1:
			var amount := _label(face, Rect2(reward_rect.position.x - 3, reward_rect.end.y - 18, 54, 26), "x%d" % reward, roundi(16 * 1.15), Color.WHITE)
			amount.name = "TournamentRowRewardAmount"
			amount.z_index = 2
			amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			amount.add_theme_font_override("font", FONTS.heavy_display_font())
			TEXT_STYLE.apply_display(amount)
		var nickname: Label = face.get_node("PlayerName")
		nickname.size.x = reward_rect.position.x - 8 - nickname.position.x
		_shrink(nickname, 14)
	return row

func _display_entry(entry: Dictionary) -> Dictionary:
	var display_entry := entry.duplicate(true)
	display_entry.nickname = _name(entry)
	if bool(entry.mine):
		display_entry.merge(GameState.get_player_profile(), true)
	return display_entry

func _icon(parent: Control, rect: Rect2, texture: Texture2D) -> TextureRect:
	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = texture
	ICON_SHADOW.OUTLINE.apply(icon, texture)
	icon.position = rect.position
	icon.size = rect.size
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(icon)
	return icon

func _label(parent: Control, rect: Rect2, text: String, font_size: int, color: Color = PALETTE.TEXT_DARK) -> Label:
	var label := Label.new()
	label.position = rect.position
	label.size = rect.size
	label.text = text
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", FONTS.regular_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _shrink(label: Label, minimum: int) -> void:
	var font_size := label.get_theme_font_size("font_size")
	var font := label.get_theme_font("font")
	while font_size > minimum and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > label.size.x:
		font_size -= 1
	label.add_theme_font_size_override("font_size", font_size)

func _layout() -> void:
	if !is_node_ready() or !_live:
		return
	var list_top := LIST_TOP_GAP
	scroll.position = Vector2(ROW.CARD_SIDE_MARGIN - 8, list_top)
	var list_bottom := size.y
	if play_button != null and play_button.visible:
		var bottom_inset := PLAY_SCREEN_BOTTOM_GAP - PAGE_BOTTOM_MARGIN
		var play_position := Vector2((size.x - PLAY_SIZE.x) * 0.5, size.y - PLAY_SIZE.y - bottom_inset)
		play_button.stage_rect = Rect2(play_position, PLAY_SIZE)
		list_bottom = play_position.y - PLAY_TOP_GAP
	scroll.size = Vector2(ROW.ROW_WIDTH, maxf(0, list_bottom - list_top))
	if !_building_rows and entrance_enabled and _entrance_pending and is_visible_in_tree() and scroll.size.y > 0 and rows.get_child_count() > 0:
		_entrance_pending = false
		_list_entrance.play(rows, scroll)

func standings_ready() -> bool:
	return !_building_rows and is_instance_valid(own_row) and (!entrance_enabled or !_entrance_pending) and !_list_entrance.is_playing()

func _on_visibility_changed() -> void:
	if PAGE_TRANSFER.active(self):
		return
	if !is_visible_in_tree():
		_list_entrance.stop()
		_entrance_pending = false
	elif is_node_ready():
		_continue_rows()
		_layout()

func dispose() -> void:
	if !_live:
		return
	_live = false
	if is_instance_valid(play_button):
		_stop_play_attention()
	_list_entrance.stop()
	if is_instance_valid(countdown):
		countdown.hide()
	if GameState.tournament_changed.is_connected(refresh):
		GameState.tournament_changed.disconnect(refresh)
	if !GameState.tournament_state.is_empty():
		GameState.save_game()

func _exit_tree() -> void:
	if PAGE_TRANSFER.active(self):
		return
	dispose()
	if is_instance_valid(countdown) and countdown.get_parent() != self:
		countdown.queue_free()
