extends RefCounted

const PAPER_TEXTURE: Texture2D = preload("res://flash_assets/word_paper_torn.png")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const MAX_PAPER_SCALE: float = 1.15

static func configure_material(target: ShaderMaterial, viewport_size: Vector2) -> void:
	target.set_shader_parameter("paper_texture", PAPER_TEXTURE)
	target.set_shader_parameter("paper_base_color", PALETTE.WHATMAN_PAPER_FILL)
	target.set_shader_parameter("paper_canvas_size", viewport_size)
