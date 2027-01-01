class_name StageLetterButton
extends "res://scripts/ui/flash_stage_texture_button.gd"

signal feedback_started(is_correct: bool)
signal wrong_letter_feedback_finished

const UI_FONTS = preload("res://scripts/ui/ui_fonts.gd")
const UI_PALETTE = preload("res://scripts/ui/ui_palette.gd")
const CARD_STYLE = preload("res://scripts/ui/quiz_answer_card_style.gd")
const BUTTON_TEXT_STYLE = preload("res://scripts/ui/button_text_style.gd")
const COUNTED_FACE_SHADER: Shader = preload("res://shaders/crossword_key_gradient.gdshader")
const FADE = preload("res://scripts/ui/composited_fade.gd")

enum LetterState {
	NORMAL,
	WRONG,
	CORRECT,
	PARTIAL,
}

const USED_OPACITY: float = 0.48
const DEFAULT_FONT_SIZE: int = 27
const COUNT_BADGE_DIAMETER: float = 19.0
const COUNT_FONT_SIZE: int = 15
const WRONG_LETTER_FEEDBACK_SPEED: float = 1.5
const LETTER_PRESSED_SCALE := Vector2(0.90, 0.90)
const LETTER_MARK_BOUNCE_SCALE := Vector2(1.32, 1.32)
const LETTER_MARK_BOUNCE_GROW_DURATION: float = 0.18
const LETTER_MARK_BOUNCE_SETTLE_DURATION: float = 0.25
const WRONG_GUESS_SHAKE_OFFSETS := [-4.0, 4.0, -3.2, 3.2, -1.6, 1.6, 0.0]

const NORMAL_COLOR := UI_PALETTE.UI_BLUE
const CROSSED_COLOR := UI_PALETTE.ERROR
const CIRCLED_COLOR := UI_PALETTE.SUCCESS

var letter_text: String = ""
var letter_state: int = LetterState.NORMAL
var letter_font_size: int = DEFAULT_FONT_SIZE
var remaining_count: int = 0

var _key_visual: FADE
var _used_layer: FADE
var _entrance_active := false
var _face: Panel
static var _key_style: StyleBoxFlat
var _counted_face_material: ShaderMaterial
var _label: Label
var _count_badge: Panel
var _count_label: Label
var _letter_bounce_tween: Tween
var _feedback_duration: float = 0.0
var _feedback_pending: bool = false
var _feedback_correct: bool = false
var _last_count_during_feedback: int = 0
var _count_badge_pending: bool = false
var _count_badge_bounce_duration: float = 0.22
var _correct_guess_glyph: Label
var _wrong_guess_feedback: bool = false
var _wrong_guess_fade: FADE
var _wrong_shake_step: float = 0.065

func _ready() -> void:
	press_scale_enabled = true
	pressed_scale = LETTER_PRESSED_SCALE
	disabled_overlay_alpha = 0.0
	# Establish the button size before adding children to avoid repeated layout.
	super._ready()
	_build_key_visual()
	resized.connect(_sync_layout)
	_sync_visuals()
	_sync_layout()
	if _feedback_pending:
		_start_feedback.call_deferred()

func _exit_tree() -> void:
	_feedback_pending = false
	_count_badge_pending = false
	_last_count_during_feedback = 0
	if _letter_bounce_tween != null and _letter_bounce_tween.is_valid():
		_letter_bounce_tween.kill()
	_letter_bounce_tween = null
	_clear_cell_feedback()
	super._exit_tree()

func configure(
	letter_value: String,
	state_value: int = LetterState.NORMAL,
	font_size_value: int = DEFAULT_FONT_SIZE,
	disabled_value: bool = false,
	animate_feedback: bool = false,
	count_value: int = 0,
	misplaced_feedback: bool = false
) -> void:
	var next_letter: String = letter_value.to_upper()
	var keep_feedback: bool = (
		!animate_feedback and letter_text == next_letter and letter_state == state_value and remaining_count == count_value
		and (_feedback_pending or (_letter_bounce_tween != null and _letter_bounce_tween.is_valid()))
	)
	var was_wrong_feedback: bool = has_wrong_letter_feedback()
	var was_count_badge_pending: bool = _count_badge_pending
	var first_count: bool = animate_feedback and state_value == LetterState.PARTIAL and count_value > 0 and (next_letter != letter_text or remaining_count == 0)
	if !keep_feedback:
		if _letter_bounce_tween != null and _letter_bounce_tween.is_valid():
			_letter_bounce_tween.kill()
		_letter_bounce_tween = null
		_clear_cell_feedback()
		_feedback_pending = animate_feedback and state_value != LetterState.NORMAL
		_feedback_correct = !misplaced_feedback and state_value in [LetterState.CORRECT, LetterState.PARTIAL]
		_count_badge_pending = first_count or (_feedback_pending and count_value > 0 and next_letter == letter_text and was_count_badge_pending)
		_last_count_during_feedback = 0
		if _feedback_pending and _feedback_correct and count_value == 0 and letter_text == next_letter and !was_count_badge_pending:
			_last_count_during_feedback = remaining_count
		if is_instance_valid(_label):
			_label.scale = Vector2.ONE
		if _count_badge != null:
			_count_badge.scale = Vector2.ONE
	letter_text = next_letter
	letter_state = state_value
	letter_font_size = font_size_value
	remaining_count = count_value
	disabled = disabled_value
	if !is_inside_tree():
		return
	if !keep_feedback:
		_sync_visuals()
		if _counted_face_material != null and (first_count or !_count_badge_pending):
			_counted_face_material.set_shader_parameter("reveal", 0.0 if first_count else 1.0)
	if _feedback_pending:
		_start_feedback.call_deferred()
	if was_wrong_feedback and !has_wrong_letter_feedback():
		wrong_letter_feedback_finished.emit()

func _build_key_visual() -> void:
	_key_visual = FADE.new()
	_key_visual.name = "KeyVisual"
	_key_visual.enable_opaque_bypass()
	if _key_style == null:
		_key_style = CARD_STYLE.face_style()
		_key_style.set_corner_radius_all(PORTRAIT_LAYOUT.CROSSWORD_CELL_CORNER_RADIUS)
	_face = Panel.new()
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.add_theme_stylebox_override("panel", _key_style)
	_key_visual.add_visual(_face)

	_label = Label.new()
	_label.name = "Text"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", UI_FONTS.gameplay_letter_font())
	_key_visual.add_visual(_label)
	add_child(_key_visual)

func _build_count_badge() -> void:
	var badge_style := StyleBoxFlat.new()
	badge_style.bg_color = UI_PALETTE.BUTTON_ORANGE_PRESSED
	badge_style.set_corner_radius_all(roundi(COUNT_BADGE_DIAMETER * 0.5))
	_count_badge = Panel.new()
	_count_badge.name = "RemainingCountBadge"
	_count_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_badge.size = Vector2.ONE * COUNT_BADGE_DIAMETER
	_count_badge.pivot_offset = _count_badge.size * 0.5
	_count_badge.add_theme_stylebox_override("panel", badge_style)
	_position_count_badge()

	_count_label = Label.new()
	_count_label.name = "RemainingCount"
	_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count_label.add_theme_font_override("font", UI_FONTS.gameplay_letter_font())
	_count_label.add_theme_font_size_override("font_size", COUNT_FONT_SIZE)
	_count_label.add_theme_color_override("font_color", Color.WHITE)
	_count_badge.add_child(_count_label)
	_count_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_key_visual.add_visual(_count_badge)

func _position_count_badge() -> void:
	_count_badge.position = Vector2(size.x - COUNT_BADGE_DIAMETER * 0.82, -COUNT_BADGE_DIAMETER * 0.18)

func _sync_visuals() -> void:
	_label.text = letter_text
	_label.add_theme_font_size_override("font_size", letter_font_size)
	_sync_key_mark(_feedback_pending)
	_sync_used_layer()

func bind_used_layer(layer: FADE, wait_for_entrance: bool) -> void:
	_used_layer = layer
	_entrance_active = wait_for_entrance

func finish_entrance() -> void:
	if _entrance_active:
		_entrance_active = false
		_sync_used_layer()

func is_grouped() -> bool:
	return _key_visual.get_parent() != self

func key_opacity() -> float:
	return _used_layer.opacity if is_grouped() else _key_visual.opacity

func _sync_used_layer() -> void:
	# Keep input and animated keys on the button. Only settled, non-overlapping
	# faces share a single compositing pass in the keyboard's coordinate space.
	var alpha := 1.0 if _feedback_pending else _rest_opacity()
	var grouped := _used_layer != null and !_entrance_active and alpha == USED_OPACITY
	if grouped != is_grouped():
		if grouped:
			_key_visual.reparent(_used_layer._layout_root, false)
			_sync_grouped_transform()
		else:
			_key_visual.reparent(self, false)
			_key_visual.position = Vector2.ZERO
			_sync_visual_child_scales()
	_key_visual.opacity = 1.0 if grouped else alpha

func _sync_to_stage() -> void:
	super._sync_to_stage()
	if is_instance_valid(_key_visual) and is_grouped():
		_sync_grouped_transform()

func _sync_grouped_transform() -> void:
	_key_visual.pivot_offset = Vector2.ZERO
	_key_visual.position = position
	_key_visual.scale = scale

func _sync_key_mark(show_feedback: bool = false) -> void:
	var glyph_color: Color = UI_PALETTE.DISABLED
	match letter_state:
		LetterState.NORMAL, LetterState.PARTIAL:
			glyph_color = UI_PALETTE.TEXT_DARK
	if show_feedback:
		if _feedback_correct:
			glyph_color = UI_PALETTE.SUCCESS_BORDER
		else:
			glyph_color = UI_PALETTE.ERROR
	_label.add_theme_color_override("font_color", glyph_color)
	var visible_count: int = maxi(remaining_count, _last_count_during_feedback)
	var has_count: bool = visible_count > 0
	if _count_badge == null:
		if !has_count:
			return
		_build_count_badge()
	_count_label.visible = has_count and !_count_badge_pending
	_count_badge.visible = _count_label.visible
	_count_label.text = str(visible_count) if has_count else ""
	if has_count and !_count_label.has_node("DisplayTextShaderEffect"):
		BUTTON_TEXT_STYLE.apply_display(_count_label)
	if has_count and _counted_face_material == null:
		_counted_face_material = ShaderMaterial.new()
		_counted_face_material.shader = COUNTED_FACE_SHADER
		_counted_face_material.set_shader_parameter("corner_color", UI_PALETTE.BUTTON_ORANGE)
		_counted_face_material.set_shader_parameter("face_size", _face.size)
		_counted_face_material.set_shader_parameter("reveal", 0.0 if _count_badge_pending else 1.0)
	_face.material = _counted_face_material if has_count else null

func add_overlay_below_count(overlay: Control) -> void:
	_key_visual.add_visual(overlay)
	if _count_badge != null:
		overlay.get_parent().move_child(overlay, _count_badge.get_index())
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _rest_opacity() -> float:
	return 1.0 if letter_state in [LetterState.NORMAL, LetterState.PARTIAL] else USED_OPACITY

func _sync_layout() -> void:
	_key_visual.size = size
	_face.size = size
	if _counted_face_material != null:
		_counted_face_material.set_shader_parameter("face_size", size)
	_label.size = size
	_label.pivot_offset = size * 0.5
	if _count_badge != null:
		_position_count_badge()
	_sync_visual_child_scales()

func feedback_bounce_time_left() -> float:
	if _feedback_pending:
		return _planned_feedback_duration()
	if _letter_bounce_tween != null and _letter_bounce_tween.is_valid():
		return maxf(0.0, _feedback_duration - _letter_bounce_tween.get_total_elapsed_time())
	return 0.0

func _planned_feedback_duration() -> float:
	var duration: float = (LETTER_MARK_BOUNCE_GROW_DURATION + LETTER_MARK_BOUNCE_SETTLE_DURATION) / _feedback_speed()
	if _wrong_guess_feedback:
		duration += _wrong_shake_step * WRONG_GUESS_SHAKE_OFFSETS.size()
	if _count_badge_pending:
		duration += _count_badge_bounce_duration
	return duration

func _feedback_speed() -> float:
	return 1.0 if _feedback_correct else WRONG_LETTER_FEEDBACK_SPEED

func track_correct_guess(glyph: Label) -> void:
	if _feedback_pending and _feedback_correct:
		_correct_guess_glyph = glyph
		glyph.add_theme_color_override("font_color", UI_PALETTE.SUCCESS_BORDER)

func track_wrong_guess(fade: FADE) -> void:
	_wrong_guess_feedback = true
	_wrong_guess_fade = fade

func has_wrong_letter_feedback() -> bool:
	return !_feedback_correct and (_feedback_pending or _letter_bounce_tween != null)

func _apply_wrong_guess_shake(offset: float) -> void:
	_label.position.x = offset
	if is_instance_valid(_wrong_guess_fade):
		_wrong_guess_fade.position.x = offset

func _set_wrong_guess_opacity(opacity: float) -> void:
	if is_instance_valid(_wrong_guess_fade):
		_wrong_guess_fade.opacity = opacity

func _clear_cell_feedback() -> void:
	if is_instance_valid(_correct_guess_glyph):
		_correct_guess_glyph.add_theme_color_override("font_color", UI_PALETTE.TEXT_DARK)
	_correct_guess_glyph = null
	if is_instance_valid(_wrong_guess_fade):
		_wrong_guess_fade.hide()
		_wrong_guess_fade.queue_free()
	_wrong_guess_fade = null
	_wrong_guess_feedback = false
	if is_instance_valid(_label):
		_label.position.x = 0.0

func _settle_letter_feedback() -> void:
	_clear_cell_feedback()
	_last_count_during_feedback = 0
	_sync_key_mark()
	_sync_used_layer()

func _show_count_badge() -> void:
	_count_badge_pending = false
	_count_badge.scale = Vector2.ZERO
	_sync_key_mark()

func append_state_entrance(tween: Tween) -> void:
	var rest_opacity: float = _rest_opacity()
	if rest_opacity < 1.0:
		_key_visual.opacity = 1.0
		_set_entrance_glyph_color(UI_PALETTE.TEXT_DARK)
		tween.tween_property(_key_visual, "opacity", rest_opacity, LETTER_MARK_BOUNCE_SETTLE_DURATION) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_method(_set_entrance_glyph_color, UI_PALETTE.TEXT_DARK,
			UI_PALETTE.DISABLED, LETTER_MARK_BOUNCE_SETTLE_DURATION).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		return
	if remaining_count <= 0:
		return
	_count_badge_pending = true
	_sync_key_mark()
	_counted_face_material.set_shader_parameter("reveal", 0.0)
	_tween_count_gradient(tween, LETTER_MARK_BOUNCE_SETTLE_DURATION)
	tween.tween_callback(_show_count_badge).set_delay(LETTER_MARK_BOUNCE_SETTLE_DURATION)
	tween.tween_property(_count_badge, "scale", Vector2.ONE, _count_badge_bounce_duration) \
		.from(Vector2.ZERO).set_delay(LETTER_MARK_BOUNCE_SETTLE_DURATION).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _set_entrance_glyph_color(color: Color) -> void:
	_label.add_theme_color_override("font_color", color)

func _tween_count_gradient(tween: Tween, duration: float) -> void:
	tween.tween_property(_counted_face_material, "shader_parameter/reveal", 1.0, duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _append_count_badge_reveal(tween: Tween) -> void:
	tween.tween_callback(_show_count_badge)
	tween.tween_property(_count_badge, "scale", Vector2.ONE, _count_badge_bounce_duration) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _finish_feedback() -> void:
	_letter_bounce_tween = null
	if !_feedback_correct:
		wrong_letter_feedback_finished.emit()

func _start_feedback() -> void:
	if !_feedback_pending or !is_inside_tree():
		return
	_feedback_pending = false
	_feedback_duration = _planned_feedback_duration()
	var speed: float = _feedback_speed()
	var grow_duration: float = LETTER_MARK_BOUNCE_GROW_DURATION / speed
	var settle_duration: float = LETTER_MARK_BOUNCE_SETTLE_DURATION / speed
	_letter_bounce_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_letter_bounce_tween.tween_property(_label, "scale", LETTER_MARK_BOUNCE_SCALE, grow_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _wrong_guess_feedback:
		_letter_bounce_tween.parallel().tween_method(_set_wrong_guess_opacity, 0.0, 1.0, grow_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if !_feedback_correct:
		# Keep the wrong-answer sound at the peak of the bounce.
		_letter_bounce_tween.tween_callback(feedback_started.emit.bind(false))
	if _wrong_guess_feedback:
		var previous_offset: float = 0.0
		for offset: float in WRONG_GUESS_SHAKE_OFFSETS:
			_letter_bounce_tween.tween_method(_apply_wrong_guess_shake, previous_offset, offset, _wrong_shake_step).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
			previous_offset = offset
	var rest_opacity: float = _rest_opacity()
	var fade_on_return: bool = rest_opacity < 1.0 and _last_count_during_feedback == 0
	if fade_on_return:
		_letter_bounce_tween.tween_callback(_sync_key_mark)
	_letter_bounce_tween.tween_property(_label, "scale", Vector2.ONE, settle_duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _wrong_guess_feedback:
		_letter_bounce_tween.parallel().tween_method(_set_wrong_guess_opacity, 1.0, 0.0, settle_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if fade_on_return:
		_letter_bounce_tween.parallel().tween_property(_key_visual, "opacity", rest_opacity, settle_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if _count_badge_pending:
		_tween_count_gradient(_letter_bounce_tween.parallel(), settle_duration)
	_letter_bounce_tween.tween_callback(_settle_letter_feedback)
	if _count_badge_pending:
		_append_count_badge_reveal(_letter_bounce_tween)
	_letter_bounce_tween.finished.connect(_finish_feedback, CONNECT_ONE_SHOT)
	if _feedback_correct:
		feedback_started.emit(true)
