extends Control

var _gaze := Vector2(0.88, -0.36)
var _target := _gaze
var _rng := RandomNumberGenerator.new()
var _blink_in := 0.0
var _blink := 0.0

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_blink_in = _rng.randf_range(2.4, 4.5)

func _eye_origin() -> Vector2:
	return size * 0.5

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch and event.pressed:
		_look_at_press(event.position)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_look_at_press(event.position)

func _look_at_press(point: Vector2) -> void:
	var local := get_global_transform_with_canvas().affine_inverse() * point
	_target = (local - _eye_origin()).normalized()

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_advance_animation(delta)
	if _gaze != _target:
		_gaze = _gaze.move_toward(_target, 10.0 * delta)
		_refresh_eyes()
	_blink_in -= delta
	if _blink_in <= 0.0:
		_blink = smoothstep(0.0, 0.075, -_blink_in) * (1.0 - smoothstep(0.12, 0.22, -_blink_in))
		_refresh_eyes()
		if _blink_in <= -0.22:
			_blink_in = _rng.randf_range(2.4, 4.5)

func _advance_animation(_delta: float) -> void:
	pass

func _refresh_eyes() -> void:
	queue_redraw()
