extends "res://scripts/ui/portrait_presentation.gd"
const FADE = preload("res://scripts/ui/composited_fade.gd")
## Shared reward presentation for campaign stages, level summaries and tournaments.
## The caller supplies the prize, controls, and callbacks for its reward policy.

var UI_REGULAR_FONT: Font = UI_FONTS.regular_font()

const SOFT_CURRENCY_COIN_TEXTURE: Texture2D = preload("res://flash_assets/soft_currency_coin.png")

const PORTRAIT_GAME_DESIGN: GDScript = preload("res://scripts/core/game_design_config.gd")

const PORTRAIT_UI_PALETTE: GDScript = preload("res://scripts/ui/ui_palette.gd")

const PORTRAIT_REWARD_SPARKLES: GDScript = preload("res://scripts/ui/portrait_reward_sparkles.gd")

const PORTRAIT_ICON_EXTRUSION: GDScript = preload("res://scripts/ui/portrait_icon_extrusion.gd")

const UI_MATERIALS: GDScript = preload("res://scripts/ui/ui_materials.gd")

const PORTRAIT_STAGE_LAYOUT: GDScript = preload("res://scripts/ui/portrait_stage_layout.gd")

const COIN_PACK_04_TEXTURE: Texture2D = preload("res://flash_assets/coin_pack_04.png")
const REWARD_CHEST_FLASH_SHADER: Shader = preload("res://shaders/reward_chest_flash.gdshader")
const REWARD_CONFETTI_SCRIPT: GDScript = preload("res://scripts/ui/reward_confetti.gd")
const CHEST_STARS_TEXTURE: Texture2D = preload("res://flash_assets/chest_stars_reward.png")

const WATCH_AD_ICON_TEXTURE: Texture2D = preload("res://flash_assets/watch_ad_icon.png")

const FINAL_REWARD_ROTATING_GLOW_TEXTURE: Texture2D = preload(
	"res://flash_assets/final_reward_rotating_glow.png"
)

const PORTRAIT_STAGE_SIZE := Vector2(480.0, 800.0)

const PORTRAIT_LONG_BUTTON_SIZE := Vector2(300.0, 64.0)

const PORTRAIT_FOOTER_LONG_BUTTON_WIDTH_SCALE: float = 0.85

const PORTRAIT_FOOTER_CONTROL_SCALE: float = 1.10

const PORTRAIT_PRIMARY_BOTTOM_BUTTON_WIDTH_SCALE: float = 1.15

const PORTRAIT_PRIMARY_BOTTOM_BUTTON_WIDTH: float = (
	PORTRAIT_LONG_BUTTON_SIZE.x
	* PORTRAIT_FOOTER_LONG_BUTTON_WIDTH_SCALE
	* PORTRAIT_FOOTER_CONTROL_SCALE
	* PORTRAIT_PRIMARY_BOTTOM_BUTTON_WIDTH_SCALE
)

const PORTRAIT_FINAL_REWARD_COIN_SIZE := Vector2(172.8, 172.8)
const LARGE_REWARD_OUTLINE_UNITS: float = 3.0
const PORTRAIT_FINAL_REWARD_AMOUNT_FONT_SIZE: int = 48
const PORTRAIT_FINAL_REWARD_AMOUNT_SIZE := Vector2(300.0, 58.0)
const CHEST_PAYOUT_ICON_SIZE := Vector2(150.8, 150.8)
const CHEST_PAYOUT_AMOUNT_FONT_SIZE: int = 44
# Account for the paired art's transparent padding and smaller amount font to match the tournament gap.
const PAYOUT_AMOUNT_OFFSET_Y: float = -19.0
const CHEST_PAYOUT_HORIZONTAL_OFFSET: float = 110.0
const CHEST_PAYOUT_GLOW_SIZE := Vector2(208.0, 208.0)
const PRIZE_GLOW_ALPHA: float = 0.7
const CHEST_PAYOUT_GLOW_ALPHA: float = 0.65
const REWARD_GLOW_Z_INDEX: int = 10
const REWARD_CONTINUE_COLOR: int = 0

var prize_scale: float = 1.0

var PORTRAIT_FINAL_REWARD_GLOW_ROTATION_DURATION: float = PORTRAIT_GAME_DESIGN.get_float(
	"timings.animations.final_reward.glow_rotation_seconds"
)

var PORTRAIT_FINAL_REWARD_ACTION_REVEAL_DURATION: float = PORTRAIT_GAME_DESIGN.get_float(
	"timings.animations.final_reward.action_reveal_seconds"
)

var PORTRAIT_FINAL_REWARD_COLLECT_DELAY: float = PORTRAIT_GAME_DESIGN.get_float(
	"timings.animations.final_reward.collect_delay_seconds"
)

const PORTRAIT_FINAL_REWARD_DOUBLE_BUTTON_BONUS_COIN_SIZE := Vector2(28.0, 28.0)

const PORTRAIT_FINAL_REWARD_DOUBLE_BUTTON_PLAY_GAP: float = -8.0

const PORTRAIT_DARK_BLUE := PORTRAIT_UI_PALETTE.UI_BLUE_DARK

const PORTRAIT_AD_BADGE_PURPLE := PORTRAIT_UI_PALETTE.AD_PURPLE

const PORTRAIT_FINAL_REWARD_SPARKLE_FADE_IN_DURATION: float = 0.23

const PORTRAIT_FINAL_REWARD_SPARKLE_FADE_OUT_DURATION: float = 0.44

const PORTRAIT_FINAL_REWARD_SPARKLE_LOOP_DELAY: float = 1.43

const PORTRAIT_FINAL_REWARD_SPARKLE_BASE_SCALE: float = 0.82

const PORTRAIT_FINAL_REWARD_SPARKLE_PEAK_SCALE: float = 1.00

func _stage_final_reward_glow(rect: Rect2, tint_color: Color = Color.WHITE) -> TextureRect:
	var holder := _stage_holder(rect, Control.MOUSE_FILTER_IGNORE)
	holder.name = "FinalRewardGlowHolder"
	holder.z_index = REWARD_GLOW_Z_INDEX
	var glow := _create_reward_glow(tint_color)
	holder.add_child(glow)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.pivot_offset = rect.size * 0.5
	return glow

func _create_reward_glow(tint_color: Color) -> TextureRect:
	# The source glow texture is authored in grayscale, like the long-button
	# textures. White is therefore the neutral/default appearance, while modulate
	# can tint the same asset to any UI color without extra shaders.
	var glow := TextureRect.new()
	glow.name = "FinalRewardGlow"
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.texture = FINAL_REWARD_ROTATING_GLOW_TEXTURE
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	glow.modulate = Color(tint_color.r, tint_color.g, tint_color.b, 0.0)
	glow.set_meta(&"glow_tint_color", tint_color)
	return glow

func _start_final_reward_glow_rotation(
	glow: Control,
	duration: float = PORTRAIT_FINAL_REWARD_GLOW_ROTATION_DURATION
) -> void:
	if glow == null or !is_instance_valid(glow) or !glow.is_inside_tree():
		return
	glow.pivot_offset = glow.size * 0.5
	var rotation_tween := _tween(glow)
	rotation_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	rotation_tween.set_loops()
	rotation_tween.tween_property(
		glow,
		"rotation",
		TAU,
		duration
	).from(0.0)

func play_prize_flight(prize: Control, target_rect: Rect2, duration: float) -> Tween:
	var flight_tween := _tween(prize)
	flight_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	var flight := flight_tween.tween_property(prize, "stage_rect", target_rect, duration)
	flight.set_trans(Tween.TRANS_LINEAR)
	flight_tween.parallel().tween_property(FADE.branch(prize), "opacity", 1.0,
		PORTRAIT_GAME_DESIGN.get_float("timings.animations.final_reward.icon_crossfade_seconds"))
	return flight_tween

func _play_final_reward_pack_bounce(pack: Control, peak_callback: Callable = Callable()) -> void:
	var animation: Tween = _create_final_reward_pack_bounce(pack, peak_callback)
	if animation != null:
		await animation.finished

static func coin_reward_collect_rect(text_y: float, rect_builder: Callable) -> Rect2:
	var rect := Rect2(Vector2(90.0, text_y + 24.0), PORTRAIT_STAGE_LAYOUT.POPUP_COIN_BUTTON_SIZE)
	if rect_builder.is_valid():
		rect = rect_builder.call(rect)
	var center_x: float = rect.get_center().x
	rect.size.x *= 0.85
	rect.position.x = center_x - rect.size.x * 0.5
	return rect

func _stage_coin_reward_collect_button(rect: Rect2, on_pressed: Callable, amount: int, button_name: String, coin_content_builder: Callable) -> Control:
	var button := _stage_main_button(
		rect, on_pressed, "", 18, true, 0.32, false, false, false, LONG_BUTTON_COLOR_BLUE)
	button.name = button_name
	button.z_index = 120
	button.set("drop_shadow_enabled", true)
	if coin_content_builder.is_valid():
		var row: Dictionary = coin_content_builder.call(button, tr("REWARD_GET"), amount)
		var price: Label = row["price"]
		price.remove_from_group(&"portrait_coin_price_badge_label")
	else:
		button.set("button_text", "%s %d" % [tr("REWARD_GET"), amount])
		button.set("trailing_icon_texture", SOFT_CURRENCY_COIN_TEXTURE)
	FADE.set_opacity(button, 0.0)
	return button

func stage_reward_action(parent: Control, rect: Rect2, on_pressed: Callable, button_name: String, watch_ad: bool) -> Control:
	var previous_content := content
	content = parent
	var caption := tr("REWARD_GET") if watch_ad else tr("COMMON_CONTINUE")
	var color := LONG_BUTTON_COLOR_BLUE if watch_ad else REWARD_CONTINUE_COLOR
	var button := _stage_main_button(rect, on_pressed, caption, 22, watch_ad, 0.32, false, false, false, color)
	content = previous_content
	button.name = button_name
	if watch_ad:
		button.set_meta(&"single_shine_after_reveal", true)
	else:
		button.set("drop_shadow_enabled", true)
		button.set_meta(&"attention_after_reveal", true)
	FADE.set_opacity(button, 0.0)
	button.z_index = 120
	button.set("button_disabled", true)
	return button

static func style_reward_heading(label: Label, color: Color) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = false
	BUTTON_TEXT_STYLE_SCRIPT.apply_display_tinted(label, color.darkened(0.42), color.darkened(0.62))

func _reveal_final_reward_actions(
	double_button: Control,
	collect_button: Control = null,
	on_collect_reveal: Callable = Callable()
) -> void:
	if double_button == null or !is_instance_valid(double_button) or !double_button.is_inside_tree():
		return
	double_button.set("button_disabled", false)
	double_button.set("visual_scale", Vector2.ONE * 0.94)
	var reveal_tween := _tween(double_button)
	reveal_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	reveal_tween.set_parallel(true)
	reveal_tween.tween_property(
		FADE.branch(double_button), "opacity",
		1.0,
		PORTRAIT_FINAL_REWARD_ACTION_REVEAL_DURATION
	)
	var button_grow := reveal_tween.tween_property(
		double_button,
		"visual_scale",
		Vector2.ONE,
		PORTRAIT_FINAL_REWARD_ACTION_REVEAL_DURATION
	)
	button_grow.set_trans(Tween.TRANS_BACK)
	button_grow.set_ease(Tween.EASE_OUT)
	reveal_tween.finished.connect(
		Callable(self, "_finish_final_reward_action_reveal").bind(double_button),
		CONNECT_ONE_SHOT
	)
	if is_instance_valid(collect_button):
		_schedule_final_reward_collect(collect_button, _reveal_final_reward_actions.bind(collect_button, null, on_collect_reveal))
	elif on_collect_reveal.is_valid():
		on_collect_reveal.call()

func _schedule_final_reward_collect(holder: Control, reveal: Callable) -> void:
	if !is_instance_valid(holder) or !holder.is_inside_tree():
		return
	var delay := _tween(holder)
	delay.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	delay.tween_interval(PORTRAIT_FINAL_REWARD_ACTION_REVEAL_DURATION + PORTRAIT_FINAL_REWARD_COLLECT_DELAY)
	delay.tween_callback(reveal)

func _finish_final_reward_action_reveal(button: Control) -> void:
	if button == null or !is_instance_valid(button) or !button.is_inside_tree():
		return
	if button.name in [&"StageCoinRewardDoubleButton", &"FinalRewardDoubleButton"]:
		var placement: String = "stage_coin" if button.name == &"StageCoinRewardDoubleButton" else "final"
		var target: Dictionary = GameState._rewarded_double_target(placement)
		Analytics.watch_ad_offer(button, placement, str(target.get("target", button.get_instance_id())))
	if (
		bool(button.get_meta(&"single_shine_after_reveal", false))
		and button.has_method("play_single_attention_shine")
	):
		button.call("play_single_attention_shine")
	_enable_final_reward_continue_attention(button)

func _enable_final_reward_continue_attention(button: Control) -> void:
	if button == null or !is_instance_valid(button) or !button.is_inside_tree():
		return
	if !bool(button.get_meta(&"attention_after_reveal", false)):
		return
	button.set("attention_bounce_enabled", true)

func _stage_main_reward_coin_pack_transition(rect: Rect2, outline_pixels: float = -1.0) -> Control:
	return _stage_main_reward_resource_transition(rect, COIN_PACK_04_TEXTURE, outline_pixels)

func _stage_main_reward_resource_transition(rect: Rect2, texture: Texture2D, outline_pixels: float = -1.0) -> Control:
	# FlashStageTexture draws its image on the parent CanvasItem itself, so negative-z
	# child extrusion layers can be visually swallowed by the main draw. Mirror the
	# chest implementation instead: use a transparent stage holder, place the shadow
	# layers behind it, and draw the coin pack as a full-rect child above them.
	var holder := _stage_holder(rect, Control.MOUSE_FILTER_IGNORE)
	holder.name = "SingleStageLevelCoinReward"
	holder.z_index = 20
	_build_reward_resource_visual(holder, texture, outline_pixels)
	return holder

func _build_reward_resource_visual(holder: Control, texture: Texture2D, outline_pixels: float = -1.0) -> void:
	var shadows := _attach_main_reward_icon_shadow(
		holder,
		texture,
		"SingleStageLevelCoinRewardShadow",
		outline_pixels if outline_pixels >= 0.0 else LARGE_REWARD_OUTLINE_UNITS
	)
	var visual := TextureRect.new()
	visual.name = "CoinPackVisual"
	visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.texture = texture
	visual.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	visual.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	holder.add_child(visual)
	visual.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visual.z_index = 0
	if outline_pixels >= 0.0:
		UI_MATERIALS.OUTLINE.apply(visual, texture, outline_pixels)
	else:
		_bind_large_reward_outline(holder, [visual], shadows)

func _bind_large_reward_outline(holder: Control, visuals: Array[TextureRect], shadows: Array[TextureRect],
	flash_material: ShaderMaterial = null) -> void:
	var face_material := UI_MATERIALS.OUTLINE.material().duplicate() as ShaderMaterial
	for visual: TextureRect in visuals:
		if UI_MATERIALS.OUTLINE.supports(visual.texture):
			visual.material = face_material
	var viewport := holder.get_viewport()
	var sync_width := func() -> void:
		# Include the root viewport's stretch and leave transient prize bounces out.
		var fit: float = PORTRAIT_STAGE_LAYOUT.fit_scale(viewport.get_visible_rect().size)
		var stretch := viewport.get_stretch_transform().get_scale().abs()
		var pixels := LARGE_REWARD_OUTLINE_UNITS * fit * minf(stretch.x, stretch.y)
		face_material.set_shader_parameter("outline_pixels", pixels)
		for shadow: TextureRect in shadows:
			if is_instance_valid(shadow):
				(shadow.material as ShaderMaterial).set_shader_parameter("outline_pixels", pixels)
		if flash_material != null:
			flash_material.set_shader_parameter("outline_pixels", pixels)
	sync_width.call()
	viewport.size_changed.connect(sync_width)
	holder.tree_exiting.connect(func() -> void: viewport.size_changed.disconnect(sync_width), CONNECT_ONE_SHOT)

func _set_main_reward_icon_shadow_texture(holder: Control, texture: Texture2D) -> void:
	if holder == null or !is_instance_valid(holder) or texture == null:
		return
	var layers_variant: Variant = holder.get_meta(&"main_reward_icon_shadow_layers", [])
	if !(layers_variant is Array):
		return
	for layer_variant: Variant in layers_variant:
		var layer := layer_variant as TextureRect
		if layer != null and is_instance_valid(layer):
			layer.texture = texture

func stage_reward_chest(rect: Rect2, closed_texture: Texture2D, open_texture: Texture2D) -> Control:
	# Keep both final-prize states alive from the moment the transition is created.
	# Swapping a Texture2D on the animated FlashStageControl proved unreliable on
	# exported Android builds. Two full-rect children make the peak change a simple
	# visibility toggle, while both textures are already loaded before the flight.
	var holder := _stage_holder(rect, Control.MOUSE_FILTER_IGNORE)
	holder.name = "FinalRewardChest"
	# The summary panel is z=22. Keep the complete gift below it so the panel can
	# mask the lower part of the icon like the comment-popup shell masks its theme
	# icon. Child z-indices stay at zero because CanvasItem z is relative by default.
	holder.z_index = 20
	var shadows := _attach_main_reward_icon_shadow(
		holder,
		closed_texture,
		"FinalRewardChestShadow",
		LARGE_REWARD_OUTLINE_UNITS
	)
	# Keep the chest shadow completely hidden throughout the white pressure/flash
	# effect. It is revealed only after that overlay has fully faded away.
	_set_main_reward_icon_shadow_alpha(holder, 0.0)

	var closed_visual := TextureRect.new()
	closed_visual.name = "ChestClosedVisual"
	closed_visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	closed_visual.texture = closed_texture
	closed_visual.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	closed_visual.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	holder.add_child(closed_visual)
	closed_visual.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	closed_visual.z_index = 0

	var open_visual := TextureRect.new()
	open_visual.name = "ChestOpenVisual"
	open_visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	open_visual.texture = open_texture
	open_visual.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	open_visual.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	holder.add_child(open_visual)
	open_visual.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	open_visual.z_index = 0
	open_visual.visible = false

	var flash_overlay := TextureRect.new()
	flash_overlay.name = "ChestFlashOverlay"
	flash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash_overlay.texture = closed_texture
	flash_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flash_overlay.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var flash_material := ShaderMaterial.new()
	flash_material.shader = REWARD_CHEST_FLASH_SHADER
	flash_material.set_shader_parameter("colored_outline", true)
	flash_overlay.material = flash_material
	holder.add_child(flash_overlay)
	flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash_overlay.z_index = 1
	FADE.set_opacity(flash_overlay, 0.0)
	flash_overlay.visible = false
	_bind_large_reward_outline(holder, [closed_visual, open_visual], shadows, flash_material)

	holder.set_meta(&"reward_chest_closed_visual", closed_visual)
	holder.set_meta(&"reward_chest_open_visual", open_visual)
	holder.set_meta(&"reward_chest_flash_overlay", flash_overlay)
	# Reward shine follows the final visible prize art. The chest is a composite
	# Control, so publish its open texture explicitly for the overlay effect.
	return holder

func _set_reward_chest_icon_open_state(chest_icon: Control, is_open: bool) -> void:
	if chest_icon == null or !is_instance_valid(chest_icon):
		return

	# Large level-summary prize: both states are pre-created and full-rect. The
	# bounce-peak callback only flips visibility, so no texture replacement or
	# relayout can race with the running scale tween.
	var closed_visual := chest_icon.get_meta(
		&"reward_chest_closed_visual", null
	) as TextureRect
	var open_visual := chest_icon.get_meta(
		&"reward_chest_open_visual", null
	) as TextureRect
	if closed_visual == null and chest_icon.has_node("ChestClosedVisual"):
		closed_visual = chest_icon.get_node("ChestClosedVisual") as TextureRect
	if open_visual == null and chest_icon.has_node("ChestOpenVisual"):
		open_visual = chest_icon.get_node("ChestOpenVisual") as TextureRect
	if (
		closed_visual != null
		and is_instance_valid(closed_visual)
		and open_visual != null
		and is_instance_valid(open_visual)
	):
		closed_visual.visible = !is_open
		open_visual.visible = is_open
		_set_main_reward_icon_shadow_texture(
			chest_icon,
			open_visual.texture if is_open else closed_visual.texture
		)
		var flash_overlay := _reward_chest_flash_overlay(chest_icon)
		if flash_overlay != null and is_instance_valid(flash_overlay):
			flash_overlay.texture = open_visual.texture if is_open else closed_visual.texture
		return

func _reward_chest_flash_overlay(chest_icon: Control) -> TextureRect:
	if chest_icon == null or !is_instance_valid(chest_icon):
		return null
	var flash_overlay := chest_icon.get_meta(
		&"reward_chest_flash_overlay", null
	) as TextureRect
	if flash_overlay == null and chest_icon.has_node("ChestFlashOverlay"):
		flash_overlay = chest_icon.get_node("ChestFlashOverlay") as TextureRect
	return flash_overlay

func play_chest_burst(
	pack: Control,
	chest_payouts: Array[Control]
) -> void:
	if _stopped or !is_instance_valid(pack) or !pack.is_inside_tree():
		return
	var rest_position: Vector2 = pack.position
	var rest_scale: Vector2 = pack.scale
	pack.pivot_offset = pack.size * 0.5
	pack.position = rest_position + (rest_scale - Vector2.ONE) * pack.pivot_offset
	var peak_anchor_position: Vector2 = pack.position

	var grow_tween := _tween(pack)
	grow_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	var grow := grow_tween.tween_property(
		pack,
		"scale",
		rest_scale * PORTRAIT_FINAL_REWARD_PACK_BOUNCE_SCALE,
		PORTRAIT_FINAL_REWARD_PACK_BOUNCE_GROW_DURATION
	)
	grow.set_trans(Tween.TRANS_QUAD)
	grow.set_ease(Tween.EASE_OUT)
	await grow_tween.finished
	if _stopped or !is_instance_valid(pack) or !pack.is_inside_tree():
		return

	var flash_overlay: TextureRect = _reward_chest_flash_overlay(pack)
	if flash_overlay != null and is_instance_valid(flash_overlay):
		FADE.set_opacity(flash_overlay, 0.0)
		flash_overlay.visible = true

	var shake_unit: float = maxf(6.0, pack.size.x * 0.045)
	var shake_step_seconds: float = 0.035
	var peak_flash_alpha: float = 0.82
	var shake_offsets: Array = [
		-shake_unit,
		shake_unit,
		-shake_unit * 0.72,
		shake_unit * 0.72,
		-shake_unit * 0.42,
		shake_unit * 0.42,
		0.0
	]
	var shake_tween := _tween(pack)
	shake_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	for offset: float in shake_offsets:
		var shake_step := shake_tween.tween_property(
			pack,
			"position",
			peak_anchor_position + Vector2(offset, 0.0),
			shake_step_seconds
		)
		shake_step.set_trans(Tween.TRANS_SINE)
		shake_step.set_ease(Tween.EASE_IN_OUT)
	var pressure_duration: float = shake_step_seconds * float(shake_offsets.size())
	if flash_overlay != null and is_instance_valid(flash_overlay):
		var flash_in_tween := _tween(flash_overlay)
		flash_in_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		flash_in_tween.tween_property(
			FADE.branch(flash_overlay),
			"opacity",
			peak_flash_alpha,
			pressure_duration
		)
	await shake_tween.finished
	if _stopped or !is_instance_valid(pack) or !pack.is_inside_tree():
		return

	_set_reward_chest_icon_open_state(pack, true)
	_play_level_reward_confetti(pack)

	var settle_tween := _tween(pack)
	settle_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	settle_tween.set_parallel(true)
	var settle_scale := settle_tween.tween_property(
		pack,
		"scale",
		rest_scale,
		PORTRAIT_FINAL_REWARD_PACK_BOUNCE_SETTLE_DURATION
	)
	settle_scale.set_trans(Tween.TRANS_BOUNCE)
	settle_scale.set_ease(Tween.EASE_OUT)
	var settle_position := settle_tween.tween_property(
		pack,
		"position",
		peak_anchor_position,
		PORTRAIT_FINAL_REWARD_PACK_BOUNCE_SETTLE_DURATION
	)
	settle_position.set_trans(Tween.TRANS_SINE)
	settle_position.set_ease(Tween.EASE_OUT)
	if flash_overlay != null and is_instance_valid(flash_overlay):
		settle_tween.tween_property(
			FADE.branch(flash_overlay),
			"opacity",
			0.0,
			PORTRAIT_FINAL_REWARD_PACK_BOUNCE_SETTLE_DURATION
		)
	if !chest_payouts.is_empty():
		animate_chest_payout(pack, chest_payouts, settle_tween)
	await settle_tween.finished
	if _stopped or !is_instance_valid(pack) or !pack.is_inside_tree():
		return
	pack.pivot_offset = Vector2.ZERO
	pack.position = rest_position
	if flash_overlay != null and is_instance_valid(flash_overlay):
		FADE.set_opacity(flash_overlay, 0.0)
		flash_overlay.visible = false
	if chest_payouts.is_empty():
		# Only now, after the white overlay is fully gone, ease the shader shadow in.
		_fade_main_reward_icon_shadow_in(pack)
	else:
		pack.hide()
		for payout: Control in chest_payouts:
			if is_instance_valid(payout):
				_play_reward_coin_sparkles(payout.get_node("PayoutVisual"))

func reveal_prize_details(
	glow: Control,
	amount_label: Label,
	extra_callback: Callable = Callable()
) -> void:
	if glow != null and is_instance_valid(glow):
		_start_final_reward_glow_rotation(glow)
		var glow_tween := _tween(glow)
		glow_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		glow_tween.tween_property(
			FADE.branch(glow),
			"opacity",
			PRIZE_GLOW_ALPHA,
			PORTRAIT_FINAL_REWARD_ACTION_REVEAL_DURATION
		)
	if amount_label != null and is_instance_valid(amount_label):
		var amount_tween := _tween(amount_label)
		amount_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		amount_tween.tween_property(
			FADE.wrap(amount_label),
			"opacity",
			1.0,
			PORTRAIT_FINAL_REWARD_ACTION_REVEAL_DURATION
		)
	if extra_callback.is_valid():
		extra_callback.call()

func _play_level_reward_confetti(chest_icon: Control) -> void:
	if chest_icon == null or !is_instance_valid(chest_icon) or !chest_icon.is_inside_tree():
		return
	if chest_icon.has_meta(&"reward_confetti_started"):
		return
	chest_icon.set_meta(&"reward_confetti_started", true)
	var confetti: Node2D = REWARD_CONFETTI_SCRIPT.new() as Node2D
	confetti.name = "LevelRewardConfetti"
	# Sibling ownership keeps flying paper independent of the chest's settle scale,
	# and screen cleanup removes it. Node2D cannot intercept UI input.
	chest_icon.get_parent().add_child(confetti)
	# Glow = 10, paper = 15, chest = 20, star award = 24.
	confetti.z_index = 15
	var emission_origin: Vector2 = chest_icon.get_global_transform() * (chest_icon.size * Vector2(0.5, 0.48))
	var stage_scale: float = PORTRAIT_STAGE_LAYOUT.fit_scale(get_viewport_rect().size)
	confetti.global_transform = Transform2D(0.0, Vector2.ONE * stage_scale, 0.0, emission_origin)
	chest_icon.tree_exiting.connect(Callable(confetti, "queue_free"), CONNECT_ONE_SHOT)
	confetti.call("burst")

func stage_chest_payout(center: Vector2, coins: int, stars: int) -> Array[Control]:
	var offset: float = CHEST_PAYOUT_HORIZONTAL_OFFSET if stars > 0 else 0.0
	var amount_offset_y: float = PAYOUT_AMOUNT_OFFSET_Y if stars > 0 else 4.0
	var coin_prize := _stage_payout_resource(center - Vector2(offset, 0.0), COIN_PACK_04_TEXTURE,
		coins, "ChestCoinPayout", amount_offset_y)
	var rewards: Array[Control] = [coin_prize]
	if stars > 0:
		rewards.append(_stage_payout_resource(center + Vector2(offset, 0.0), CHEST_STARS_TEXTURE, stars, "ChestStarPayout"))
	return rewards

func _stage_payout_resource(center: Vector2, texture: Texture2D, amount: int, reward_name: String,
	amount_offset_y: float = PAYOUT_AMOUNT_OFFSET_Y) -> Control:
	var icon_size := CHEST_PAYOUT_ICON_SIZE * prize_scale
	var rect := Rect2(center - icon_size * 0.5, icon_size)
	var reward := _stage_holder(rect, Control.MOUSE_FILTER_IGNORE)
	reward.name = reward_name
	reward.z_index = 24
	var glow := _create_reward_glow(Color.WHITE)
	glow.name = "PayoutGlow"
	glow.z_index = REWARD_GLOW_Z_INDEX - reward.z_index
	glow.position = (rect.size - CHEST_PAYOUT_GLOW_SIZE) * 0.5
	glow.size = CHEST_PAYOUT_GLOW_SIZE
	reward.add_child(glow)
	FADE.set_opacity(glow, 0.0)
	var visual := Control.new()
	visual.name = "PayoutVisual"
	visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.size = rect.size
	visual.pivot_offset = rect.size * 0.5
	reward.add_child(visual)
	_build_reward_resource_visual(visual, texture)
	var label := Label.new()
	label.name = "PayoutAmount"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var amount_rect := payout_amount_rect(Rect2(Vector2.ZERO, rect.size), amount_offset_y)
	label.position = amount_rect.position
	label.size = amount_rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", UI_FONTS.display_font())
	label.add_theme_font_size_override("font_size", roundi(CHEST_PAYOUT_AMOUNT_FONT_SIZE * prize_scale))
	label.text = _single_player_reward_chain_count_text(amount)
	BUTTON_TEXT_STYLE_SCRIPT.apply_display(label)
	visual.add_child(label)
	FADE.wrap(label).set("opacity", 0.0)
	FADE.set_opacity(reward, 0.0)
	return reward

func animate_chest_payout(chest: Control, rewards: Array[Control], transition: Tween) -> void:
	var origin_rect: Rect2 = chest.get("stage_rect")
	var grow_duration: float = PORTRAIT_FINAL_REWARD_PACK_BOUNCE_GROW_DURATION
	var settle_duration: float = PORTRAIT_FINAL_REWARD_PACK_BOUNCE_SETTLE_DURATION
	transition.tween_property(FADE.branch(chest), "opacity", 0.0, settle_duration
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	for reward: Control in rewards:
		var visual := reward.get_node("PayoutVisual") as Control
		var amount_label := visual.find_child("PayoutAmount", true, false) as Label
		var glow := reward.get_node("PayoutGlow") as TextureRect
		_start_final_reward_glow_rotation(glow)
		var destination: Rect2 = reward.get("stage_rect")
		reward.set("stage_rect", Rect2(origin_rect.get_center() - destination.size * 0.5, destination.size))
		visual.scale = Vector2.ONE / PORTRAIT_FINAL_REWARD_PACK_BOUNCE_SCALE
		transition.tween_property(FADE.branch(reward), "opacity", 1.0, grow_duration)
		transition.tween_property(FADE.wrap(amount_label), "opacity", 1.0, settle_duration).set_delay(grow_duration)
		transition.tween_property(FADE.branch(glow), "opacity", CHEST_PAYOUT_GLOW_ALPHA, settle_duration
		).set_delay(grow_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		transition.tween_property(reward, "stage_rect", destination, grow_duration + settle_duration
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		transition.tween_property(visual, "scale", Vector2.ONE * PORTRAIT_FINAL_REWARD_PACK_BOUNCE_SCALE,
			grow_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		transition.tween_property(visual, "scale", Vector2.ONE, settle_duration
		).set_delay(grow_duration).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

func _attach_main_reward_icon_shadow(
	holder: Control,
	texture: Texture2D,
	prefix: String,
	outline_pixels: float
) -> Array[TextureRect]:
	var layers: Array[TextureRect] = []
	if holder == null or !is_instance_valid(holder) or texture == null:
		return layers
	# Match the theme-unlock icon exactly: the regular ad-button shader extrusion,
	# half depth, tinted with the dark-blue progress-bar track color. Keep the
	# layers as children of the reward visual so flight/bounce scale affects both.
	layers = _create_portrait_icon_extrusion_layers(
		holder,
		texture,
		prefix,
		-1
	)
	var shadow_color := Color(
		PORTRAIT_DARK_BLUE.r,
		PORTRAIT_DARK_BLUE.g,
		PORTRAIT_DARK_BLUE.b,
		PORTRAIT_UI_PALETTE.NAV_TEXT_SHADOW.a
	)
	var shadow_material: ShaderMaterial = UI_MATERIALS.icon_shadow(shadow_color, outline_pixels)
	PORTRAIT_ICON_EXTRUSION.set_shadow_material(layers, shadow_material)
	_layout_portrait_icon_holder_extrusion(holder, layers, 0.5)
	var resize_callback := Callable(self, "_layout_portrait_icon_holder_extrusion").bind(
		holder,
		layers,
		0.5
	)
	if !holder.resized.is_connected(resize_callback):
		holder.resized.connect(resize_callback)
	holder.set_meta(&"main_reward_icon_shadow_layers", layers)
	return layers

func _set_main_reward_icon_shadow_alpha(holder: Control, alpha: float) -> void:
	if !is_instance_valid(holder):
		return
	for layer: TextureRect in holder.get_meta(&"main_reward_icon_shadow_layers", []):
		if is_instance_valid(layer):
			# Install the independent controller before the prize branch collects it.
			FADE.set_opacity(layer, clampf(alpha, 0.0, 1.0))

func _fade_main_reward_icon_shadow_in(holder: Control, duration: float = 0.22) -> Tween:
	if !is_instance_valid(holder) or !holder.is_inside_tree():
		return null
	var tween: Tween
	for layer: TextureRect in holder.get_meta(&"main_reward_icon_shadow_layers", []):
		if !is_instance_valid(layer):
			continue
		if tween == null:
			tween = _tween(holder)
			tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tween.set_parallel(true)
		var fade := tween.tween_property(FADE.branch(layer), "opacity", 1.0, maxf(duration, 0.01))
		fade.set_trans(Tween.TRANS_SINE)
		fade.set_ease(Tween.EASE_OUT)
	return tween

func _create_portrait_icon_extrusion_layers(
	parent: Control,
	texture: Texture2D,
	prefix: String,
	z_index: int = 0,
	shadow_alpha: float = 1.0
) -> Array[TextureRect]:
	return PORTRAIT_ICON_EXTRUSION._create_portrait_icon_extrusion_layers(parent, texture, prefix, z_index, shadow_alpha)

func _layout_portrait_icon_holder_extrusion(
	holder: Control,
	layers: Array[TextureRect],
	shadow_offset_scale: float = 1.0
) -> void:
	PORTRAIT_ICON_EXTRUSION._layout_portrait_icon_holder_extrusion(holder, layers, shadow_offset_scale)

func _set_panel_fill_color(color: Color, panel: Panel) -> void:
	if panel == null or !is_instance_valid(panel):
		return
	var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if style == null:
		return
	style.bg_color = color
	panel.add_theme_stylebox_override("panel", style)

static func centered_prize_rect(viewport_size: Vector2, size: Vector2, offset_y: float = 0.0) -> Rect2:
	var logical_height: float = PORTRAIT_STAGE_LAYOUT.expanded_stage_height(viewport_size)
	var safe_top: float = PORTRAIT_STAGE_LAYOUT.safe_top_stage(viewport_size)
	var center_stage_y: float = logical_height * 0.5 - safe_top
	return Rect2(
		Vector2(
			(PORTRAIT_STAGE_SIZE.x - size.x) * 0.5,
			center_stage_y - size.y * 0.5 + offset_y
		),
		size
	)

static func prize_amount_rect(prize_rect: Rect2, offset_y: float = -26.0) -> Rect2:
	return Rect2(
		Vector2(
			(PORTRAIT_STAGE_SIZE.x - PORTRAIT_FINAL_REWARD_AMOUNT_SIZE.x) * 0.5,
			prize_rect.end.y + offset_y
		),
		PORTRAIT_FINAL_REWARD_AMOUNT_SIZE
	)

static func payout_amount_rect(prize_rect: Rect2, offset_y: float = PAYOUT_AMOUNT_OFFSET_Y) -> Rect2:
	return Rect2(prize_rect.position.x, prize_rect.end.y + offset_y, prize_rect.size.x, 44.0)

func _set_reward_coin_amount(button: Control, amount: int) -> void:
	var caption := "%s %d" % [tr("REWARD_GET"), amount]
	if str(button.get("button_text")) != caption.to_upper():
		button.set("button_text", caption)

func _sync_final_reward_double_button_content(button: Control) -> void:
	if button == null or !is_instance_valid(button):
		return
	# Use StageLongButton's native text+icon layout. It measures the caption and
	# icon as one row and centers that complete row inside the authored button.
	button.set("icon_texture", WATCH_AD_ICON_TEXTURE)
	button.set("icon_stage_size", PORTRAIT_FINAL_REWARD_DOUBLE_BUTTON_BONUS_COIN_SIZE * 2.0)
	button.set("icon_gap_stage", PORTRAIT_FINAL_REWARD_DOUBLE_BUTTON_PLAY_GAP)
	button.set("icon_before_text", true)
	button.set("icon_shadow_enabled", true)
	button.set("trailing_icon_texture", SOFT_CURRENCY_COIN_TEXTURE)
	button.set("trailing_icon_stage_size", PORTRAIT_FINAL_REWARD_DOUBLE_BUTTON_BONUS_COIN_SIZE)
	button.set("trailing_icon_gap_stage", 6.0)
	button.set("trailing_icon_shadow_enabled", true)
	var label := button.find_child("Text", true, false) as Label
	if label != null and is_instance_valid(label):
		label.visible = true
		label.add_theme_font_override("font", UI_BUTTON_FONT)
		label.add_theme_font_size_override("font_size", 24)
		label.clip_text = false
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
	var built_in_icon := button.get_node_or_null("Icon") as TextureRect
	if built_in_icon != null and is_instance_valid(built_in_icon):
		built_in_icon.visible = true

func _configure_final_reward_double_button(button: Control) -> void:
	if button == null or !is_instance_valid(button):
		return
	_sync_final_reward_double_button_content(button)
	button.set("drop_shadow_enabled", true)
	# Keep the standard stretchable long-button slices and only tint them to the
	# same purple used by rewarded-ad indicators.
	if button.has_method("set_color_palette"):
		button.call(
			"set_color_palette",
			PORTRAIT_AD_BADGE_PURPLE,
			PORTRAIT_UI_PALETTE.AD_PURPLE_PRESSED,
			PORTRAIT_UI_PALETTE.AD_PURPLE_SELECTED
		)

func _play_reward_coin_sparkles(reward_visual: Control) -> void:
	PORTRAIT_REWARD_SPARKLES._play_reward_coin_sparkles(reward_visual, PORTRAIT_FINAL_REWARD_SPARKLE_BASE_SCALE, PORTRAIT_FINAL_REWARD_SPARKLE_PEAK_SCALE, PORTRAIT_FINAL_REWARD_SPARKLE_FADE_IN_DURATION, PORTRAIT_FINAL_REWARD_SPARKLE_FADE_OUT_DURATION, PORTRAIT_FINAL_REWARD_SPARKLE_LOOP_DELAY)

func _single_player_reward_chain_count_text(amount: int) -> String:
	return "x%d" % maxi(amount, 0)

func _portrait_primary_bottom_button_rect(rect: Rect2) -> Rect2:
	var resized_rect: Rect2 = rect
	resized_rect.position.x = rect.get_center().x - PORTRAIT_PRIMARY_BOTTOM_BUTTON_WIDTH * 0.5
	resized_rect.size.x = PORTRAIT_PRIMARY_BOTTOM_BUTTON_WIDTH
	return resized_rect
