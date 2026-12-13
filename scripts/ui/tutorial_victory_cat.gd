extends TextureRect

const ART := preload("res://assets/tutorial_victory.png")
const CROSSFADE := preload("res://scripts/ui/tutorial_victory_cat.gdshader")
const HOLD := 0.24
const FADE := 0.20

var _elapsed := -1.0
var _blend := ShaderMaterial.new()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	expand_mode = EXPAND_IGNORE_SIZE
	stretch_mode = STRETCH_SCALE
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture = ART
	_blend.shader = CROSSFADE
	material = _blend
	set_process(false)

func celebrate() -> void:
	if _elapsed < 0.0:
		_elapsed = 0.0
		set_process(true)

func _process(delta: float) -> void:
	_elapsed += delta
	_blend.set_shader_parameter("fade", smoothstep(HOLD, HOLD + FADE, _elapsed))
	if _elapsed >= HOLD + FADE:
		set_process(false)
