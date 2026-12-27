extends RefCounted
## Pattern/gradient renderer. The supplied background owns all nodes and animation.

const DESIGN = preload("res://scripts/core/game_design_config.gd")
const ICON_SIZE: float = 133.12
const SPACING: float = 218.7
const SCREEN_SPACING := SPACING * 0.92
const SCREEN_ICON_SIZE := ICON_SIZE * 1.10
const ICON_ROTATION: float = -PI / 10.0

static func add_screen_pattern(background: Control, textures: Array, pattern_name: String, material: ShaderMaterial = null, texture_row_stride: int = 0, animated: bool = true) -> Control:
	return _add_multi_theme_pattern(
		background, textures, pattern_name,
		Color.WHITE if material != null else Color(1.0, 1.0, 1.0, 0.13),
		0.92, 1.10, 0.87, -1.0 if material != null else 0.0, 0.70,
		SPACING, ICON_SIZE, DESIGN.get_float("timings.animations.final_reward.pattern_move_seconds"),
		material, texture_row_stride, animated
	)

# A newly built screen may not have run its deferred pattern layout yet.
# Preserve the row origin as well as the phase when crossing a header inset.
static func hold_like(clip: Control, source: Control = null) -> Control:
	var motion := clip.get_node("PatternMotion") as Control
	var phase := 0.0
	if is_instance_valid(source):
		var origin := source.get_parent_control().global_position.y - clip.get_parent_control().global_position.y
		# The staggered grid repeats every two rows. Extend above the viewport
		# instead of leaving a gap at the top of a full-screen destination.
		clip.offset_top = -fposmod(-origin, SCREEN_SPACING * 2.0)
		phase = clampf(-source.position.y / SCREEN_SPACING, 0.0, 1.0)
	motion.set_meta(&"loading_phase", phase)
	_seek_and_hold(motion, phase)
	return motion

static func _seek_and_hold(motion: Control, phase: float) -> void:
	var tween := _optional_node_meta(motion, &"pattern_move_tween") as Tween
	if tween == null or !tween.is_valid():
		return
	var signature: Vector2 = motion.get_meta(&"pattern_motion_signature")
	tween.stop()
	tween.play()
	tween.custom_step(phase * signature.y)
	tween.pause()

static func release_hold(motion: Control) -> void:
	if !is_instance_valid(motion) or !motion.has_meta(&"loading_phase"):
		return
	motion.remove_meta(&"loading_phase")
	var tween := _optional_node_meta(motion, &"pattern_move_tween") as Tween
	if tween != null and tween.is_valid():
		tween.play()

static func _optional_node_meta(node: Object, key: StringName) -> Variant:
	return node.get_meta(key) if node.has_meta(key) else null

static func _run_for_live_control(target_ref: WeakRef, action: Callable, args: Array = []) -> void:
	var target := target_ref.get_ref() as Control
	if target == null or !target.is_inside_tree() or !action.is_valid():
		return
	var call_args: Array = [target]
	call_args.append_array(args)
	action.callv(call_args)

static func _layout_multi_theme_pattern(clip_root: Control, motion: Control, theme_textures: Array, icon_modulate: Color, spacing_multiplier: float, icon_scale: float, move_duration_multiplier: float, bottom_alpha: float, full_alpha_screen_ratio: float, base_spacing: float, base_icon_size: float, base_move_duration: float, material: ShaderMaterial = null, texture_row_stride: int = 0, animated: bool = true) -> void:
	if clip_root == null or !is_instance_valid(clip_root):
		return
	if motion == null or !is_instance_valid(motion):
		return
	if theme_textures.is_empty():
		return

	var clip_size: Vector2 = clip_root.size
	if clip_size.x <= 0.0 or clip_size.y <= 0.0:
		return

	var signature: Array = [clip_size, theme_textures.duplicate(), icon_modulate,
		spacing_multiplier, icon_scale, move_duration_multiplier, bottom_alpha,
		full_alpha_screen_ratio, texture_row_stride, animated]
	var existing_tween: Tween = _optional_node_meta(motion, "pattern_move_tween") as Tween
	var tween_running: bool = existing_tween != null and existing_tween.is_valid()
	if motion.get_meta("pattern_layout_signature", []) == signature and (!animated or tween_running):
		return

	var spacing: float = base_spacing * maxf(spacing_multiplier, 0.05)
	var icon_size := Vector2.ONE * base_icon_size * maxf(icon_scale, 0.05)
	if material != null:
		material.set_shader_parameter("icon_size", icon_size)
	var move_duration: float = base_move_duration * maxf(move_duration_multiplier, 0.01)
	var motion_signature: Vector2 = Vector2(spacing, move_duration)
	var restart_motion: bool = !animated or !tween_running or motion.get_meta("pattern_motion_signature", Vector2.ZERO) != motion_signature
	if restart_motion:
		if tween_running:
			existing_tween.kill()
			motion.remove_meta("pattern_move_tween")
		motion.position = Vector2.ZERO
	var overscan: float = spacing * 2.0
	motion.size = clip_size + Vector2.ONE * overscan * 2.0
	var cols: int = int(ceil((clip_size.x + overscan * 2.0) / spacing)) + 2
	var rows: int = int(ceil((clip_size.y + overscan * 2.0) / spacing)) + 2
	var clip_bounds := Rect2(Vector2.ZERO, clip_size)
	var repeat_offset := Vector2(spacing * 0.5, -spacing)
	if animated:
		# Include every icon that can enter the clip during one linear loop.
		# Keep the original row/column indices for texture selection and alpha.
		clip_bounds = clip_bounds.merge(Rect2(-repeat_offset, clip_size))
	var icon_bounds: Rect2 = Transform2D(ICON_ROTATION, Vector2.ZERO) * Rect2(Vector2.ZERO, icon_size)
	var icon_count: int = 0
	var texture_count: int = theme_textures.size()
	var row_stride: int = texture_row_stride if texture_row_stride > 0 else cols
	var gradient_height: float = maxf(clip_size.y + overscan * 2.0, 1.0)
	var top_alpha: float = icon_modulate.a
	var effective_bottom_alpha: float = top_alpha if bottom_alpha < 0.0 else clampf(bottom_alpha, 0.0, 1.0)
	var clamped_full_alpha_ratio: float = clampf(full_alpha_screen_ratio, 0.0, 1.0)
	for row: int in range(rows):
		for col: int in range(cols):
			var icon_position := Vector2(
				-overscan + float(col) * spacing + (spacing * 0.5 if row % 2 == 0 else 0.0),
				-overscan + float(row) * spacing
			)
			if (!animated or clip_root.clip_contents) and !clip_bounds.intersects(Rect2(icon_position + icon_bounds.position, icon_bounds.size)):
				continue
			var icon: TextureRect
			if icon_count < motion.get_child_count():
				icon = motion.get_child(icon_count) as TextureRect
			else:
				icon = TextureRect.new()
				icon.material = material
				icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
				icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				icon.rotation = ICON_ROTATION
			icon_count += 1
			icon.texture = theme_textures[(row * row_stride + col) % texture_count] as Texture2D
			icon.size = icon_size
			icon.position = icon_position
			var icon_center_y: float = icon.position.y + icon.size.y * 0.5
			var screen_y_ratio: float = clampf((icon_center_y + overscan) / gradient_height, 0.0, 1.0)
			var icon_alpha: float = top_alpha
			if bottom_alpha >= 0.0:
				if clamped_full_alpha_ratio > 0.0 and clamped_full_alpha_ratio < 1.0:
					var fade_t: float = clampf(
						(1.0 - screen_y_ratio) / (1.0 - clamped_full_alpha_ratio),
						0.0,
						1.0
					)
					# Softer ease-in: 30% closer to linear than the previous t^2 curve,
					# while still growing slowly at first and accelerating toward the threshold.
					fade_t = pow(fade_t, 1.7)
					icon_alpha = lerpf(effective_bottom_alpha, top_alpha, fade_t)
				else:
					icon_alpha = lerpf(top_alpha, effective_bottom_alpha, screen_y_ratio)
			icon.modulate = Color(icon_modulate.r, icon_modulate.g, icon_modulate.b, icon_alpha)
			if icon.get_parent() == null:
				motion.add_child(icon)
	# Keep the existing prefix on resize; allocate/release only the difference.
	while motion.get_child_count() > icon_count:
		motion.get_child(motion.get_child_count() - 1).free()

	motion.set_meta("pattern_layout_signature", signature)
	if !animated or !restart_motion:
		return
	motion.set_meta("pattern_motion_signature", motion_signature)
	var move_tween := motion.create_tween()
	move_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	move_tween.set_loops()
	var move := move_tween.tween_property(
		motion,
		"position",
		repeat_offset,
		move_duration
	)
	move.from(Vector2.ZERO)
	move.set_trans(Tween.TRANS_LINEAR)
	motion.set_meta("pattern_move_tween", move_tween)
	if motion.has_meta(&"loading_phase"):
		_seek_and_hold(motion, motion.get_meta(&"loading_phase"))

static func _add_multi_theme_pattern(background_overlay: Control, theme_textures: Array, pattern_name: String, icon_modulate: Color, spacing_multiplier: float, icon_scale: float, move_duration_multiplier: float, bottom_alpha: float, full_alpha_screen_ratio: float, base_spacing: float, base_icon_size: float, base_move_duration: float, material: ShaderMaterial = null, texture_row_stride: int = 0, animated: bool = true) -> Control:
	if background_overlay == null or !is_instance_valid(background_overlay):
		return null
	if theme_textures.is_empty():
		return null
	var clip_root := Control.new()
	clip_root.name = pattern_name
	clip_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_root.clip_contents = true
	clip_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	clip_root.offset_left = 0.0
	clip_root.offset_top = 0.0
	clip_root.offset_right = 0.0
	clip_root.offset_bottom = 0.0
	background_overlay.add_child(clip_root)

	var motion := Control.new()
	motion.name = "PatternMotion"
	motion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	motion.position = Vector2.ZERO
	clip_root.add_child(motion)
	clip_root.resized.connect(_layout_multi_theme_pattern.bind(clip_root, motion, theme_textures, icon_modulate, spacing_multiplier, icon_scale, move_duration_multiplier, bottom_alpha, full_alpha_screen_ratio, base_spacing, base_icon_size, base_move_duration, material, texture_row_stride, animated))
	_run_for_live_control.call_deferred(
		weakref(clip_root),
		_layout_multi_theme_pattern,
		[motion, theme_textures, icon_modulate, spacing_multiplier, icon_scale,
			move_duration_multiplier, bottom_alpha, full_alpha_screen_ratio,
			base_spacing, base_icon_size, base_move_duration, material, texture_row_stride, animated]
	)
	return clip_root

static func _add_full_rect_gradient_overlay(background_overlay: Control, top_color: Color, bottom_color: Color, overlay_name: String = "GradientOverlay") -> void:
	if background_overlay == null or !is_instance_valid(background_overlay):
		return
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([top_color, bottom_color])
	gradient.offsets = PackedFloat32Array([0.0, 1.0])
	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.fill = GradientTexture2D.FILL_LINEAR
	gradient_texture.fill_from = Vector2(0.5, 0.0)
	gradient_texture.fill_to = Vector2(0.5, 1.0)
	gradient_texture.width = 1
	gradient_texture.height = 256
	var overlay := TextureRect.new()
	overlay.name = overlay_name
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.texture = gradient_texture
	overlay.stretch_mode = TextureRect.STRETCH_SCALE
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.offset_left = 0.0
	overlay.offset_top = 0.0
	overlay.offset_right = 0.0
	overlay.offset_bottom = 0.0
	# Keep the gradient above the patterned body but below the top-bar surface
	# and all interactive Home controls. The parent background itself sits at -1.
	overlay.z_index = 0
	background_overlay.add_child(overlay)
