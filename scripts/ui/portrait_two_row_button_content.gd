extends Control

const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const TEXT_STYLE = preload("res://scripts/ui/button_text_style.gd")
const ICON_EXTRUSION = preload("res://scripts/ui/portrait_icon_extrusion.gd")

var _icon_holder: Control
var _detail_label: Label

func configure(caption: String, icon: Texture2D, price: int = -1, price_color: Color = Color.WHITE) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font_size: int = FONTS.display_button_font_size(21)
	_add_label("Caption", caption.to_upper(), Rect2(8.0, size.y * 0.12, size.x - 16.0, size.y * 0.36),
		FONTS.display_button_font_size(17))

	var detail_center_y: float = size.y * 0.71
	var icon_size := Vector2(36.0, 28.0) if price < 0 else Vector2(30.0, 30.0)
	var gap: float = 6.0
	var price_text: String = str(price)
	var price_width: float = ceilf(FONTS.button_font().get_string_size(
		price_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size
	).x) if price >= 0 else 0.0
	var detail_width: float = icon_size.x + (gap + price_width if price >= 0 else 0.0)
	var detail_x: float = (size.x - detail_width) * 0.5
	_icon_holder = Control.new()
	_icon_holder.name = "DetailIcon"
	_icon_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_holder.position = Vector2(detail_x, detail_center_y - icon_size.y * 0.5)
	_icon_holder.size = icon_size
	add_child(_icon_holder)
	ICON_EXTRUSION._add_portrait_icon_with_extrusion_to_holder(_icon_holder, icon, "Icon")

	if price >= 0:
		_detail_label = _add_label("Price", price_text, Rect2(
			detail_x + icon_size.x + gap, detail_center_y - 18.0, price_width, 36.0
		), font_size)
		_detail_label.add_theme_color_override("font_color", price_color)
		_detail_label.set_meta(&"portrait_coin_price", price)
		_detail_label.set_meta(&"portrait_coin_price_sufficient_color", Color.WHITE)
		_detail_label.add_to_group(&"portrait_coin_price_badge_label")
	else:
		_detail_label = _add_label("Cooldown", "", Rect2(0.0, detail_center_y - 18.0, size.x, 36.0), font_size)
		_detail_label.hide()

func set_cooldown(value: String) -> void:
	_detail_label.text = value
	_detail_label.visible = !value.is_empty()
	_icon_holder.visible = value.is_empty()

func _add_label(node_name: String, text: String, rect: Rect2, font_size: int) -> Label:
	var label := Label.new()
	label.name = node_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position = rect.position
	label.size = rect.size
	label.text = text
	label.add_theme_font_override("font", FONTS.button_font())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color.WHITE)
	add_child(label)
	TEXT_STYLE.apply_display(label)
	return label
