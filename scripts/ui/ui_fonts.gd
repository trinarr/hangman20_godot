extends RefCounted

const FALLBACK_DISPLAY_FONT: Font = preload("res://fonts/RobotoFlex-Variable.ttf")

# Headings.
const ROBOTO_FLEX_DISPLAY_WEIGHT: float = 760.0
const ROBOTO_FLEX_HEAVY_DISPLAY_WEIGHT: float = 900.0
const ROBOTO_FLEX_DISPLAY_WIDTH: float = 35.0
const ROBOTO_FLEX_DISPLAY_MIN_WIDTH: float = 30.0
const ROBOTO_FLEX_DISPLAY_WIDTHS: Array[int] = [35, 32, 30]
const ROBOTO_FLEX_DISPLAY_GRADE: float = -10.0
const ROBOTO_FLEX_DISPLAY_THIN_STROKE: float = 90.0

# Buttons and gameplay.
const ROBOTO_FLEX_BUTTON_WEIGHT: float = 680.0
const ROBOTO_FLEX_BUTTON_WIDTH: float = 25.0
const ROBOTO_FLEX_BUTTON_GRADE: float = -30.0
const ROBOTO_FLEX_BUTTON_THIN_STROKE: float = 80.0
const ROBOTO_FLEX_KEYBOARD_WEIGHT: float = 600.0
const ROBOTO_FLEX_GAMEPLAY_LETTER_WEIGHT: float = 550.0
# Both grades keep the Cyrillic Э free of stray MSDF strokes at their weights.
const ROBOTO_FLEX_KEYBOARD_GRADE: float = -30.0
const ROBOTO_FLEX_GAMEPLAY_LETTER_GRADE: float = -25.0

# Default theme and popup fallback.
const ROBOTO_FLEX_REGULAR_WEIGHT: float = 650.0
const ROBOTO_FLEX_REGULAR_WIDTH: float = 75.0
const ROBOTO_FLEX_REGULAR_GRADE: float = 0.0
const ROBOTO_FLEX_REGULAR_THIN_STROKE: float = 80.0

# Shared Roboto Flex axes.
const ROBOTO_FLEX_THICK_STROKE: float = 80.0

# Subway-style buttons devote more of their height to the caption. Keep this
# separate from heading sizing so page/popup titles are not enlarged.
const DISPLAY_BUTTON_FONT_SCALE: float = 1.25

# A font profile is immutable at runtime. All labels/buttons using the same
# axes can share one variation instead of creating one for every new widget.
static var _variations: Dictionary = {}
static var _variable_bitmap_font: FontFile
static var _msdf_warning_paths: Dictionary = {}
static var _loads = preload("res://scripts/core/threaded_resource_queue.gd").new()
static var _prepared: Dictionary = {}

static func _msdf_path(weight: float, width: float, grade: float, thin_stroke: float) -> String:
	return "res://fonts/msdf/RobotoFlexUI_%d_%d_%d_%d_%d.ttf" % [
		int(weight), int(width), int(grade), int(thin_stroke), int(ROBOTO_FLEX_THICK_STROKE)]

static func prepare_gameplay_fonts() -> void:
	for path: String in [
		_msdf_path(ROBOTO_FLEX_KEYBOARD_WEIGHT, ROBOTO_FLEX_BUTTON_WIDTH, ROBOTO_FLEX_KEYBOARD_GRADE, ROBOTO_FLEX_BUTTON_THIN_STROKE),
		_msdf_path(ROBOTO_FLEX_GAMEPLAY_LETTER_WEIGHT, ROBOTO_FLEX_BUTTON_WIDTH, ROBOTO_FLEX_GAMEPLAY_LETTER_GRADE, ROBOTO_FLEX_BUTTON_THIN_STROKE),
	]:
		if !ResourceLoader.has_cached(path) and ResourceLoader.exists(path):
			_loads.request(path, "FontFile", _retain_font)

static func _retain_font(path: String, resource: Resource) -> void:
	if resource is FontFile:
		_prepared[path] = resource

static func _load_msdf_font(path: String, expected_size: int = 64) -> FontFile:
	_loads.take(path, true)
	var font := _prepared.get(path) as FontFile
	_prepared.erase(path)
	if font == null and ResourceLoader.exists(path):
		font = ResourceLoader.load(path) as FontFile
	if font != null and font.multichannel_signed_distance_field and font.msdf_size == expected_size and font.msdf_pixel_range == 24:
		return font
	if !_msdf_warning_paths.has(path):
		_msdf_warning_paths[path] = true
		push_warning("UI MSDF profile missing or incorrectly imported; using raster fallback: " + path)
	return null

static func display_button_font_size(font_size: int) -> int:
	return maxi(1, int(round(float(font_size) * DISPLAY_BUTTON_FONT_SCALE)))

static func _roboto_flex_font(
	weight: float,
	width: float,
	grade: float,
	thin_stroke: float,
	use_msdf: bool = false
) -> Font:
	var profile := "%s:%s" % [Vector4(weight, width, grade, thin_stroke), use_msdf]
	if _variations.has(profile):
		return _variations[profile] as Font
	# Use baked outlines for MSDF and the hinted variable source for fallback.
	var base_font: Font = FALLBACK_DISPLAY_FONT
	var msdf_path := _msdf_path(weight, width, grade, thin_stroke)
	var msdf_font: FontFile = _load_msdf_font(msdf_path, 48 if weight == ROBOTO_FLEX_HEAVY_DISPLAY_WEIGHT else 64) if use_msdf else null
	if msdf_font != null:
		base_font = msdf_font
	else:
		if _variable_bitmap_font == null:
			_variable_bitmap_font = base_font.duplicate() as FontFile
			_variable_bitmap_font.multichannel_signed_distance_field = false
			_variable_bitmap_font.hinting = TextServer.HINTING_LIGHT
		base_font = _variable_bitmap_font
	var variation := FontVariation.new()
	variation.base_font = base_font
	var text_server := TextServerManager.get_primary_interface()
	variation.variation_opentype = {
		text_server.name_to_tag("wght"): weight,
		text_server.name_to_tag("wdth"): width,
		text_server.name_to_tag("GRAD"): grade,
		text_server.name_to_tag("XOPQ"): ROBOTO_FLEX_THICK_STROKE,
		text_server.name_to_tag("YOPQ"): thin_stroke,
	}
	_variations[profile] = variation
	return variation

static func display_font() -> Font:
	return display_font_with_width(ROBOTO_FLEX_DISPLAY_WIDTH)

static func heavy_display_font() -> Font:
	return _roboto_flex_font(
		ROBOTO_FLEX_HEAVY_DISPLAY_WEIGHT, ROBOTO_FLEX_DISPLAY_WIDTH,
		ROBOTO_FLEX_DISPLAY_GRADE, ROBOTO_FLEX_DISPLAY_THIN_STROKE, true
	)

static func display_font_with_width(width: float = ROBOTO_FLEX_DISPLAY_WIDTH) -> Font:
	var requested_width: float = clampf(
		roundf(width),
		ROBOTO_FLEX_DISPLAY_MIN_WIDTH,
		ROBOTO_FLEX_DISPLAY_WIDTH
	)
	# Round toward the next narrower baked profile so fitted text cannot expand.
	var resolved_width: float = ROBOTO_FLEX_DISPLAY_MIN_WIDTH
	for candidate: int in ROBOTO_FLEX_DISPLAY_WIDTHS:
		if float(candidate) <= requested_width:
			resolved_width = float(candidate)
			break
	return _roboto_flex_font(
		ROBOTO_FLEX_DISPLAY_WEIGHT,
		resolved_width,
		ROBOTO_FLEX_DISPLAY_GRADE,
		ROBOTO_FLEX_DISPLAY_THIN_STROKE,
		true
	)

static func button_font() -> Font:
	return _roboto_flex_font(
		ROBOTO_FLEX_BUTTON_WEIGHT, ROBOTO_FLEX_BUTTON_WIDTH,
		ROBOTO_FLEX_BUTTON_GRADE, ROBOTO_FLEX_BUTTON_THIN_STROKE, true
	)

static func keyboard_font() -> Font:
	return _roboto_flex_font(
		ROBOTO_FLEX_KEYBOARD_WEIGHT, ROBOTO_FLEX_BUTTON_WIDTH,
		ROBOTO_FLEX_KEYBOARD_GRADE, ROBOTO_FLEX_BUTTON_THIN_STROKE, true
	)

static func gameplay_letter_font() -> Font:
	return _roboto_flex_font(
		ROBOTO_FLEX_GAMEPLAY_LETTER_WEIGHT, ROBOTO_FLEX_BUTTON_WIDTH,
		ROBOTO_FLEX_GAMEPLAY_LETTER_GRADE, ROBOTO_FLEX_BUTTON_THIN_STROKE, true
	)

static func regular_font() -> Font:
	return _roboto_flex_font(
		ROBOTO_FLEX_REGULAR_WEIGHT,
		ROBOTO_FLEX_REGULAR_WIDTH,
		ROBOTO_FLEX_REGULAR_GRADE,
		ROBOTO_FLEX_REGULAR_THIN_STROKE
	)

# Keep native LineEdit metrics independent of the visible MSDF nickname.
static func native_input_font() -> Font:
	return _roboto_flex_font(500.0, 100.0, 0.0, 80.0)
