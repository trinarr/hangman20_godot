extends Control

signal changed
signal letter_requested(letter: String)

const STAGE = preload("res://scripts/ui/portrait_stage_layout.gd")
const CAT = preload("res://scripts/ui/tutorial_cat.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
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
var _next := Label.new()
var _focus := Control.new()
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
	style.bg_color = Color.WHITE
	style.set_corner_radius_all(16)
	style.shadow_size = 5
	style.shadow_color = Color(0, 0, 0, 0.15)
	_bubble.add_theme_stylebox_override("panel", style)
	for label: Label in [_heading, _detail, _next]:
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", FONTS.keyboard_font())
		label.add_theme_color_override("font_color", PALETTE.TEXT_DARK)
		_bubble.add_child(label)
	_next.text = tr("TUTORIAL_NEXT")
	_next.add_theme_color_override("font_color", PALETTE.UI_BLUE)
	_bubble.draw.connect(_draw_separator)
	_decorate(_focus)
	_focus.z_index = 2
	_focus.draw.connect(_draw_focus)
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
		_next.visible = step != Step.CELL and step != Step.KEY
		_focus.visible = step <= Step.COUNT
		_layout()
	if refresh:
		changed.emit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready() and visible:
		_layout()

func _layout() -> void:
	var fit := STAGE.fit_scale(size)
	var y := STAGE.safe_top_stage(size) + 12.0
	_cat.size = Vector2.ONE * 93.0 * fit
	_cat.position = Vector2(4, y + 6.5) * fit
	_bubble.position = Vector2(101, y) * fit
	_bubble.size = Vector2(366, 106) * fit
	for label: Label in [_heading, _detail, _next]:
		label.add_theme_font_size_override("font_size", roundi(fit * (21 if label == _heading else 17)))
		label.position.x = 5 * fit
		label.size.x = 356 * fit
	_heading.position.y = 3 * fit
	var title_height := 69 if _next.visible else 100
	if !_detail.text.is_empty():
		title_height = 36 if _next.visible else 55
	_heading.size.y = title_height * fit
	_detail.position.y = (39 if _next.visible else 58) * fit
	_detail.size.y = 28 * fit
	_next.position.y = 71 * fit
	_next.size.y = 33 * fit
	_bubble.queue_redraw()
	_update_target()

func _process(delta: float) -> void:
	if visible and _focus.visible:
		_time += delta
		_update_target()

func _update_target() -> void:
	if _focus.visible:
		var node: Control = _key if step >= Step.KEY else _grid.tutorial_tile(1 if step == Step.RULE else target)
		var rect: Rect2 = get_global_transform().affine_inverse() * node.get_global_rect()
		_focus.position = rect.position
		_focus.size = rect.size
		_focus.queue_redraw()
	var hit := _bubble.get_rect() if _next.visible else _focus.get_rect()
	_action.position = hit.position
	_action.size = hit.size

func _draw_separator() -> void:
	if _next.visible:
		var edge := Vector2(_bubble.size.x * 0.05, _next.position.y)
		_bubble.draw_line(edge, Vector2(_bubble.size.x - edge.x, edge.y), Color("#ccd3e6"), 2.0)

func _draw_focus() -> void:
	var fit := STAGE.fit_scale(size)
	var ring := _ring
	ring.draw_center = false
	ring.border_color = Color("#448aff") if step == Step.RULE else Color("#ffdc42")
	ring.set_border_width_all(maxi(2, roundi(3 * fit)))
	ring.set_corner_radius_all(roundi(10 * fit))
	_focus.draw_style_box(ring, Rect2(Vector2.ZERO, _focus.size).grow(3 * fit))
	if _next.visible:
		return
	var hand_scale := fit * (0.94 + 0.06 * cos(_time * TAU))
	var point := _focus.size * Vector2(0.72, 0.5)
	var angle := 0.35
	if step == Step.KEY:
		point = _focus.size * Vector2(0.6, 0.22)
		angle = -1.45
	_focus.draw_set_transform(point + Vector2.RIGHT.rotated(angle) * (5 + 5 * cos(_time * TAU)) * fit, angle, Vector2.ONE * hand_scale)
	var outline := PackedVector2Array([Vector2(0,0),Vector2(2,-5),Vector2(7,-7),Vector2(31,-7),
		Vector2(25,-14),Vector2(25,-19),Vector2(30,-22),Vector2(37,-19),Vector2(54,-7),
		Vector2(60,2),Vector2(60,23),Vector2(54,32),Vector2(31,32),Vector2(26,28),
		Vector2(25,21),Vector2(22,18),Vector2(22,12),Vector2(20,8),Vector2(20,6),
		Vector2(6,6),Vector2(2,4),Vector2(0,0)])
	_focus.draw_colored_polygon(outline, Color("#ffcc99"))
	_focus.draw_polyline(outline, Color.WHITE, 3, true)
	for i: int in range(3):
		_focus.draw_line(Vector2(21 + 2*i, 6 + 8*i), Vector2(32 + i, 6 + 8*i), Color("#d38962"), 2, true)
	_focus.draw_set_transform(Vector2.ZERO)
