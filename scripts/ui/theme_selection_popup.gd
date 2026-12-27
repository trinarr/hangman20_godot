class_name ThemeSelectionPopup
extends RefCounted
## Owns one picker and its cards. Main retains the campaign and payment actions.
var popup: CanvasLayer
var key: Array
var seed: int
var opening: Callable
var _host: Node
var level: int = -1
var selection: int = -1
var panels: Dictionary = {}
var stage: Control = null
var nodes: Array[Node] = []
var play: Control = null
var refresh: Control = null
var refresh_visuals: Array[CanvasItem] = []
var badge: Dictionary = {}
var visuals: Array = []
var can_reroll := false
var _pending_cards: Array = []

func _prepare_card() -> void:
	if _pending_cards.is_empty() or !is_instance_valid(popup) or popup.is_queued_for_deletion() or !popup.is_inside_tree():
		return
	var index := visuals.size()
	_build_cards(level, _pending_cards, 256.0, index, index + 1)
	if visuals.size() < _pending_cards.size():
		popup.get_tree().process_frame.connect(_prepare_card, CONNECT_ONE_SHOT)
	else:
		_pending_cards = []

func _select(index: int) -> void:
	if _host._picker == self:
		_host._select_single_player_popup_theme(level, visuals[index].theme_index)

func _press(index: int, pressed: bool) -> void:
	if _host._picker == self:
		_host._set_single_player_popup_theme_card_pressed(visuals[index].theme_index, pressed)

func present(resume: bool) -> void:
	popup.process_mode = Node.PROCESS_MODE_INHERIT
	popup.present_prepared(resume)

func suspend() -> void:
	# Closing can interrupt a reel, bounce or press. Resume from a settled
	# layout even when the next open happens in the same frame.
	for visual: Dictionary in visuals:
		for control: Control in _host._single_player_popup_theme_card_press_controls(visual):
			var press := _host._optional_node_meta(control, &"theme_card_press_tween") as Tween
			if press != null:
				press.kill()
			_host._restore_single_player_popup_theme_card_press_transform(control)
		var tween := _host._optional_node_meta(visual.card, &"theme_card_selection_tween") as Tween
		if tween != null:
			tween.kill()
	_host._restore_picker_controls()
	play.show()
	popup.process_mode = Node.PROCESS_MODE_DISABLED

func cancel_opening() -> void:
	if opening.is_valid() and is_instance_valid(stage) and stage.is_connected(&"open_bounce_finished", opening):
		stage.disconnect(&"open_bounce_finished", opening)
	opening = Callable()

func update_cards(options: Array) -> void:
	if !_pending_cards.is_empty():
		_pending_cards = []
		if visuals.size() < options.size():
			_build_cards(level, options, 256.0, visuals.size())
	var first_offer: int = _host._single_player_first_offer_unlocked_theme_index(level)
	panels.clear()
	if options.size() != visuals.size():
		for node: Node in nodes:
			stage.remove_child(node)
			node.queue_free()
		nodes.clear()
		visuals.clear()
		_build_cards(level, options, 256.0)
		return
	for i in options.size():
		var visual: Dictionary = visuals[i]
		var theme: int = options[i]
		panels[theme] = visual.card
		if is_instance_valid(visual.new_badge) and theme != first_offer:
			visual.new_badge.queue_free()
			visual.new_badge = null
			visual.new_badge_label = null
		elif theme == first_offer and !is_instance_valid(visual.new_badge):
			_add_ribbon(visual)
		if theme == visual.theme_index:
			continue
		visual.theme_index = theme
		visual.theme_label.text = Database.get_theme_name(theme).to_upper()
		var texture: Texture2D = _host._theme_icon_texture(theme)
		visual.theme_icon.texture = texture
		_host.UI_MATERIALS.OUTLINE.apply(visual.theme_icon, texture, _host.UI_MATERIALS.OUTLINE.THEME_SELECTION_UNITS)

func build(host: Node, level_index: int, options: Array, selected_theme: int, retry_after_loss: bool,
		return_to_menu_on_close: bool, prepare_only: bool = false, stagger_cards: bool = false) -> void:
	_host = host
	level = level_index
	selection = selected_theme
	var theme_selection_locked: bool = _host._single_player_theme_selection_is_locked(level_index)
	var close_action := Callable(_host, "_remove_single_player_theme_popup")
	if retry_after_loss:
		close_action = Callable(_host, "_close_single_player_retry_popup")
	elif return_to_menu_on_close:
		close_action = Callable(_host, "_close_single_player_theme_popup_to_menu")
	var previous_content: Control = _host._portrait_popup_begin(
		"SinglePlayerLevelPopup",
		"single_player_theme_popup",
		135,
		close_action,
		118.0,
		568.0 + _host._portrait_popup_extra_bottom_space(),
		true,
		Callable(_host, "_return_to_single_player_theme_popup").bind(
			level_index,
			retry_after_loss,
			selected_theme,
			return_to_menu_on_close
		),
		!theme_selection_locked, _host.PORTRAIT_POPUP_DIM_ALPHA, prepare_only
	)
	stage = _host.content
	var rect: Rect2 = _host._portrait_popup_with_bottom_space(Rect2(24.0, 118.0, 432.0, 450.0))
	var challenge_level: bool = _host._single_player_is_bonus_level(level_index)
	_host._portrait_popup_shell(
		rect,
		("%s %d" % [_host._single_player_level_label(), _host.PORTRAIT_GAME_DESIGN.display_level_number(level_index)]).to_upper(),
		close_action,
		29,
		_host.PORTRAIT_BLUE,
		_host.PORTRAIT_DARK_BLUE,
		_host.PORTRAIT_ORANGE,
		tr("CHALLENGE_SHORT_LABEL") if challenge_level else "",
		!theme_selection_locked
	)
	var instruction_label: Label = _host._stage_popup_body_label(
		Rect2(44.0, 208.0, 392.0, 38.0),
		_host._single_player_choose_theme_label().to_upper()
	)
	instruction_label.clip_text = false
	var card_y: float = 256.0
	# Place the reroll/ad control in the same bottom CTA row as the orange Play
	# button. The row spans the popup's full content width. The round control uses
	# exactly the same visible height as the orange button.
	var bottom_button_height: float = 56.0 * _host.PORTRAIT_POPUP_BUTTON_UNIFORM_SCALE
	var bottom_button_y: float = rect.end.y - _host.PORTRAIT_POPUP_BOTTOM_BUTTON_GAP - bottom_button_height
	var bottom_row_left: float = rect.position.x + 20.0
	var bottom_row_right: float = rect.end.x - 20.0
	var bottom_row_gap: float = 10.0
	var refresh_button_size := Vector2.ONE * bottom_button_height
	var refresh_button_rect := Rect2(
		Vector2(bottom_row_right - refresh_button_size.x, bottom_button_y),
		refresh_button_size
	)
	var play_button_rect := Rect2(
		Vector2(bottom_row_left, bottom_button_y),
		Vector2(
			refresh_button_rect.position.x - bottom_row_gap - bottom_row_left,
			bottom_button_height
		)
	)
	can_reroll = _host._single_player_can_reroll_themes(level_index)
	refresh = null
	badge = {}
	refresh_visuals.clear()
	if !can_reroll:
		play_button_rect.position.x = rect.get_center().x - play_button_rect.size.x * 0.5
	else:
		var refresh_button: Control = _host._stage_round_icon_button(
			refresh_button_rect,
			Callable(_host, "_refresh_single_player_theme_popup").bind(level_index),
			_host.SINGLE_PLAYER_REFRESH_ICON,
			Vector2.ONE * 27.0 * _host.STAGE_ROUND_BUTTON_SCRIPT.NAV_CANVAS_SCALE * _host.PORTRAIT_SINGLE_PLAYER_REFRESH_BUTTON_SCALE,
			false
		)
		refresh = refresh_button
		# Theme reroll uses the standard round-button shadow profile (4/3 px),
		# not the compact top-bar/settings profile.
		refresh_button.set("drop_shadow_enabled", true)
		refresh_button.z_index = 15
		var refresh_price_badge_size := Vector2(44.0, 22.0)
		var refresh_price_badge_rect := Rect2(
			Vector2(
				refresh_button.size.x - refresh_price_badge_size.x * 0.82,
				-refresh_price_badge_size.y * 0.18
			),
			refresh_price_badge_size
		)
		var refresh_ad_badge_size := Vector2(
			_host.PORTRAIT_GAME_HINT_COUNTER_SIZE,
			_host.PORTRAIT_GAME_HINT_COUNTER_SIZE
		)
		var refresh_ad_badge_rect := Rect2(
			Vector2(
				refresh_button.size.x - refresh_ad_badge_size.x * 0.82,
				-refresh_ad_badge_size.y * 0.18
			),
			refresh_ad_badge_size
		)
		badge = _host._create_portrait_button_badge(
			refresh_button,
			{
				"coin_rect": refresh_price_badge_rect,
				"ad_rect": refresh_ad_badge_rect,
				"free_rect": refresh_ad_badge_rect,
				"price": _host.SINGLE_PLAYER_THEME_REFRESH_COST,
				"price_font_size": 13,
				"price_font": _host.UI_BUTTON_FONT,
				"ad_icon_scale": 1.4025,
				"panel_shader_shadow": true,
				"panel_shader_shadow_states": [
					_host.PORTRAIT_BUTTON_BADGE_STATE_COINS,
					_host.PORTRAIT_BUTTON_BADGE_STATE_AD,
				],
				"panel_shadow_enabled": false,
				"state": _host.PORTRAIT_BUTTON_BADGE_STATE_COINS,
			}
		)
		refresh_visuals.append(refresh_button)
		if !prepare_only:
			_host._update_single_player_theme_reroll_badge()
			_host._update_single_player_theme_reroll_button_state()
	if stagger_cards and prepare_only and !options.is_empty():
		_pending_cards = options.duplicate()
		stage.get_tree().process_frame.connect(_prepare_card, CONNECT_ONE_SHOT)
	else:
		_build_cards(level_index, options, card_y)

	play = _host._stage_main_button(
		play_button_rect,
		Callable(_host, "_start_single_player_popup_level").bind(level_index),
		_host._single_player_theme_start_label(),
		_host._portrait_popup_font_size(18),
		selected_theme < 0,
		0.32,
		false,
		false,
		false,
		_host.LONG_BUTTON_COLOR_ORANGE
	)
	play.set("drop_shadow_enabled", true)
	play.set("attention_bounce_enabled", false)
	popup = _host.content.get_parent().get_parent() as CanvasLayer
	_host.content = previous_content
	if prepare_only:
		popup.process_mode = Node.PROCESS_MODE_DISABLED

# Return the left/right ink bounds relative to a left-aligned text origin.
# Shape the full string so kerning, ligatures, RTL and fallback fonts agree
# with Label; individual character widths are not sufficient here.
func _theme_badge_text_horizontal_bounds(
	text: String, font: Font, font_size: int, language: String
) -> Vector2:
	var line := TextLine.new()
	line.direction = TextServer.DIRECTION_AUTO
	line.add_string(text, font, font_size, language)
	var line_width: float = line.get_size().x
	var text_server: TextServer = TextServerManager.get_primary_interface()
	var left: float = INF
	var right: float = -INF
	var pen_x: float = 0.0
	for glyph: Dictionary in text_server.shaped_text_get_glyphs(line.get_rid()):
		var glyph_font: RID = glyph["font_rid"]
		var points := PackedVector3Array()
		if glyph_font.is_valid():
			var contours: Dictionary = text_server.font_get_glyph_contours(
				glyph_font, int(glyph["font_size"]), int(glyph["index"])
			)
			points = contours.get("points", PackedVector3Array())
		var glyph_offset: Vector2 = glyph["offset"]
		for _repeat_index: int in range(int(glyph["repeat"])):
			var origin_x: float = pen_x + glyph_offset.x
			if points.is_empty():
				# Bitmap/missing glyphs have no vector outline. Reserve their
				# advance rather than dropping them from the ribbon's width.
				left = minf(left, origin_x)
				right = maxf(right, origin_x + float(glyph["advance"]))
			else:
				for point: Vector3 in points:
					left = minf(left, origin_x + point.x)
					right = maxf(right, origin_x + point.x)
			pen_x += float(glyph["advance"])
	if left == INF:
		return Vector2(0.0, line_width)
	return Vector2(left, right)

func _build_cards(
	level_index: int,
	options: Array,
	card_y: float, first: int = 0, end: int = -1
) -> void:

	if stage == null or !is_instance_valid(stage):
		return
	var previous_content: Control = _host.content
	_host.content = stage
	var first_card_node_index: int = _host.content.get_child_count()
	var authored_card_size := Vector2(128.0, 202.0)
	var card_gap: float = 12.0
	var card_row_left: float = 44.0
	var card_row_right: float = 436.0
	var target_card_width: float = (card_row_right - card_row_left - card_gap * 2.0) / 3.0
	var card_scale: float = target_card_width / authored_card_size.x
	var card_size := Vector2(target_card_width, authored_card_size.y * 0.9975 * card_scale)
	var challenge_level: bool = _host._single_player_is_bonus_level(level_index)
	var first_offer_theme: int = _host._single_player_first_offer_unlocked_theme_index(level_index)
	var card_fill: Color = (
		_host.PORTRAIT_CHALLENGE_THEME_CARD
		if challenge_level
		else _host.PORTRAIT_UI_PALETTE.THEME_CARD
	)
	var card_border: Color = (
		_host.PORTRAIT_CHALLENGE_POPUP_HEADER
		if challenge_level
		else _host.PORTRAIT_RULE
	)
	for option_index in range(first, options.size() if end < 0 else end):
		var theme_index: int = int(options[option_index])
		var card_rect := Rect2(
			card_row_left + float(option_index) * (card_size.x + card_gap),
			card_y + (authored_card_size.y - card_size.y) * 0.5,
			card_size.x,
			card_size.y
		)
		var card: Control = _host._stage_panel(
			card_rect,
			card_fill,
			18.0,
			card_border,
			2.0
		)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Reserve a layer between the popup body and the card for ribbon folds.
		card.z_index = 1
		panels[theme_index] = card
		var theme_icon: Control = null
		var theme_glow: Control = null
		var theme_icon_texture: Texture2D = _host._theme_icon_texture(theme_index)
		var theme_icon_rect := Rect2()
		if theme_icon_texture != null:
			var theme_icon_size: Vector2 = Vector2.ONE * _host.PORTRAIT_SINGLE_PLAYER_THEME_CARD_ICON_SIZE
			theme_icon_rect = Rect2(
				card_rect.position + Vector2(
					(card_rect.size.x - theme_icon_size.x) * 0.5,
					35.0
				),
				theme_icon_size
			)
			var theme_glow_size: Vector2 = theme_icon_size * _host.PORTRAIT_SINGLE_PLAYER_THEME_CARD_GLOW_SCALE
			var theme_glow_rect := Rect2(
				theme_icon_rect.get_center() - theme_glow_size * 0.5,
				theme_glow_size
			)
			theme_glow = _host._stage_final_reward_glow(theme_glow_rect, Color.WHITE)
			if theme_glow.get_parent() != null and theme_glow.get_parent() is CanvasItem:
				(theme_glow.get_parent() as CanvasItem).z_index = 11
			theme_glow.modulate = Color(
				1.0,
				1.0,
				1.0,
				_host.PORTRAIT_SINGLE_PLAYER_THEME_CARD_INACTIVE_GLOW_ALPHA
			)
			theme_icon = _host._stage_texture(theme_icon_rect, theme_icon_texture)
			_host.UI_MATERIALS.OUTLINE.apply(theme_icon, theme_icon_texture, _host.UI_MATERIALS.OUTLINE.THEME_SELECTION_UNITS)
			theme_icon.z_index = 12
		var theme_name: String = Database.get_theme_name(theme_index).to_upper()
		var theme_name_height: float = 56.0
		var theme_name_rect := Rect2(
			Vector2(
				card_rect.position.x + 6.0,
				card_rect.end.y - theme_name_height - 18.0
			),
			Vector2(card_rect.size.x - 12.0, theme_name_height)
		)
		var theme_label: Label = _host._stage_popup_body_label(
			theme_name_rect,
			theme_name,
			18
		)
		theme_label.get_parent().set("z_index", 2)
		theme_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		theme_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		theme_label.clip_text = false
		var theme_button: Button = _host._stage_button(
			card_rect,
			_select.bind(option_index),
			""
		)
		theme_button.disabled = false
		visuals.append({
			"card": card,
			"card_rect": card_rect,
			"theme_icon_rect": theme_icon_rect,
			"theme_index": theme_index,
			"theme_glow": theme_glow,
			"theme_icon": theme_icon,
			"new_badge": null,
			"new_badge_label": null,
			"theme_label": theme_label,
			"theme_button": theme_button,
		})
		if theme_index == first_offer_theme:
			_add_ribbon(visuals.back())
		theme_button.button_down.connect(
			_press.bind(option_index, true)
		)
		theme_button.button_up.connect(
			_press.bind(option_index, false)
		)
		theme_button.mouse_exited.connect(
			_press.bind(option_index, false)
		)
	for child_index in range(first_card_node_index, _host.content.get_child_count()):
		nodes.append(_host.content.get_child(child_index))
	_host.content = previous_content

func _add_ribbon(visual: Dictionary) -> void:
	var card: Control = visual.card
	var card_rect: Rect2 = visual.card_rect
	var new_badge: Control
	var new_badge_label: Label
	var new_badge_text: String = tr("THEME_NEW_BADGE")
	var new_badge_font_size: int = 12
	var new_badge_font: Font = _host.UI_BUTTON_FONT
	new_badge_label = Label.new()
	new_badge_label.name = "ThemeNewBadgeLabel"
	new_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	new_badge_label.text = new_badge_text
	new_badge_label.language = TranslationServer.get_locale()
	new_badge_label.text_direction = Control.TEXT_DIRECTION_AUTO
	# Keep the layout origin on the physical left, including RTL locales.
	new_badge_label.layout_direction = Control.LAYOUT_DIRECTION_LTR
	new_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	new_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	new_badge_label.add_theme_font_override("font", new_badge_font)
	new_badge_label.add_theme_font_size_override("font_size", new_badge_font_size)
	new_badge_label.add_theme_color_override("font_color", Color.WHITE)
	_host.BUTTON_TEXT_STYLE_SCRIPT.apply_display(new_badge_label)
	var new_badge_ink_bounds: Vector2 = _theme_badge_text_horizontal_bounds(
		new_badge_text, new_badge_font, new_badge_font_size, new_badge_label.language
	)
	var new_badge_text_effect := new_badge_label.get_node("DisplayTextShaderEffect") as DisplayTextEffect
	var new_badge_effect_padding: Vector2 = new_badge_text_effect.get_horizontal_ink_padding()
	new_badge_ink_bounds.x -= new_badge_effect_padding.x
	new_badge_ink_bounds.y += new_badge_effect_padding.y
	var new_badge_padding: float = 6.0
	var new_badge_slant: float = 5.0
	# Pad the visible glyphs and their effect, not the font's advance box.
	# The diagonal is measured at the caption's midline, as before.
	var new_badge_ink_width: float = new_badge_ink_bounds.y - new_badge_ink_bounds.x
	var new_badge_size := Vector2(
		ceilf(new_badge_ink_width + new_badge_padding * 2.0 + new_badge_slant * 0.5),
		20.0
	)
	var new_badge_side_padding: float = (
		new_badge_size.x - new_badge_slant * 0.5 - new_badge_ink_width
	) * 0.5
	new_badge_label.size = Vector2(new_badge_size.x, new_badge_size.y)
	new_badge_label.position = Vector2(new_badge_side_padding - new_badge_ink_bounds.x, -1.0)
	var new_badge_local_position := Vector2(
		-8.0,
		card_rect.size.y * 0.10
	)
	new_badge = Control.new()
	new_badge.name = "ThemeNewBadge"
	new_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	new_badge.position = new_badge_local_position
	new_badge.size = new_badge_size
	new_badge.z_index = 16
	card.add_child(new_badge)

	var new_badge_panel := ColorRect.new()
	new_badge_panel.name = "ThemeNewBadgePanel"
	new_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	new_badge_panel.position = Vector2.ZERO
	new_badge_panel.size = new_badge_size
	new_badge.add_child(new_badge_panel)
	new_badge_panel.color = Color.WHITE
	var new_badge_material := ShaderMaterial.new()
	new_badge_material.shader = _host.THEME_NEW_BADGE_SHADER
	new_badge_material.set_shader_parameter("panel_size", new_badge_size)
	new_badge_material.set_shader_parameter("right_slant", new_badge_slant)
	new_badge_material.set_shader_parameter("top_color", _host.PORTRAIT_THEME_NEW_BADGE_FILL.lightened(0.08))
	new_badge_material.set_shader_parameter("bottom_color", _host.PORTRAIT_THEME_NEW_BADGE_FILL.darkened(0.08))
	new_badge_panel.material = new_badge_material

	# Only the shadow is clipped to the card. The ribbon and its return
	# remain free to extend outside, including during card press/reveal.
	var new_badge_shadow_clip := Control.new()
	new_badge_shadow_clip.name = "ThemeNewBadgeShadowClip"
	new_badge_shadow_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	new_badge_shadow_clip.position = -new_badge_local_position
	new_badge_shadow_clip.size = card_rect.size
	new_badge_shadow_clip.clip_contents = true
	new_badge_shadow_clip.z_index = -1
	new_badge.add_child(new_badge_shadow_clip)
	var new_badge_shadow_layers: Array[ColorRect] = _host._create_portrait_rounded_panel_extrusion_layers(
		new_badge_shadow_clip,
		"ThemeNewBadge",
		0
	)
	_host._layout_portrait_rounded_panel_extrusion_layers(
		new_badge_shadow_layers,
		new_badge_size,
		3.0
	)
	for shadow_layer: ColorRect in new_badge_shadow_layers:
		# Convert the standard ribbon-local offsets into card-local space.
		shadow_layer.position += new_badge_local_position
		shadow_layer.show_behind_parent = false
	if !new_badge_shadow_layers.is_empty():
		var new_badge_shadow_material := new_badge_shadow_layers[0].material as ShaderMaterial
		if new_badge_shadow_material != null:
			# Match the diagonal silhouette while retaining the standard shadow profile.
			new_badge_shadow_material.shader = _host.THEME_NEW_BADGE_SHADER
			new_badge_shadow_material.set_shader_parameter("panel_size", new_badge_size)
			new_badge_shadow_material.set_shader_parameter("right_slant", new_badge_slant)
			new_badge_shadow_material.set_shader_parameter("shadow_pass", true)
			new_badge_shadow_material.set_shader_parameter(
				"shadow_color",
				_host.PORTRAIT_UI_PALETTE.with_alpha(
					_host.PORTRAIT_UI_PALETTE.NAV_TEXT_SHADOW,
					_host.BADGE_SHADOW_STYLE_SCRIPT.SHADOW_ALPHA
				)
			)

	# The return folds from the exact lower-left edge behind the card.
	# Extend it under the card, whose fill/border masks the inner end.
	# show_behind_parent alone only puts it behind the ribbon, not the card.
	var new_badge_fold := Polygon2D.new()
	new_badge_fold.name = "ThemeNewBadgeFold"
	new_badge_fold.color = _host.PORTRAIT_THEME_NEW_BADGE_FOLD
	var new_badge_fold_width: float = -new_badge_local_position.x + 2.0
	new_badge_fold.polygon = PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(new_badge_fold_width, 0.0),
		Vector2(new_badge_fold_width, 6.0),
	])
	new_badge_fold.position = Vector2(0.0, new_badge_size.y - 0.5)
	new_badge_fold.z_index = -new_badge.z_index - 1
	new_badge.add_child(new_badge_fold)

	new_badge.add_child(new_badge_label)
	visual.new_badge = new_badge
	visual.new_badge_label = new_badge_label
