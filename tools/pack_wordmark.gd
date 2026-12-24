extends SceneTree
## Build a GPU-sized wordmark from the original lossless import. The shader
## restores the authored coordinates, including the transparent outer margins.
const SOURCE := "res://flash_assets/main_menu_logo_word_trials.png"
const OUTPUT := "res://flash_assets/wordmark_strip.res"
const REGION := Rect2i(24, 580, 1206, 196)

func _initialize() -> void:
	var source := load(SOURCE) as Texture2D
	var image := source.get_image()
	if image == null or image.get_size() != Vector2i(1254, 1254) or !REGION.grow(-2).encloses(image.get_used_rect()):
		push_error("Update the wordmark packing region and home_logo_ink.gdshaderinc")
		quit(1)
		return
	var strip := image.get_region(REGION)
	var texture := PortableCompressedTexture2D.new()
	texture.keep_compressed_buffer = true
	texture.create_from_image(strip, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
	var error := ResourceSaver.save(texture, OUTPUT)
	var packed := load(OUTPUT) as Texture2D
	if error != OK or packed == null or packed.get_image().get_data() != strip.get_data():
		push_error("Wordmark texture did not round-trip losslessly")
		quit(1)
		return
	print("Packed wordmark ", packed.get_size())
	quit()
