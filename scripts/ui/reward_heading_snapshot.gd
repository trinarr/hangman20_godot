extends TextureRect
## One transparent surface per settled reward label. Keep the panel, HUD and
## anything crossing the heading live. The original label owns the layout.

const MARGIN := Vector2(16, 16)
const MAX_PIXELS := 1024 * 1024
var _source: Label

static func capture(label: Label) -> void:
	if DisplayServer.get_name() == "headless" or !is_instance_valid(label) or !label.is_visible_in_tree():
		return
	var parent := label.get_parent()
	var snapshot_name := str(label.name) + "Snapshot"
	if parent.has_node(snapshot_name) or label.size.x <= 0.0 or label.size.y <= 0.0:
		return
	var transform := label.get_viewport().get_final_transform() * label.get_global_transform_with_canvas()
	var scale_px := transform.get_scale()
	if scale_px.x <= 0.0 or scale_px.y <= 0.0:
		return
	# Align both the offscreen glyphs and the textured rectangle to physical pixels.
	var bounds := transform * Rect2(-MARGIN, label.size + MARGIN * 2.0)
	var origin := bounds.position.floor()
	var pixels := Vector2i(bounds.end.ceil() - origin)
	if pixels.x > 4096 or pixels.y > 4096 or pixels.x * pixels.y > MAX_PIXELS:
		return
	var image := new()
	image.name = snapshot_name
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.z_index = label.z_index
	image.position = label.position + (origin - transform.origin) / scale_px
	image.size = Vector2(pixels) / scale_px
	image.hide()
	parent.add_child(image)
	parent.move_child(image, label.get_index() + 1)
	image._render(label, pixels, scale_px, transform.origin - origin)

func _render(label: Label, pixels: Vector2i, scale_px: Vector2, offset: Vector2) -> void:
	_source = label
	var surface := SubViewport.new()
	surface.disable_3d = true
	surface.gui_disable_input = true
	surface.transparent_bg = true
	surface.size = pixels
	surface.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(surface)
	surface.canvas_transform = Transform2D.IDENTITY.scaled(scale_px)
	# Copy the already laid-out text layers without signals or scripts.
	var layers := label.duplicate(0) as Label
	layers.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	layers.position = offset / scale_px
	layers.size = label.size
	surface.add_child(layers)
	get_viewport().size_changed.connect(_discard)
	label.resized.connect(_discard)
	label.theme_changed.connect(_discard)
	label.tree_exiting.connect(_discard)
	await RenderingServer.frame_post_draw
	if !is_inside_tree() or is_queued_for_deletion() or !_source.is_visible_in_tree():
		_discard()
		return
	layers.queue_free()
	texture = surface.get_texture()
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	material = blend
	_source.hide()
	show()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_instance_valid(_source):
		_discard()

func _discard() -> void:
	if is_queued_for_deletion():
		return
	hide()
	if is_instance_valid(_source) and texture != null:
		_source.show()
	queue_free()
