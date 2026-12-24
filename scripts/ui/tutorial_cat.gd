extends "res://scripts/ui/mascot_control.gd"

signal pose_settled

var art_texture := load("res://assets/tutorial_cat.png")
var paw_texture := load("res://assets/tutorial_cat_paw.png")
const EYES := preload("res://scripts/ui/tutorial_cat.gdshader")
const PALETTE := preload("res://scripts/ui/ui_palette.gd")
const ICON_EXTRUSION := preload("res://scripts/ui/portrait_icon_extrusion.gd")
const RISE := 0.30
const SETTLE := 0.18
const POSE_FADE := 0.14
const PAW_SHADOW_LAYER_ALPHA := 0.13
const PAW_SHADOW_OFFSET_SCALE := 1.8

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
	_eyes.set_shader_parameter("rest_gaze", REST_GAZE)
	_body.material = _eyes
	_body.texture = art_texture
	_body.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_body.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for layer: Control in [_body, _paws]:
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(layer)
		layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_add_paw(Vector2(0.59, 0.866), -0.22)
	_add_paw(Vector2(0.833, 0.637), -0.86)
	# A restored first guess may start in the sly pose.
	_transition = 2.0 * POSE_FADE if joyful else 0.0
	_update_layers()

func _add_paw(center: Vector2, angle: float) -> void:
	var paw := TextureRect.new()
	paw.mouse_filter = MOUSE_FILTER_IGNORE
	paw.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	paw.texture = paw_texture
	paw.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_paws.add_child(paw)
	paw.anchor_left = center.x - 0.154
	paw.anchor_right = center.x + 0.154
	paw.anchor_top = center.y - 0.154
	paw.anchor_bottom = center.y + 0.154
	var shadows := ICON_EXTRUSION._create_portrait_icon_extrusion_layers(
		paw, paw_texture, "PawShadow", 0, PAW_SHADOW_LAYER_ALPHA
	)
	for shadow: TextureRect in shadows:
		shadow.show_behind_parent = true
	paw.resized.connect(_layout_paw.bind(paw, shadows))
	_layout_paw(paw, shadows)
	paw.rotation = angle

func _layout_paw(paw: TextureRect, shadows: Array[TextureRect]) -> void:
	paw.pivot_offset = paw.size * 0.5
	ICON_EXTRUSION._layout_portrait_icon_holder_extrusion(paw, shadows, PAW_SHADOW_OFFSET_SCALE)

func _draw() -> void:
	var center := size * 0.5
	var side := minf(size.x, size.y)
	draw_circle(center, side * 0.484, PALETTE.BUTTON_BLUE_OUTLINE, true, -1.0, true)
	draw_circle(center, side * 0.472, PALETTE.TOURNAMENT_PLACE_COLORS[0], true, -1.0, true)
	draw_circle(center, side * 0.419, PALETTE.BUTTON_BLUE_OUTLINE, true, -1.0, true)
	draw_circle(center, side * 0.408, PALETTE.CROSSWORD_ACTIVE_WORD_FILL, true, -1.0, true)

func replay_entrance() -> void:
	_entrance = 0.0
	_update_layers()

func _advance_animation(delta: float) -> void:
	var end := RISE + SETTLE
	var target := 2.0 * POSE_FADE if joyful else 0.0
	if _entrance >= end and _transition == target:
		return
	var rise_time := minf(end - _entrance, delta)
	_entrance += rise_time
	_transition = move_toward(_transition, target, delta - rise_time)
	_update_layers()
	if _entrance >= end and _transition == target:
		pose_settled.emit()

func _update_layers() -> void:
	# Only the vertical offset changes. The fixed ring clips the moving chest.
	var offset := lerpf(0.9, -0.035, ease(minf(_entrance / RISE, 1.0), 0.45))
	offset += 0.035 * smoothstep(RISE, RISE + SETTLE, _entrance)
	_eyes.set_shader_parameter("drop", offset)
	var sly := _transition >= POSE_FADE
	var opacity := smoothstep(0.0, POSE_FADE, absf(_transition - POSE_FADE))
	_eyes.set_shader_parameter("pose", 1.0 if sly else 0.0)
	_body.modulate.a = opacity
	_paws.modulate.a = opacity if sly else 0.0

func _refresh_eyes() -> void:
	_eyes.set_shader_parameter("gaze", _gaze)
	_eyes.set_shader_parameter("blink", _blink)
