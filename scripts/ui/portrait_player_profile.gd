extends Control
## Logical 480-unit body: centered identity stays fixed; statistics scroll.
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const TEXT_STYLE = preload("res://scripts/ui/button_text_style.gd")
const SCROLL = preload("res://scripts/ui/leaderboard_scroll.gd")
const IDENTITY = preload("res://scripts/ui/profile_identity.gd")
const LAYOUT = preload("res://scripts/ui/portrait_stage_layout.gd")
const LINE_ICON = preload("res://scripts/ui/profile_line_icon.gd")
const EDITOR = preload("res://scripts/ui/profile_editor_popup.gd")
const STAT_KEYS := ["levels_completed", "hard_levels_completed", "quizzes_solved", "words_solved"]
const ROW_HEIGHT := 64
var identity: Control
var statistics_scroll: ScrollContainer
var _values: Dictionary = {}
var _editor: CanvasLayer
var editor_style: Dictionary = {}
var host: Node

func _ready() -> void:
	name = "PlayerProfileBody"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	identity = IDENTITY.new()
	identity.name = "PlayerIdentity"
	identity.position = Vector2(18, 30)
	identity.size = IDENTITY.BLOCK_SIZE
	identity.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(identity)
	_add_identity_paper()
	identity.build(host, _open_editor)
	statistics_scroll = SCROLL.new()
	statistics_scroll.name = "ProfileStatisticsScroll"
	statistics_scroll.position = Vector2(18, 184)
	add_child(statistics_scroll)
	var panel_size := Vector2(444, 20 + STAT_KEYS.size() * ROW_HEIGHT)
	var panel := _panel(null, Rect2(Vector2.ZERO, panel_size), PALETTE.UI_BLUE_DARK)
	panel.name = "ProfileStatisticsList"
	panel.custom_minimum_size = panel_size
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for index in range(STAT_KEYS.size()):
		_stat_row(panel, STAT_KEYS[index], index)
	# Build all five text layers once, with final alignment, values and sizes.
	refresh()
	for value: Label in _values.values():
		TEXT_STYLE.apply_regular_display(value)
	statistics_scroll.set_list(panel)
	resized.connect(_layout)
	visibility_changed.connect(_close_editor_if_hidden)
	GameState.profile_changed.connect(refresh)
	_layout()

func _add_identity_paper() -> void:
	var surface: TextureRect = identity.add_paper(Vector2(LAYOUT.PORTRAIT_STAGE_SIZE.x, identity.size.y))
	get_viewport().size_changed.connect(_fit_paper_width.bind(surface))
	_fit_paper_width(surface)

func _fit_paper_width(surface: TextureRect) -> void:
	var screen := get_viewport_rect().size
	# Extend past the screen so the mask's antialiased sides stay offscreen.
	var width := screen.x / LAYOUT.fit_scale(screen) + 2.0
	surface.position.x = (identity.size.x - width) * 0.5
	surface.scale.x = width / surface.size.x

func _stat_row(parent: Control, key: String, index: int) -> void:
	var row := Control.new()
	row.name = "ProfileStat_" + key
	row.position = Vector2(0, 10 + index * ROW_HEIGHT)
	row.size = Vector2(444, ROW_HEIGHT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	_vector_icon(row, key, Rect2(18, 18, 28, 28))
	var description := _label(row, Rect2(60, 4, 274, 56), tr("PROFILE_STAT_" + key.to_upper()), 20)
	description.name = "StatDescription"
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	TEXT_STYLE.apply_regular_display(description)
	var value := _label(row, Rect2(344, 4, 82, 56), "", 26)
	value.name = "StatValue"
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_values[key] = value
	if index < STAT_KEYS.size() - 1:
		var rule := ColorRect.new()
		rule.name = "StatDivider"
		rule.position = Vector2(18, ROW_HEIGHT - 1)
		rule.size = Vector2(408, 2)
		rule.color = PALETTE.UI_BLUE_RULE
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(rule)

func refresh() -> void:
	if identity == null:
		return
	identity.preview(GameState.player_name, int(GameState.settings[5]), GameState.player_frame_id)
	var totals := GameState.get_profile_statistics()
	for key: String in _values:
		var label: Label = _values[key]
		var text := str(totals.get(key, 0))
		if label.text == text:
			continue
		label.text = text
		var font := label.get_theme_font("font")
		var font_size := 26
		while font_size > 12 and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > label.size.x:
			font_size -= 1
		if label.get_theme_font_size("font_size") != font_size:
			label.add_theme_font_size_override("font_size", font_size)

func _layout() -> void:
	statistics_scroll.size = Vector2(444, maxf(40, size.y - statistics_scroll.position.y))

func _open_editor() -> void:
	if is_instance_valid(_editor):
		return
	_editor = EDITOR.new()
	_editor.host = host
	_editor.popup_style = editor_style
	add_child(_editor)

func _close_editor_if_hidden() -> void:
	if !is_visible_in_tree() and is_instance_valid(_editor):
		_editor.queue_free()

func _panel(parent: Control, rect: Rect2, color: Color) -> Panel:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(14)
	panel.add_theme_stylebox_override("panel", style)
	if parent != null:
		parent.add_child(panel)
	return panel

func _label(parent: Control, rect: Rect2, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.position = rect.position
	label.size = rect.size
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", FONTS.keyboard_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color.WHITE)
	parent.add_child(label)
	return label

func _vector_icon(parent: Control, kind: String, rect: Rect2) -> void:
	var icon := LINE_ICON.new()
	icon.kind = kind
	icon.position = rect.position
	icon.size = rect.size
	parent.add_child(icon)
