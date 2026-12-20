extends RefCounted
## Geometry and icon shadow shared by HUD counters and leaderboard scores.
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const TEXT_STYLE = preload("res://scripts/ui/button_text_style.gd")
const ICON_SHADOW_ALPHA := PALETTE.NAV_TEXT_SHADOW.a * 0.3
const ADD_BADGE_FILL := PALETTE.SUCCESS_SOFT
const PANEL_WIDTH_SCALE := 0.84
const PANEL_HEIGHT_SCALE := 0.80
const TRAILING_INSET := 6.0
const FONT_SCALE := 0.90
const ICON_SIZE := 36.6597
const STAR_ICON_OFFSET := Vector2(-2, -1)

static func add_badge_plus(badge_size: Vector2) -> Control:
	var plus := Control.new()
	plus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var arm: float = badge_size.x * 0.493
	var stroke: float = maxf(2.0, badge_size.x * 0.16)
	var center := badge_size * 0.5
	var arms: Array[Rect2] = [
		Rect2(center - Vector2(arm, stroke) * 0.5, Vector2(arm, stroke)),
		Rect2(center - Vector2(stroke, arm) * 0.5, Vector2(stroke, arm)),
	]
	# Match the regular display effect at the hint counter's 17-point size.
	var shadow_offset := Vector2(17.0 * DisplayTextEffect.SHADOW_OFFSET_X_RATIO, DisplayTextEffect.SHADOW_DEPTH_MIN)
	shadow_offset *= TEXT_STYLE.REGULAR_DISPLAY_SHADOW_OFFSET_SCALE
	var outline_color: Color = PALETTE.UI_BLUE.darkened(0.40)
	for color: Color in [PALETTE.NAV_TEXT_SHADOW, outline_color, Color.WHITE]:
		for arm_rect: Rect2 in arms:
			var layer_rect := arm_rect.grow(1.0) if color != Color.WHITE else arm_rect
			if color == PALETTE.NAV_TEXT_SHADOW:
				layer_rect.position += shadow_offset
			var layer := Panel.new()
			layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			layer.position = layer_rect.position
			layer.size = layer_rect.size
			var style := StyleBoxFlat.new()
			style.bg_color = color
			style.set_corner_radius_all(roundi(minf(layer_rect.size.x, layer_rect.size.y) * 0.5))
			layer.add_theme_stylebox_override("panel", style)
			plus.add_child(layer)
	return plus

static func panel_rect(rect: Rect2) -> Rect2:
	var panel_size := rect.size * Vector2(PANEL_WIDTH_SCALE, PANEL_HEIGHT_SCALE)
	var right := rect.end.x - 2.0 * rect.size.y / 48.0
	return Rect2(Vector2(right - panel_size.x, rect.get_center().y - panel_size.y * 0.5), panel_size)

static func value_rect(rect: Rect2) -> Rect2:
	var factor := rect.size.y / 48.0
	var panel := panel_rect(rect)
	var left := rect.position.x + 43.0 * factor
	var right := panel.end.x - TRAILING_INSET * factor
	return Rect2(Vector2(left, panel.position.y), Vector2(maxf(1.0, right - left), panel.size.y))
