extends CanvasLayer
const FADE = preload("res://scripts/ui/composited_fade.gd")
const COVER = preload("res://scripts/ui/screen_cover_transition.gd")

signal finished

const PATTERN = preload("res://scripts/ui/portrait_theme_pattern.gd")
var loading: RefCounted
var loading_crossword := false
var _level_cover: TextureRect
const PROGRESS_FADE_SECONDS := 0.14
var _loading_screen: Control
var _screen_fade: Node
var _ratio := 0.0
var _returning := false
var _covered_reward: Control
var _paused_movement: Tween
var _destination_motion: Control

const LOGO_SCRIPT: GDScript = preload("res://scripts/ui/home_logo_paper_reveal.gd")
const FADE_OUT_SECONDS: float = 0.20
const PAPER_CLOSE_SPEED_MULTIPLIER: float = 1.30
const BACKGROUND_BLEND_SECONDS: float = 0.34

# Shared navigation contract with HomePaperTransition: _clear() retains the
# transition while its action builds the destination, and cancels it otherwise.
var committing: bool = false
var fade_to_solid_background: bool = false
var _home: Control
var _logo: Control
var _header: Control
var _header_opacity: float = 1.0
var _buttons: Array[Control] = []
var _button_opacities: Array[float] = []
var _action: Callable
var _tween: Tween
var _blocker: Control
var _navigated: bool = false
var _old_pattern: Control
var _new_pattern: Control

func start(home_content: Control, logo: Control, buttons: Array[Control], action: Callable, header: Control = null) -> void:
	layer = 1000
	_home = home_content
	_logo = logo
	_header = header
	if is_instance_valid(_header):
		_header_opacity = FADE.get_opacity(_header)
	_buttons = buttons
	_action = action
	for button: Control in _buttons:
		_button_opacities.append(FADE.get_opacity(button))
	var progress: float = _logo.call("prepare_reverse_departure")
	var close_seconds: float = maxf(FADE_OUT_SECONDS,
		float(_logo.get("reveal_duration")) / LOGO_SCRIPT.PEEL_SPEED_MULTIPLIER / PAPER_CLOSE_SPEED_MULTIPLIER * progress)
	_blocker = Control.new()
	_blocker.name = "HomeBlueTransitionInputBlocker"
	_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_blocker.z_index = RenderingServer.CANVAS_ITEM_Z_MAX
	add_child(_blocker)
	_sync_layout()
	get_viewport().size_changed.connect(_sync_layout)
	_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_method(_fade_foreground, 1.0, 0.0, FADE_OUT_SECONDS)
	# Same geometry and easing as the entrance, reversed with faster paper closure.
	_tween.parallel().tween_method(Callable(_logo, "_set_reveal_progress"), progress, 0.0, close_seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_tween.chain().tween_callback(_show_loading_screen if loading != null else _navigate)

# A completed reward has no Home paper to gather. Cover it before starting
# the work and keep the same input barrier until Home has drawn.
func start_return(action: Callable) -> void:
	layer = 1000
	_action = action
	_returning = true
	_blocker = Control.new()
	add_child(_blocker)
	_sync_layout()
	get_viewport().size_changed.connect(_sync_layout)
	_show_loading_screen()

func _resume_pattern() -> void:
	if _paused_movement != null and _paused_movement.is_valid():
		_paused_movement.play()
	_paused_movement = null
	PATTERN.release_hold(_destination_motion)
	_destination_motion = null

func _show_loading_screen() -> void:
	# The retry control must receive input above the blocker.
	_blocker.z_index = 0
	_loading_screen = load("res://scripts/ui/startup_screen.gd").new()
	_loading_screen.campaign_mode = true
	var source: Control = get_parent().get("content") if _returning else _home
	var motion: Control
	if is_instance_valid(source):
		var pattern_name := "FinalRewardThemePattern" if _returning else "HomeThemePattern"
		var pattern := source.find_child(pattern_name, true, false)
		if pattern != null:
			motion = pattern.get_node_or_null("PatternMotion") as Control
	if motion != null and motion.has_meta(&"pattern_move_tween"):
		var movement: Tween = motion.get_meta(&"pattern_move_tween")
		if movement.is_valid() and movement.is_running():
			_paused_movement = movement
			movement.pause()
	# Home already fills the viewport. Fade only the loading controls over
	# that exact grid, including its current textures, gradient and position.
	_loading_screen.use_live_background = !_returning and (motion != null or loading_crossword)
	add_child(_loading_screen)
	if !_loading_screen.use_live_background:
		if _loading_screen.pattern_motion != null:
			_hold_background(motion)
		else:
			_loading_screen.background_ready.connect(_hold_background.bind(motion), CONNECT_ONE_SHOT)
	_loading_screen.apply_database_language()
	_loading_screen.retry_requested.connect(_begin_loading)
	_screen_fade = FADE.branch(_loading_screen)
	_screen_fade.opacity = 0.0
	if loading_crossword and _loading_screen.use_live_background and DisplayServer.get_name() != "headless":
		RenderingServer.frame_post_draw.connect(_freeze_home, CONNECT_ONE_SHOT)
	_tween = create_tween()
	_tween.tween_property(_screen_fade, "opacity", 1.0, 0.20).set_trans(Tween.TRANS_SINE)
	_tween.tween_callback(_begin_loading)

func _freeze_home() -> void:
	# Only the stationary background belongs in this frame, never the progress bar.
	if is_queued_for_deletion() or !is_zero_approx(_screen_fade.opacity) or !is_instance_valid(_home):
		return
	if _install_frame():
		_home.hide()

func _install_frame() -> bool:
	var frame := COVER.try_gpu_snapshot(get_viewport())
	if frame == null:
		return false
	_level_cover = COVER.snapshot_rect(frame)
	_level_cover.size = _blocker.size
	add_child(_level_cover)
	move_child(_level_cover, 0)
	return true

func _restore_home() -> void:
	if is_instance_valid(_level_cover) and !_returning and !_navigated:
		_level_cover.hide()
		_level_cover.queue_free()
		_level_cover = null
		if is_instance_valid(_home):
			_home.show()

func _hold_background(motion: Control) -> void:
	PATTERN.hold_like(_loading_screen.pattern_motion.get_parent_control(), motion if is_instance_valid(motion) else null)

func _begin_loading() -> void:
	# The loader is now opaque. Keep the reward layout for the collection
	# origins, but stop submitting its draw calls during loading and retries.
	if _returning and !is_instance_valid(_covered_reward):
		_covered_reward = get_parent().get("content") as Control
		if is_instance_valid(_covered_reward) and _covered_reward.visible:
			RenderingServer.canvas_item_set_visible(_covered_reward.get_canvas_item(), false)
		else:
			_covered_reward = null
	_loading_screen.start_fonts()
	_ratio = 0.0
	_loading_screen.clear_load_error()
	_loading_screen.set_progress(0.05)
	loading.begin()
	get_tree().process_frame.connect(_poll_loading)

func _restore_reward() -> void:
	if is_instance_valid(_covered_reward) and _covered_reward.visible:
		RenderingServer.canvas_item_set_visible(_covered_reward.get_canvas_item(), true)
	_covered_reward = null

func _poll_loading() -> void:
	var target: float = loading.progress(self)
	if target < 0.0:
		get_tree().process_frame.disconnect(_poll_loading)
		_loading_screen.show_load_error()
		return
	_ratio = move_toward(_ratio, target, get_process_delta_time() * 4.0)
	_loading_screen.set_progress(0.05 + 0.95 * _ratio)
	if _ratio < 1.0:
		return
	get_tree().process_frame.disconnect(_poll_loading)
	if !_returning:
		loading = null
		if !loading_crossword:
			_resume_pattern()
		_navigate()
		return
	# Present 100% before capturing. Earlier frames still animate the progress bar.
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		if !is_inside_tree() or is_queued_for_deletion():
			return
		if _install_frame():
			_loading_screen.hide()
	loading = null
	# Prepare Home behind the opaque loader and keep both grids stationary
	# at the same coordinates until the last frame of the fade.
	_restore_reward()
	committing = true
	_action.call()
	committing = false
	var destination: Control = get_parent().get("content")
	var clip := destination.find_child("HomeThemePattern", true, false) as Control
	if clip != null:
		_destination_motion = PATTERN.hold_like(clip, _loading_screen.pattern_motion)
	_tween = create_tween()
	if is_instance_valid(_level_cover):
		_tween.tween_property(_level_cover, "modulate:a", 0.0, 0.18).set_trans(Tween.TRANS_SINE)
	else:
		_tween.tween_property(_screen_fade, "opacity", 0.0, 0.18).set_trans(Tween.TRANS_SINE)
	_tween.tween_callback(_finish_return)

func _finish_return() -> void:
	_resume_pattern()
	_finish()

func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()

func _sync_layout() -> void:
	_blocker.size = get_viewport().get_visible_rect().size
	_restore_home()
	if is_instance_valid(_level_cover):
		_level_cover.size = _blocker.size

func _fade_foreground(opacity: float) -> void:
	if is_instance_valid(_header):
		FADE.set_opacity(_header, _header_opacity * opacity)
	if is_instance_valid(_logo):
		_logo.call("set_foreground_opacity", opacity)
	for index: int in range(_buttons.size()):
		if is_instance_valid(_buttons[index]):
			FADE.set_opacity(_buttons[index], _button_opacities[index] * opacity)

func _navigate() -> void:
	if _navigated:
		return
	_navigated = true
	_home.theme = _home.get_parent_control().theme
	if loading_crossword and !is_instance_valid(_level_cover):
		# Render the frozen blue background once so its gradient and icons
		# fade as one image. The progress controls remain above it.
		var surface := SubViewport.new()
		surface.gui_disable_input = true
		# Match the root's pixel grid, including fractional canvas_items scaling.
		var stretch := get_viewport().get_stretch_transform()
		surface.size = Vector2i((_blocker.size * stretch.get_scale()).round())
		surface.size_2d_override = Vector2i(_blocker.size.round())
		surface.global_canvas_transform = stretch
		surface.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(surface)
		_home.reparent(surface, false)
		_level_cover = COVER.snapshot_rect(surface.get_texture())
		_level_cover.size = _blocker.size
		add_child(_level_cover)
		move_child(_level_cover, 0)
	else:
		_home.reparent(self, false)
		move_child(_home, 0)
	if loading_crossword and OS.has_feature("mobile"):
		# Submit 100% and detach Home before building the field. The transition
		# owns the old tree until the fade ends, even with a cached GPU frame.
		await get_tree().process_frame
		if !is_inside_tree() or is_queued_for_deletion() or !is_instance_valid(_home):
			return
	committing = true
	if _action.is_valid():
		_action.call()
	committing = false
	_action = Callable()
	call_deferred("_blend_destination")

func _blend_destination() -> void:
	if is_queued_for_deletion():
		return
	if loading_crossword:
		_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_tween.tween_property(_level_cover, "modulate:a", 0.0, BACKGROUND_BLEND_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_fade_progress()
		_tween.tween_callback(_finish)
		return
	if fade_to_solid_background:
		# The destination owns an opaque dark fill. Fade the live Home above it,
		# including its pattern, so the body changes smoothly to a solid color.
		_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_tween.tween_property(_home, "modulate:a", 0.0, BACKGROUND_BLEND_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_fade_progress()
		_tween.tween_callback(_finish)
		return
	# Deferred destination layout has created its pattern tween by now. Align
	# its phase so icons replace each other in place, without a pattern jump.
	var destination: Control = get_parent().get("content")
	var old_motion: Control = _home.find_child("PatternMotion", true, false) as Control
	var new_motion: Control = destination.find_child("PatternMotion", true, false) as Control
	if old_motion != null and new_motion != null:
		PATTERN.hold_like(new_motion.get_parent_control(), old_motion)
		PATTERN.release_hold(new_motion)
		# Reuse the live Home icons on the destination's opaque blue surface.
		# Only the two icon layers blend; the fill and gradient never lose alpha.
		_old_pattern = old_motion.get_parent() as Control
		_new_pattern = new_motion.get_parent() as Control
		var old_background := _old_pattern.get_parent() as Control
		var new_background := _new_pattern.get_parent() as Control
		# Home now extends behind its HUD; preserve icon screen positions when
		# a destination keeps its pattern below the header.
		_old_pattern.reparent(new_background, true)
		new_background.move_child(_old_pattern, _new_pattern.get_index())
		_new_pattern.modulate.a = 0.0
		old_background.hide()
	# The remaining Home tree is foreground only.
	# Fading a whole page would composite its lower layers independently and
	# reveal the old grid through its own translucent blue overlay.
	var home_background := _home.get_node_or_null("HomeBackgroundOverlay") as Control
	if home_background != null:
		home_background.hide()
	var home_base := _home.get_node_or_null("PortraitBlueBackground") as Control
	if home_base != null:
		home_base.hide()
	_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_property(_home, "modulate:a", 0.0, BACKGROUND_BLEND_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if _old_pattern != null and _new_pattern != null:
		_tween.parallel().tween_property(_old_pattern, "modulate:a", 0.0, BACKGROUND_BLEND_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_tween.parallel().tween_property(_new_pattern, "modulate:a", 1.0, BACKGROUND_BLEND_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_fade_progress()
	_tween.tween_callback(_finish)

func _fade_progress() -> void:
	if is_instance_valid(_screen_fade):
		_tween.parallel().tween_property(_screen_fade, "opacity", 0.0, PROGRESS_FADE_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _finish() -> void:
	finished.emit()
	queue_free()

func _exit_tree() -> void:
	_restore_reward()
	if RenderingServer.frame_post_draw.is_connected(_freeze_home):
		RenderingServer.frame_post_draw.disconnect(_freeze_home)
	_restore_home()
	_resume_pattern()
	if get_tree().process_frame.is_connected(_poll_loading):
		get_tree().process_frame.disconnect(_poll_loading)
	# The old pattern was temporarily adopted by the destination. Release it on
	# completion and cancellation, and leave the destination pattern fully shown.
	if is_instance_valid(_old_pattern):
		_old_pattern.queue_free()
	if is_instance_valid(_new_pattern):
		_new_pattern.modulate.a = 1.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if get_viewport().size_changed.is_connected(_sync_layout):
		get_viewport().size_changed.disconnect(_sync_layout)
