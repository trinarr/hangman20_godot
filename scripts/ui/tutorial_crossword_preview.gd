extends Node2D

const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const NUMBER_SIZE := 15
# Precomputed extensions of the opening pair, in the model's untransposed coordinates.
const INTRO_WORDS := {
	"ru": [
		["ОМЕГА", 5, 0, true], ["СНОСКА", 0, 4, false],
		["ПРОЛОГ", 3, -4, true], ["РЕМЕНЬ", 4, 2, false],
		["РЮКЗАК", 6, -5, true], ["КАСИО", -1, -2, false],
		["РЕМОНТ", 8, -2, true], ["УЗОР", 5, -2, false],
		["СПИЧКИ", -1, -6, true], ["ШЕРСТЬ", 4, -5, false],
		["КОСТЮМ", -3, -6, false], ["ЯЩИК", -3, -4, false],
		["ЖЕСТ", 0, 2, true], ["БЛОГ", 2, 2, true],
		["БАЙТ", -3, 5, false], ["АРЕНДА", -2, 0, true],
	],
	"en": [
		["HOODIE", 2, -1, true], ["REVIEW", -2, 4, false],
		["ERRAND", -3, 2, false], ["MIRROR", -2, -1, true],
		["BLOUSE", 5, -2, true], ["ASICS", 4, 2, false],
		["WEBCAM", 3, -2, false], ["CANDLE", 4, -7, true],
		["IKEA", 7, -5, true], ["JACKET", 2, -7, false],
		["FILA", 6, -5, false], ["SOAP", 9, -7, true],
		["OXYGEN", -1, -5, false], ["COWBOY", -3, -3, false],
		["BROOCH", -3, -7, true], ["CASIO", 8, 0, true],
	],
}

const PIXELS := 2.0
const PADDING := Vector2(2, 2)
const ATLAS_COLUMNS := 5
const EXTRA_TOP := 44.0
const EXTRA_BOTTOM := 50.0
const START_SCALE := 0.85

var bounds := Rect2()
var _positions := PackedVector2Array()
var _numbers := PackedStringArray()
var _opacity: Dictionary[float, float] = {}
var _regions: Array[Rect2] = []
var _atlas: SubViewport
var _start_scale := 1.0
var _font: Font
var _style: StyleBoxFlat
var _shadow: StyleBoxFlat
var _shadow_offsets := PackedVector2Array()
var _side: float
var _baseline: Vector2

func setup(grid: Control, numbers: Dictionary, font: Font, shadow: StyleBoxFlat, shadow_offset: Vector2) -> void:
	name = "TutorialCrosswordPreview"
	_font = font
	_style = grid._styles[0]
	_shadow = shadow
	for fraction: float in grid.CELL_SHADOW_LAYERS:
		_shadow_offsets.append(shadow_offset * fraction)
	_side = grid.TILE_SIZE
	_baseline = Vector2(4, 2 + floorf((16.0 - font.get_height(NUMBER_SIZE)) * 0.5) + font.get_ascent(NUMBER_SIZE))
	var board: RefCounted = grid.model
	var transpose: bool = board.should_transpose()
	var seen := {}
	# Only the coordinates and printed numbers survive setup. Never extend the session.
	for entry: Array in INTRO_WORDS[Database.current_language]:
		var word: String = entry[0]
		var start := Vector2i(entry[1], entry[2])
		var direction := Vector2i.DOWN if entry[3] else Vector2i.RIGHT
		for i in word.length():
			var point := start + direction * i
			if board.cells.has(point) or seen.has(point):
				continue
			seen[point] = true
			var offset: Vector2i = point - board.bounds.position
			var pos: Vector2 = (Vector2(offset.y, offset.x) if transpose else Vector2(offset)) * grid.PITCH
			_positions.append(pos)
			_numbers.append(str(numbers.get_or_add(word[i], numbers.size() + 1)))
			bounds = bounds.expand(pos).expand(pos + Vector2.ONE * _side)
			_opacity[pos.x] = 1.0
	_prepare_atlas(shadow_offset)

# One tile per distinct number. The preview owns the surface until dismissal.
func _prepare_atlas(offset: Vector2) -> void:
	var slots: Dictionary[String, Rect2] = {}
	var stride := (Vector2.ONE * _side + PADDING * 2 + offset.ceil()) * PIXELS
	for number in _numbers:
		if !slots.has(number):
			var slot := slots.size()
			var origin := Vector2(slot % ATLAS_COLUMNS, floorf(float(slot) / ATLAS_COLUMNS)) * stride
			slots[number] = Rect2(origin, stride)
		_regions.append(slots[number])
	_atlas = SubViewport.new()
	_atlas.disable_3d = true
	_atlas.gui_disable_input = true
	_atlas.transparent_bg = true
	_atlas.size = Vector2i(stride * Vector2(ATLAS_COLUMNS, ceilf(float(slots.size()) / ATLAS_COLUMNS)))
	_atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_atlas)
	var painter := Node2D.new()
	painter.scale = Vector2.ONE * PIXELS
	painter.draw.connect(_paint_atlas.bind(painter, slots), CONNECT_ONE_SHOT)
	_atlas.add_child(painter)
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	material = blend

func _paint_atlas(painter: Node2D, slots: Dictionary[String, Rect2]) -> void:
	var size := Vector2.ONE * _side
	for number: String in slots:
		var pos := slots[number].position / PIXELS + PADDING
		for offset: Vector2 in _shadow_offsets:
			painter.draw_style_box(_shadow, Rect2(pos + offset, size))
		painter.draw_style_box(_style, Rect2(pos, size))
		painter.draw_string(_font, pos + _baseline, number, HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE, PALETTE.TEXT_DARK)

func append_entrance(wave: Tween, sweep: Rect2, delay: float, travel: float, duration: float, start_scale: float) -> void:
	_start_scale = start_scale
	for x: float in _opacity:
		_opacity[x] = 0.0
		var start := delay + (sweep.end.x - x) / sweep.size.x * travel
		wave.tween_method(_reveal_column.bind(x), 0.0, 1.0, duration) \
			.set_delay(start).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	queue_redraw()

func _reveal_column(progress: float, x: float) -> void:
	_opacity[x] = progress
	queue_redraw()

func _draw() -> void:
	var texture := _atlas.get_texture()
	var half := Vector2.ONE * (_side * 0.5)
	for i in _positions.size():
		var pos := _positions[i]
		var alpha := _opacity[pos.x]
		if alpha <= 0.0:
			continue
		var factor := lerpf(_start_scale, 1.0, alpha)
		var dest := Rect2(pos + half - (half + PADDING) * factor, _regions[i].size * (factor / PIXELS))
		# The atlas already composites the number with the tile. Fade premultiplied RGB too.
		draw_texture_rect_region(texture, dest, _regions[i], Color(alpha, alpha, alpha, alpha))
