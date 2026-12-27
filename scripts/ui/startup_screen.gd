extends Control
signal retry_requested
## The small, static visual shell drawn before the gameplay scene is requested.
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const LAYOUT = preload("res://scripts/ui/portrait_stage_layout.gd")
const PATTERN = preload("res://scripts/ui/portrait_theme_pattern.gd")
const THEMES = preload("res://scripts/core/theme_asset_cache.gd")
const LOGO = preload("res://scripts/ui/startup_logo.gd")
const TRACK = preload("res://scripts/ui/theme_unlock_track.gd")
const TRACK_SHADER = preload("res://shaders/stage_reward_track.gdshader")
const VERSION = preload("res://scripts/ui/application_version.gd")
const TEXT_STYLE = preload("res://scripts/ui/button_text_style.gd")
const DESIGN = preload("res://scripts/core/game_design_config.gd")

var campaign_mode := false
var progress: float = 0.0
var _visual_progress: float = 0.0
var _progress_paused: bool = false
var _idle_speed: float = DESIGN.get_float_range("timings.animations.startup_loading.idle_progress_per_second", 0.001, 1.0)
var _maximum_lead: float = DESIGN.get_float_range("timings.animations.startup_loading.maximum_visual_lead", 0.001, 1.0)
var _incomplete_limit: float = DESIGN.get_float_range("timings.animations.startup_loading.incomplete_limit", 0.01, 0.99)
var use_live_background := false
var pattern_motion: Control
var _logo: Control
var _progress_group: Control
var _track: Panel
var _percentage: Label
var _version: Label
var _retry: Control
var _toast: Control
var _toast_anchor: Control
var _localized: bool = false

signal background_ready
var _awaiting_icons := false
var _fonts: Node

func prepare_background() -> void:
	if use_live_background or pattern_motion != null:
		return
	THEMES.prewarm_background()
	_awaiting_icons = true
	_attach_background()

func _attach_background() -> void:
	var icons := THEMES.background_icons()
	if icons.is_empty():
		_awaiting_icons = THEMES.is_prewarm_pending()
		return
	_awaiting_icons = false
	var clip := PATTERN.add_screen_pattern(self, icons, "LoadingThemePattern", null, 0, campaign_mode)
	move_child(clip, 0)
	pattern_motion = clip.get_node("PatternMotion")
	background_ready.emit()

func start_fonts() -> void:
	if is_instance_valid(_fonts):
		return
	_fonts = preload("res://scripts/ui/home_font_warmup.gd").new()
	add_child(_fonts)
	_fonts.start()

func _ready() -> void:
	name = "LoadingScreen"
	mouse_filter = Control.MOUSE_FILTER_STOP
	if !use_live_background:
		# A return transition can already have a warm grid. Cold startup begins
		# requesting artwork only after the base frame has been submitted.
		if campaign_mode:
			prepare_background()
		PATTERN._add_full_rect_gradient_overlay(self, Color(PALETTE.UI_BLUE_DARK, 0.0),
			Color(PALETTE.UI_BLUE_DARK, 0.7), "BackgroundGradient")
	if !campaign_mode:
		_logo = LOGO.new()
		add_child(_logo)
	_progress_group = Control.new()
	_progress_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_progress_group)
	_build_progress()
	get_viewport().size_changed.connect(_layout)
	_layout()

func _build_progress() -> void:
	_track = TRACK.new()
	_track.name = "LoadingTrack"
	_track.size = Vector2(316.0, 36.5)
	_track.clip_contents = true
	_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var empty := StyleBoxEmpty.new()
	_track.add_theme_stylebox_override("panel", empty)
	_progress_group.add_child(_track)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", empty)
	bar.add_theme_stylebox_override("fill", empty)
	_progress_group.add_child(bar)
	var fill := ColorRect.new()
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill_material := ShaderMaterial.new()
	fill_material.shader = TRACK_SHADER
	fill_material.set_shader_parameter("segmented", false)
	fill_material.set_shader_parameter("track_color", PALETTE.UI_BLUE_DARK)
	fill_material.set_shader_parameter("base_color", PALETTE.BUTTON_BLUE)
	fill_material.set_shader_parameter("highlight_color", Color("#96A9FF"))
	fill.material = fill_material
	_track.add_child(fill)
	_track.configure(bar, fill)
	_percentage = _label(20)
	_percentage.name = "LoadingPercentage"
	_percentage.size = _track.size
	_percentage.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_progress_group.add_child(_percentage)
	set_progress(progress)
	if campaign_mode:
		return
	_version = Label.new()
	VERSION.style_label(_version)
	_version.name = "LoadingVersion"
	_version.text = VERSION.text("Version:")
	_progress_group.add_child(_version)
	_version.size = Vector2(400.0, _version.get_minimum_size().y)
	_version.position = Vector2((_track.size.x - _version.size.x) * 0.5,
		_track.size.y + 3.0 + TRACK.CAPTION_GAP_UNITS)

func _label(font_size: int) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", FONTS.button_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color.WHITE)
	TEXT_STYLE.apply_display(label)
	return label

func set_progress(value: float) -> void:
	progress = clampf(maxf(progress, value), 0.0, 1.0)
	# Real milestones still jump forward; repeated reports keep the idle advance.
	_visual_progress = maxf(_visual_progress, progress)
	_update_progress_view()

func _process(delta: float) -> void:
	if _awaiting_icons and is_visible_in_tree():
		_attach_background()
	if _progress_paused or !is_visible_in_tree() or progress <= 0.0 or progress >= 1.0:
		return
	# Ease toward a bounded lead so long waits never reach completion on their own.
	var ceiling: float = minf(progress + _maximum_lead, _incomplete_limit)
	if _visual_progress < ceiling:
		_visual_progress = lerpf(_visual_progress, ceiling, 1.0 - exp(-_idle_speed / _maximum_lead * delta))
		_update_progress_view()

func _update_progress_view() -> void:
	if _track != null:
		_track.set_value_ratio(_visual_progress)
		_percentage.text = "%d%%" % int(_visual_progress * 100.0)

func apply_database_language() -> void:
	_localized = true
	if _version != null:
		_version.text = VERSION.text()
	if is_instance_valid(_retry):
		_retry.configure(tr("LEADERBOARD_RETRY"), 20)

func clear_load_error() -> void:
	_progress_paused = false
	if is_instance_valid(_retry):
		_retry.hide()
	hide_status_toast()

func show_load_error() -> void:
	_progress_paused = true
	if _retry == null:
		_retry = load("res://scripts/ui/stage_long_button.gd").new()
		_retry.position = Vector2(48.0, -76.0)
		_retry.size = Vector2(220.0, 58.0)
		_progress_group.add_child(_retry)
		_retry.configure(tr("LEADERBOARD_RETRY") if _localized else "Retry", 20)
		_retry.pressed.connect(func():
			_retry.hide()
			retry_requested.emit()
		)
	_retry.show()
	_show_portrait_status_toast(tr("STARTUP_LOAD_ERROR") if _localized else "Couldn't load the game. Please try again")

func _show_portrait_status_toast(message: String) -> void:
	if _toast == null:
		_toast = load("res://scripts/ui/stage_toast.gd").new()
		_toast.grow_downward = true
		var toast_layer := CanvasLayer.new()
		toast_layer.layer = 1003
		add_child(toast_layer)
		_toast_anchor = Control.new()
		_toast_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		toast_layer.add_child(_toast_anchor)
		_toast_anchor.add_child(_toast)
	_layout_toast()
	_toast.set_available_width(480.0)
	_toast.show_message(message, false)

func _layout_toast() -> void:
	if !is_instance_valid(_toast_anchor):
		return
	var fit: float = LAYOUT.fit_scale(size)
	_toast_anchor.scale = Vector2.ONE * fit
	_toast_anchor.position = Vector2(LAYOUT.horizontal_offset(size), LAYOUT.safe_top_inset_pixels(size) + 40.0 * fit)
	_toast_anchor.size = Vector2(480.0, 0.0)

func hide_status_toast() -> void:
	if is_instance_valid(_toast):
		_toast.hide_message()

func _layout() -> void:
	size = get_viewport_rect().size
	var fit: float = LAYOUT.fit_scale(size)
	var adaptive: float = LAYOUT.adaptive_ui_scale(size)
	if _logo != null:
		var logo_scale: float = fit * adaptive
		var bounds := Vector2(506.88, 304.128)
		var texture_size: Vector2 = LAYOUT.WORDMARK_CANVAS
		var logo_size: Vector2 = texture_size * minf(bounds.x / texture_size.x, bounds.y / texture_size.y) * logo_scale
		var logo_position := Vector2(size.x * 0.5, 294.864 * fit) - logo_size * 0.5
		_logo.set_geometry(size, Rect2(logo_position, logo_size))
	_progress_group.scale = Vector2.ONE * fit * adaptive
	var group_height: float = 86.0 * fit * adaptive
	_progress_group.position = Vector2((size.x - 316.0 * fit * adaptive) * 0.5, size.y * 0.9 - group_height * 0.5)
	_layout_toast()
	queue_redraw()

func _draw() -> void:
	if !use_live_background:
		draw_rect(Rect2(Vector2.ZERO, size), PALETTE.REWARD_HEADER)

func pattern_icon_size() -> Vector2:
	return Vector2.ONE * PATTERN.SCREEN_ICON_SIZE

func _exit_tree() -> void:
	if get_viewport().size_changed.is_connected(_layout):
		get_viewport().size_changed.disconnect(_layout)
