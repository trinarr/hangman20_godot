extends RefCounted

# Empty filters preserve the original coverage of each scene.
static func languages() -> Array[String]:
	var lang := OS.get_environment("HANGMAN_TEST_LANG")
	if !lang.is_empty():
		return [lang]
	return ["ru", "en"]

static func sizes(extra := Vector2i.ZERO) -> Array[Vector2i]:
	var selected := OS.get_environment("HANGMAN_TEST_SIZE")
	if !selected.is_empty():
		var dimensions := selected.split("x")
		return [Vector2i(int(dimensions[0]), int(dimensions[1]))]
	var result: Array[Vector2i] = [Vector2i(960, 1600), Vector2i(690, 1536)]
	if extra != Vector2i.ZERO and OS.get_environment("HANGMAN_TEST_MODE") != "standard":
		result.append(extra)
	return result

static func is_first(lang: String, dimensions: Vector2i) -> bool:
	return lang == languages()[0] and dimensions == sizes()[0]
