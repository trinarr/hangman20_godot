extends RefCounted
## Immutable default material; animated/disabled effects retain their own shaders.
const SHADER = preload("res://shaders/colored_icon_outline.gdshader")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const STAGE_LAYOUT = preload("res://scripts/ui/portrait_stage_layout.gd")
const DEFAULT_PIXELS := 2.0
const DEFAULT_UNITS := 1.2
const THEME_SELECTION_UNITS := 2.0
const THEME_UNLOCK_PROGRESS_UNITS := 1.0
const POPUP_UNITS := 3.0
const CHAIN_UNITS := 3.0
const VIEWPORT_MATERIALS := &"_stage_outline_materials"
const TARGET_UNITS := &"_stage_outline_units"
const TARGET_MATERIAL := &"_stage_outline_material"
const PATHS := [
	"res://flash_assets/star_currency_icon.png", "res://flash_assets/soft_currency_coin.png",
	"res://flash_assets/life_heart_icon.png", "res://flash_assets/coin_pack_04.png",
	"res://flash_assets/chest_stars_reward.png",
	"res://flash_assets/reward_chest_closed.png", "res://flash_assets/reward_chest_open.png",
	"res://flash_assets/tournament_trophy_front.png", "res://assets/tournament/start_trophy_low.png",
	"res://flash_assets/life_ticket_icon.png", "res://flash_assets/torn_ticket_icon.png",
	"res://flash_assets/extra_attempts_icon.png",
	"res://flash_assets/reward_status_check_wide.png",
]
static var _materials: Dictionary = {}

static func supports(texture: Texture2D) -> bool:
	return texture != null and (texture.resource_path in PATHS or texture.resource_path.begins_with("res://flash_assets/theme_icons/"))

static func material(outline_pixels: float = DEFAULT_PIXELS) -> ShaderMaterial:
	var width := clampf(outline_pixels, 0.0, 12.0)
	if !_materials.has(width):
		var result := ShaderMaterial.new()
		result.shader = SHADER
		result.set_shader_parameter("colored_outline", true)
		result.set_shader_parameter("outline_color", PALETTE.TEXT_DARK)
		result.set_shader_parameter("outline_pixels", width)
		_materials[width] = result
	return _materials[width]

static func apply(target: CanvasItem, texture: Texture2D, outline_units: float = DEFAULT_UNITS) -> void:
	var on_enter := _restore_stage_outline.bind(target)
	if !supports(texture):
		if target.tree_entered.is_connected(on_enter):
			target.tree_entered.disconnect(on_enter)
			if target.has_meta(TARGET_MATERIAL) and target.material == target.get_meta(TARGET_MATERIAL):
				target.material = null
			target.remove_meta(TARGET_UNITS)
			target.remove_meta(TARGET_MATERIAL)
		return
	target.set_meta(TARGET_UNITS, outline_units)
	if !target.tree_entered.is_connected(on_enter):
		target.tree_entered.connect(on_enter)
	if target.is_inside_tree():
		_apply_stage_outline(target)

static func _restore_stage_outline(target: CanvasItem) -> void:
	# A consumer may have replaced the automatic outline with a custom effect.
	if target.material == null or (target.has_meta(TARGET_MATERIAL) and target.material == target.get_meta(TARGET_MATERIAL)):
		_apply_stage_outline(target)

static func _apply_stage_outline(target: CanvasItem) -> void:
	var outline_units: float = target.get_meta(TARGET_UNITS)
	target.material = shared_stage_material(target.get_viewport(), outline_units, material())
	target.set_meta(TARGET_MATERIAL, target.material)

static func shared_stage_material(viewport: Viewport, outline_units: float, profile: ShaderMaterial) -> ShaderMaterial:
	var materials: Dictionary = viewport.get_meta(VIEWPORT_MATERIALS, {})
	var key := [profile, outline_units]
	if !materials.has(key):
		var shared := profile.duplicate() as ShaderMaterial
		materials[key] = shared
		viewport.set_meta(VIEWPORT_MATERIALS, materials)
		var bound_materials: Array[ShaderMaterial] = [shared]
		var sync_width := func() -> void:
			_update_width(viewport, outline_units, bound_materials)
		sync_width.call()
		viewport.size_changed.connect(sync_width)
	return materials[key] as ShaderMaterial

static func stage_material(owner: CanvasItem, outline_units: float) -> ShaderMaterial:
	var result := material().duplicate() as ShaderMaterial
	bind_stage_width(owner, outline_units, [result])
	return result

static func bind_stage_width(owner: CanvasItem, outline_units: float, materials: Array[ShaderMaterial]) -> void:
	var on_enter := func() -> void:
		_bind_to_viewport(owner, outline_units, materials)
	owner.tree_entered.connect(on_enter)
	if owner.is_inside_tree():
		on_enter.call()

static func _bind_to_viewport(owner: CanvasItem, outline_units: float, materials: Array[ShaderMaterial]) -> void:
	var viewport := owner.get_viewport()
	var sync_width := func() -> void:
		_update_width(viewport, outline_units, materials)
	sync_width.call()
	viewport.size_changed.connect(sync_width)
	owner.tree_exiting.connect(func() -> void: viewport.size_changed.disconnect(sync_width), CONNECT_ONE_SHOT)

static func _update_width(viewport: Viewport, outline_units: float, materials: Array[ShaderMaterial]) -> void:
	# Include viewport stretch without scaling the outline during icon animations.
	var pixels: float = outline_units * STAGE_LAYOUT.pixel_scale(viewport)
	for shader_material: ShaderMaterial in materials:
		shader_material.set_shader_parameter("outline_pixels", pixels)
