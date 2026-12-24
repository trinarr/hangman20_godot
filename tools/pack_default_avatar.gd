extends SceneTree
## Pack the calm half of the tutorial sheet at the same resolution as the other portraits.
func _initialize() -> void:
	var sheet := load("res://assets/tutorial_cat.png") as Texture2D
	var side := sheet.get_height()
	if sheet.get_width() != side * 2:
		push_error("Check tutorial pose layout")
		quit(1)
		return
	var image := sheet.get_image().get_region(Rect2i(0, 0, side, side))
	image.resize(504, 504, Image.INTERPOLATE_LANCZOS)
	image.generate_mipmaps()
	var packed := PortableCompressedTexture2D.new()
	packed.keep_compressed_buffer = true
	packed.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
	quit(ResourceSaver.save(packed, "res://assets/profile/default_avatar.res"))
