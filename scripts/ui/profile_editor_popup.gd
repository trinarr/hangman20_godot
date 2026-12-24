extends CanvasLayer
## Failed server saves restore the previous identity while retaining the editor draft.
const DESIGN = preload("res://scripts/core/game_design_config.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const TEXT_STYLE = preload("res://scripts/ui/button_text_style.gd")
const POPUP = preload("res://scripts/ui/portrait_popup.gd")
const HOLDER = preload("res://scripts/ui/flash_stage_control.gd")
const LONG = preload("res://scripts/ui/stage_long_button.gd")
const ROUND = preload("res://scripts/ui/stage_round_button.gd")
const RANDOM_ICON = preload("res://flash_assets/custom_word_random_doodle.png")
const NICKNAMES = preload("res://scripts/core/profile_nicknames.gd")
const CHECK_PATH := "res://flash_assets/reward_status_check_wide.png"
const OUTLINE = preload("res://scripts/ui/colored_icon_outline.gd")
const AVATAR = preload("res://scripts/ui/profile_avatar_button.gd")
const IDENTITY = preload("res://scripts/ui/profile_identity.gd")
const TABS = preload("res://scripts/ui/tabbed_page_style.gd")
enum Page { AVATARS, FRAMES }
const WORD_MARKER = preload("res://scripts/ui/portrait_word_marker.gd")
const PROFILE = preload("res://scripts/core/player_profile.gd")
const FADE = preload("res://scripts/ui/composited_fade.gd")
const COLORS = PROFILE.FRAME_COLORS
const FORM_SIZE := Vector2(424, 514)
const NICKNAME_MAX_LENGTH := PROFILE.NAME_MAX_LENGTH

class NickInput extends "res://scripts/ui/stage_word_input.gd":
	func _ready() -> void:
		super._ready()
		# Word entry normally forces the caret to the end after every tap.
		_line_edit.gui_input.disconnect(_on_line_edit_gui_input)
		_line_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_line_edit.caret_blink = true
		_line_edit.add_theme_color_override("caret_color", UI_PALETTE.TEXT_DARK)
		_line_edit.add_theme_constant_override("caret_width", 2)

	func _rebuild_visuals() -> void:
		super._rebuild_visuals()
		# Native hit testing and caret placement must follow the fitted label.
		if is_instance_valid(_display_label):
			_line_edit.add_theme_font_override("font", _display_label.get_theme_font("font"))
			_line_edit.add_theme_font_size_override("font_size", _display_label.get_theme_font_size("font_size"))

	func _sync_to_stage() -> void:
		position = stage_rect.position
		scale = Vector2.ONE
		size = stage_rect.size
		custom_minimum_size = size

var popup_style: Dictionary = {}
var host: Node
var rename_only := false
var selected_character := PROFILE.DEFAULT_AVATAR_ID
var frame_color := PALETTE.BUTTON_ORANGE
var nickname: Control
var save_button: Control
var profile_service: Node
var _saving := false
var _save_input_states: Array[Dictionary] = []
var _purchase_content: Control
var _purchase_price: Label
var _displayed_save_cost := -1
var _nickname_changed := false
var _nickname_filter_pending := false
var _nickname_pending_space_after := ""
var _shown_name := ""
var _root: Control
var _dimmer: ColorRect
var _stage: PopupStageCenter
var _form: HOLDER
var _preview: IDENTITY
var _tabs: Array[Button] = []
var _portraits: Array[Button] = []
const RENAME_GROUP := &"profile_rename_popup"
var _rename_popup: CanvasLayer
var _rename_card := HOLDER.new()
var _rename_close: Control
var _save_name_button := LONG.new()
var _swatches: Array[Control] = []
var _selected_color_index := -1
var _closing := false
var _last_viewport := Vector2.ZERO
var _last_keyboard_height := -1
var close_button: Control

func _ready() -> void:
	name = "ProfileEditorPopup"
	layer = 150
	_root = Control.new()
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameState.soft_currency_changed.connect(_on_balance_changed)
	if rename_only:
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_build_rename()
		_initialize_nickname()
		_open_rename()
		return
	add_to_group("portrait_modal_popup")
	_dimmer = POPUP.add_backdrop(_root, close, float(popup_style["dim_alpha"]))
	if is_instance_valid(host):
		host._play_popup_open_sound()
	var current := GameState.get_player_profile()
	selected_character = current.character_id
	frame_color = COLORS[int(current.frame_id) - 1]
	var inset := float(popup_style["top_trim"]) + 32.0
	var bounds := Rect2(28, 40, FORM_SIZE.x, FORM_SIZE.y + inset)
	var bottom := bounds.end.y + float(popup_style["close_gap"]) + float(popup_style["close_size"])
	_stage = POPUP.center_content(_root, bounds.position.y, bottom)
	POPUP.opening_input_guard(_root).wait_for(_stage.open_bounce_finished, _stage)
	_stage.open_bounce_finished.connect(POPUP.set_close_ready_from_ref.bind(weakref(_dimmer), true), CONNECT_ONE_SHOT)
	close_button = POPUP.build_shell(_stage, popup_style, bounds, tr("PROFILE_EDIT_TITLE"), close)
	close_button.name = "ProfileEditorClose"
	_form = HOLDER.new()
	_preview = IDENTITY.new()
	_form.stage_rect = Rect2(bounds.position + Vector2(0, inset), FORM_SIZE)
	_stage.add_child(_form)
	_build_form()

func _build_form() -> void:
	_preview.name = "DraftIdentity"
	_preview.scale = Vector2.ONE * (FORM_SIZE.x / IDENTITY.BLOCK_SIZE.x)
	_preview.position.y = 7
	_form.add_child(_preview)
	var paper := _preview.add_paper(Vector2((FORM_SIZE.x - 6) / _preview.scale.x, IDENTITY.BLOCK_SIZE.y))
	paper.position.x = 3 / _preview.scale.x
	_preview.build(host, _open_rename, true)
	var band := ColorRect.new()
	band.position = Vector2(3, 134)
	band.size = Vector2(FORM_SIZE.x - 6, 49)
	band.color = PALETTE.UI_BLUE_DARK
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_form.add_child(band)
	var titles := ["PROFILE_AVATARS", "PROFILE_FRAMES"]
	for index in range(titles.size()):
		var tab := Button.new()
		tab.name = "EditorTab%d" % index
		tab.position = Vector2(8 + 206 * index, 139)
		tab.size = Vector2(202, 44)
		TABS.configure(tab, tr(titles[index]), false)
		TABS.enable_caption_press(tab)
		tab.get_node("TabCaption").add_theme_font_size_override("font_size", 20)
		tab.pressed.connect(_select_page.bind(index, true))
		_tabs.append(tab)
		_form.add_child(tab)
	var body := Panel.new()
	body.name = "PickerBackground"
	body.position = Vector2(3, band.get_rect().end.y)
	body.size = FORM_SIZE - body.position - Vector2(3, 3)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = PALETTE.UI_BLUE
	style.corner_radius_bottom_left = roundi(popup_style["corner_radius"]) - 3
	style.corner_radius_bottom_right = style.corner_radius_bottom_left
	body.add_theme_stylebox_override("panel", style)
	_form.add_child(body)
	for id: int in PROFILE.AVATARS:
		var tile := _make_tile(_portraits.size(), "Selected")
		tile.name = "Avatar%d" % id
		tile.set_cat(id)
		tile.pressed.connect(_select_avatar.bind(id))
		_portraits.append(tile)
	for index in range(COLORS.size()):
		var swatch := _make_tile(index, "SelectionCheck", COLORS[index])
		swatch.name = "FrameColor%d" % index
		swatch.pressed.connect(_select_color.bind(index))
		_swatches.append(swatch)
	_build_rename()
	_initialize_nickname()
	save_button = LONG.new()
	save_button.name = "SaveProfileDraft"
	save_button.use_stage_layout = false
	save_button.stage_rect = _action_rect(433)
	save_button.configure(tr("PROFILE_SAVE"), FONTS.display_button_font_size(20))
	save_button.set_color_preset(LONG.ColorPreset.ORANGE)
	save_button.drop_shadow_enabled = true
	save_button.pressed.connect(_save_draft.bind(false))
	_form.add_child(save_button)
	_select_page(Page.AVATARS)
	_select_color(maxi(COLORS.find(frame_color), 0))
	_update_name_action(nickname.get_line_edit().text)

func _initialize_nickname() -> void:
	var initial_name: String = GameState.get_player_profile().nickname
	_shown_name = initial_name
	# Opening a legacy profile must not turn an appearance edit into a rename.
	nickname.configure(initial_name, maxi(initial_name.length(), NICKNAME_MAX_LENGTH), roundi(26 * 1.2))
	var edit: LineEdit = nickname.get_line_edit()
	# Filter before limiting length, so discarded pasted characters use no slots.
	edit.max_length = 0
	edit.text_changed.connect(_on_nickname_text_changed)
	edit.gui_input.connect(_on_nickname_navigation)
	edit.focus_exited.connect(func(): _nickname_pending_space_after = "")
	GameState.profile_changed.connect(_refresh_automatic_nickname)

func _make_tile(index: int, badge_name: String, border := Color.WHITE) -> Button:
	var tile := AVATAR.new()
	tile.position = Vector2(50 + (index % 3) * 116, 202 + floori(index / 3.0) * 111)
	tile.size = Vector2(92, 92)
	tile.portrait_enabled = false
	tile.configure_profile_appearance(tile.size.x)
	tile.frame_color = border
	_form.add_child(tile)
	var badge := TextureRect.new()
	badge.name = badge_name
	badge.texture = load(CHECK_PATH)
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.position = Vector2(65, 65)
	badge.size = Vector2(34, 34)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	OUTLINE.apply(badge, badge.texture)
	tile.add_child(badge)
	return tile

func _action_rect(y: float) -> Rect2:
	var width := float(popup_style["long_button_width"])
	return Rect2((FORM_SIZE.x - width) * 0.5, y, width, 56)

func _build_rename() -> void:
	set_process(false)
	var bounds := Rect2(28, 180, FORM_SIZE.x, float(popup_style["top_trim"]) + 310)
	var bottom := bounds.end.y
	if !rename_only:
		bottom += float(popup_style["close_gap"]) + float(popup_style["close_size"])
	var cancel := Callable() if rename_only else _close_rename
	_rename_popup = POPUP.open(self, "RenamePopup", RENAME_GROUP, &"portrait_modal_popup",
		layer + 1, cancel, bounds.position.y, bottom, _root.theme, FONTS.regular_font(),
		float(popup_style["dim_alpha"]), 0.18, false, Callable(), true)
	if !rename_only and is_instance_valid(host):
		host._stage_popup_coin_balance_above_dimmer(_rename_popup.popup_root, Callable(), _return_from_coin_store, true)
	_rename_close = POPUP.build_shell(_rename_popup.stage, popup_style, bounds, tr("PROFILE_RENAME"), cancel,
		28, PALETTE.UI_BLUE, PALETTE.UI_BLUE_DARK, PALETTE.ACCENT_ORANGE, "", !rename_only)
	_rename_popup.set_prepared_close_button(_rename_close, popup_style)
	_rename_popup.stage.open_bounce_finished.connect(_layout)
	_rename_card.stage_rect = Rect2(28, bounds.end.y - 310, FORM_SIZE.x, 310)
	_rename_popup.stage.add_child(_rename_card)
	var keys := ["PROFILE_NAME_RULE", "PROFILE_NAME_CHARS"]
	for i in range(keys.size()):
		var label := Label.new()
		label.text = tr(keys[i])
		label.position = Vector2(0, 137 + i * 29)
		label.size = Vector2(424, 36)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", FONTS.keyboard_font())
		label.add_theme_font_size_override("font_size", 22)
		label.add_theme_color_override("font_color", Color.WHITE)
		TEXT_STYLE.apply_regular_display(label)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rename_card.add_child(label)
	nickname = NickInput.new()
	nickname.name = "ProfileNicknameInput"
	nickname.stage_rect = Rect2(40, 53, 344, 62.4)
	var marker := WORD_MARKER._stage_portrait_result_word_marker(Vector2(252, 42), true)
	marker.scale = Vector2(1.2, 1.6)
	marker.position = Vector2(23.2, (nickname.stage_rect.size.y - 42 * marker.scale.y) * 0.5)
	nickname.add_child(marker)
	nickname.set_marker_node(marker)
	_rename_card.add_child(nickname)
	nickname.set_marker_tint(PALETTE.MARKER_INFO)
	_save_name_button.name = "SaveName"
	_save_name_button.use_stage_layout = false
	_save_name_button.stage_rect = Rect2(20, 229, 318, 56)
	_save_name_button.configure(tr("PROFILE_SAVE"), FONTS.display_button_font_size(20))
	_save_name_button.set_color_preset(LONG.ColorPreset.GREEN)
	_save_name_button.drop_shadow_enabled = true
	_save_name_button.pressed.connect(_save_draft.bind(true))
	_rename_card.add_child(_save_name_button)
	var random_button := ROUND.new()
	random_button.name = "RandomizeName"
	random_button.use_stage_layout = false
	random_button.stage_rect = Rect2(348, 229, 56, 56)
	random_button.configure_texture(RANDOM_ICON, Vector2(50, 50))
	random_button.set_color_preset(ROUND.ColorPreset.BLUE)
	random_button.drop_shadow_enabled = true
	random_button.icon_shadow_enabled = true
	random_button.tooltip_text = tr("PROFILE_RANDOM_NAME")
	random_button.pressed.connect(_randomize_name)
	_rename_card.add_child(random_button)

func _randomize_name() -> void:
	if _saving or _closing or !_rename_popup.popup_root.visible:
		return
	var edit: LineEdit = nickname.get_line_edit()
	if edit.has_ime_text():
		edit.cancel_ime()
	_nickname_pending_space_after = ""
	edit.text = NICKNAMES.random_name(Database.interface_language, edit.text)
	edit.caret_column = edit.text.length()
	_on_nickname_text_changed(edit.text)
	_sync_android_keyboard(edit)

func _open_rename() -> void:
	if _closing or _saving or _rename_popup.popup_root.visible:
		return
	var edit: LineEdit = nickname.get_line_edit()
	_update_name_action(edit.text)
	if is_instance_valid(host):
		host._play_popup_open_sound()
	_rename_popup.present_prepared(false, !rename_only, !rename_only)
	set_process(true)
	_layout()
	# Finish dispatching the opening tap before starting the Android IME session.
	_start_rename_input.call_deferred()

func _start_rename_input() -> void:
	if _closing or _saving or !nickname.is_visible_in_tree():
		return
	var edit: LineEdit = nickname.get_line_edit()
	if edit.has_focus() or _nickname_filter_pending or _nickname_changed:
		return
	edit.deselect()
	edit.caret_column = edit.text.length()
	edit.grab_focus()
	if !edit.is_editing():
		edit.edit()
	_sync_android_keyboard(edit)

func _sync_android_keyboard(edit: LineEdit) -> void:
	# Android sends Backspace only while its own input buffer has text before the caret.
	if OS.get_name() != "Android" or !edit.has_focus() or !edit.is_editing():
		return
	DisplayServer.virtual_keyboard_show(edit.text, edit.get_global_rect(),
		DisplayServer.KEYBOARD_TYPE_DEFAULT, -1, edit.caret_column)

func _close_rename() -> void:
	if _saving or !_rename_popup.popup_root.visible or (rename_only and !GameState.tournament_intro_completed):
		return
	var edit: LineEdit = nickname.get_line_edit()
	edit.release_focus()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()
	if rename_only:
		_closing = true
		POPUP.remove_group(get_parent(), RENAME_GROUP, 0.14)
		queue_free()
		return
	POPUP.remove_group(self, RENAME_GROUP, 0.14)
	set_process(false)
	_nickname_pending_space_after = ""
	_nickname_filter_pending = false
	_nickname_changed = false
	_refresh_automatic_nickname()

func _select_page(index: int, animate := false) -> void:
	if _saving or _closing:
		return
	for i in range(_tabs.size()):
		TABS.select(_tabs[i], i == index, animate)
	for tile in _portraits:
		tile.visible = index == Page.AVATARS
	for swatch in _swatches:
		swatch.visible = index == Page.FRAMES

func _select_avatar(id: int) -> void:
	if _saving or _closing:
		return
	selected_character = id
	_update_appearance()

func _refresh_automatic_nickname() -> void:
	_update_appearance()
	var edit: LineEdit = nickname.get_line_edit()
	if _rename_popup.popup_root.visible and (_nickname_changed or edit.text != _shown_name or _nickname_has_ime_text()):
		_update_name_action(edit.text)
		return
	_shown_name = GameState.get_player_profile().nickname
	_nickname_pending_space_after = ""
	if edit.text != _shown_name:
		# A late server suffix can arrive after the keyboard has opened.
		# Assigning LineEdit.text resets the caret to the beginning.
		var caret := edit.caret_column
		var at_end := caret == edit.text.length()
		edit.text = _shown_name
		edit.caret_column = _shown_name.length() if at_end else mini(caret, _shown_name.length())
		_sync_android_keyboard(edit)
	nickname.set_display_text(_shown_name)
	_update_name_action(_shown_name)

func _on_nickname_text_changed(_value: String) -> void:
	var edit: LineEdit = nickname.get_line_edit()
	var value := edit.text
	var caret := edit.caret_column
	var waiting_for_word := !_nickname_pending_space_after.is_empty() \
		and value.begins_with(_nickname_pending_space_after) and caret >= _nickname_pending_space_after.length()
	if waiting_for_word and !PROFILE.filter_name_input(value.substr(_nickname_pending_space_after.length())).is_empty():
		# A separator appears only once there is a word on both sides of it.
		value = _nickname_pending_space_after + " " + value.substr(_nickname_pending_space_after.length())
		caret += 1
		waiting_for_word = false
	var filtered: String = PROFILE.filter_name_input(value)
	nickname.set_display_text(filtered)
	# Never reset the native buffer/caret during an active keyboard composition.
	_nickname_filter_pending = _nickname_has_ime_text()
	if _nickname_filter_pending:
		_update_name_action(filtered)
		return
	if value.ends_with(" ") and caret == value.length() and !filtered.is_empty() and filtered.length() < PROFILE.NAME_MAX_LENGTH - 1:
		_nickname_pending_space_after = filtered
	elif !waiting_for_word or filtered != _nickname_pending_space_after:
		_nickname_pending_space_after = ""
	if filtered != edit.text:
		caret = mini(filtered.length(), PROFILE.filter_name_input(value.left(caret), true).length())
		edit.text = filtered
		edit.caret_column = caret
	_nickname_changed = _nickname_changed or filtered != _shown_name
	_update_name_action(filtered)

func _on_nickname_navigation(event: InputEvent) -> void:
	if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventKey and event.pressed and event.keycode in [KEY_BACKSPACE, KEY_DELETE, KEY_LEFT, KEY_RIGHT, KEY_HOME, KEY_END]):
		_nickname_pending_space_after = ""

func _nickname_has_ime_text() -> bool:
	return nickname.get_line_edit().has_ime_text()

func _update_name_action(value: String) -> void:
	if _saving:
		return
	var current := GameState.get_player_profile()
	var candidate := PROFILE.trim_name_spaces(value)
	var allowed: bool = rename_only if candidate == current.nickname else PROFILE.valid_custom_name(candidate)
	_save_name_button.button_disabled = !allowed or _nickname_has_ime_text()
	_refresh_name_offer()

func _update_appearance() -> void:
	if _saving:
		return
	var current := GameState.get_player_profile()
	if _selected_color_index >= 0:
		_preview.preview(current.nickname, selected_character, _selected_color_index + 1)
		for i in range(_portraits.size()):
			var tile := _portraits[i]
			var selected: bool = tile.get_meta("character_id") == selected_character
			tile.get_node("Selected").visible = selected
			var color := frame_color if selected else PALETTE.UI_BLUE_LIGHT_BORDER
			for state in ["normal", "hover", "pressed", "disabled", "focus"]:
				(tile.get_theme_stylebox(state) as StyleBoxFlat).border_color = color
	if is_instance_valid(save_button):
		save_button.button_disabled = selected_character == int(current.character_id) and _selected_color_index + 1 == int(current.frame_id)

func _refresh_name_offer() -> void:
	var cost := DESIGN.get_int("economy.profile_name_change_cost") if GameState.player_name_free_change_used and !rename_only else 0
	if cost != _displayed_save_cost:
		_displayed_save_cost = cost
		if is_instance_valid(_purchase_content):
			_purchase_content.free()
		_purchase_price = null
		_save_name_button.set_color_preset(LONG.ColorPreset.GREEN if cost == 0 else LONG.ColorPreset.ORANGE)
		_save_name_button.button_text = tr("PROFILE_SAVE") if cost == 0 else ""
		if cost > 0 and is_instance_valid(host):
			_purchase_content = Control.new()
			_purchase_content.name = "ProfileSavePrice"
			_purchase_content.size = _save_name_button.size
			_purchase_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_save_name_button.add_child(_purchase_content)
			var row: Dictionary = host._stage_portrait_popup_coin_purchase_content(_purchase_content, tr("PROFILE_SAVE"), cost)
			_purchase_price = row.price
	if is_instance_valid(_purchase_price):
		_purchase_price.add_theme_color_override("font_color", Color.WHITE if GameState.get_soft_currency() >= cost else PALETTE.PRICE_ERROR)
		FADE.set_opacity(_purchase_content, PALETTE.DISABLED_OPACITY if _save_name_button.button_disabled else 1.0)

func _on_balance_changed(_balance: int) -> void:
	_update_name_action(nickname.get_line_edit().text)

func _return_from_coin_store() -> void:
	if !_closing:
		_update_name_action(nickname.get_line_edit().text)

func _save_draft(rename: bool) -> void:
	if _closing or _saving or rename != _rename_popup.popup_root.visible or (is_instance_valid(host) and host._portrait_coin_store_active):
		return
	var value: String = PROFILE.trim_name_spaces(nickname.get_line_edit().text)
	if rename:
		_update_name_action(value)
	else:
		_update_appearance()
	if (_save_name_button if rename else save_button).button_disabled:
		return
	var current := GameState.get_player_profile()
	if rename and !rename_only and GameState.get_player_name_change_cost(value) > GameState.get_soft_currency():
		if is_instance_valid(host):
			nickname.get_line_edit().release_focus()
			if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
				DisplayServer.virtual_keyboard_hide()
			host._open_coin_store(_return_from_coin_store)
		return
	if is_instance_valid(host) and is_instance_valid(host._portrait_ad_toast):
		host._portrait_ad_toast.hide_message()
	_set_saving(true)
	var service: Node = profile_service if is_instance_valid(profile_service) else Leaderboard
	# Each dialog commits only its own fields, even when the other draft differs.
	_wait_for_profile_sync(weakref(self), service, value if rename else current.nickname,
		current.character_id if rename else selected_character,
		current.frame_id if rename else _selected_color_index + 1, rename)

static func _wait_for_profile_sync(editor_ref: WeakRef, service: Node, value: String,
	character_id: int, frame_id: int, nickname_changed: bool) -> void:
	var success: bool = await GameState.save_player_profile_and_wait(value, character_id,
		frame_id, nickname_changed, service, editor_ref.get_ref(), editor_ref.get_ref().rename_only)
	var editor: Node = editor_ref.get_ref()
	if is_instance_valid(editor) and editor.is_inside_tree() and !editor.is_queued_for_deletion() and !editor._closing:
		editor._finish_save(success, nickname_changed)

func _set_saving(value: bool) -> void:
	_saving = value
	if value:
		_lock_save_inputs()
		nickname.get_line_edit().release_focus()
		if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
			DisplayServer.virtual_keyboard_hide()
		if is_instance_valid(_purchase_content):
			_purchase_content.hide()
		var action: Control = _save_name_button if _rename_popup.popup_root.visible else save_button
		action.button_text = tr("PROFILE_SAVING")
	else:
		_restore_save_inputs()
		if is_instance_valid(save_button):
			save_button.button_text = tr("PROFILE_SAVE")
		_displayed_save_cost = -1
		_update_appearance()
		_update_name_action(nickname.get_line_edit().text)

func _lock_save_inputs() -> void:
	_save_input_states.clear()
	for node: Node in find_children("*", "", true, false):
		var property: StringName
		if node is StageLongButton or node is StageRoundButton:
			property = &"button_disabled"
		elif node is BaseButton:
			property = &"disabled"
		elif node is LineEdit:
			property = &"editable"
		else:
			continue
		_save_input_states.append({"target": weakref(node), "property": property, "previous": node.get(property)})
		node.set(property, property != &"editable")

func _restore_save_inputs() -> void:
	for state: Dictionary in _save_input_states:
		var target: Node = state.target.get_ref()
		if is_instance_valid(target):
			target.set(state.property, state.previous)
	_save_input_states.clear()

func _finish_save(success: bool, rename: bool) -> void:
	_set_saving(false)
	if success:
		if rename:
			_close_rename()
		else:
			close()
		if is_instance_valid(host):
			host._show_portrait_status_toast(tr("PROFILE_NAME_SAVED" if rename else "PROFILE_SAVE_SUCCESS"), true)
	elif is_instance_valid(host):
		host._show_portrait_status_toast(tr("PROFILE_SAVE_FAILED"))

func _select_color(index: int) -> void:
	if _saving:
		return
	if index == _selected_color_index:
		return
	_selected_color_index = index
	frame_color = COLORS[index]
	for i in range(_swatches.size()):
		_swatches[i].get_node("SelectionCheck").visible = i == index
	_update_appearance()

func _process(_delta: float) -> void:
	if _nickname_filter_pending and !_closing and !_nickname_has_ime_text():
		_on_nickname_text_changed(nickname.get_line_edit().text)
	if _rename_popup.popup_root.visible and !_closing and (_root.get_viewport_rect().size != _last_viewport or _keyboard_height() != _last_keyboard_height):
		_layout()

func _keyboard_height() -> int:
	return DisplayServer.virtual_keyboard_get_height() if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) else 0

func _layout() -> void:
	var viewport := _root.get_viewport_rect().size
	_last_viewport = viewport
	_last_keyboard_height = _keyboard_height()
	var keyboard := float(_last_keyboard_height) * viewport.y / maxf(get_window().size.y, 1)
	if !_rename_popup.popup_root.visible:
		return
	var stage: PopupStageCenter = _rename_popup.stage
	stage._sync_to_viewport()
	if keyboard > 0:
		var available := viewport.y - keyboard
		var card := _rename_card.get_global_rect()
		var shift := maxf(0, card.end.y + 8 - available)
		stage.position.y -= minf(shift, maxf(0, card.position.y - 8))

func close() -> void:
	if _closing or _saving:
		return
	if _rename_popup.popup_root.visible:
		_close_rename()
		return
	if rename_only:
		return
	_closing = true
	_stage.cancel_open_bounce()
	POPUP.spawn_fade_out(get_parent(), self, _dimmer, host.MODAL_DIMMER_FADE_OUT_DURATION if is_instance_valid(host) else 0.14)
	queue_free()

func _unhandled_key_input(event: InputEvent) -> void:
	if is_instance_valid(host) and host._portrait_coin_store_active:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

func _exit_tree() -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()
