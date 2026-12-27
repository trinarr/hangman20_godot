class_name ThemeAssetCache
extends RefCounted

# The first loading frame needs no textures. Backgrounds only use ready icons.
const COLOR_ICON_PATHS := {
	1: "res://flash_assets/theme_icons/theme_icon_sport.png",
	2: "res://flash_assets/theme_icons/theme_icon_geography.png",
	3: "res://flash_assets/theme_icons/theme_icon_nature.png",
	4: "res://flash_assets/theme_icons/theme_icon_technics.png",
	5: "res://flash_assets/theme_icons/theme_icon_people.png",
	6: "res://flash_assets/theme_icons/theme_icon_food.png",
	7: "res://flash_assets/theme_icons/theme_icon_science.png",
	8: "res://flash_assets/theme_icons/theme_icon_history.png",
	9: "res://flash_assets/theme_icons/theme_icon_general.png",
	10: "res://flash_assets/theme_icons/theme_icon_film_music.png",
}

const MONO_ICON_PATHS := {
	1: "res://flash_assets/theme_icons_mono/theme_icon_sport_white.png",
	2: "res://flash_assets/theme_icons_mono/theme_icon_geography_white.png",
	3: "res://flash_assets/theme_icons_mono/theme_icon_nature_white.png",
	4: "res://flash_assets/theme_icons_mono/theme_icon_technics_white.png",
	5: "res://flash_assets/theme_icons_mono/theme_icon_people_white.png",
	6: "res://flash_assets/theme_icons_mono/theme_icon_food_white.png",
	7: "res://flash_assets/theme_icons_mono/theme_icon_science_white.png",
	8: "res://flash_assets/theme_icons_mono/theme_icon_history_white.png",
	9: "res://flash_assets/theme_icons_mono/theme_icon_general_white.png",
	10: "res://flash_assets/theme_icons_mono/theme_icon_film_music_white.png",
}

static var _cache: Dictionary = {}
static var _requests: Dictionary = {}
static var _loads = preload("res://scripts/core/threaded_resource_queue.gd").new()

static func is_prewarm_pending() -> bool:
	return _loads.pending_count() > 0

static func background_icons() -> Array[Texture2D]:
	var icons: Array[Texture2D] = []
	for path: String in MONO_ICON_PATHS.values():
		if !_cache.has(path):
			return []
		icons.append(_cache[path])
	return icons

static func prewarm_background() -> void:
	for path: String in MONO_ICON_PATHS.values():
		_request(path)

static func prewarm() -> void:
	prewarm_background()
	for path_variant: Variant in COLOR_ICON_PATHS.values():
		_request(str(path_variant))

static func get_icon(theme_id: int, monochrome: bool = false) -> Texture2D:
	var catalog: Dictionary = MONO_ICON_PATHS if monochrome else COLOR_ICON_PATHS
	var path: String = str(catalog.get(theme_id, ""))
	if path.is_empty():
		return null
	var cached: Variant = _cache.get(path)
	if cached is Texture2D:
		return cached as Texture2D

	var threaded_texture: Texture2D = _take_threaded_texture_if_ready(path)
	if threaded_texture != null:
		return threaded_texture

	# An immediate category tap can beat the background request. Loading only the
	# requested texture preserves correct UI while the remaining catalog continues
	# in the worker pool.
	var resource: Resource = _loads.take(path, true) if _requests.has(path) else ResourceLoader.load(path, "Texture2D")
	if resource is Texture2D:
		var texture := resource as Texture2D
		_cache[path] = texture
		return texture
	return null

static func _request(path: String) -> void:
	if path.is_empty() or _cache.has(path) or _requests.has(path):
		return
	if !ResourceLoader.exists(path):
		return
	var error: int = _loads.request(path, "Texture2D", _texture_loaded)
	if error == OK:
		_requests[path] = true

static func _take_threaded_texture_if_ready(path: String) -> Texture2D:
	return _loads.take(path) as Texture2D

static func _texture_loaded(path: String, resource: Resource) -> void:
	_requests.erase(path)
	if resource is Texture2D:
		_cache[path] = resource
