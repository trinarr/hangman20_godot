extends Button
## Shared portrait and frame styling for Home, Profile and rankings.
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const MASK = preload("res://scripts/ui/rounded_rect_texture_mask.gdshader")
const PROFILE = preload("res://scripts/core/player_profile.gd")
const CATS_PATH := "res://assets/profile/cats.png"
const TUTORIAL_CAT = preload("res://assets/profile/default_avatar.res")
static var _portraits: Dictionary = {}
static var _silhouette: ImageTexture

static func portrait(id: int) -> AtlasTexture:
	id = clampi(id, 1, PROFILE.AVATARS.size())
	# Share tiles while visible without pinning the costume atlas after leaving.
	var tile: AtlasTexture = _portraits[id].get_ref() if _portraits.has(id) else null
	if tile == null:
		tile = AtlasTexture.new()
		var region: Rect2 = PROFILE.AVATARS[id].region
		if !region.has_area():
			tile.atlas = TUTORIAL_CAT
			var side := TUTORIAL_CAT.get_height()
			tile.region = Rect2(0, 0, side, side)
		else:
			tile.atlas = load(CATS_PATH)
			tile.region = region
		tile.filter_clip = true
		_portraits[id] = weakref(tile)
	return tile

const PROFILE_SIZE := 117.0
const SMALL_OUTLINE_WIDTH := 1
const LARGE_OUTLINE_WIDTH := SMALL_OUTLINE_WIDTH
var _appearance_scale := 1.0
var outer_outline_width := SMALL_OUTLINE_WIDTH
var portrait_enabled := true
var frame_shadow_enabled := true
var solid_background_color := Color.TRANSPARENT
var resting_scale: float = 1.0:
	set(value):
		resting_scale = value
		if _press_tween != null and _press_tween.is_valid():
			_press_tween.kill()
		scale = Vector2.ONE * resting_scale
var extra_hit_rect := Rect2()
var frame_color: Color = PALETTE.BUTTON_BLUE_OUTLINE
var frame_width: int = 2
var corner_radius: int = 12
var image_inset: float = 4.0
var avatar_texture: Texture2D:
	set(value):
		avatar_texture = value
		if is_instance_valid(_image):
			_image.texture = value
			_sync_silhouette()
var _press_tween: Tween
var _image: TextureRect
var _outer_frame_style: StyleBoxFlat

func configure_profile_appearance(side: float) -> void:
	_appearance_scale = side / PROFILE_SIZE
	outer_outline_width = LARGE_OUTLINE_WIDTH if side >= PROFILE_SIZE else SMALL_OUTLINE_WIDTH
	solid_background_color = Color.WHITE
	frame_color = PROFILE.FRAME_COLORS[GameState.player_frame_id - 1]
	frame_width = maxi(1, roundi(6 * _appearance_scale)) + 1
	corner_radius = maxi(1, roundi(14 * _appearance_scale))
	image_inset = frame_width
	refresh_character()

func refresh_character() -> void:
	if portrait_enabled:
		set_portrait(int(GameState.settings[5]), GameState.player_frame_id)

func set_portrait(id: int, frame_id: int) -> void:
	frame_color = PROFILE.FRAME_COLORS[frame_id - 1]
	set_cat(id)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		if has_theme_stylebox_override(state):
			(get_theme_stylebox(state) as StyleBoxFlat).border_color = frame_color
	set_meta("frame_id", frame_id)

func set_cat(id: int) -> void:
	avatar_texture = portrait(id)
	solid_background_color = PROFILE.AVATARS[id].background
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		if has_theme_stylebox_override(state):
			(get_theme_stylebox(state) as StyleBoxFlat).bg_color = solid_background_color
	set_meta("character_id", id)

func _ready() -> void:
	if portrait_enabled:
		visible = GameState.is_single_player_guided_onboarding_completed()
		GameState.guided_onboarding_finished.connect(show)
	resized.connect(_sync_press_pivot)
	button_down.connect(func(): _animate_press(true))
	button_up.connect(func(): _animate_press(false))
	visibility_changed.connect(_reset_press_if_hidden)
	_sync_press_pivot()
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_outer_frame_style = StyleBoxFlat.new()
	_outer_frame_style.draw_center = false
	_outer_frame_style.border_color = PALETTE.TEXT_DARK
	_outer_frame_style.set_border_width_all(outer_outline_width)
	_outer_frame_style.set_corner_radius_all(corner_radius + outer_outline_width)
	queue_redraw()
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = PALETTE.BUTTON_BLUE_PRESSED if state == "pressed" else PALETTE.BUTTON_BLUE
		if solid_background_color.a > 0.0:
			style.bg_color = solid_background_color
		style.border_color = frame_color
		style.set_border_width_all(frame_width)
		style.set_corner_radius_all(corner_radius)
		if frame_shadow_enabled:
			style.shadow_color = Color(0.07, 0.12, 0.24, 0.22)
			style.shadow_size = 1
			style.shadow_offset = Vector2(0, 2 if state != "pressed" else 1)
		add_theme_stylebox_override(state, style)
	_image = TextureRect.new()
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_image.name = "AvatarTexture"
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_image.texture = avatar_texture
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_image.offset_left = image_inset
	_image.offset_top = image_inset
	_image.offset_right = -image_inset
	_image.offset_bottom = -image_inset
	var mask := ShaderMaterial.new()
	mask.shader = MASK
	mask.set_shader_parameter("local_coordinates", true)
	_image.material = mask
	_sync_silhouette()
	add_child(_image)
	# Keep previously attached decorations above the portrait.
	move_child(_image, 0)
	_image.resized.connect(_sync_mask)
	_sync_mask()

func _draw() -> void:
	if _outer_frame_style != null:
		draw_style_box(_outer_frame_style, Rect2(Vector2.ZERO, size).grow(outer_outline_width))

func _has_point(point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).has_point(point) or extra_hit_rect.has_point(point)

func _sync_silhouette() -> void:
	var tile := avatar_texture as AtlasTexture
	var costumed := tile != null and tile.atlas != null and tile.atlas.resource_path == CATS_PATH
	if costumed and _silhouette == null:
		_silhouette = ImageTexture.create_from_image(preload("res://assets/profile/cats_mask.res"))
	(_image.material as ShaderMaterial).set_shader_parameter("silhouette", _silhouette if costumed else null)

func _sync_mask() -> void:
	var mask := _image.material as ShaderMaterial
	mask.set_shader_parameter("source_size", _image.size)
	mask.set_shader_parameter("mask_rect", Vector4(0, 0, _image.size.x, _image.size.y))
	mask.set_shader_parameter("corner_radius", maxf(0, corner_radius - image_inset))

func _sync_press_pivot() -> void:
	pivot_offset = size * 0.5

func _animate_press(down: bool) -> void:
	if _press_tween != null and _press_tween.is_valid():
		_press_tween.kill()
	_press_tween = create_tween()
	_press_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_press_tween.tween_property(self, "scale", Vector2.ONE * resting_scale * (0.94 if down else 1.0), 0.055 if down else 0.085).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _reset_press_if_hidden() -> void:
	if !is_visible_in_tree():
		if _press_tween != null and _press_tween.is_valid():
			_press_tween.kill()
		scale = Vector2.ONE * resting_scale

func _exit_tree() -> void:
	if _press_tween != null and _press_tween.is_valid():
		_press_tween.kill()
