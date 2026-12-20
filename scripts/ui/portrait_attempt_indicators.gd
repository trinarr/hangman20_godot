extends Control

const MATERIALS = preload("res://scripts/ui/ui_materials.gd")
const ICON_EXTRUSION = preload("res://scripts/ui/portrait_icon_extrusion.gd")
const COUNTER_STYLE = preload("res://scripts/ui/resource_counter_style.gd")
const HEART_TEXTURE: Texture2D = preload("res://flash_assets/life_heart_icon.png")
const SPENT_HEART_SHADER: Shader = preload("res://shaders/crossword_spent_heart.gdshader")
const SPENT_HEART_FILL := Color("#B8B8B8")

const ROW_HEIGHT: float = 25.0

var total: int = 0
var remaining: int = 0
var _row := HBoxContainer.new()
var _spent_material := ShaderMaterial.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.add_theme_constant_override("separation", 3)
	add_child(_row)
	_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_spent_material.shader = SPENT_HEART_SHADER
	_spent_material.set_shader_parameter("colored_outline", true)
	_spent_material.set_shader_parameter("outline_color", MATERIALS.OUTLINE.PALETTE.TEXT_DARK)
	_spent_material.set_shader_parameter("fill_color", SPENT_HEART_FILL)
	MATERIALS.OUTLINE.bind_stage_width(self, MATERIALS.OUTLINE.DEFAULT_UNITS, [_spent_material])
	_refresh_icons()

func set_attempts(new_total: int, new_remaining: int) -> void:
	if total == new_total and remaining == new_remaining:
		return
	total = new_total
	remaining = new_remaining
	if is_node_ready():
		_refresh_icons()

func _refresh_icons() -> void:
	while _row.get_child_count() > total:
		var holder: Node = _row.get_child(-1)
		_row.remove_child(holder)
		holder.queue_free()
	while _row.get_child_count() < total:
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.custom_minimum_size = Vector2.ONE * ROW_HEIGHT
		_row.add_child(holder)
		ICON_EXTRUSION._add_portrait_icon_with_extrusion_to_holder(
			holder, HEART_TEXTURE, "AttemptHeart", 1, COUNTER_STYLE.ICON_SHADOW_ALPHA
		)
	for index: int in range(total):
		var holder := _row.get_child(index)
		var icon := holder.get_node("AttemptHeart") as TextureRect
		var shadow := holder.get_node("AttemptHeartExtrusion01") as TextureRect
		var has_attempt: bool = index < remaining
		if has_attempt:
			MATERIALS.OUTLINE.apply(icon, HEART_TEXTURE)
		else:
			icon.material = _spent_material
		shadow.visible = has_attempt
