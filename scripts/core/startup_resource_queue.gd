extends "res://scripts/core/threaded_resource_queue.gd"
## Keep Main's non-script dependencies alive until its threaded load completes.
## Nested cold loads from GDScript leave RefCounted objects at shutdown on 4.8.
const ASSETS = preload("res://scripts/core/startup_assets.gd")
const MAIN := "res://scenes/Main.tscn"
const MAX_PENDING := 16
const ASSET_WEIGHT := 0.15

var _held: Array[Resource] = []
var _groups: Array
var _optional: Dictionary
var _group := 0
var _index := 0
var _failed := false
var _completed: Callable

func start(completed: Callable, textures: Dictionary = {}) -> Error:
	if pending_count() > 0:
		return ERR_BUSY
	_optional = textures
	_groups = ASSETS.GROUPS.duplicate()
	if !textures.is_empty():
		_groups.append(textures.keys())
	_group = 0
	_index = 0
	_failed = false
	_completed = completed
	var error := _advance()
	if error != OK:
		_reset()
	return error

func _advance() -> Error:
	while _group < _groups.size():
		var paths: Array = _groups[_group]
		while _index < paths.size() and pending_count() < MAX_PENDING and !_failed:
			var path: String = paths[_index]
			_index += 1
			var cached := ResourceLoader.get_cached_ref(path)
			if cached != null:
				_on_asset(path, cached)
				continue
			var error := request(path, "", _on_asset)
			if error != OK:
				if pending_count() == 0:
					return error
				_failed = true
		# Drain accepted requests before reporting failure or starting dependants.
		if pending_count() > 0:
			return OK
		if _failed:
			return ERR_CANT_OPEN
		_group += 1
		_index = 0
	return request(MAIN, "PackedScene", _on_main)

func _on_asset(path: String, resource: Resource) -> void:
	if resource == null:
		_failed = true
	else:
		if _optional.has(path):
			_optional[path] = resource
		_held.append(resource)

func poll() -> void:
	super.poll()
	if _completed.is_valid() and _group < _groups.size() and _advance() != OK:
		_on_main(MAIN, null)

func progress() -> float:
	if _group < _groups.size():
		return ASSET_WEIGHT * _held.size() / (ASSETS.COUNT + _optional.size())
	var values: Array = []
	loader.load_threaded_get_status(MAIN, values)
	return lerpf(ASSET_WEIGHT, 1.0, float(values[0]) if !values.is_empty() else 0.0)

func _on_main(path: String, resource: Resource) -> void:
	var callback := _completed
	_reset()
	if callback.is_valid():
		callback.call(path, resource)

func _reset() -> void:
	_optional = {}
	_completed = Callable()
	_held.clear()

func cancel() -> void:
	_reset()
	# Each outstanding callback retains only this queue until take() removes it.
	# Never wait for a worker on the UI thread when leaving the loading screen.
	for path: String in _pending:
		_pending[path] = _discard.bind(self)

static func _discard(_path: String, _resource: Resource, _owner: RefCounted) -> void:
	pass

func finish() -> void:
	cancel()
	super.finish()
