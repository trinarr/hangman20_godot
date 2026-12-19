extends RefCounted

static func _build_portrait_result_word_marker_layer(
	layer_name: String,
	layer_size: Vector2,
	stroke_specs: Array,
	stroke_width: float
) -> CanvasGroup:
	var layer := CanvasGroup.new()
	layer.name = layer_name
	layer.self_modulate = Color(1.0, 1.0, 1.0, 0.0)
	var marker_width: float = maxf(layer_size.x, 10.0)
	var marker_height: float = maxf(layer_size.y, 10.0)
	for index in range(stroke_specs.size()):
		var spec: Dictionary = stroke_specs[index]
		var jitter: Array = spec.get("jitter", [])
		var start_x: float = float(spec.get("left", 0.0))
		var end_x: float = marker_width + float(spec.get("right", 0.0))
		var y_start: float = marker_height * float(spec.get("y_start", 0.5))
		var y_end: float = marker_height * float(spec.get("y_end", 0.5))
		var points := PackedVector2Array()
		for point_index in range(jitter.size()):
			var t: float = float(point_index) / maxf(float(jitter.size() - 1), 1.0)
			var y_base: float = lerpf(y_start, y_end, t)
			var y_offset: float = float(jitter[point_index]) * marker_height
			points.append(Vector2(lerpf(start_x, end_x, t), y_base + y_offset))
		var stroke := Line2D.new()
		stroke.name = "%sStroke%d" % [layer_name, index]
		stroke.points = points
		stroke.width = stroke_width
		stroke.begin_cap_mode = Line2D.LINE_CAP_ROUND
		stroke.end_cap_mode = Line2D.LINE_CAP_ROUND
		stroke.joint_mode = Line2D.LINE_JOINT_ROUND
		stroke.default_color = Color.WHITE
		stroke.antialiased = true
		layer.add_child(stroke)
	return layer

static func _stage_portrait_result_word_marker(marker_size: Vector2, solid_center: bool = false) -> Node2D:
	# Compose a broad base highlight plus a tighter darker pass on top.
	# Each pass is rendered into its own CanvasGroup so opacity is applied once per
	# layer instead of accumulating at stroke crossings.
	var marker := Node2D.new()
	marker.name = "ResultWordMarker"
	var marker_width: float = maxf(marker_size.x, 10.0)
	var marker_height: float = maxf(marker_size.y, 10.0)
	var base_stroke_specs := [
		{
			"y_start": 0.18,
			"y_end": 0.24,
			"left": -10.0,
			"right": 16.0,
			"jitter": [0.04, -0.03, 0.03, -0.02, 0.04, -0.03, 0.02, -0.02, 0.03],
		},
		{
			"y_start": 0.33,
			"y_end": 0.27,
			"left": -20.0,
			"right": 14.0,
			"jitter": [-0.02, 0.03, -0.03, 0.02, -0.01, 0.03, -0.02, 0.02, -0.02],
		},
		{
			"y_start": 0.45,
			"y_end": 0.56,
			"left": -34.0,
			"right": 30.0,
			"jitter": [0.03, -0.03, 0.04, -0.02, 0.03, -0.02, 0.03, -0.03, 0.02],
		},
		{
			"y_start": 0.66,
			"y_end": 0.58,
			"left": -24.0,
			"right": 18.0,
			"jitter": [-0.03, 0.02, -0.02, 0.03, -0.02, 0.02, -0.01, 0.02, -0.02],
		},
		{
			"y_start": 0.80,
			"y_end": 0.86,
			"left": -8.0,
			"right": 10.0,
			"jitter": [0.03, -0.02, 0.02, -0.03, 0.03, -0.03, 0.02, -0.02, 0.01],
		},
	]
	var base_layer := _build_portrait_result_word_marker_layer(
		"BaseLayer",
		Vector2(marker_width, marker_height),
		base_stroke_specs,
		maxf(marker_height * 0.24, 13.0)
	)
	marker.add_child(base_layer)
	var detail_margin_x: float = 8.0
	var detail_margin_y: float = 4.0
	var detail_size := Vector2(
		maxf(marker_width - detail_margin_x * 2.0, 10.0),
		maxf(marker_height - detail_margin_y * 2.0, 10.0)
	)
	var detail_stroke_specs := [
		{
			"y_start": 0.22,
			"y_end": 0.29,
			"left": -6.0,
			"right": 10.0,
			"jitter": [0.03, -0.02, 0.02, -0.02, 0.03, -0.02, 0.02],
		},
		{
			"y_start": 0.46,
			"y_end": 0.40,
			"left": -12.0,
			"right": 12.0,
			"jitter": [-0.02, 0.02, -0.03, 0.02, -0.01, 0.02, -0.02],
		},
		{
			"y_start": 0.66,
			"y_end": 0.74,
			"left": -8.0,
			"right": 8.0,
			"jitter": [0.02, -0.02, 0.03, -0.02, 0.02, -0.01, 0.01],
		},
	]
	var detail_layer := _build_portrait_result_word_marker_layer(
		"DetailLayer",
		detail_size,
		detail_stroke_specs,
		maxf(detail_size.y * 0.20, 10.0)
	)
	detail_layer.scale = Vector2(1.1, 1.1)
	detail_layer.position = Vector2(detail_margin_x, detail_margin_y) - detail_size * 0.05
	marker.add_child(detail_layer)
	if solid_center:
		_fill_between_strokes(base_layer)
		_fill_between_strokes(detail_layer)
	return marker

static func _fill_between_strokes(layer: CanvasGroup) -> void:
	# Join the outer stroke centerlines inside the same opacity group.
	# The original rounded tips and uneven outer contours stay visible.
	var top := layer.get_child(0) as Line2D
	var bottom := layer.get_child(-1) as Line2D
	var outline := top.points
	var lower := bottom.points
	lower.reverse()
	outline.append_array(lower)
	var fill := Polygon2D.new()
	fill.polygon = outline
	layer.add_child(fill)
