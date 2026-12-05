extends Control

signal word_wave_finished

const STAGE = preload("res://scripts/ui/portrait_stage_layout.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const FADE = preload("res://scripts/ui/composited_fade.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const ICON_EXTRUSION = preload("res://scripts/ui/portrait_icon_extrusion.gd")
const WORD_CROSSWORD = preload("res://scripts/core/word_crossword.gd")
const PAPER_SHADER = preload("res://shaders/crossword_paper.gdshader")
const PATTERN = preload("res://scripts/ui/portrait_theme_pattern.gd")
const PATTERN_SHADER = preload("res://shaders/crossword_paper_pattern.gdshader")
const DESIGN = preload("res://scripts/core/game_design_config.gd")
const PITCH: float = 56.0
const TILE_SIZE: float = 52.0
const GRID_SIDE_MARGIN: float = 25.0
const GRID_VERTICAL_PADDING: float = 18.0
const CELL_LETTER_FONT_SIZE: int = 30
# The right inset includes one unit for the outermost MSDF pixels.
const CELL_LETTER_INSET := Vector2(7.0, 4.0)
const CELL_SHADOW_ALPHA: float = 0.045
const CELL_SHADOW_LAYERS := [0.25, 0.55, 0.80, 1.0]
const COMMENT_SIDE_MARGIN: float = 24.0
const COMMENT_HEIGHT: float = 76.0
const COMMENT_BOTTOM_PADDING: float = 14.0
const COMMENT_LOWER_OFFSET: float = 6.0
const COMMENT_BACKDROP_HEIGHT: float = 104.0
const COMMENT_GRID_GAP: float = 8.0
const COMMENT_HINT_GAP: float = 12.0
const COMMENT_HINT_RIGHT_MARGIN: float = 18.0
const COMMENT_SWIPE_THRESHOLD: float = 36.0
const SWIPE_NO_POINTER: int = -2
const SWIPE_MOUSE_POINTER: int = -1
const COMMENT_FONT_SIZE: int = 22
const COMMENT_MIN_FONT_SIZE: int = 15

var model: RefCounted
var selected_cell: int = -1
var _selected_word: int = 0
var _comments := PackedStringArray()
var _comment_label: Label
var _comment_fade: FADE
var _comment_tween: Tween
var _target_comment: String = ""
var _comment_swipe_area: Control
var _comment_swipe_pointer: int = SWIPE_NO_POINTER
var _comment_swipe_start: Vector2
var _comment_hint_size: Vector2
var _input_enabled: bool = false
var _word_cells: Array[PackedInt32Array] = []
var _completed_words: Dictionary = {}
var _word_wave_queue: Array[PackedInt32Array] = []
var _word_wave: Tween
var _victory_bounce: Tween
var _victory_shown: bool = false
var _tiles: Array[Panel] = []
var _glyphs: Array[Label] = []
var _number_labels: Array[Label] = []
var _styles: Array[StyleBoxFlat] = []
var _revealed: Array = []
var _show_solution: bool = false
var _board_size: Vector2
var _letter_block_width: float
var _field: FlashStagePanel
var _paper: ColorRect
var _paper_material: ShaderMaterial
var _comment_backdrop: TextureRect
var _pattern_clip: Control
var _pattern_material: ShaderMaterial
var _grid: Control
var _grid_bottom: float
var _paper_bottom: float
var _comment_fade_duration: float = DESIGN.get_float("timings.animations.crossword.comment_fade_seconds")
var _bounce_peak: Vector2 = Vector2.ONE * DESIGN.get_float("timings.animations.word_letters.peak_scale")
var _bounce_grow: float = DESIGN.get_float("timings.animations.word_letters.grow_seconds")
var _bounce_settle: float = DESIGN.get_float("timings.animations.word_letters.settle_seconds")
var _wave_step: float = DESIGN.get_float("timings.animations.word_letters.wave_step_seconds")
var _wave_max_travel: float = DESIGN.get_float("timings.animations.word_letters.wave_max_travel_seconds")

func build(
	board: RefCounted, field: FlashStagePanel, paper_bottom: float, comments: PackedStringArray,
	pattern_texture: Texture2D = null, comment_hint_size: Vector2 = Vector2.ZERO
) -> void:
	model = board
	_field = field
	_grid_bottom = paper_bottom - COMMENT_BOTTOM_PADDING - COMMENT_HEIGHT - COMMENT_GRID_GAP
	_comments = comments
	_comment_hint_size = comment_hint_size
	_paper_bottom = paper_bottom
	_paper = ColorRect.new()
	_paper.name = "CrosswordPaper"
	_paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paper_material = ShaderMaterial.new()
	_paper_material.shader = PAPER_SHADER
	_paper_material.set_shader_parameter("paper_color", PALETTE.WHATMAN_PAPER_FILL)
	_paper.material = _paper_material
	add_child(_paper)
	move_child(_paper, 0)
	if pattern_texture != null:
		_pattern_material = ShaderMaterial.new()
		_pattern_material.shader = PATTERN_SHADER
		_pattern_material.set_shader_parameter("pattern_color", PALETTE.CROSSWORD_PAPER_PATTERN)
		_pattern_clip = PATTERN.add_screen_pattern(self, [pattern_texture], "CrosswordPaperPattern", _pattern_material, 0, false)
		_pattern_clip.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		move_child(_pattern_clip, _paper.get_index() + 1)
	_comment_backdrop = TextureRect.new()
	_comment_backdrop.name = "CrosswordCommentBackdrop"
	_comment_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_comment_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var backdrop_gradient := Gradient.new()
	backdrop_gradient.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	backdrop_gradient.colors = PackedColorArray([Color("#569cdb00"), Color("#569cdb16"), Color("#569cdb48")])
	var backdrop_texture := GradientTexture2D.new()
	backdrop_texture.gradient = backdrop_gradient
	backdrop_texture.width = 4
	backdrop_texture.height = 256
	backdrop_texture.fill_from = Vector2.ZERO
	backdrop_texture.fill_to = Vector2.DOWN
	_comment_backdrop.texture = backdrop_texture
	add_child(_comment_backdrop)
	_comment_label = Label.new()
	_comment_label.name = "CrosswordComment"
	_comment_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_comment_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_comment_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_comment_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_comment_label.clip_text = true
	_comment_label.add_theme_font_override("font", FONTS.question_comment_font())
	_comment_label.add_theme_color_override("font_color", PALETTE.TEXT_DARK)
	_comment_label.hide()
	add_child(_comment_label)
	_comment_fade = FADE.wrap(_comment_label) as FADE
	_comment_swipe_area = Control.new()
	_comment_swipe_area.name = "CrosswordCommentSwipeArea"
	_comment_swipe_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_comment_swipe_area.gui_input.connect(_on_comment_swipe_input)
	add_child(_comment_swipe_area)
	_grid = Control.new()
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_grid)
	var shadow_layer := Node2D.new()
	shadow_layer.name = "CellShadows"
	shadow_layer.draw.connect(_draw_cell_shadows.bind(shadow_layer))
	_grid.add_child(shadow_layer)
	var transpose: bool = _should_transpose_board()
	var board_extent := Vector2(board.bounds.size)
	if transpose:
		board_extent = Vector2(board_extent.y, board_extent.x)
	_board_size = board_extent * PITCH - Vector2.ONE * (PITCH - TILE_SIZE)
	_tiles.resize(board.letters.size())
	_glyphs.resize(board.letters.size())
	_number_labels.resize(board.letters.size())
	_styles.assign([
		_tile_style(Color.WHITE, PALETTE.UI_BLUE_LIGHT_BORDER),
		_tile_style(PALETTE.BUTTON_ORANGE, PALETTE.BUTTON_ORANGE_PRESSED, 2),
		_tile_style(PALETTE.MARKER_ERROR, PALETTE.ERROR_SOFT),
		_tile_style(PALETTE.CROSSWORD_ACTIVE_WORD_FILL, PALETTE.BUTTON_ORANGE_PRESSED),
		_tile_style(PALETTE.MARKER_SUCCESS, PALETTE.SUCCESS_BORDER),
	])
	var space_style: StyleBoxFlat = _tile_style(PALETTE.CROSSWORD_SPACE_FILL, PALETTE.CROSSWORD_SPACE_BORDER)
	var numbers: Dictionary = {}
	var number_font: Font = FONTS.gameplay_letter_font()
	var letter_font: Font = FONTS.keyboard_font()
	_letter_block_width = ceilf(letter_font.get_string_size("Щ", HORIZONTAL_ALIGNMENT_LEFT, -1.0, CELL_LETTER_FONT_SIZE).x)
	for point: Vector2i in board.cells:
		var index: int = board.cells[point]
		var letter: String = board.letters[index]
		var tile := Panel.new()
		tile.name = "Cell%d" % index
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var offset: Vector2i = point - board.bounds.position
		tile.position = Vector2(offset.y, offset.x) * PITCH if transpose else Vector2(offset) * PITCH
		tile.size = Vector2.ONE * TILE_SIZE
		_grid.add_child(tile)
		_tiles[index] = tile
		if letter == " ":
			tile.add_theme_stylebox_override("panel", space_style)
			continue
		if WORD_CROSSWORD.is_separator(letter):
			tile.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
			_label(tile, "Separator", letter, Rect2(0, 0, TILE_SIZE, TILE_SIZE), 28, FONTS.gameplay_word_font())
			continue
		if !numbers.has(letter):
			numbers[letter] = numbers.size() + 1
		tile.add_theme_stylebox_override("panel", _styles[0])
		var number_label: Label = _label(tile, "Number", str(numbers[letter]), Rect2(4, 2, 20, 16), 15, number_font)
		number_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_number_labels[index] = number_label
		var glyph: Label = _label(tile, "Letter", letter, Rect2(Vector2.ZERO, tile.size), CELL_LETTER_FONT_SIZE, letter_font)
		glyph.clip_text = true
		glyph.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		glyph.hide()
		_glyphs[index] = glyph
		tile.gui_input.connect(_on_tile_input.bind(index))
	for word_index: int in range(board.entries.size()):
		_word_cells.append(board.word_cell_indices(word_index))
	get_viewport().size_changed.connect(_layout)
	_layout()

func _on_comment_swipe_input(event: InputEvent) -> void:
	# One physical gesture may also produce emulated events of the other type.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var pointer: int
	if event is InputEventScreenTouch:
		pointer = event.index
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pointer = SWIPE_MOUSE_POINTER
	else:
		return
	if event.is_pressed():
		if _comment_swipe_pointer == SWIPE_NO_POINTER or _comment_swipe_pointer == pointer:
			_comment_swipe_pointer = pointer
			_comment_swipe_start = event.position
		return
	if _comment_swipe_pointer != pointer:
		return
	_comment_swipe_pointer = SWIPE_NO_POINTER
	if event.is_canceled():
		return
	var delta: Vector2 = event.position - _comment_swipe_start
	var threshold: float = COMMENT_SWIPE_THRESHOLD * STAGE.fit_scale(get_viewport_rect().size)
	if absf(delta.x) >= threshold and absf(delta.x) > absf(delta.y):
		_switch_word(1 if delta.x < 0.0 else -1)

func _switch_word(direction: int) -> void:
	if !_input_enabled or selected_cell < 0 or _waiting_for_next_word():
		return
	for offset: int in range(1, _word_cells.size()):
		var word_index: int = posmod(_selected_word + direction * offset, _word_cells.size())
		for cell: int in _word_cells[word_index]:
			if !_glyphs[cell].visible:
				_select_cell(cell, word_index)
				return

func _sync_comment_swipe() -> void:
	var enabled: bool = _input_enabled and selected_cell >= 0 and !_waiting_for_next_word() and _word_cells.size() - _completed_words.size() > 1
	_comment_swipe_area.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	if !enabled:
		_comment_swipe_pointer = SWIPE_NO_POINTER

func _should_transpose_board() -> bool:
	var longest_length: int = 0
	var longest_is_vertical: bool = false
	for entry: Dictionary in model.entries:
		var word_length: int = String(entry.text).length()
		if word_length > longest_length:
			longest_length = word_length
			longest_is_vertical = entry.vertical
		elif word_length == longest_length and entry.vertical:
			longest_is_vertical = true
	# Swap display axes only. Cell indices and reading order still belong to the model.
	return longest_length > 0 and !longest_is_vertical

func _exit_tree() -> void:
	if _comment_tween != null:
		_comment_tween.kill()
		_comment_tween = null
	if _word_wave != null:
		_word_wave.kill()
		_word_wave = null
	_word_wave_queue.clear()
	if get_viewport().size_changed.is_connected(_layout):
		get_viewport().size_changed.disconnect(_layout)

func refresh(revealed: Array, bounce: Callable = Callable(), reveal_solution: bool = false) -> void:
	if !reveal_solution:
		_queue_completed_words(revealed, !_revealed.is_empty())
	_revealed = revealed
	_show_solution = reveal_solution
	var hidden_letters: Dictionary = {}
	if !reveal_solution:
		for index: int in range(revealed.size()):
			if !revealed[index] and _number_labels[index] != null:
				hidden_letters[model.letters[index]] = true
	for index: int in range(_tiles.size()):
		var glyph: Label = _glyphs[index]
		if glyph == null:
			continue
		_number_labels[index].visible = hidden_letters.has(model.letters[index])
		var found: bool = revealed[index]
		var show_letter: bool = found or reveal_solution
		_tiles[index].mouse_filter = Control.MOUSE_FILTER_STOP if _input_enabled and !show_letter else Control.MOUSE_FILTER_IGNORE
		if show_letter == glyph.visible:
			continue
		glyph.visible = show_letter
		if show_letter:
			_clear_wrong_guess(_tiles[index])
		if found and bounce.is_valid():
			bounce.call(glyph)
	_sync_selection()

func _sync_selection() -> void:
	var previous_cell: int = selected_cell
	if selected_cell >= 0 and (_show_solution or (_revealed[selected_cell] and !_waiting_for_next_word())):
		selected_cell = -1
	if _input_enabled and !_show_solution and selected_cell == -1:
		_advance_selection(previous_cell)
	_sync_tile_styles()
	_sync_comment()

func letter_glyph(cell: int) -> Label:
	return _glyphs[cell]

func selected_word_index() -> int:
	return _selected_word if selected_cell >= 0 else -1

func show_wrong_guess(cell: int, letter: String) -> FADE:
	var tile: Panel = _tiles[cell]
	_clear_wrong_guess(tile)
	var original: Label = _glyphs[cell]
	var glyph := _label(tile, "WrongGuess", letter, Rect2(original.position, original.size), CELL_LETTER_FONT_SIZE, FONTS.keyboard_font())
	glyph.clip_text = true
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	glyph.add_theme_color_override("font_color", PALETTE.ERROR)
	var fade := FADE.wrap(glyph) as FADE
	fade.opacity = 0.0
	return fade

func _clear_wrong_guess(tile: Panel) -> void:
	var fade := tile.get_node_or_null("WrongGuessFade") as FADE
	if fade != null:
		tile.remove_child(fade)
		fade.queue_free()

func _queue_completed_words(revealed: Array, animate: bool) -> void:
	for word_index: int in range(_word_cells.size()):
		if _completed_words.has(word_index):
			continue
		var cells: PackedInt32Array = _word_cells[word_index]
		if cells.is_empty():
			continue
		var complete: bool = true
		for cell: int in cells:
			if !revealed[cell]:
				complete = false
				break
		if complete:
			_completed_words[word_index] = true
			if animate:
				_word_wave_queue.append(cells)

func primary_word_completed_in_grid() -> bool:
	return _completed_words.has(0)

func has_pending_word_wave() -> bool:
	return _word_wave != null or !_word_wave_queue.is_empty()

func _waiting_for_next_word() -> bool:
	return _input_enabled and _completed_words.has(_selected_word) and has_pending_word_wave()

func play_next_word_wave() -> void:
	if _word_wave != null or _word_wave_queue.is_empty():
		return
	var cells: PackedInt32Array = _word_wave_queue.pop_front()
	# Words can share a glyph, so finish this wave before playing the next one.
	var step: float = minf(_wave_step, _wave_max_travel / maxi(cells.size() - 1, 1))
	_word_wave = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	for i: int in range(cells.size()):
		add_letter_bounce(_word_wave, _glyphs[cells[i]], Vector2.ONE, float(i) * step)
	_word_wave.finished.connect(_finish_word_wave, CONNECT_ONE_SHOT)

func _finish_word_wave() -> void:
	var should_advance: bool = _waiting_for_next_word() and _word_wave_queue.is_empty()
	_word_wave = null
	if should_advance:
		_sync_selection()
	word_wave_finished.emit()

func play_victory_bounce(on_finished: Callable) -> void:
	if _victory_shown:
		return
	_victory_shown = true
	_sync_tile_styles()
	_victory_bounce = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	for glyph: Label in _glyphs:
		if glyph != null:
			add_letter_bounce(_victory_bounce, glyph, Vector2.ONE)
	_victory_bounce.finished.connect(on_finished, CONNECT_ONE_SHOT)

func add_letter_bounce(tween: Tween, glyph: Label, start_scale: Vector2, delay: float = 0.0) -> void:
	glyph.pivot_offset = glyph.size * 0.5
	tween.tween_property(glyph, "scale", _bounce_peak, _bounce_grow).from(start_scale) \
		.set_delay(delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(glyph, "scale", Vector2.ONE, _bounce_settle).from(_bounce_peak) \
		.set_delay(delay + _bounce_grow).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _advance_selection(previous_cell: int) -> void:
	for step: int in range(_word_cells.size()):
		var word_index: int = (_selected_word + step) % _word_cells.size()
		var cells: PackedInt32Array = _word_cells[word_index]
		var start: int = cells.find(previous_cell) + 1 if step == 0 else 0
		for offset: int in range(cells.size()):
			var index: int = cells[(start + offset) % cells.size()]
			if !_glyphs[index].visible:
				selected_cell = index
				_selected_word = word_index
				return

func set_input_enabled(enabled: bool) -> void:
	if _input_enabled == enabled:
		return
	_input_enabled = enabled
	_sync_comment_swipe()
	for index: int in range(_glyphs.size()):
		var glyph: Label = _glyphs[index]
		if glyph != null:
			_tiles[index].mouse_filter = Control.MOUSE_FILTER_STOP if enabled and !glyph.visible else Control.MOUSE_FILTER_IGNORE

func select_cell(index: int) -> void:
	if !_input_enabled or _waiting_for_next_word() or index < 0 or index >= _glyphs.size() or _glyphs[index] == null or _glyphs[index].visible:
		return
	if index != selected_cell and _word_cells[_selected_word].has(index):
		_select_cell(index, _selected_word)
		return
	for word_index: int in range(_word_cells.size()):
		if word_index != _selected_word and _word_cells[word_index].has(index):
			_select_cell(index, word_index)
			return

func _select_cell(index: int, word_index: int) -> void:
	selected_cell = index
	_selected_word = word_index
	_sync_tile_styles()
	_sync_comment()

func _sync_comment() -> void:
	var comment: String = _comments[_selected_word] if selected_cell >= 0 and _selected_word < _comments.size() else ""
	_sync_comment_swipe()
	if comment == _target_comment and selected_cell >= 0:
		return
	_target_comment = comment
	if _comment_tween != null:
		_comment_tween.kill()
		_comment_tween = null
	if selected_cell < 0:
		_set_comment_text("")
		return
	_comment_tween = create_tween().set_trans(Tween.TRANS_SINE)
	if !_comment_label.visible:
		_comment_fade.opacity = 0.0
		_set_comment_text(comment)
	elif _comment_label.text != comment:
		_comment_tween.tween_property(_comment_fade, "opacity", 0.0, _comment_fade_duration)
		_comment_tween.tween_callback(_set_comment_text.bind(comment))
	if !comment.is_empty():
		_comment_tween.tween_property(_comment_fade, "opacity", 1.0, _comment_fade_duration)

func _set_comment_text(comment: String) -> void:
	_comment_label.text = comment
	_fit_comment(STAGE.fit_scale(get_viewport_rect().size))
	_comment_label.visible = !comment.is_empty()

func _fit_comment(fit: float) -> void:
	if _comment_label.text.is_empty():
		return
	# Rasterize at the viewport's resolution, like the unscaled native labels.
	var min_size: int = maxi(1, roundi(COMMENT_MIN_FONT_SIZE * fit))
	var font_size: int = maxi(min_size, roundi(COMMENT_FONT_SIZE * fit))
	_comment_label.add_theme_font_size_override("font_size", font_size)
	while font_size > min_size:
		var line_count: int = _comment_label.get_line_count()
		if _comment_label.get_visible_line_count() >= line_count:
			break
		font_size -= 1
		_comment_label.add_theme_font_size_override("font_size", font_size)

func _sync_tile_styles() -> void:
	var active_word: PackedInt32Array = _word_cells[_selected_word] if selected_cell >= 0 else PackedInt32Array()
	for index: int in range(_tiles.size()):
		var glyph: Label = _glyphs[index]
		if glyph == null:
			continue
		var style_index: int = 0
		if _victory_shown:
			style_index = 4
		elif index == selected_cell:
			style_index = 1
		elif _show_solution and !_revealed[index]:
			style_index = 2
		elif active_word.has(index):
			style_index = 3
		var tile: Panel = _tiles[index]
		var style: StyleBoxFlat = _styles[style_index]
		if tile.get_theme_stylebox("panel") != style:
			tile.add_theme_stylebox_override("panel", style)
		var border_width: float = style.get_border_width(SIDE_RIGHT)
		var letter_edge: Vector2 = tile.size - Vector2.ONE * border_width - CELL_LETTER_INSET
		var letter_size := Vector2(_letter_block_width, letter_edge.y)
		glyph.position.x = letter_edge.x - _letter_block_width
		if glyph.size != letter_size:
			glyph.size = letter_size
			glyph.pivot_offset = letter_size * 0.5

func _on_tile_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		select_cell(index)

func comment_hint_position() -> Vector2:
	return Vector2(
		STAGE.BASE_SIZE.x - COMMENT_HINT_RIGHT_MARGIN - _comment_hint_size.x,
		_paper_bottom - COMMENT_BOTTOM_PADDING + COMMENT_LOWER_OFFSET - (COMMENT_HEIGHT + _comment_hint_size.y) * 0.5
	)

func set_bottom(bottom: float) -> void:
	_grid_bottom = bottom
	_paper_bottom = bottom
	_comment_hint_size = Vector2.ZERO
	_layout()

func _layout() -> void:
	var viewport_size: Vector2 = get_viewport_rect().size
	# The sheet extends below the grid to hold the selected word's comment.
	var field_rect: Rect2 = _field.stage_rect
	var top: float = field_rect.position.y + STAGE.safe_top_stage(viewport_size)
	var extra_height: float = STAGE.extra_stage_height(viewport_size)
	field_rect.size.y = maxf(_grid_bottom + extra_height - top, GRID_VERTICAL_PADDING * 2.0 + 1.0)
	_field.stage_rect = field_rect
	var fit: float = STAGE.fit_scale(viewport_size)
	var paper_height: float = maxf(field_rect.size.y, _paper_bottom + extra_height - top)
	_paper.scale = Vector2.ONE * fit
	_paper.size = Vector2(viewport_size.x / fit, top + paper_height)
	var comment_width: float = STAGE.BASE_SIZE.x - 2.0 * COMMENT_SIDE_MARGIN
	var show_comment_backdrop: bool = _comment_hint_size.x > 0.0
	var hint_space: float = 0.0
	if show_comment_backdrop:
		hint_space = _comment_hint_size.x + COMMENT_HINT_GAP + COMMENT_HINT_RIGHT_MARGIN - COMMENT_SIDE_MARGIN
	var comment_top: float = _paper.size.y - COMMENT_BOTTOM_PADDING - COMMENT_HEIGHT
	if show_comment_backdrop:
		comment_top += COMMENT_LOWER_OFFSET
	_comment_label.size = Vector2(comment_width - hint_space, COMMENT_HEIGHT) * fit
	_comment_label.position = Vector2(
		(_paper.size.x - comment_width) * 0.5, comment_top
	) * fit
	_comment_backdrop.visible = show_comment_backdrop
	_comment_backdrop.position = Vector2(0.0, _paper.size.y - COMMENT_BACKDROP_HEIGHT) * fit
	_comment_backdrop.size = Vector2(_paper.size.x, COMMENT_BACKDROP_HEIGHT) * fit
	_comment_swipe_area.position = _comment_label.position
	_comment_swipe_area.size = _comment_label.size
	_fit_comment(fit)
	_paper_material.set_shader_parameter("paper_pixel_size", _paper.size * fit)
	if _pattern_material != null:
		_pattern_material.set_shader_parameter("tear_fade_y", Vector2(_paper.size.y - 62.0, _paper.size.y - 14.0) * fit)
		_pattern_clip.size = viewport_size
	if _board_size.x <= 0.0:
		return
	var area := Rect2(
		-_field.position.x / fit + GRID_SIDE_MARGIN, GRID_VERTICAL_PADDING,
		_paper.size.x - 2.0 * GRID_SIDE_MARGIN, field_rect.size.y - 2.0 * GRID_VERTICAL_PADDING
	)
	var grid_scale: float = minf(1.0, minf(area.size.x / _board_size.x, area.size.y / _board_size.y))
	_grid.position = area.get_center() - _board_size * grid_scale * 0.5
	_grid.scale = Vector2.ONE * grid_scale

func _draw_cell_shadows(layer: Node2D) -> void:
	var shadow_style := StyleBoxFlat.new()
	shadow_style.bg_color = PALETTE.with_alpha(PALETTE.NAV_TEXT_SHADOW, CELL_SHADOW_ALPHA)
	shadow_style.set_corner_radius_all(STAGE.CROSSWORD_CELL_CORNER_RADIUS)
	var offset: Vector2 = ICON_EXTRUSION.shadow_offset(Vector2.ONE * TILE_SIZE, ICON_EXTRUSION.ACTION_SHADOW_OFFSET_SCALE)
	for index: int in range(_tiles.size()):
		if _glyphs[index] == null:
			continue
		var tile: Panel = _tiles[index]
		for fraction: float in CELL_SHADOW_LAYERS:
			layer.draw_style_box(shadow_style, Rect2(tile.position + offset * fraction, tile.size))

func _tile_style(fill: Color, border: Color, border_width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(STAGE.CROSSWORD_CELL_CORNER_RADIUS)
	return style

func _label(tile: Panel, node_name: String, value: String, rect: Rect2, font_size: int, font: Font) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = rect.position
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", PALETTE.TEXT_DARK)
	tile.add_child(label)
	return label
