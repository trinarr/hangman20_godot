extends "res://scripts/core/threaded_resource_queue.gd"
## A short-lived reservation for the next screen. Once consumed, only the
## controls displaying the texture keep it alive.
var _reserved: Dictionary = {}

func prepare(paths: Array) -> void:
	for path: String in paths:
		if _reserved.has(path):
			continue
		var cached := ResourceLoader.get_cached_ref(path) as Texture2D
		_reserved[path] = cached
		if cached == null and request(path, "Texture2D", _loaded.bind(self)) != OK:
			_reserved.erase(path)

# The callback keeps the queue (never the screen) alive until take() drains it.
static func _loaded(path: String, resource: Resource, queue: RefCounted) -> void:
	if resource == null:
		queue._reserved.erase(path)
	elif queue._reserved.has(path):
		queue._reserved[path] = resource

func consume(path: String) -> Texture2D:
	# Direct restores and immediate taps must still show the full first frame.
	take(path, true)
	var texture := _reserved.get(path) as Texture2D
	_reserved.erase(path)
	return texture if texture != null else load(path) as Texture2D

func ready_count(paths: Array) -> int:
	var count := 0
	for path: String in paths:
		if _reserved.get(path) != null or (!_reserved.has(path) and ResourceLoader.has_cached(path)):
			count += 1
	return count

func release() -> void:
	_reserved.clear()
