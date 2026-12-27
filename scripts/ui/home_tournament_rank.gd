extends Control
## One remembered Home position per tournament, acknowledged by opening the list.
const DIRECTION = preload("res://scripts/ui/leaderboard_rank_direction.gd")
const FADE = preload("res://scripts/ui/composited_fade.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const STYLE = preload("res://scripts/ui/button_text_style.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const STEP := 26.0
const ARROW_OFFSET := 17.5
static var _event := ""
static var _last := 0
static var _direction := 0
var _block := Control.new()
var _prefix := Label.new()
var _digits := Label.new()
var _outgoing := Label.new()
var _arrow := DIRECTION.new()
var _fade: Control
var _motion: Tween
var _target := 0
var _id := ""

static func acknowledge(snapshot: Dictionary) -> void:
	_event = str(snapshot.get("id", ""))
	_last = int(snapshot.get("rank", 0))
	_direction = 0

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_block.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_block)
	var window := Control.new()
	window.mouse_filter = MOUSE_FILTER_IGNORE
	window.clip_contents = true
	window.size = Vector2(64, STEP)
	window.position = -window.size * 0.5
	_block.add_child(window)
	for label: Label in [_prefix, _digits, _outgoing]:
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", FONTS.button_font())
		label.add_theme_font_size_override("font_size", 20)
		label.add_theme_color_override("font_color", Color.WHITE)
		STYLE.apply_display(label)
		window.add_child(label)
	_prefix.text = "#"
	_outgoing.hide()
	_arrow.name = "TournamentRankDirection"
	_arrow.size = DIRECTION.SIZE
	_arrow.position = -_arrow.size * 0.5
	_arrow.hide()
	add_child(_arrow)
	_fade = FADE.wrap(_arrow)
	visibility_changed.connect(_on_visibility_changed)

func _width(value: String) -> float:
	return FONTS.button_font().get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x

func _layout_number(rank: int) -> void:
	_digits.text = str(rank)
	var width := _width(_digits.text)
	var prefix_width := _width("#")
	_prefix.position = Vector2(32 - (prefix_width + width) * 0.5, 0)
	_prefix.size = Vector2(prefix_width, STEP)
	_digits.position = _prefix.position + Vector2(prefix_width, 0)
	_digits.size = Vector2(width, STEP)

func _show_direction(direction: int) -> void:
	_arrow.visible = direction != 0
	if direction == 0:
		return
	_arrow.set_direction(direction > 0, PALETTE.SUCCESS if direction > 0 else PALETTE.ERROR)
	_arrow.position.y = ARROW_OFFSET * direction - _arrow.size.y * 0.5
	_fade.opacity = 1.0

func _stop() -> void:
	if _motion != null:
		_motion.kill()
		_motion = null
	_block.scale = Vector2.ONE
	_outgoing.hide()

func _on_visibility_changed() -> void:
	if !is_visible_in_tree():
		_stop()
		_target = 0

func refresh(snapshot: Dictionary) -> void:
	visible = snapshot.phase == "active" and bool(snapshot.unlocked)
	if !visible or !is_visible_in_tree():
		return
	var rank := int(snapshot.rank)
	var event := str(snapshot.id)
	if _id == event and _target == rank:
		return
	_stop()
	var previous := _last if event == _event else rank
	if event != _event:
		acknowledge(snapshot)
	if _id != event or _target == 0:
		_show_direction(_direction)
	_id = event
	_target = rank
	_layout_number(previous)
	if rank == previous:
		return
	_direction = signi(previous - rank)
	_last = rank
	_motion = create_tween()
	if _arrow.visible:
		_motion.tween_property(_fade, "opacity", 0.0, 0.11)
	_motion.tween_callback(_start_roll.bind(rank, _direction))
	_motion.tween_method(_roll.bind(_direction), 0.0, 1.0, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_callback(_outgoing.hide)
	_motion.tween_property(_block, "scale", Vector2.ONE * 1.22, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_motion.tween_callback(_reveal.bind(_direction))
	_motion.tween_property(_block, "scale", Vector2.ONE, 0.23).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_motion.parallel().tween_property(_fade, "opacity", 1.0, 0.17)
	_motion.parallel().tween_property(_arrow, "position:y", ARROW_OFFSET * _direction - _arrow.size.y * 0.5, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _start_roll(rank: int, direction: int) -> void:
	_arrow.hide()
	_outgoing.text = _digits.text
	_outgoing.size = _digits.size
	_outgoing.position = _digits.position
	_outgoing.show()
	_layout_number(rank)
	_roll(0.0, direction)

func _roll(progress: float, direction: int) -> void:
	_outgoing.position.y = -direction * STEP * progress
	_digits.position.y = direction * STEP * (1.0 - progress)
	_prefix.position.x = lerpf(_outgoing.position.x, _digits.position.x, progress) - _prefix.size.x

func _reveal(direction: int) -> void:
	_show_direction(direction)
	_fade.opacity = 0.0
	_arrow.position.y += direction * 4.0
