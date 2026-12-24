extends Control
## Shared layout for the saved profile and the editor draft.
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const AVATAR = preload("res://scripts/ui/profile_avatar_button.gd")
const COUNTER = preload("res://scripts/ui/resource_counter_plate.gd")
const LAYOUT = preload("res://scripts/ui/portrait_stage_layout.gd")
const STAR = preload("res://flash_assets/star_currency_icon.png")
const ROUND_BUTTON = preload("res://scripts/ui/stage_round_button.gd")
const ICON_EXTRUSION = preload("res://scripts/ui/portrait_icon_extrusion.gd")
const PENCIL = preload("res://assets/profile/pencil.png")
const BLOCK_SIZE := Vector2(444, 125)
const PENCIL_GAP := 10.0
var host: Node
var _nickname: Label
var _name_hit: Button
var _stars: COUNTER
var _pencil: StageRoundButton
var _avatar: Button

func add_paper(paper_size: Vector2) -> TextureRect:
	# Cache the paper grain. The avatar and nickname remain live.
	var surface := TextureRect.new()
	surface.name = "IdentityPaper"
	surface.size = paper_size
	surface.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(surface)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(surface.size * 2)
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	surface.add_child(viewport)
	surface.texture = viewport.get_texture()
	var paper := ColorRect.new()
	paper.size = Vector2(viewport.size)
	paper.color = PALETTE.WHATMAN_PAPER_FILL
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grain := ShaderMaterial.new()
	grain.shader = preload("res://shaders/whatman_paper.gdshader")
	grain.set_shader_parameter("paper_pixel_size", Vector2(viewport.size))
	grain.set_shader_parameter("grain_strength", 1.0)
	paper.material = grain
	viewport.add_child(paper)
	var mask := ShaderMaterial.new()
	mask.shader = preload("res://shaders/profile_editor_mask.gdshader")
	mask.set_shader_parameter("source_size", surface.size)
	mask.set_shader_parameter("mask_rect", Vector4(0, 0, surface.size.x, surface.size.y))
	mask.set_shader_parameter("tear_progress", 1.0)
	surface.material = mask
	return surface

func build(owner_screen: Node, on_edit: Callable, editor := false) -> void:
	host = owner_screen
	size = BLOCK_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_avatar = AVATAR.new()
	_avatar.name = "ProfileAvatar"
	_avatar.size = Vector2(90, 90)
	_avatar.position = Vector2(30, (size.y - _avatar.size.y) * 0.5)
	_avatar.configure_profile_appearance(_avatar.size.x)
	add_child(_avatar)
	var edit := ROUND_BUTTON.new()
	_pencil = edit
	edit.use_stage_layout = false
	edit.set_color_preset(ROUND_BUTTON.ColorPreset.BLUE)
	edit.drop_shadow_enabled = true
	if editor:
		_avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edit.name = "EditNickname"
		edit.stage_rect = Rect2(0, 44.5, 36, 36)
		edit.pressed.connect(on_edit)
		add_child(edit)
	else:
		_avatar.extra_hit_rect = Rect2(_avatar.size.x - 22, -8, 36, 36)
		_avatar.pressed.connect(on_edit)
		edit.name = "ProfileAvatarEdit"
		edit.stage_rect = _avatar.extra_hit_rect
		_avatar.add_child(edit)
		edit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.position = Vector2(8, 8)
	art.size = Vector2(20, 20)
	edit.add_child(art)
	ICON_EXTRUSION._add_portrait_icon_with_extrusion_to_holder(art, PENCIL, "Pencil", 1, 0.50, 0.70)
	var name_rect := Rect2(156, 39.5, 220, 46) if editor else Rect2(164, 14, 248, 46)
	_nickname = Label.new()
	_nickname.position = name_rect.position
	_nickname.size = name_rect.size
	_nickname.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_nickname.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_nickname.add_theme_font_override("font", FONTS.button_font())
	add_child(_nickname)
	_nickname.name = "PlayerNickname"
	_nickname.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_nickname.add_theme_color_override("font_color", PALETTE.TEXT_DARK)
	_nickname.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if editor:
		_name_hit = Button.new()
		_name_hit.name = "NicknameHitArea"
		_name_hit.position = name_rect.position
		_name_hit.size.y = name_rect.size.y
		_name_hit.focus_mode = Control.FOCUS_NONE
		_name_hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var empty := StyleBoxEmpty.new()
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			_name_hit.add_theme_stylebox_override(state, empty)
		_name_hit.pressed.connect(on_edit)
		add_child(_name_hit)
		return
	_stars = COUNTER.new()
	_stars.name = "PlayerCurrentStars"
	_stars.size = LAYOUT.PORTRAIT_CURRENCY_COUNTER_RECT.size
	_stars.icon_texture = STAR
	_stars.icon_offset = Vector2.ZERO
	_stars.position = Vector2(name_rect.position.x - _stars.icon_origin().x, name_rect.end.y)
	_update_stars(GameState.get_stars())
	add_child(_stars)
	GameState.stars_changed.connect(_update_stars)

func _update_stars(balance: int) -> void:
	_stars.set_value(host._soft_currency_balance_text(balance) if is_instance_valid(host) else str(balance))

func preview(value: String, character_id: int, frame_id: int) -> void:
	_nickname.text = value if !value.is_empty() else tr("PROFILE_DEFAULT_NAME")
	var nickname_font := _nickname.get_theme_font("font")
	var nickname_size := 26
	var width := nickname_font.get_string_size(_nickname.text, HORIZONTAL_ALIGNMENT_LEFT, -1, nickname_size).x
	while nickname_size > 9 and width > _nickname.size.x:
		nickname_size -= 1
		width = nickname_font.get_string_size(_nickname.text, HORIZONTAL_ALIGNMENT_LEFT, -1, nickname_size).x
	_nickname.add_theme_font_size_override("font_size", nickname_size)
	if _name_hit != null:
		_name_hit.size.x = minf(width, _nickname.size.x) + PENCIL_GAP
		_pencil.stage_rect.position.x = _name_hit.get_rect().end.x
	if _avatar.get_meta("character_id", -1) != character_id or _avatar.get_meta("frame_id", -1) != frame_id:
		_avatar.set_portrait(character_id, frame_id)
