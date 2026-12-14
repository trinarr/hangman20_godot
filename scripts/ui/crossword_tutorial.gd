extends Control

signal changed
signal letter_requested(letter: String)

const STAGE = preload("res://scripts/ui/portrait_stage_layout.gd")
const CAT = preload("res://scripts/ui/tutorial_cat.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const EXTRA_COMMENT_AREA_HEIGHT: float = 32.0
const BUBBLE_COLOR := Color.WHITE
const BUBBLE_TAIL_TIP := Vector2(-15.16, 43.7)
const POINTER := preload("res://assets/tutorial_pointer.png")
const POINTER_SHADER := preload("res://scripts/ui/tutorial_pointer.gdshader")
const PAW_TIP := Vector2(0.397, 0.865)
const TEXT := [
	["TUTORIAL_RULE", "TUTORIAL_SAME"],
	["TUTORIAL_CELL", "TUTORIAL_TARGET"],
	["TUTORIAL_KEY", ""],
	["TUTORIAL_MORE", "TUTORIAL_COUNT"],
	["TUTORIAL_FINISH", ""],
]
enum Step { RULE, CELL, KEY, COUNT, FINISH, FREE }

var step := Step.RULE
var target := -1
var letter := ""
var _grid: Control
var _keys: Array
var _key: Control
var _cat := CAT.new()
var _bubble := Panel.new()
var _heading := Label.new()
var _detail := Label.new()
var _focus := Control.new()
var _paw := TextureRect.new()
var _action := Button.new()
var _time := 0.0
var _ring := StyleBoxFlat.new()

func prepare(grid: Control, keys: Array) -> void:
	name = "CrosswordTutorial"
	_grid = grid
	_keys = keys
	target = GameSession.revealed.find(false)
	letter = GameSession.letters[1]
	for entry: Dictionary in keys:
		if entry.letter == letter:
			_key = entry.button
	# A restored first guess still needs the counter explanation.
	var remaining: int = GameSession.revealed.count(false)
	if remaining < 4:
		step = Step.COUNT if remaining == 3 else Step.FREE
	z_index = 50
	mouse_filter = MOUSE_FILTER_STOP
	hide()
	var shade := ColorRect.new()
	shade.color = Color(0.06, 0.08, 0.2, 0.64)
	_decorate(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_decorate(_cat)
	_decorate(_bubble)
	var style := StyleBoxFlat.new()
	style.bg_color = BUBBLE_COLOR
	style.set_corner_radius_all(16)
	style.shadow_size = 5
	style.shadow_color = Color(0, 0, 0, 0.15)
	_bubble.add_theme_stylebox_override("panel", style)
	for label: Label in [_heading, _detail]:
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", FONTS.keyboard_font())
		label.add_theme_color_override("font_color", PALETTE.TEXT_DARK)
		_bubble.add_child(label)
	_bubble.draw.connect(_draw_bubble)
	_decorate(_focus)
	_focus.z_index = 2
	_focus.draw.connect(_draw_focus)
	_decorate(_paw)
	_paw.z_index = 3
	_paw.texture = POINTER
	_paw.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_paw.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var paw_material := ShaderMaterial.new()
	paw_material.shader = POINTER_SHADER
	paw_material.set_shader_parameter("outline_color", PALETTE.BUTTON_BLUE_OUTLINE)
	paw_material.set_shader_parameter("shadow_color", Color(PALETTE.NAV_TEXT_SHADOW, 0.30))
	_paw.material = paw_material
	_action.flat = true
	_action.focus_mode = FOCUS_NONE
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		_action.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_action.pressed.connect(_advance)
	add_child(_action)

func _decorate(node: Control) -> void:
	node.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(node)

func _ready() -> void:
	get_viewport().size_changed.connect(_resize)
	_resize()

func _resize() -> void:
	size = get_viewport_rect().size

func begin() -> void:
	if step == Step.FREE:
		return
	show()
	_sync()

func _advance() -> void:
	match step:
		Step.RULE:
			step = Step.CELL
		Step.CELL:
			_grid.select_cell(target)
			step = Step.KEY
		Step.KEY:
			letter_requested.emit(letter)
			return
		Step.COUNT:
			step = Step.FINISH
		Step.FINISH:
			step = Step.FREE
	_sync()

func accept_letter(value: String) -> bool:
	if step == Step.FREE:
		return true
	if step != Step.KEY or value != letter or _grid.selected_cell != target:
		return false
	step = Step.COUNT
	_sync(false)
	return true

func _sync(refresh: bool = true) -> void:
	_grid.set_tutorial_focus(step < Step.FREE, step < Step.KEY)
	for entry: Dictionary in _keys:
		entry.button.z_index = 51 if step >= Step.KEY and step < Step.FREE else 0
	visible = step != Step.FREE
	if visible:
		_cat.joyful = step >= Step.COUNT
		_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if step == Step.FINISH else TextServer.AUTOWRAP_OFF
		_heading.text = tr(TEXT[step][0])
		_detail.text = tr(TEXT[step][1]) if TEXT[step][1] != "" else ""
		_focus.visible = step <= Step.COUNT
		_layout()
	if refresh:
		changed.emit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready() and visible:
		_layout()

func _layout() -> void:
	var fit := STAGE.fit_scale(size)
	var first_key: Control = _keys[0].button
	var center_y := lerpf(_grid.comment_area_top(), first_key.get_global_rect().position.y, 0.5)
	var center := get_global_transform().affine_inverse() * Vector2(global_position.x + size.x * 0.5, center_y)
	_cat.size = Vector2.ONE * 93.0 * fit
	_bubble.size = Vector2(362, 106) * fit
	var gap := 8.0 * fit
	var row_left := center.x - (_cat.size.x + gap + _bubble.size.x) * 0.5
	_cat.position = Vector2(row_left, center.y - _cat.size.y * 0.5)
	_bubble.position = Vector2(_cat.position.x + _cat.size.x + gap, center.y - _bubble.size.y * 0.5)
	for label: Label in [_heading, _detail]:
		label.add_theme_font_size_override("font_size", roundi(fit * (21 if label == _heading else 17)))
		label.position.x = 5 * fit
		label.size.x = _bubble.size.x - 2.0 * label.position.x
	_heading.position.y = 3 * fit
	var title_height := 100 if _detail.text.is_empty() else 55
	_heading.size.y = title_height * fit
	_detail.position.y = 58 * fit
	_detail.size.y = 28 * fit
	_bubble.queue_redraw()
	_update_target()
	_animate_paw()

func _advances_from_bubble() -> bool:
	return step == Step.RULE or step == Step.COUNT or step == Step.FINISH

func _process(delta: float) -> void:
	if !visible:
		return
	_time += delta
	if !_advances_from_bubble():
		_update_target()
	_animate_paw()

func _update_target() -> void:
	if _focus.visible:
		var node: Control = _key if step >= Step.KEY else _grid.tutorial_tile(1 if step == Step.RULE else target)
		var rect: Rect2 = get_global_transform().affine_inverse() * node.get_global_rect()
		_focus.position = rect.position
		_focus.size = rect.size
		_focus.queue_redraw()
	var hit := _bubble.get_rect() if _advances_from_bubble() else _focus.get_rect()
	_action.position = hit.position
	_action.size = hit.size

func _draw_bubble() -> void:
	var fit := STAGE.fit_scale(size)
	var tail := PackedVector2Array([Vector2(1, 45) * fit, BUBBLE_TAIL_TIP * fit, Vector2(1, 67) * fit])
	_bubble.draw_colored_polygon(tail, BUBBLE_COLOR)
	_bubble.draw_polyline(tail, BUBBLE_COLOR, fit, true)

func _draw_focus() -> void:
	var fit := STAGE.fit_scale(size)
	var ring := _ring
	ring.draw_center = false
	ring.border_color = Color("#448aff") if step == Step.RULE else Color("#ffdc42")
	ring.set_border_width_all(maxi(2, roundi(3 * fit)))
	ring.set_corner_radius_all(roundi(10 * fit))
	_focus.draw_style_box(ring, Rect2(Vector2.ZERO, _focus.size).grow(3 * fit))

func _animate_paw() -> void:
	var fit := STAGE.fit_scale(size)
	var point: Vector2
	var angle := 0.0
	if _advances_from_bubble():
		point = _bubble.position + Vector2(_bubble.size.x - 34 * fit, 18 * fit)
	elif step == Step.KEY:
		point = _focus.position + _focus.size * Vector2(0.5, 0.19)
	else:
		point = _focus.position + _focus.size * Vector2(0.72, 0.5)
		angle = PI * 0.6
	var lift := 0.5 + 0.5 * cos(_time * TAU)
	var offset := Vector2.UP.rotated(angle) * 8.0 * lift * fit
	_paw.size = Vector2.ONE * 85.0 * fit
	_paw.pivot_offset = PAW_TIP * _paw.size
	_paw.position = point + offset - _paw.pivot_offset
	_paw.rotation = angle
	(_paw.material as ShaderMaterial).set_shader_parameter("shadow_opacity", 1.0 - lift)
