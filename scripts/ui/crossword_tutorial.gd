extends Control

signal changed
signal letter_requested(letter: String)

const STAGE = preload("res://scripts/ui/portrait_stage_layout.gd")
const FADE = preload("res://scripts/ui/composited_fade.gd")
const CAT = preload("res://scripts/ui/tutorial_cat.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const EXTRA_COMMENT_AREA_HEIGHT: float = 32.0
const BUBBLE_COLOR := Color.WHITE
const DIM_ALPHA := 0.64
const BUBBLE_TAIL_TIP := Vector2(-15.16, 43.7)
const POINTER_PATH := "res://assets/tutorial_pointer.png"
const POINTER_SHADER := preload("res://scripts/ui/tutorial_pointer.gdshader")
const PAW_TIP := Vector2(0.397, 0.865)
const EXAMPLE_CELL := 1
const NUMBER_WAVE_DURATION := 0.4
const WAVE_DURATION := 1.0
const KEY_PAW_DELAY := 0.18
const SLIDE_DURATION := 0.36
const ROW_FADE := 0.16
const INTRO_ZOOM_DURATION := 0.36
const BUBBLE_SLIDE := 12.0
const TEXT_FADE := 0.12
const TEXT_PADDING := 10.0
const PREVIEW = preload("res://scripts/ui/tutorial_crossword_preview.gd")
const TEXT := [
	"TUTORIAL_WELCOME",
	"TUTORIAL_RULE",
	"TUTORIAL_CELL",
	"TUTORIAL_KEY",
	"TUTORIAL_MORE",
	"TUTORIAL_FINISH",
]
enum Step { WELCOME, RULE, CELL, KEY, COUNT, FINISH, FREE }

var skip_button: Control
var step := Step.WELCOME
var target := -1
var letter := ""
var _grid: Control
var _keys: Array
var _key: Control
var _keyboard: Control
var _shade := ColorRect.new()
var _shade_fade_out: float
var _avatar_fade := FADE.new()
var _bubble_fade := FADE.new()
var _text_fade: Control
var _intro: Tween
var _outro: Tween
var _dialogue: Tween
var _slide: Tween
var _focus_fade: Tween
var _cat := CAT.new()
var _bubble := Panel.new()
var _tail := Node2D.new()
var _heading := RichTextLabel.new()
var _focus := Control.new()
var _count_wave := Control.new()
var _paw := TextureRect.new()
var _action := Button.new()
var _time := 0.0
var _rule_start := 0.0
var _ring := StyleBoxFlat.new()
var _wave := StyleBoxFlat.new()

func create_preview() -> PREVIEW:
	return PREVIEW.new() if GameSession.revealed.count(false) == 4 else null

func prepare(grid: Control, keys: Array, keyboard: Control) -> void:
	name = "CrosswordTutorial"
	_grid = grid
	_keys = keys
	_keyboard = keyboard
	target = GameSession.revealed.find(false)
	letter = GameSession.letters[EXAMPLE_CELL]
	for entry: Dictionary in keys:
		if entry.letter == letter:
			_key = entry.button
	# A restored first guess still needs the counter explanation.
	var remaining: int = GameSession.revealed.count(false)
	if remaining < 4:
		step = Step.COUNT if remaining == 3 and GameSession.correct_letters.has(letter) else Step.FREE
	z_index = 50
	mouse_filter = MOUSE_FILTER_STOP
	hide()
	_shade.color = Color(Color.BLACK, 0.0)
	_decorate(_shade)
	_shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for layer in [_avatar_fade, _bubble_fade]:
		_decorate(layer)
		layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		layer.enable_opaque_bypass()
	_bubble.mouse_filter = MOUSE_FILTER_IGNORE
	_cat.joyful = step == Step.WELCOME or step >= Step.COUNT
	_avatar_fade.add_visual(_cat)
	_bubble_fade.add_visual(_bubble)
	var style := StyleBoxFlat.new()
	style.bg_color = BUBBLE_COLOR
	style.set_corner_radius_all(16)
	style.shadow_size = 5
	style.shadow_color = Color(0, 0, 0, 0.15)
	_bubble.add_theme_stylebox_override("panel", style)
	_heading.bbcode_enabled = true
	_heading.scroll_active = false
	_heading.add_theme_font_override("normal_font", FONTS.keyboard_font())
	_heading.add_theme_color_override("default_color", PALETTE.TEXT_DARK)
	_heading.mouse_filter = MOUSE_FILTER_IGNORE
	_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bubble.add_child(_heading)
	_text_fade = FADE.wrap(_heading)
	_text_fade.enable_opaque_bypass()
	# Give the protruding tail its own drawing bounds during the composited fade.
	_bubble.add_child(_tail)
	_tail.draw.connect(_draw_tail)
	_decorate(_focus)
	_focus.z_index = 2
	_focus.draw.connect(_draw_focus)
	_count_wave.mouse_filter = MOUSE_FILTER_IGNORE
	_count_wave.hide()
	_key.add_overlay_below_count(_count_wave)
	_count_wave.draw.connect(_draw_count_wave)
	_ring.draw_center = false
	_ring.border_color = PALETTE.SUCCESS
	_wave.draw_center = false
	_decorate(_paw)
	_paw.z_index = 3
	_paw.texture = load(POINTER_PATH)
	_paw.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_paw.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var paw_material := ShaderMaterial.new()
	paw_material.shader = POINTER_SHADER
	paw_material.set_shader_parameter("outline_color", PALETTE.BUTTON_BLUE_OUTLINE)
	paw_material.set_shader_parameter("shadow_color", Color(PALETTE.NAV_TEXT_SHADOW, 0.30))
	_paw.material = paw_material
	_action.flat = true
	_action.focus_mode = FOCUS_NONE
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		_action.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_action.pressed.connect(_advance)
	add_child(_action)

func _decorate(node: Control) -> void:
	node.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(node)

func _ready() -> void:
	get_viewport().size_changed.connect(_resize)
	_resize()
	if step == Step.WELCOME:
		# Shape the first line at its final width while the grid is entering.
		_heading.text = tr(TEXT[step])
		_layout()
		_heading.get_content_height()

func _resize() -> void:
	size = get_viewport_rect().size

func warm_up() -> void:
	if step != Step.WELCOME:
		return
	# Draw the real materials, font and composited layers behind the opaque loader.
	# Freeze input, gaze and pose until the normal entrance starts.
	process_mode = Node.PROCESS_MODE_DISABLED
	_action.disabled = true
	_avatar_fade.opacity = 0.5
	_bubble_fade.opacity = 0.5
	_paw.show()
	show()

func finish_warm_up() -> void:
	if process_mode != Node.PROCESS_MODE_DISABLED:
		return
	hide()
	_paw.hide()
	process_mode = Node.PROCESS_MODE_INHERIT

func begin(fade_duration: float, fade_out_duration: float) -> void:
	if step == Step.FREE or visible:
		return
	_shade_fade_out = fade_out_duration
	_action.disabled = true
	_avatar_fade.opacity = 0.0
	_bubble_fade.opacity = 0.0
	_cat.pose_settled.connect(_show_bubble, CONNECT_ONE_SHOT)
	_sync()
	_intro = create_tween().set_parallel(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_intro.tween_method(_set_shade, 0.0, DIM_ALPHA, fade_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_intro.tween_property(_avatar_fade, "opacity", 1.0, fade_duration).set_trans(Tween.TRANS_SINE)

func _set_shade(amount: float) -> void:
	_shade.color.a = amount
	_grid.set_tutorial_paper_dim(amount)

func _show_bubble() -> void:
	if !visible or _outro != null:
		return
	_dialogue = create_tween().set_trans(Tween.TRANS_SINE)
	_dialogue.tween_method(_reveal_bubble, 0.0, 1.0, ROW_FADE)
	_dialogue.finished.connect(_finish_dialogue, CONNECT_ONE_SHOT)

func _reveal_bubble(progress: float) -> void:
	_bubble_fade.position.x = lerpf(-BUBBLE_SLIDE * STAGE.fit_scale(size), 0.0, progress)
	_bubble_fade.opacity = progress

func _change_text(title: String) -> void:
	if _bubble_fade.opacity == 0.0:
		if _heading.text != title:
			_heading.text = title
		return
	_action.disabled = true
	_dialogue = create_tween().set_trans(Tween.TRANS_SINE)
	_dialogue.tween_property(_text_fade, "opacity", 0.0, TEXT_FADE)
	_dialogue.tween_callback(_heading.set_text.bind(title))
	_dialogue.tween_property(_text_fade, "opacity", 1.0, TEXT_FADE)
	_dialogue.finished.connect(_finish_dialogue, CONNECT_ONE_SHOT)

func _finish_dialogue() -> void:
	if step == Step.RULE:
		_rule_start = _time
	_dialogue = null
	_action.disabled = false

func _exit_tree() -> void:
	_stop_transitions()
	if _outro != null:
		_outro.kill()

func _stop_transitions() -> void:
	for tween: Tween in [_intro, _dialogue, _slide, _focus_fade]:
		if tween != null:
			tween.kill()

func _show_keyboard() -> void:
	_action.disabled = true
	_paw.hide()
	_focus.hide()
	_keyboard.show()
	_slide_keyboard(0.0)
	_slide = create_tween()
	_slide.tween_method(_slide_keyboard, 0.0, 1.0, SLIDE_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	for layer in [_avatar_fade, _bubble_fade]:
		_slide.parallel().tween_property(layer, "opacity", 0.0, ROW_FADE).set_trans(Tween.TRANS_SINE)
	_slide.tween_callback(_show_key_instruction)
	_slide.tween_property(_avatar_fade, "opacity", 1.0, ROW_FADE).set_trans(Tween.TRANS_SINE)
	_slide.finished.connect(func(): _slide = null, CONNECT_ONE_SHOT)

func _slide_keyboard(progress: float) -> void:
	var offset: float = _grid.keyboard_slide_distance() * (1.0 - progress)
	_keyboard.position.y = offset
	_grid.set_keyboard_offset(offset)
	_update_shade_bounds()

func _update_shade_bounds() -> void:
	# The keyboard background starts where the moving crossword paper ends.
	_shade.offset_bottom = minf(0.0, _grid.paper_bottom_y() - get_global_rect().end.y)

func _show_key_instruction() -> void:
	step = Step.KEY
	_time = 0.0
	_cat.pose_settled.connect(_show_bubble, CONNECT_ONE_SHOT)
	_cat.replay_entrance()
	_sync()

func dismiss(on_finished: Callable) -> void:
	if !visible or _outro != null:
		return
	_stop_transitions()
	_action.disabled = true
	skip_button.mouse_filter = MOUSE_FILTER_IGNORE
	_outro = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE)
	_outro.tween_method(_set_shade, _shade.color.a, 0.0, _shade_fade_out).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for layer in [_avatar_fade, _bubble_fade]:
		_outro.tween_property(layer, "opacity", 0.0, ROW_FADE)
	for control: Control in [_paw, _focus, _count_wave, skip_button]:
		_outro.tween_property(control, "modulate:a", 0.0, ROW_FADE)
	_outro.finished.connect(_finish_dismiss.bind(on_finished), CONNECT_ONE_SHOT)

func _finish_dismiss(on_finished: Callable) -> void:
	hide()
	skip_button.hide()
	process_mode = PROCESS_MODE_DISABLED
	on_finished.call()

func _finish_tutorial() -> void:
	if _slide != null:
		_slide_keyboard(1.0)
		_slide = null
	step = Step.FREE
	_sync()

func _show_rule() -> void:
	_grid.dismiss_intro()
	step = Step.RULE
	_sync()
	_show_bubble()

func _advance() -> void:
	if _action.disabled:
		return
	match step:
		Step.WELCOME:
			_action.disabled = true
			_paw.hide()
			_cat.joyful = false
			_dialogue = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			_dialogue.tween_property(_bubble_fade, "opacity", 0.0, ROW_FADE)
			_dialogue.tween_method(_grid.set_intro_progress, 0.0, 1.0, INTRO_ZOOM_DURATION)
			_dialogue.finished.connect(_show_rule, CONNECT_ONE_SHOT)
			return
		Step.RULE:
			step = Step.CELL
		Step.CELL:
			_grid.select_cell(target)
			_show_keyboard()
			return
		Step.KEY:
			letter_requested.emit(letter)
			return
		Step.COUNT:
			step = Step.FINISH
		Step.FINISH:
			dismiss(_finish_tutorial)
			return
	_sync()

func accept_letter(value: String) -> bool:
	if step == Step.FREE:
		return true
	if _action.disabled or step != Step.KEY or value != letter or _grid.selected_cell != target:
		return false
	step = Step.COUNT
	_sync(false)
	return true

func _sync(refresh: bool = true) -> void:
	_grid.set_tutorial_focus(step < Step.FREE, step < Step.KEY, EXAMPLE_CELL if step in [Step.RULE, Step.CELL] else -1)
	visible = step != Step.FREE
	_count_wave.visible = step == Step.COUNT
	# Keep the expanding ripple above adjacent keys, still below its own badge.
	_key.z_index = 1 if _count_wave.visible else 0
	if visible:
		_cat.joyful = step == Step.WELCOME or step >= Step.COUNT
		var title := tr(TEXT[step])
		if step == Step.RULE:
			var green := "[color=#" + PALETTE.SUCCESS_BORDER.to_html(false) + "]%s[/color]"
			title = title % [green % _grid.tutorial_number(EXAMPLE_CELL), green % letter]
		elif step == Step.COUNT:
			title = title % ("#" + PALETTE.BUTTON_ORANGE_PRESSED.to_html(false))
		_change_text(title)
		_focus.visible = step in [Step.RULE, Step.CELL, Step.KEY]
		if _focus_fade != null:
			_focus_fade.kill()
		if _focus.visible:
			_focus.modulate.a = 0.0
			_focus_fade = create_tween()
			_focus_fade.tween_property(_focus, "modulate:a", 1.0, 0.2).set_trans(Tween.TRANS_SINE)
		_layout()
	if refresh:
		changed.emit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready() and visible:
		_layout()

func _layout() -> void:
	_update_shade_bounds()
	var fit := STAGE.fit_scale(size)
	var first_key: Control = _keys[0].button
	var bottom := get_global_rect().end.y if step < Step.KEY else first_key.get_global_rect().position.y
	var center_y := lerpf(_grid.comment_area_top(), bottom, 0.5)
	var center := get_global_transform().affine_inverse() * Vector2(global_position.x + size.x * 0.5, center_y)
	_cat.size = Vector2.ONE * 93.0 * fit
	_bubble.size = Vector2(362, 106) * fit
	var gap := 8.0 * fit
	var row_left := center.x - (_cat.size.x + gap + _bubble.size.x) * 0.5
	_cat.position = Vector2(row_left, center.y - _cat.size.y * 0.5)
	_bubble.position = Vector2(_cat.position.x + _cat.size.x + gap, center.y - _bubble.size.y * 0.5)
	_heading.add_theme_font_size_override("normal_font_size", roundi(fit * 21))
	_heading.position = Vector2(TEXT_PADDING, 3) * fit
	_heading.size = _bubble.size - 2.0 * _heading.position
	_tail.queue_redraw()
	_update_target()
	_animate_paw()

func _advances_from_bubble() -> bool:
	return step in [Step.WELCOME, Step.RULE, Step.COUNT, Step.FINISH]

func _process(delta: float) -> void:
	if !visible or _outro != null or (_slide != null and step == Step.CELL):
		return
	_time += delta
	if _focus.visible:
		_update_target()
	if _count_wave.visible:
		_count_wave.queue_redraw()
	_animate_paw()

func _update_target() -> void:
	if _focus.visible:
		var cell := EXAMPLE_CELL if step == Step.RULE else target
		var node: Control = _key if step == Step.KEY else _grid.tutorial_tile(cell)
		var rect: Rect2 = get_global_transform().affine_inverse() * node.get_global_rect()
		_focus.position = rect.position
		_focus.size = rect.size
		_focus.queue_redraw()
	var hit := Rect2(Vector2.ZERO, size) if _advances_from_bubble() else _focus.get_rect()
	_action.position = hit.position
	_action.size = hit.size

func _draw_tail() -> void:
	var fit := STAGE.fit_scale(size)
	var tail := PackedVector2Array([Vector2(1, 45) * fit, BUBBLE_TAIL_TIP * fit, Vector2(1, 67) * fit])
	_tail.draw_colored_polygon(tail, BUBBLE_COLOR)
	_tail.draw_polyline(tail, BUBBLE_COLOR, fit, true)

func _draw_focus() -> void:
	var fit := STAGE.fit_scale(size)
	var rect := Rect2(Vector2.ZERO, _focus.size).grow(3 * fit)
	if step == Step.RULE:
		if _dialogue != null:
			return
		var elapsed := fposmod(_time - _rule_start, NUMBER_WAVE_DURATION + WAVE_DURATION)
		if elapsed < NUMBER_WAVE_DURATION:
			var center: Vector2 = _focus.get_global_transform().affine_inverse() * _grid.tutorial_number_center(EXAMPLE_CELL)
			var radius := 9.0 * fit
			var number_rect := Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)
			_draw_wave(_focus, number_rect, fit, elapsed / NUMBER_WAVE_DURATION)
		else:
			_draw_wave(_focus, rect, fit, (elapsed - NUMBER_WAVE_DURATION) / WAVE_DURATION)
		return
	_ring.set_border_width_all(maxi(2, roundi(3 * fit)))
	_ring.set_corner_radius_all(roundi(10 * fit))
	_focus.draw_style_box(_ring, rect)
	_draw_wave(_focus, rect, fit)

func _draw_count_wave() -> void:
	_draw_wave(_count_wave, Rect2(Vector2.ZERO, _count_wave.size), 1.0)

func _draw_wave(layer: Control, rect: Rect2, fit: float, phase: float = fposmod(_time - 0.5, WAVE_DURATION) / WAVE_DURATION) -> void:
	var spread := 9.0 * fit * (1.0 - pow(1.0 - phase, 2.0))
	_wave.border_color = Color(PALETTE.SUCCESS, 0.85 * (1.0 - phase))
	_wave.set_border_width_all(maxi(1, roundi(2 * fit)))
	_wave.set_corner_radius_all(roundi(10 * fit + spread))
	layer.draw_style_box(_wave, rect.grow(spread))

func _animate_paw() -> void:
	var keep_bubble_paw := step == Step.FINISH
	_paw.visible = keep_bubble_paw or (!_action.disabled and (step != Step.KEY or _time >= KEY_PAW_DELAY))
	var fit := STAGE.fit_scale(size)
	var point: Vector2
	var angle := 0.0
	if _advances_from_bubble():
		point = _bubble.position + Vector2(_bubble.size.x - 34 * fit, 18 * fit)
	elif step == Step.KEY:
		point = _focus.position + _focus.size * Vector2(0.5, 0.19)
	else:
		point = _focus.position + _focus.size * Vector2(0.72, 0.5)
		angle = PI * 0.6
	var lift := 0.5 + 0.5 * cos(_time * TAU)
	var offset := Vector2.UP.rotated(angle) * 8.0 * lift * fit
	_paw.size = Vector2.ONE * 85.0 * fit
	_paw.pivot_offset = PAW_TIP * _paw.size
	_paw.position = point + offset - _paw.pivot_offset
	_paw.rotation = angle
	(_paw.material as ShaderMaterial).set_shader_parameter("shadow_opacity", 1.0 - lift)
