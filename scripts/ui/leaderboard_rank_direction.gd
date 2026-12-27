extends Control
## Navigation-icon effects; tint only the fill, never the outline or shadow.
const TEXTURE = preload("res://flash_assets/portrait_back_arrow_icon.png")
const SHADER = preload("res://shaders/rank_direction.gdshader")
const ICON_STYLE = preload("res://scripts/ui/portrait_icon_extrusion.gd")
const SIZE := Vector2.ONE * 14.0 * 1.15
# Zero-gap origins match the down arrow above and up arrow below 25px rank ink.
const GAP := 4.0
const UPPER_Y := 9.7 - GAP
const LOWER_Y := 39.5 + GAP
var color := Color.WHITE
var promoted := true
static var _front_profiles: Dictionary = {}

static func _front_profile(tint: Color) -> ShaderMaterial:
	if !_front_profiles.has(tint):
		var profile := ShaderMaterial.new()
		profile.shader = SHADER
		profile.set_shader_parameter("colored_outline", true)
		profile.set_shader_parameter("source_tint", tint)
		profile.set_shader_parameter("outline_color", ICON_STYLE.OUTLINE.PALETTE.TEXT_DARK)
		_front_profiles[tint] = profile
	return _front_profiles[tint]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	ICON_STYLE._add_portrait_icon_with_extrusion_to_holder(
		self, TEXTURE, "Arrow", 1,
		ICON_STYLE.ACTION_SHADOW_ALPHA, ICON_STYLE.ACTION_SHADOW_OFFSET_SCALE
	)
	tree_entered.connect(_update_front)
	var shadow: TextureRect = get_node("ArrowExtrusion01")
	var shadow_color: Color = shadow.material.get_shader_parameter("shadow_color")
	# Cast the complete outlined silhouette. The tiny fill-only shadow otherwise
	# stays underneath the front contour instead of projecting visibly below it.
	shadow.set_shadow_material(ICON_STYLE.UI_MATERIALS.icon_shadow(shadow_color, ICON_STYLE.OUTLINE.DEFAULT_PIXELS))
	ICON_STYLE.OUTLINE.bind_stage_width(self, ICON_STYLE.OUTLINE.DEFAULT_UNITS, [shadow.material as ShaderMaterial])
	set_direction(promoted, color)

func _update_front() -> void:
	$Arrow.material = ICON_STYLE.OUTLINE.shared_stage_material(get_viewport(), ICON_STYLE.OUTLINE.DEFAULT_UNITS, _front_profile(color))

func set_direction(up: bool, tint: Color) -> void:
	promoted = up
	color = tint
	_update_front()
	for visual: TextureRect in [$ArrowExtrusion01, $Arrow]:
		visual.pivot_offset = size * 0.5
		visual.rotation = PI * 0.5 if promoted else -PI * 0.5
