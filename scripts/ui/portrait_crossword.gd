extends Control

signal word_wave_started
signal word_wave_finished

const STAGE = preload("res://scripts/ui/portrait_stage_layout.gd")
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const FADE = preload("res://scripts/ui/composited_fade.gd")
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
const ICON_EXTRUSION = preload("res://scripts/ui/portrait_icon_extrusion.gd")
const WORD_CROSSWORD = preload("res://scripts/core/word_crossword.gd")
const PREVIEW = preload("res://scripts/ui/tutorial_crossword_preview.gd")
const PAPER_SHADER = preload("res://shaders/crossword_paper.gdshader")
const EDGE_FADE_SHADER = preload("res://shaders/crossword_edge_fade.gdshader")
const PATTERN = preload("res://scripts/ui/portrait_theme_pattern.gd")
const PATTERN_SHADER = preload("res://shaders/crossword_paper_pattern.gdshader")
const PITCH: float = 56.0
const TILE_SIZE: float = 52.0
const MIN_TILE_SIZE: float = 44.0
const GRID_SIDE_MARGIN: float = 25.0
const GRID_VERTICAL_PADDING: float = 18.0
const GRID_PADDING := Vector2(GRID_SIDE_MARGIN, GRID_VERTICAL_PADDING)
const GRID_MIN_SCALE: float = 0.6
const GRID_MAX_SCALE: float = 2.0
const GRID_EDGE_FADE: float = 24.0
const GRID_DRAG_THRESHOLD: float = 8.0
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
const COMMENT_HINT_RIGHT_MARGIN: float = 20.0
const COMMENT_SWIPE_THRESHOLD: float = 36.0
const SWIPE_NO_POINTER: int = -2
const SWIPE_MOUSE_POINTER: int = -1
const COMMENT_FONT_SIZE: int = 22
const COMMENT_MAX_LINES: int = 3
const COMMENT_LINE_SPACING: int = 2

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
var _entrance_wave: Tween
var _victory_wave: Tween
var _victory_wave_finished: bool = false
var _tiles: Array[Panel] = []
var _preview: PREVIEW
var _preview_fade: FADE
var _normal_scale := 1.0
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
var _grid_clip: Control
var _play_area_size: Vector2
var _edge_overlay: CanvasGroup
var _edge_paper: ColorRect
var _edge_pattern: Control
var _edge_material: ShaderMaterial
var _grid_pixel_scale := 1.0
var _grid: Control
var _manual_scale: float = 0.0
var _grid_origin: Vector2
var _grid_scroll: Vector2
var _grid_scroll_limit: Vector2
var _grid_pointer: int = SWIPE_NO_POINTER
var _grid_drag_start: Vector2
var _grid_point: Vector2
var _second_pointer: int = SWIPE_NO_POINTER
var _second_point: Vector2
var _pinch_anchor: Vector2
var _pinch_span: float
var _grid_dragged: bool = false
var _grid_bottom: float
var _paper_bottom: float
var _comment_fade_duration: float = 0.12
var _cell_wave_scale: Vector2 = Vector2.ONE * 1.15
var _letter_peak: Vector2 = Vector2.ONE * 1.24
var _bounce_grow: float = 0.18
var _bounce_settle: float = 0.24
var _wave_step: float = 0.065
var _wave_max_travel: float = 0.54

func build(
	board: RefCounted, field: FlashStagePanel, paper_bottom: float, comments: PackedStringArray,
	pattern_texture: Texture2D = null, comment_hint_size: Vector2 = Vector2.ZERO,
	extra_comment_area_height: float = 0.0, preview: PREVIEW = null
) -> void:
	model = board
	_field = field
	_grid_bottom = paper_bottom - COMMENT_BOTTOM_PADDING - COMMENT_HEIGHT - COMMENT_GRID_GAP - extra_comment_area_height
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
	_comment_backdrop.visible = _comment_hint_size.x > 0.0
	var backdrop_gradient := Gradient.new()
	backdrop_gradient.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	var backdrop_color := Color("#7798ef")
	backdrop_gradient.colors = PackedColorArray([
		Color(backdrop_color, 0.0), Color(backdrop_color, 0.075), Color(backdrop_color, 0.25),
	])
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
	_comment_label.max_lines_visible = COMMENT_MAX_LINES
	_comment_label.add_theme_constant_override("line_spacing", COMMENT_LINE_SPACING)
	_comment_label.add_theme_font_override("font", FONTS.keyboard_font())
	_comment_label.add_theme_color_override("font_color", PALETTE.TEXT_DARK)
	_comment_label.hide()
	add_child(_comment_label)
	_comment_fade = FADE.wrap(_comment_label) as FADE
	_comment_fade.enable_opaque_bypass()
	_comment_swipe_area = Control.new()
	_comment_swipe_area.name = "CrosswordCommentSwipeArea"
	_comment_swipe_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_comment_swipe_area.gui_input.connect(_on_comment_swipe_input)
	add_child(_comment_swipe_area)
	_grid_clip = Control.new()
	_grid_clip.name = "CrosswordGridClip"
	_grid_clip.clip_contents = true
	_grid_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid_clip.gui_input.connect(_on_grid_input)
	_grid_clip.visibility_changed.connect(_reset_grid_gesture)
	_field.add_child(_grid_clip)
	_grid = Control.new()
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid_clip.add_child(_grid)
	# Repaint the paper only at the edges, outside the cells' own text groups.
	_edge_material = ShaderMaterial.new()
	_edge_material.shader = EDGE_FADE_SHADER
	_edge_overlay = CanvasGroup.new()
	_edge_overlay.material = _edge_material
	_edge_overlay.hide()
	_grid_clip.add_child(_edge_overlay)
	var overlay_root := Control.new()
	overlay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edge_overlay.add_child(overlay_root)
	_edge_paper = _paper.duplicate() as ColorRect
	overlay_root.add_child(_edge_paper)
	_paper.add_child(preload("res://scripts/ui/crossword_paper_cache.gd").new())
	if pattern_texture != null:
		_edge_pattern = PATTERN.add_screen_pattern(overlay_root, [pattern_texture], "CrosswordEdgePattern", _pattern_material, 0, false)
		_edge_pattern.clip_contents = false
		_edge_pattern.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	var transpose: bool = model.should_transpose()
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
	var separator_style: StyleBoxFlat = _tile_style(PALETTE.CROSSWORD_SPACE_FILL, PALETTE.CROSSWORD_SPACE_BORDER)
	var shadow_style := StyleBoxFlat.new()
	shadow_style.bg_color = PALETTE.with_alpha(PALETTE.NAV_TEXT_SHADOW, CELL_SHADOW_ALPHA)
	shadow_style.set_corner_radius_all(STAGE.CROSSWORD_CELL_CORNER_RADIUS)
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
		_tiles[index] = tile
		if WORD_CROSSWORD.is_separator(letter):
			tile.add_theme_stylebox_override("panel", separator_style)
			if letter != " ":
				_add_separator(tile, letter, letter_font)
			_grid.add_child(tile)
			continue
		if !numbers.has(letter):
			numbers[letter] = numbers.size() + 1
		var shadow := Node2D.new()
		shadow.name = "CellShadow"
		shadow.show_behind_parent = true
		shadow.draw.connect(_draw_cell_shadow.bind(shadow, shadow_style))
		tile.add_child(shadow)
		tile.add_theme_stylebox_override("panel", _styles[0])
		var number_label: Label = _label(tile, "Number", str(numbers[letter]), Rect2(4, 2, 20, 16), 15, number_font)
		number_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_number_labels[index] = number_label
		var glyph: Label = _label(tile, "Letter", letter, Rect2(Vector2.ZERO, tile.size), CELL_LETTER_FONT_SIZE, letter_font)
		glyph.clip_text = true
		glyph.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		glyph.hide()
		_glyphs[index] = glyph
		_grid.add_child(tile)
	if preview != null:
		_preview = preview
		_preview.setup(self, numbers, number_font, shadow_style, _shadow_offset())
		_preview_fade = FADE.new()
		_preview_fade.enable_opaque_bypass()
		_preview_fade.add_visual(_preview)
		_grid.add_child(_preview_fade)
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
	var enabled: bool = !_tutorial_focus_active and _input_enabled and selected_cell >= 0 and !_waiting_for_next_word() and _word_cells.size() - _completed_words.size() > 1
	_comment_swipe_area.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	if !enabled:
		_comment_swipe_pointer = SWIPE_NO_POINTER

func _exit_tree() -> void:
	if _tutorial_highlight != null:
		_tutorial_highlight.kill()
	if _entrance_wave != null:
		_entrance_wave.kill()
		_entrance_wave = null
	if _comment_tween != null:
		_comment_tween.kill()
		_comment_tween = null
	if _word_wave != null:
		_word_wave.kill()
		_word_wave = null
	if _victory_wave != null:
		_victory_wave.kill()
		_victory_wave = null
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
		var number_visible := hidden_letters.has(model.letters[index])
		if _number_labels[index].visible != number_visible:
			_number_labels[index].visible = number_visible
		var found: bool = revealed[index]
		var show_letter: bool = found or reveal_solution
		if show_letter == glyph.visible:
			continue
		glyph.visible = show_letter
		if show_letter:
			_clear_wrong_guess(_tiles[index])
		if found and bounce.is_valid():
			bounce.call(glyph)
	_sync_selection()
	_sync_grid_input()

func _sync_selection() -> void:
	var previous_cell: int = selected_cell
	if selected_cell >= 0 and (_show_solution or (_revealed[selected_cell] and !_waiting_for_next_word())):
		selected_cell = -1
	if _input_enabled and !_show_solution and selected_cell == -1:
		_advance_selection(previous_cell)
	if selected_cell != previous_cell:
		show_selected_cell()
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
	return is_word_wave_playing() or !_word_wave_queue.is_empty()

func is_word_wave_playing() -> bool:
	return _word_wave != null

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
		_add_cell_bounce(_word_wave, _tiles[cells[i]], i, step)
	_word_wave.finished.connect(_finish_word_wave, CONNECT_ONE_SHOT)
	word_wave_started.emit()

func _finish_word_wave() -> void:
	var should_advance: bool = _waiting_for_next_word() and _word_wave_queue.is_empty()
	_word_wave = null
	if should_advance:
		_sync_selection()
	word_wave_finished.emit()

func prepare_entrance() -> void:
	# Spread wrapping over the covered frames. The wave reuses these branches
	# and creates any remaining ones if the transition finishes early.
	if !is_inside_tree() or _field.visible:
		return
	for index in _tiles.size():
		if index > 0 and index % 8 == 0:
			await get_tree().process_frame
			if !is_inside_tree() or _field.visible or is_queued_for_deletion():
				return
		if _tiles[index] != null:
			FADE.branch(_tiles[index], true)

func play_entrance_wave(start_delay: float, travel: float, duration: float, start_scale: float, on_finished: Callable) -> void:
	var bounds := Rect2()
	var tiles: Array[Panel] = []
	for tile: Panel in _tiles:
		if tile != null:
			bounds = Rect2(tile.position, Vector2.ZERO) if tiles.is_empty() else bounds.expand(tile.position)
			tiles.append(tile)
	if tiles.is_empty():
		on_finished.call()
		return
	if _preview != null:
		bounds = bounds.merge(Rect2(_preview.bounds.position, _preview.bounds.size - Vector2.ONE * TILE_SIZE))
	var span: float = bounds.size.x if bounds.size.x > 0.0 else bounds.size.y
	_entrance_wave = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	if _preview != null:
		_preview.append_entrance(_entrance_wave, bounds, start_delay, travel, duration, start_scale)
	for tile: Panel in tiles:
		# Sweep right to left, or top to bottom for a single-column grid.
		var distance: float = bounds.end.x - tile.position.x if bounds.size.x > 0.0 else tile.position.y - bounds.position.y
		var delay: float = start_delay + distance / maxf(span, 1.0) * travel
		var fade: Node = FADE.branch(tile, true)
		fade.opacity = 0.0
		tile.pivot_offset = tile.size * 0.5
		tile.scale = Vector2.ONE * start_scale
		_entrance_wave.tween_property(fade, "opacity", 1.0, duration) \
			.set_delay(delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_entrance_wave.tween_property(tile, "scale", Vector2.ONE, duration) \
			.set_delay(delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_entrance_wave.finished.connect(on_finished, CONNECT_ONE_SHOT)

func set_intro_progress(progress: float) -> void:
	if _preview == null:
		return
	_preview_fade.opacity = 1.0 - progress
	_set_grid_scale(_normal_scale * lerpf(PREVIEW.START_SCALE, 1.0, progress))
	_set_grid_scroll(_grid_scroll)

func dismiss_intro() -> void:
	if _preview == null:
		return
	_preview_fade.queue_free()
	_preview_fade = null
	_preview = null
	_layout_grid_clip()
	_set_grid_scroll(_grid_scroll)

func play_victory_wave(on_finished: Callable) -> void:
	if _victory_wave != null or _victory_wave_finished:
		return
	_word_wave_queue.clear()
	# Follow the final active word in the displayed grid, including transposed boards.
	var vertical: bool = bool(model.entries[_selected_word].vertical) != model.should_transpose()
	var axis := Vector2.DOWN if vertical else Vector2.RIGHT
	var first := INF
	var last := -INF
	for index: int in range(_tiles.size()):
		if _glyphs[index] != null:
			var position_on_axis := _tiles[index].position.dot(axis)
			first = minf(first, position_on_axis)
			last = maxf(last, position_on_axis)
	var step: float = minf(_wave_step, _wave_max_travel / maxf((last - first) / PITCH, 1.0))
	var normal := _styles[0]
	var green := _styles[4]
	# Cells at the same wave offset with the same starting style change together.
	# Each tile scales independently.
	var wave_styles: Dictionary = {}
	_victory_wave = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
	for index: int in range(_tiles.size()):
		var glyph := _glyphs[index]
		if glyph == null:
			continue
		var tile := _tiles[index]
		var lane := roundi((tile.position.dot(axis) - first) / PITCH)
		var delay := step * lane
		_add_cell_bounce(_victory_wave, tile, lane, step)
		var source := tile.get_theme_stylebox("panel")
		var key := [source, delay]
		if wave_styles.has(key):
			tile.add_theme_stylebox_override("panel", wave_styles[key])
			continue
		var style := source.duplicate() as StyleBoxFlat
		wave_styles[key] = style
		tile.add_theme_stylebox_override("panel", style)
		_victory_wave.tween_property(style, "bg_color", green.bg_color, _bounce_grow).set_delay(delay)
		_victory_wave.tween_property(style, "border_color", green.border_color, _bounce_grow).set_delay(delay)
		var settle_delay := delay + _bounce_grow
		_victory_wave.tween_property(style, "bg_color", normal.bg_color, _bounce_settle) \
			.from(green.bg_color).set_delay(settle_delay)
		_victory_wave.tween_property(style, "border_color", normal.border_color, _bounce_settle) \
			.from(green.border_color).set_delay(settle_delay)
	_victory_wave.finished.connect(_finish_victory_wave.bind(on_finished), CONNECT_ONE_SHOT)

func _finish_victory_wave(on_finished: Callable) -> void:
	_victory_wave = null
	_victory_wave_finished = true
	_sync_tile_styles()
	on_finished.call()

func add_letter_bounce(tween: Tween, glyph: Label, start_scale: Vector2) -> void:
	_add_bounce(tween, glyph, start_scale, _letter_peak, 0.0)

func _add_cell_bounce(tween: Tween, tile: Panel, lane: int, step: float) -> void:
	# Later lanes overlap earlier ones regardless of the order cells were created.
	var delay := step * lane
	var resting_z := tile.z_index
	tween.tween_callback(tile.set_z_index.bind(resting_z + lane + 1)).set_delay(delay)
	_add_bounce(tween, tile, Vector2.ONE, _cell_wave_scale, delay)
	tween.tween_callback(tile.set_z_index.bind(resting_z)).set_delay(delay + _bounce_grow + _bounce_settle)

func _add_bounce(tween: Tween, target: Control, start_scale: Vector2, peak: Vector2, delay: float) -> void:
	target.pivot_offset = target.size * 0.5
	tween.tween_property(target, "scale", peak, _bounce_grow).from(start_scale) \
		.set_delay(delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(target, "scale", Vector2.ONE, _bounce_settle).from(peak) \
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
	if enabled and selected_cell < 0 and !_revealed.is_empty():
		_sync_selection()
	else:
		_sync_comment_swipe()
	_sync_grid_input()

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
	show_selected_cell()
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
	# The comment label is sized in viewport units along with its font.
	var font_size: int = maxi(1, roundi(COMMENT_FONT_SIZE * fit))
	_comment_label.add_theme_font_size_override("font_size", font_size)
	while font_size > 1:
		var line_count: int = _comment_label.get_line_count()
		if line_count <= COMMENT_MAX_LINES and _comment_label.get_visible_line_count() >= line_count:
			break
		font_size -= 1
		_comment_label.add_theme_font_size_override("font_size", font_size)

var _tutorial_focus_active := false
var _tutorial_waiting_for_cell := false
var _tutorial_example := -1
var _tutorial_highlight: Tween
var _paper_rest_height := 0.0

func tutorial_number(index: int) -> String:
	return _number_labels[index].text

func tutorial_number_center(index: int) -> Vector2:
	var label := _number_labels[index]
	# The number is left-aligned inside a wider label.
	return label.get_global_transform() * (Vector2(label.get_minimum_size().x, label.size.y) * 0.5)

func tutorial_tile(index: int) -> Control:
	return _tiles[index]

func set_tutorial_focus(active: bool, waiting_for_cell: bool, example: int) -> void:
	_grid_clip.z_index = 51 if active else 0
	var entering := example >= 0 and example != _tutorial_example
	var previous: StyleBoxFlat = _tiles[example].get_theme_stylebox("panel") if entering else null
	if example != _tutorial_example and _tutorial_highlight != null:
		_tutorial_highlight.kill()
		_tutorial_highlight = null
	_tutorial_example = example
	if _tutorial_waiting_for_cell != waiting_for_cell:
		_tutorial_waiting_for_cell = waiting_for_cell
		_layout()
	if _tutorial_focus_active != active:
		_tutorial_focus_active = active
		set_comment_visible(!active)
		_sync_comment_swipe()
	_sync_tile_styles()
	if entering:
		var style := previous.duplicate() as StyleBoxFlat
		_tiles[example].add_theme_stylebox_override("panel", style)
		_tutorial_highlight = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE)
		_tutorial_highlight.tween_property(style, "bg_color", _styles[4].bg_color, 0.2)
		_tutorial_highlight.tween_property(style, "border_color", _styles[4].border_color, 0.2)
		_tutorial_highlight.finished.connect(_sync_tile_styles, CONNECT_ONE_SHOT)

func _sync_tile_styles() -> void:
	var active_word: PackedInt32Array = _word_cells[_selected_word] if selected_cell >= 0 else PackedInt32Array()
	for index: int in range(_tiles.size()):
		var glyph: Label = _glyphs[index]
		if glyph == null:
			continue
		var style_index: int = 0
		if index == _tutorial_example:
			style_index = 4
		elif index == selected_cell and !_tutorial_waiting_for_cell:
			style_index = 1
		elif _show_solution and !_revealed[index]:
			style_index = 2
		elif active_word.has(index):
			style_index = 3
		var tile: Panel = _tiles[index]
		var current := tile.get_theme_stylebox("panel") as StyleBoxFlat
		var style: StyleBoxFlat = current if _victory_wave != null else _styles[style_index]
		if current != style:
			tile.add_theme_stylebox_override("panel", style)
		elif glyph.size.x == _letter_block_width:
			continue
		var border_width: float = style.get_border_width(SIDE_RIGHT)
		var letter_edge: Vector2 = tile.size - Vector2.ONE * border_width - CELL_LETTER_INSET
		var letter_size := Vector2(_letter_block_width, letter_edge.y)
		glyph.position.x = letter_edge.x - _letter_block_width
		if glyph.size != letter_size:
			glyph.size = letter_size
			glyph.pivot_offset = letter_size * 0.5

func _on_grid_input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		_grid_pointer_button(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		_drag_grid(event.index, event.position)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_grid_pointer_button(SWIPE_MOUSE_POINTER, event.position, event.pressed, event.canceled)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var step: float = -PITCH if event.button_index == MOUSE_BUTTON_WHEEL_UP else PITCH
			var axis := Vector2.RIGHT if event.shift_pressed else Vector2.DOWN
			_set_grid_scroll(_grid_scroll + axis * step * event.factor)
	elif event is InputEventMouseMotion:
		_drag_grid(SWIPE_MOUSE_POINTER, event.position)

func _reset_grid_gesture() -> void:
	_grid_pointer = SWIPE_NO_POINTER
	_second_pointer = SWIPE_NO_POINTER
	_grid_dragged = false

func _grid_pointer_button(pointer: int, point: Vector2, pressed: bool, canceled: bool) -> void:
	if pressed:
		if _grid_pointer == SWIPE_NO_POINTER:
			_grid_pointer = pointer
			_grid_point = point
			_grid_drag_start = point
			_grid_dragged = false
		elif pointer >= 0 and _grid_pointer >= 0 and pointer != _grid_pointer and _second_pointer == SWIPE_NO_POINTER:
			_second_pointer = pointer
			_second_point = point
			_pinch_anchor = ((_grid_point + point) * 0.5 - _grid.position) / _grid.scale
			_pinch_span = maxf(_grid_point.distance_to(point), 1.0) / _grid.scale.x
			_grid_dragged = true
		return
	if pointer != _grid_pointer and pointer != _second_pointer:
		return
	if _second_pointer != SWIPE_NO_POINTER:
		# Continue panning with the remaining finger, never turn a pinch into a tap.
		if pointer == _grid_pointer:
			_grid_pointer = _second_pointer
			_grid_point = _second_point
		_second_pointer = SWIPE_NO_POINTER
		return
	_grid_pointer = SWIPE_NO_POINTER
	if canceled or _grid_dragged or point.distance_to(_grid_drag_start) >= GRID_DRAG_THRESHOLD:
		return
	if !_input_enabled or !Rect2(Vector2.ZERO, _grid_clip.size).has_point(point):
		return
	var grid_point: Vector2 = (point - _grid.position) / _grid.scale
	for index: int in range(_tiles.size()):
		var tile: Panel = _tiles[index]
		if Rect2(tile.position, tile.size).has_point(grid_point):
			select_cell(index)
			return

func _drag_grid(pointer: int, point: Vector2) -> void:
	if pointer != _grid_pointer and pointer != _second_pointer:
		return
	if _second_pointer != SWIPE_NO_POINTER:
		if pointer == _grid_pointer:
			_grid_point = point
		else:
			_second_point = point
		var center := (_grid_point + _second_point) * 0.5
		var distance := _grid_point.distance_to(_second_point)
		# Use the initial span so alternating finger events cannot accumulate drift at a limit.
		_manual_scale = clampf(distance / _pinch_span, GRID_MIN_SCALE, GRID_MAX_SCALE)
		_set_grid_scale(_manual_scale)
		_set_grid_scroll(_grid_origin + _pinch_anchor * _grid.scale - center)
		return
	var delta := point - _grid_point
	if !_grid_dragged and delta.length() < GRID_DRAG_THRESHOLD:
		return
	_grid_dragged = true
	_grid_point = point
	_set_grid_scroll(_grid_scroll - delta)

func _sync_grid_input() -> void:
	var enabled: bool = _input_enabled or _show_solution
	_grid_clip.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	if !enabled:
		_reset_grid_gesture()

func _grid_window() -> Vector2:
	return _play_area_size - GRID_PADDING * 2.0

func _set_grid_scale(value: float) -> void:
	_grid.scale = Vector2.ONE * value
	var extent := _board_size * value
	_grid_scroll_limit = (extent - _grid_window()).max(Vector2.ZERO)
	_grid_origin = ((_play_area_size - extent) * 0.5).max(GRID_PADDING)

func _set_grid_scroll(value: Vector2) -> void:
	_grid_scroll = value.clamp(Vector2.ZERO, _grid_scroll_limit)
	_grid.position = _grid_origin - _grid_scroll - Vector2(0, _grid_clip.position.y)
	_update_edge_fade()

func set_tutorial_paper_dim(amount: float) -> void:
	_edge_material.set_shader_parameter("paper_dim", amount)

func _update_edge_fade() -> void:
	# The intro extends beyond the playable grid without changing its scroll limits.
	var bounds: Rect2 = _preview.bounds if _preview != null else Rect2(Vector2.ZERO, _board_size)
	var top := _grid.position.y + bounds.position.y * _grid.scale.y
	var bottom := top + bounds.size.y * _grid.scale.y
	var fade := Vector2(-top, bottom - _grid_clip.size.y).clampf(0.0, GRID_EDGE_FADE) * _grid_pixel_scale
	_edge_overlay.visible = fade != Vector2.ZERO
	_edge_material.set_shader_parameter("fade_pixels", fade)

func show_selected_cell() -> void:
	if selected_cell < 0 or _grid_scroll_limit == Vector2.ZERO:
		return
	var tile: Panel = _tiles[selected_cell]
	var start := tile.position * _grid.scale
	var end := start + tile.size * _grid.scale
	_set_grid_scroll(_grid_scroll.max(end - _grid_window()).min(start))

func comment_area_top() -> float:
	return _comment_swipe_area.get_global_rect().position.y

func comment_hint_position() -> Vector2:
	return Vector2(
		STAGE.BASE_SIZE.x - COMMENT_HINT_RIGHT_MARGIN - _comment_hint_size.x,
		_paper_bottom - COMMENT_BOTTOM_PADDING + COMMENT_LOWER_OFFSET - (COMMENT_HEIGHT + _comment_hint_size.y) * 0.5
	)

func set_gameplay_visible(show_gameplay: bool, show_comment: bool = true) -> void:
	_field.visible = show_gameplay
	set_comment_visible(show_gameplay and show_comment)

func set_comment_visible(show_gameplay: bool) -> void:
	_comment_fade.visible = show_gameplay
	_comment_backdrop.visible = show_gameplay and _comment_hint_size.x > 0.0

func keyboard_slide_distance() -> float:
	return get_viewport_rect().size.y - (_paper_rest_height - 64.0) * _paper.scale.y

func set_keyboard_offset(offset: float) -> void:
	# Move the torn edge with the keys without relaying out the grid or comment.
	var fit := _paper.scale.y
	_paper.size.y = _paper_rest_height + offset / fit
	_edge_paper.size = _paper.size
	_paper_material.set_shader_parameter("paper_pixel_size", _paper.size * fit)
	if _pattern_material != null:
		_pattern_material.set_shader_parameter("tear_fade_y", Vector2(_paper.size.y - 62.0, _paper.size.y - 14.0) * fit)

func paper_bottom_y() -> float:
	return _paper.get_global_rect().end.y

func append_comment_entrance(tween: Tween) -> void:
	if _comment_tween != null:
		_comment_tween.kill()
		_comment_tween = null
	_set_comment_text(_target_comment)
	set_comment_visible(true)
	_comment_fade.opacity = 0.0
	_comment_backdrop.modulate.a = 0.0
	tween.tween_property(_comment_fade, "opacity", 1.0, _comment_fade_duration).set_trans(Tween.TRANS_SINE)
	tween.tween_property(_comment_backdrop, "modulate:a", 1.0, _comment_fade_duration).set_trans(Tween.TRANS_SINE)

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
	_comment_backdrop.position = Vector2(0.0, _paper.size.y - COMMENT_BACKDROP_HEIGHT) * fit
	_comment_backdrop.size = Vector2(_paper.size.x, COMMENT_BACKDROP_HEIGHT) * fit
	var swipe_top: float = (top + field_rect.size.y) * fit
	_comment_swipe_area.position = Vector2(_comment_label.position.x, swipe_top)
	_comment_swipe_area.size = Vector2(_comment_label.size.x, _paper.size.y * fit - swipe_top)
	_fit_comment(fit)
	_paper_rest_height = _paper.size.y
	set_keyboard_offset(keyboard_slide_distance() if _tutorial_waiting_for_cell else 0.0)
	if _pattern_material != null:
		_pattern_clip.size = viewport_size
	if _board_size.x <= 0.0:
		return
	_play_area_size = Vector2(_paper.size.x, field_rect.size.y)
	_grid_clip.position.x = -_field.position.x / fit
	_layout_grid_clip()
	_edge_paper.scale = _paper.scale
	if _edge_pattern != null:
		_edge_pattern.size = viewport_size
	var available := _grid_window() / _board_size
	var initial_scale := clampf(minf(available.x, available.y), MIN_TILE_SIZE / TILE_SIZE, 1.0)
	_normal_scale = _manual_scale if _manual_scale > 0.0 else initial_scale
	var scale_factor := lerpf(1.0, PREVIEW.START_SCALE, _preview_fade.opacity) if _preview != null else 1.0
	_set_grid_scale(_normal_scale * scale_factor)
	_reset_grid_gesture()
	_set_grid_scroll(_grid_scroll)
	show_selected_cell()
	_sync_grid_input()

func _layout_grid_clip() -> void:
	# Use the empty space below the title and above the dialogue without moving the pair.
	_grid_clip.position.y = -_preview.EXTRA_TOP if _preview != null else 0.0
	_grid_clip.size = _play_area_size
	if _preview != null:
		_grid_clip.size.y += _preview.EXTRA_TOP + _preview.EXTRA_BOTTOM
	_edge_overlay.global_transform = get_global_transform()
	# The shader uses framebuffer pixels, including the window's canvas stretch.
	var grid_to_pixels := get_viewport().get_stretch_transform() * _grid_clip.get_global_transform_with_canvas()
	var edge_rect: Rect2 = grid_to_pixels * Rect2(Vector2.ZERO, _grid_clip.size)
	_grid_pixel_scale = grid_to_pixels.get_scale().y
	_edge_material.set_shader_parameter("edges", Vector2(edge_rect.position.y, edge_rect.end.y))

func _shadow_offset() -> Vector2:
	return ICON_EXTRUSION.shadow_offset(Vector2.ONE * TILE_SIZE, ICON_EXTRUSION.ACTION_SHADOW_OFFSET_SCALE)

func _draw_cell_shadow(layer: Node2D, shadow_style: StyleBoxFlat) -> void:
	var offset := _shadow_offset()
	for fraction: float in CELL_SHADOW_LAYERS:
		layer.draw_style_box(shadow_style, Rect2(offset * fraction, Vector2.ONE * TILE_SIZE))

func _tile_style(fill: Color, border: Color, border_width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(STAGE.CROSSWORD_CELL_CORNER_RADIUS)
	return style

func _add_separator(tile: Panel, symbol: String, font: Font) -> void:
	var label := _label(tile, "Separator", symbol, Rect2(Vector2.ZERO, tile.size), CELL_LETTER_FONT_SIZE, font)
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	var server := TextServerManager.get_primary_interface()
	var font_rid: RID = font.get_rids()[0]
	var glyph_index := server.font_get_glyph_index(font_rid, CELL_LETTER_FONT_SIZE, symbol.unicode_at(0), 0)
	var contours := server.font_get_glyph_contours(font_rid, CELL_LETTER_FONT_SIZE, glyph_index)
	var points: PackedVector3Array = contours.get("points", PackedVector3Array())
	if points.is_empty():
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP if symbol == "'" else VERTICAL_ALIGNMENT_CENTER
		return
	var ink_top: float = points[0].y
	var ink_bottom: float = ink_top
	for point: Vector3 in points:
		ink_top = minf(ink_top, point.y)
		ink_bottom = maxf(ink_bottom, point.y)
	# Position the visible mark instead of centering the font's line box.
	var center_y: float = tile.size.y * (0.25 if symbol == "'" else 0.5)
	var ink_center_y: float = font.get_ascent(CELL_LETTER_FONT_SIZE) + (ink_top + ink_bottom) * 0.5
	label.position.y = center_y - ink_center_y

func _label(tile: Panel, node_name: String, value: String, rect: Rect2, font_size: int, font: Font) -> Label:
	var label := Label.new()
	label.name = node_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = rect.position
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", PALETTE.TEXT_DARK)
	# Size the empty label before measuring text with the final font.
	label.text = value
	tile.add_child(label)
	return label
