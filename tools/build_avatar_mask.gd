extends SceneTree
## Bake a reusable coverage mask. No avatar colors are stored here.
func _init() -> void:
	var atlas := Image.new()
	var error := atlas.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/profile/cats.png"))
	if error != OK:
		quit(error)
		return
	var coverage := Image.create_empty(atlas.get_width(), atlas.get_height(), false, Image.FORMAT_L8)
	coverage.fill(Color.BLACK)
	for id in range(5):
		var region := Rect2i(id % 3 * 512 + 4, 0 if id < 3 else 510, 504, 504)
		coverage.blit_rect(_silhouette(atlas.get_region(region)), Rect2i(Vector2i.ZERO, region.size), region.position)
	coverage.generate_mipmaps()
	var result := ResourceSaver.save(coverage, "res://assets/profile/cats_mask.res", ResourceSaver.FLAG_COMPRESS)
	quit(result)

func _silhouette(tile: Image) -> Image:
	var side := tile.get_width()
	var mask := Image.create_empty(side, side, false, Image.FORMAT_L8)
	mask.fill(Color.WHITE)
	# The torso meets the bottom edge. Flood from above, never across tiles.
	var pending: Array[Vector2i] = [Vector2i.ZERO]
	mask.set_pixelv(Vector2i.ZERO, Color.BLACK)
	var bounds := Rect2i(0, 0, side, side)
	while !pending.is_empty():
		var point: Vector2i = pending.pop_back()
		for direction: Vector2i in [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]:
			var neighbor := point + direction
			if !bounds.has_point(neighbor) or mask.get_pixelv(neighbor).r == 0:
				continue
			var pixel := tile.get_pixelv(neighbor)
			if mini(pixel.r8, mini(pixel.g8, pixel.b8)) >= 220:
				mask.set_pixelv(neighbor, Color.BLACK)
				pending.append(neighbor)
	return mask
