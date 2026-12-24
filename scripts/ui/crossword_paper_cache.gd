extends Node
## One native-resolution sheet shared by the playfield and its scroll edges.
## Only the grain is frozen. Text, icons and composited fades stay live.
const MAX_PIXELS := 3 * 1024 * 1024
const IDLE_FRAMES := 5

var _sheet: ColorRect
var _live: ShaderMaterial
var _target: SubViewport
var _source: RID
var _material: ShaderMaterial
var _last_rect := Rect2()
var _last_units := Vector2.ZERO
var _stable := 0
var _cached := false

func _enter_tree() -> void:
	_sheet = get_parent() as ColorRect
	_live = _sheet.material as ShaderMaterial
	if DisplayServer.get_name() != "headless":
		RenderingServer.frame_pre_draw.connect(_sync)

func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_sync):
		RenderingServer.frame_pre_draw.disconnect(_sync)
	_set_cached(false)
	_stable = 0
	_release_source()

func _release_source() -> void:
	if _source.is_valid():
		RenderingServer.free_rid(_source)
		_source = RID()

func _set_cached(enabled: bool) -> void:
	if enabled != _cached:
		_cached = enabled
		_live.set_shader_parameter("use_grain_cache", enabled)

func _sync() -> void:
	var viewport := _sheet.get_viewport()
	var transform := viewport.get_final_transform() * _sheet.get_global_transform_with_canvas()
	var rect := transform * Rect2(Vector2.ZERO, _sheet.size)
	var units: Vector2 = _live.get_shader_parameter("paper_pixel_size")
	if !_sheet.is_visible_in_tree() or transform.x.y != 0.0 or transform.y.x != 0.0 or \
			transform.x.x <= 0.0 or transform.y.y <= 0.0 or rect != _last_rect or units != _last_units:
		_last_rect = rect
		_last_units = units
		_stable = 0
		_set_cached(false)
		return
	if _stable > IDLE_FRAMES:
		return
	_stable += 1
	if _stable < IDLE_FRAMES:
		return
	if _stable > IDLE_FRAMES:
		_set_cached(true)
		return
	# Match the subpixel origin of the live quad without resampling its grain.
	var origin := rect.position - rect.position.floor()
	var pixels := Vector2i((origin + rect.size).ceil())
	if pixels.x < 2 or pixels.y < 2 or pixels.x > 4096 or pixels.y > 4096 or pixels.x * pixels.y > MAX_PIXELS:
		# A persistent resize beyond the pixel budget should not pin the old surface.
		if _target != null:
			_release_source()
			_live.set_shader_parameter("grain_cache", null)
			_target.queue_free()
			_target = null
			_material = null
		_stable += 1
		return
	if _target == null:
		_target = SubViewport.new()
		_target.gui_disable_input = true
		_target.gui_snap_controls_to_pixels = false
		_target.disable_3d = true
		_target.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(_target)
		_material = _live.duplicate()
		_live.set_shader_parameter("grain_cache", _target.get_texture())
	if !_source.is_valid():
		_source = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(_source, _target.find_world_2d().canvas)
		RenderingServer.canvas_item_set_material(_source, _material.get_rid())
	_target.size = pixels
	# Control redraws are deferred past frame_pre_draw. Submit the rectangle
	# directly so UPDATE_ONCE cannot capture a blank sheet.
	RenderingServer.canvas_item_clear(_source)
	RenderingServer.canvas_item_add_rect(_source, Rect2(origin, rect.size), Color.WHITE)
	_material.set_shader_parameter("paper_pixel_size", units)
	_live.set_shader_parameter("cache_rect", Vector4(origin.x, origin.y, rect.size.x, rect.size.y))
	_target.render_target_update_mode = SubViewport.UPDATE_ONCE
