extends Control
signal window_ready
signal profile_requested
const PAGE_TRANSFER = preload("res://scripts/ui/tabbed_page_transfer.gd")
signal tournament_finished
signal tournament_opened
## Native scrolling children share one stage transform; rows never map twice.
const TOURNAMENT_PAGE = preload("res://scripts/ui/portrait_tournament.gd")
const TABS = preload("res://scripts/ui/tabbed_page_style.gd")
const LAYOUT = preload("res://scripts/ui/portrait_stage_layout.gd")
const CARD = preload("res://scripts/ui/quiz_answer_card_style.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const ROW = preload("res://scripts/ui/leaderboard_row.gd")
const RANK_PROGRESS = preload("res://scripts/ui/leaderboard_rank_progress.gd")
const RANK_MEDALS = ROW.RANK_MEDALS
const STAR = ROW.STAR
const PORTRAITS = preload("res://scripts/ui/leaderboard_portraits.gd")
const SCORE_PLATE = ROW.SCORE_PLATE
const ELASTIC_SCROLL = preload("res://scripts/ui/leaderboard_scroll.gd")
const LONG_BUTTON = preload("res://scripts/ui/stage_long_button.gd")
const TEXT_STYLE = preload("res://scripts/ui/button_text_style.gd")
const PINNED_SHADOW = preload("res://shaders/pinned_list_shadow.gdshader")
const LIST_TOP_PADDING := 0.0
const ENTRANCE = preload("res://scripts/ui/list_entrance.gd")
var _list_entrance := ENTRANCE.new()
var _entrance_pending := true
const ROW_HEIGHT = ROW.ROW_HEIGHT
const CARD_CORNER_RADIUS = ROW.CARD_CORNER_RADIUS
const PINNED_EXTRA_PADDING := 3.0
const PINNED_HEIGHT := ROW_HEIGHT + PINNED_EXTRA_PADDING * 2.0
const CARD_SIDE_MARGIN = ROW.CARD_SIDE_MARGIN
const CARD_WIDTH = ROW.CARD_WIDTH
const ROW_WIDTH = ROW.ROW_WIDTH
var initial_tournament := false
var play_button_factory: Callable
var reward_art := preload("res://scripts/core/event_texture_queue.gd").new()
var service: Node
var score_formatter: Callable
var scroll: ScrollContainer
var rows: VBoxContainer
var pinned: Control
var own_row: Control
var _snapshot: Dictionary = {}
var _rank_progress := RANK_PROGRESS.new()
const BUILD_BUDGET_US := 3000
const EXTRA_ROWS := 2
var _pool: Array[Control] = []
var _above: Control
var _below: Control
var _own_index := -1
var _first := -1
var _row_by_id: Dictionary = {}
var _pin_side := ""
var _live := true
var _status: Label
var _retry: StageLongButton
var _players: Button
var _weekly: Button
var _has_error := false
var _loading := false
var _waiting_for_fresh := false
var _tournament: Control
var _tournament_selected := false
var _portraits: Node
var _expiry_timer: Timer
var _watched_tournament_id := ""
var _expiry_sent := false
var _suspended_for_profile := false

static func localized(key: String, ru: String, en: String) -> String:
	var translated := TranslationServer.translate(key)
	return translated if translated != key else (ru if Database.interface_language == "ru" else en)

func _ready() -> void:
	set_process(false)
	name = "LeaderboardScreen"
	add_child(_list_entrance)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portraits = PORTRAITS.new()
	add_child(_portraits)
	_players = _tab(1, localized("LEADERBOARD_PLAYERS", "Глобальный", "Global"), false)
	_weekly = _tab(0, localized("LEADERBOARD_TOURNAMENT", "Турнир", "Tournament"), false)
	_tournament_selected = initial_tournament
	_entrance_pending = !initial_tournament
	TABS.select(_weekly, _tournament_selected)
	TABS.select(_players, !_tournament_selected)
	_players.pressed.connect(func(): _select_tab(false))
	_weekly.pressed.connect(func(): _select_tab(true))
	scroll = ELASTIC_SCROLL.new()
	scroll.name = "LeaderboardScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	add_child(scroll)
	rows = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 0)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.set_list(rows)
	scroll.visual_offset_changed.connect(_sync_window)
	scroll.resized.connect(_sync_window)
	_status = _label(self, Rect2(35, 172, 410, 80), "", 24, Color.WHITE)
	_status.clip_text = false
	TEXT_STYLE.apply_regular_display(_status)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_retry = LONG_BUTTON.new()
	_retry.use_stage_layout = false
	_retry.configure(localized("LEADERBOARD_RETRY", "Повторить", "Retry"), FONTS.display_button_font_size(22))
	_retry.set_color_preset(LONG_BUTTON.ColorPreset.ORANGE)
	_retry.drop_shadow_enabled = true
	_retry.pressed.connect(func(): _load(true))
	add_child(_retry)
	_tournament = TOURNAMENT_PAGE.new()
	_tournament.entrance_enabled = initial_tournament
	_tournament.portraits = _portraits
	_tournament.score_formatter = score_formatter
	_tournament.play_button_factory = play_button_factory
	_tournament.profile_requested.connect(func(): profile_requested.emit())
	_tournament.visible = _tournament_selected
	_tournament.reward_art = reward_art
	add_child(_tournament)
	# Keep the clock visible with either body and inherit the Tournament tab press.
	_tournament.countdown.reparent(_weekly, false)
	if !GameState.tournament_state.is_empty() and !GameState.tournament_state.finished:
		_watched_tournament_id = str(GameState.tournament_state.id)
	_expiry_timer = Timer.new()
	_expiry_timer.wait_time = 1.0
	_expiry_timer.timeout.connect(_tick_tournament)
	add_child(_expiry_timer)
	_expiry_timer.start()
	get_viewport().size_changed.connect(_layout)
	_layout()
	if is_instance_valid(service):
		var cached: Dictionary = service.cached_snapshot()
		var language := "ru" if Database.interface_language == "ru" else "en"
		_rank_progress.begin(cached, language)
		if !_tournament_selected and !cached.is_empty() and cached.get("language", "") == language:
			set_snapshot(cached)
		service.leaderboard_ready.connect(_received)
		service.sync_failed.connect(_failed)
	if !_tournament_selected:
		_load(true)
	_layout.call_deferred()

func _tab(index: int, text: String, unavailable: bool) -> Button:
	var button := Button.new()
	button.position = Vector2(26 + index * 218, TABS.TAB_Y)
	button.size = Vector2(210, TABS.TAB_HEIGHT)
	TABS.configure(button, text, !unavailable, unavailable)
	add_child(button)
	return button

func _load(force: bool) -> void:
	if !_live or _loading or _tournament_selected:
		return
	if _snapshot.is_empty() and !_waiting_for_fresh and is_instance_valid(service):
		var cached: Dictionary = service.cached_snapshot()
		if cached.get("language", "") == ("ru" if Database.interface_language == "ru" else "en") and !cached.is_empty():
			set_snapshot(cached)
	_has_error = false
	_loading = true
	_waiting_for_fresh = true
	_retry.button_disabled = true
	_retry.hide()
	_status.text = localized("LEADERBOARD_LOADING", "Загрузка…", "Loading…")
	_layout()
	if !is_instance_valid(service) or !service.is_configured():
		_failed()
		return
	service.sync_stars(GameState.get_stars())
	service.refresh(force, true)

func _received(snapshot: Dictionary, _from_cache: bool) -> void:
	if _live and !(_from_cache and _waiting_for_fresh):
		set_snapshot(snapshot)

func _failed() -> void:
	if !_live:
		return
	_has_error = true
	_loading = false
	_retry.button_disabled = false
	_waiting_for_fresh = true
	_snapshot.clear()
	_clear_global_rows()
	_status.show()
	_status.text = localized("LEADERBOARD_ERROR", "Не удалось загрузить рейтинг", "Couldn't load the leaderboard")
	_retry.show()
	_layout()

func set_snapshot(snapshot: Dictionary) -> void:
	if !_live:
		return
	_waiting_for_fresh = false
	_loading = false
	_retry.button_disabled = false
	var unchanged := _snapshot == snapshot
	_has_error = false
	_status.hide()
	_retry.hide()
	if unchanged:
		if snapshot.get("top", []).is_empty():
			_status.text = localized("LEADERBOARD_EMPTY", "Пока нет участников", "No players yet")
			_status.show()
			_layout()
		return
	_snapshot = snapshot.duplicate(true)
	var me: Dictionary = snapshot.get("me") if snapshot.get("me") is Dictionary else {}
	var top: Array = snapshot.get("top", [])
	# The padding, row objects and pinned card survive cache/network refreshes.
	_own_index = -1
	for i in top.size():
		if !me.is_empty() and str(top[i].player_id) == str(me.player_id):
			_own_index = i
			break
	if top.is_empty():
		_clear_global_rows()
	elif !is_instance_valid(_above):
		_above = _spacer("LeaderboardTopPadding")
		_below = _spacer("LeaderboardBottomPadding")
	_first = -1
	if is_instance_valid(pinned) or top.is_empty():
		_sync_pinned_entry()
	if top.is_empty():
		_status.text = localized("LEADERBOARD_EMPTY", "Пока нет участников", "No players yet")
		_status.show()
	_layout()
	_sync_window()

func _needs_pin() -> bool:
	return _snapshot.get("me") is Dictionary and int(_snapshot.me.get("stars", 0)) > 0

func _sync_pinned_entry() -> void:
	if _needs_pin():
		var me: Dictionary = _snapshot.me
		var rank_change := _rank_progress.change(me, str(_snapshot.get("language", "")))
		if !is_instance_valid(pinned):
			pinned = _card(me, true, true, rank_change)
			pinned.name = "PinnedPlayer"
			pinned.z_index = 10
			add_child(pinned)
		elif pinned.get_meta("leaderboard_entry") != me or pinned.get_meta("rank_change", 0) != rank_change:
			ROW.update(pinned, me, true, score_formatter, rank_change)
	elif is_instance_valid(pinned):
		pinned.free()
		pinned = null

func _spacer(node_name: String) -> Control:
	var spacer := Control.new()
	spacer.name = node_name
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(spacer)
	return spacer

func _process(_delta: float) -> void:
	_sync_window(true)

func _sync_window(build: bool = false) -> void:
	if !_live or !is_instance_valid(_above):
		return
	var top: Array = _snapshot.get("top", [])
	var count := mini(top.size(), ceili(scroll.size.y / ROW_HEIGHT) + 1 + EXTRA_ROWS * 2)
	var first := clampi(floori(float(scroll.scroll_vertical) / ROW_HEIGHT) - EXTRA_ROWS, 0, top.size() - count)
	var pending_pin := _needs_pin() and !is_instance_valid(pinned)
	if first == _first and _pool.size() == count and !pending_pin:
		_update_pin()
		return
	if _first >= 0 and first != _first:
		_list_entrance.stop()
	_first = first
	while _pool.size() > count:
		_list_entrance.stop()
		var removed: Control = _pool.pop_back()
		_row_by_id.erase(str(removed.get_meta("leaderboard_entry").player_id))
		removed.free()
	var wanted: Dictionary = {}
	var free_rows: Array[Control] = []
	for i in range(first, first + count):
		wanted[str(top[i].player_id)] = true
	for row in _pool:
		if !wanted.has(str(row.get_meta("leaderboard_entry").player_id)):
			free_rows.append(row)
	var deadline := Time.get_ticks_usec() + BUILD_BUDGET_US
	if build and pending_pin:
		_sync_pinned_entry()
		pending_pin = false
		build = Time.get_ticks_usec() < deadline
	var language := str(_snapshot.get("language", ""))
	own_row = null
	var next: Dictionary = {}
	for i in range(first, first + count):
		var entry: Dictionary = top[i]
		var id := str(entry.player_id)
		var mine := i == _own_index
		var row: Control = _row_by_id.get(id)
		var change := _rank_progress.change(entry, language)
		if !is_instance_valid(row):
			if !free_rows.is_empty():
				row = free_rows.pop_back()
				row.get_node("PlayerPress").reset_press()
			elif build:
				row = _card(entry, mine, false, change)
				rows.add_child(row)
				_pool.append(row)
				if Time.get_ticks_usec() >= deadline:
					build = false
			else:
				continue
		if row.get_meta("leaderboard_entry") != entry or row.get_meta("leaderboard_mine") != mine or row.get_meta("rank_change") != change:
			ROW.update(row, entry, mine, score_formatter, change)
		row.modulate.a = 1.0
		next[id] = row
		if row.get_index() != next.size():
			rows.move_child(row, next.size())
		if mine:
			own_row = row
	_row_by_id = next
	_above.custom_minimum_size.y = LIST_TOP_PADDING + first * ROW_HEIGHT
	_below.custom_minimum_size.y = (top.size() - first - _pool.size()) * ROW_HEIGHT + (PINNED_HEIGHT if _needs_pin() and _own_index < 0 else 0.0)
	var complete := _pool.size() == count and !pending_pin
	var building := is_processing()
	set_process(!complete)
	# Keep the full scrollbar range while staging the first cascade.
	if _entrance_pending or (building and complete):
		for card in _pool:
			for visual: Control in card.get_children():
				visual.visible = complete
	_update_pin()
	if complete:
		_reveal_global_rows()
		if building:
			window_ready.emit()

func _reveal_global_rows() -> void:
	if _live and !is_processing() and _entrance_pending and !_tournament_selected and !_snapshot.get("top", []).is_empty():
		_entrance_pending = false
		_list_entrance.play(rows, scroll)

func _clear_global_rows() -> void:
	_entrance_pending = _entrance_pending or _list_entrance.is_playing()
	_list_entrance.stop()
	own_row = null
	_row_by_id.clear()
	_pool.clear()
	_first = -1
	_own_index = -1
	set_process(false)
	if is_instance_valid(pinned):
		pinned.free()
		pinned = null
	for child in rows.get_children():
		child.free()

func _card(entry: Dictionary, mine: bool, fixed: bool = false, rank_change: int = 0) -> Control:
	var row := Control.new()
	row.custom_minimum_size = Vector2(ROW_WIDTH, PINNED_HEIGHT if fixed else ROW_HEIGHT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if fixed:
		var edge_shadow := ColorRect.new()
		edge_shadow.name = "PinnedEdgeShadow"
		edge_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var shadow_material := ShaderMaterial.new()
		shadow_material.shader = PINNED_SHADOW
		edge_shadow.material = shadow_material
		row.add_child(edge_shadow)
		var backdrop := ColorRect.new()
		backdrop.name = "PinnedBackground"
		backdrop.color = PALETTE.UI_BLUE
		backdrop.size = Vector2(480, PINNED_HEIGHT)
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(backdrop)
	var card_position := Vector2(CARD_SIDE_MARGIN, (PINNED_HEIGHT - 68) * 0.5) if fixed else Vector2(8, 0)
	ROW.populate(row, entry, mine, _portraits, score_formatter, card_position, rank_change)
	row.get_node("PlayerPress").scroll_surface = scroll
	row.get_node("PlayerPress").pressed.connect(func(): profile_requested.emit(), CONNECT_DEFERRED)
	return row

func _label(parent: Control, rect: Rect2, text: String, font_size: int, color: Color = PALETTE.TEXT_DARK) -> Label:
	var label := Label.new()
	label.position = rect.position
	label.size = rect.size
	label.text = text
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", FONTS.keyboard_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _layout() -> void:
	if !is_node_ready() or !_live:
		return
	var viewport_size := get_viewport_rect().size
	var factor: float = LAYOUT.fit_scale(viewport_size)
	position = Vector2(LAYOUT.horizontal_offset(viewport_size), 0)
	scale = Vector2.ONE * factor
	size = Vector2(480, LAYOUT.expanded_stage_height(viewport_size))
	var safe: float = LAYOUT.safe_top_stage(viewport_size)
	_players.position.y = TABS.TAB_Y + safe
	_weekly.position.y = TABS.TAB_Y + safe
	var list_top := TABS.CONTENT_Y + safe + TOURNAMENT_PAGE.LIST_TOP_GAP
	scroll.position = Vector2(CARD_SIDE_MARGIN - 8, list_top)
	scroll.size = Vector2(ROW_WIDTH, maxf(80, size.y - 12 - list_top))
	_status.size = Vector2(410, 80)
	var error_top := maxf(TABS.CONTENT_Y + safe + 16.0, size.y * 0.5 - 80.0)
	_status.position = Vector2(35, size.y * 0.5 - _status.size.y * 0.5 if _loading else (error_top if _has_error else TABS.CONTENT_Y + 42 + safe))
	_retry.stage_rect = Rect2(90, error_top + 96, 300, 64)
	_tournament.position = Vector2(0, TABS.CONTENT_Y + safe)
	var countdown_size: Vector2 = _tournament.countdown.size * _tournament.countdown.scale
	_tournament.countdown.position = Vector2((_weekly.size.x - countdown_size.x) * 0.5, _weekly.size.y - countdown_size.y * 0.5)
	_tournament.size = Vector2(480, maxf(180, size.y - TOURNAMENT_PAGE.PAGE_BOTTOM_MARGIN - TABS.CONTENT_Y - safe))
	_sync_tab_visibility()
	_update_pin.call_deferred()

func _select_tab(tournament: bool) -> void:
	if !_live or tournament == _tournament_selected:
		return
	var was_tournament := _tournament_selected
	if tournament != was_tournament:
		_list_entrance.stop()
		_entrance_pending = false
	_tournament_selected = tournament
	TABS.select(_players, !tournament, true)
	TABS.select(_weekly, tournament, true)
	_sync_tab_visibility()
	if tournament:
		_tournament.refresh()
		tournament_opened.emit()
	elif was_tournament:
		_load(true)
		_reveal_global_rows()
	else:
		_update_pin.call_deferred()

func wait_for_tournament_entrance() -> bool:
	# Keep navigation blocked between the page transition and the last row.
	var guard := Control.new()
	guard.name = "TournamentEntranceGuard"
	guard.mouse_filter = Control.MOUSE_FILTER_STOP
	guard.add_to_group(&"portrait_modal_popup")
	add_child(guard)
	guard.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var tab_tween: Tween = _weekly.get_meta("tab_release_tween") if _weekly.has_meta("tab_release_tween") else null
	var ready_to_show := false
	await get_tree().process_frame
	while _live and _tournament_selected and is_visible_in_tree() and !_expiry_sent:
		if _tournament.standings_ready() and (tab_tween == null or !tab_tween.is_running()):
			ready_to_show = true
			break
		await get_tree().process_frame
	guard.remove_from_group(&"portrait_modal_popup")
	guard.queue_free()
	return ready_to_show

func _sync_tab_visibility() -> void:
	scroll.visible = !_tournament_selected and !_has_error
	_status.visible = !_tournament_selected and (_has_error or _snapshot.get("top", []).is_empty())
	_retry.visible = !_tournament_selected and _has_error
	_tournament.visible = _tournament_selected
	if is_instance_valid(pinned) and (_tournament_selected or _has_error):
		pinned.hide()

func _update_pin() -> void:
	if !_live or _has_error or !is_instance_valid(pinned):
		_pin_side = ""
		return
	_pin_side = "top" if _own_index >= 0 and _own_index * ROW_HEIGHT < scroll.scroll_vertical else "bottom"
	if is_instance_valid(own_row):
		own_row.modulate.a = 1.0
		var top := rows.get_global_rect().position.y + (LIST_TOP_PADDING + _own_index * ROW_HEIGHT) * scale.y
		var bounds := scroll.get_global_rect()
		if top < bounds.position.y - 0.5:
			_pin_side = "top"
		elif top + 72 * scale.y <= bounds.end.y + 0.5:
			_pin_side = ""
		if !_pin_side.is_empty():
			own_row.modulate.a = 0.0
	pinned.visible = !_tournament_selected and !_pin_side.is_empty() and !(_entrance_pending and is_processing())
	# Cover the full physical viewport, including centered-stage side gutters.
	var viewport_size := get_viewport_rect().size
	var gutter: float = LAYOUT.horizontal_offset(viewport_size) / scale.x
	pinned.position = Vector2(-gutter, scroll.position.y if _pin_side == "top" else scroll.position.y + scroll.size.y - PINNED_HEIGHT)
	pinned.size = Vector2(viewport_size.x / scale.x, PINNED_HEIGHT)
	var backdrop: ColorRect = pinned.get_node("PinnedBackground")
	backdrop.size = pinned.size
	# Scroll clipping rounds independently of the scaled strip's fractional edge.
	# Overlap its bottom by one viewport pixel so no row can show through.
	if _pin_side == "bottom":
		backdrop.size.y += 1.0 / scale.y
	var edge_shadow: ColorRect = pinned.get_node("PinnedEdgeShadow")
	var upper_piece := _pin_side == "top"
	var shadow_depth := 8.0 if upper_piece else 3.0
	edge_shadow.position = Vector2(0, PINNED_HEIGHT if upper_piece else -shadow_depth)
	edge_shadow.size = Vector2(pinned.size.x, shadow_depth)
	var shadow_material: ShaderMaterial = edge_shadow.material
	shadow_material.set_shader_parameter("upper_piece", upper_piece)
	shadow_material.set_shader_parameter("depth", shadow_depth)
	var face: Panel = pinned.get_node("CardFace")
	face.position.x = CARD_SIDE_MARGIN + gutter
	var shadow: Panel = pinned.get_node("CardShadow")
	shadow.position.x = face.position.x
	pinned.get_node("PlayerPress").stage_rect = Rect2(face.position, face.size)

func _tick_tournament() -> void:
	_tournament.refresh()
	_check_tournament_expiry(false)

func _check_tournament_expiry(advance: bool = true) -> void:
	if !_live or _suspended_for_profile or _expiry_sent or _watched_tournament_id.is_empty():
		return
	# Let a required choice finish, including an in-flight profile save.
	if has_node("TournamentEntranceGuard") or has_node("ProfileEditorPopup"):
		return
	if advance:
		GameState.tournament_remaining_seconds()
	if str(GameState.tournament_state.get("id", "")) != _watched_tournament_id:
		return
	if GameState.tournament_state.finished and !GameState.tournament_state.claimed:
		_expiry_sent = true
		_expiry_timer.stop()
		tournament_finished.emit()

func suspend_for_profile(destination: Node) -> void:
	_suspended_for_profile = true
	_list_entrance.stop()
	_entrance_pending = false
	scroll.reset_scroll_effect()
	_tournament.scroll.reset_scroll_effect()
	for row: Control in [own_row, pinned, _tournament.own_row]:
		if is_instance_valid(row):
			row.get_node("PlayerPress").reset_press()
	hide()
	process_mode = Node.PROCESS_MODE_DISABLED
	PAGE_TRANSFER.finish(self, destination)

func resume_from_profile(destination: Node) -> void:
	PAGE_TRANSFER.finish(self, destination)
	var snapshot := _snapshot.duplicate(true)
	var me: Dictionary = snapshot.get("me") if snapshot.get("me") is Dictionary else {}
	if !me.is_empty():
		me.merge(GameState.get_player_profile(), true)
		for entry: Dictionary in snapshot.get("top", []):
			if str(entry.get("player_id", "")) == str(me.get("player_id", "")):
				entry.merge(GameState.get_player_profile(), true)
		set_snapshot(snapshot)
	_tournament.refresh()
	_suspended_for_profile = false
	process_mode = Node.PROCESS_MODE_INHERIT
	show()
	_layout()
	_check_tournament_expiry.call_deferred()

func dispose() -> void:
	_live = false
	set_process(false)
	_list_entrance.stop()
	if is_instance_valid(_expiry_timer):
		_expiry_timer.stop()
	if is_instance_valid(_tournament):
		_tournament.dispose()
	if is_instance_valid(service):
		if service.leaderboard_ready.is_connected(_received):
			service.leaderboard_ready.disconnect(_received)
		if service.sync_failed.is_connected(_failed):
			service.sync_failed.disconnect(_failed)

func _exit_tree() -> void:
	if !PAGE_TRANSFER.active(self):
		dispose()
	if get_viewport().size_changed.is_connected(_layout):
		get_viewport().size_changed.disconnect(_layout)
