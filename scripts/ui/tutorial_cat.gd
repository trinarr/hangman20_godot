extends "res://scripts/ui/mascot_control.gd"

const ART := preload("res://assets/tutorial_cat.png")
const PAW := preload("res://assets/tutorial_cat_paw.png")
const EYES := preload("res://scripts/ui/tutorial_cat.gdshader")
const PALETTE := preload("res://scripts/ui/ui_palette.gd")
const RISE := 0.30
const SETTLE := 0.18
const CHANGE := 0.28
const REACH := 0.20

var _eyes := ShaderMaterial.new()
var _body := TextureRect.new()
var _paws := Control.new()
var _entrance := 0.0
var _transition := 0.0
var joyful := false

func _ready() -> void:
	super()
	_eyes.shader = EYES
	_eyes.set_shader_parameter("ink", PALETTE.BUTTON_BLUE_OUTLINE)
	_eyes.set_shader_parameter("gold", PALETTE.TOURNAMENT_PLACE_COLORS[0])
	_eyes.set_shader_parameter("gaze", _gaze)
	_body.material = _eyes
	_body.texture = ART
	_body.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_body.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for layer: Control in [_body, _paws]:
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(layer)
		layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_add_paw(Vector2(0.59, 0.866), -0.22)
	_add_paw(Vector2(0.833, 0.637), -0.86)
	# A restored first guess may start in the sly pose.
	_transition = CHANGE if joyful else 0.0
	_update_layers()

func _add_paw(center: Vector2, angle: float) -> void:
	var paw := TextureRect.new()
	paw.mouse_filter = MOUSE_FILTER_IGNORE
	paw.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	paw.texture = PAW
	paw.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_paws.add_child(paw)
	paw.anchor_left = center.x - 0.154
	paw.anchor_right = center.x + 0.154
	paw.anchor_top = center.y - 0.154
	paw.anchor_bottom = center.y + 0.154
	paw.resized.connect(func(): paw.pivot_offset = paw.size * 0.5)
	paw.pivot_offset = paw.size * 0.5
	paw.rotation = angle

func _draw() -> void:
	var center := size * 0.5
	var side := minf(size.x, size.y)
	draw_circle(center, side * 0.484, PALETTE.BUTTON_BLUE_OUTLINE, true, -1.0, true)
	draw_circle(center, side * 0.472, PALETTE.TOURNAMENT_PLACE_COLORS[0], true, -1.0, true)
	draw_circle(center, side * 0.419, PALETTE.BUTTON_BLUE_OUTLINE, true, -1.0, true)
	draw_circle(center, side * 0.408, PALETTE.CROSSWORD_ACTIVE_WORD_FILL, true, -1.0, true)

func _advance_animation(delta: float) -> void:
	var end := RISE + SETTLE
	var target := CHANGE + REACH if joyful else 0.0
	if _entrance >= end and _transition == target:
		return
	var rise_time := minf(end - _entrance, delta)
	_entrance += rise_time
	_transition = move_toward(_transition, target, delta - rise_time)
	_update_layers()

func _update_layers() -> void:
	# Only the vertical offset changes. The fixed ring clips the moving chest.
	var offset := lerpf(0.9, -0.035, ease(minf(_entrance / RISE, 1.0), 0.45))
	offset += 0.035 * smoothstep(RISE, RISE + SETTLE, _entrance)
	_eyes.set_shader_parameter("drop", offset)
	_eyes.set_shader_parameter("pose", smoothstep(0.0, CHANGE, _transition))
	_paws.modulate.a = smoothstep(CHANGE, CHANGE + REACH, _transition)

func _refresh_eyes() -> void:
	_eyes.set_shader_parameter("gaze", _gaze)
	_eyes.set_shader_parameter("blink", _blink)
