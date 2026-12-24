extends Node
const QUEUE = preload("res://scripts/core/threaded_resource_queue.gd")
const STARTUP_QUEUE = preload("res://scripts/core/startup_resource_queue.gd")
@export var quit_with_requests := false
var checks := 0
var failures := 0
var received: Array = []

class FakeLoader extends RefCounted:
	var statuses: Dictionary = {}
	var gets: Array[String] = []
	var rejected := false
	func load_threaded_request(path: String, _hint: String, _subthreads: bool) -> Error:
		if rejected:
			return ERR_CANT_OPEN
		statuses[path] = ResourceLoader.THREAD_LOAD_IN_PROGRESS
		return OK
	func load_threaded_get_status(path: String) -> int:
		return statuses.get(path, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE)
	func load_threaded_get(path: String) -> Resource:
		gets.append(path)
		var status: int = statuses[path]
		statuses.erase(path)
		return null if status == ResourceLoader.THREAD_LOAD_FAILED else GradientTexture2D.new()

func check(ok: bool, message: String) -> void:
	checks += 1
	if !ok:
		failures += 1
		push_error(message)

func completed(path: String, resource: Resource) -> void:
	received.append([path, resource])

func _ready() -> void:
	run.call_deferred()

func check_event_textures() -> void:
	var queue := preload("res://scripts/core/event_texture_queue.gd").new()
	var fake := FakeLoader.new()
	queue.loader = fake
	var path := "res://assets/tournament/start_pedestal.png"
	queue.prepare([path, path])
	queue.poll()
	check(queue.pending_count() == 1 and fake.gets.is_empty(), "Warmup shares one request without blocking")
	queue.release()
	fake.statuses[path] = ResourceLoader.THREAD_LOAD_LOADED
	queue.poll()
	check(queue._reserved.is_empty() and fake.gets.size() == 1, "Late results cannot retain art after leaving")
	queue.prepare([path])
	fake.statuses[path] = ResourceLoader.THREAD_LOAD_LOADED
	queue.poll()
	var texture := queue.consume(path)
	check(texture is GradientTexture2D and queue._reserved.is_empty(), "Only the view retains the consumed texture")
	queue.prepare([path])
	var owner := weakref(queue) as WeakRef
	queue = null
	fake.statuses[path] = ResourceLoader.THREAD_LOAD_LOADED
	await get_tree().process_frame
	await get_tree().process_frame
	check(owner.get_ref() == null and fake.gets.size() == 3, "Pending art drains after host deletion")

func check_startup_queue() -> void:
	var queue := STARTUP_QUEUE.new()
	var fake := FakeLoader.new()
	queue.loader = fake
	var callback := Callable(self, "completed")
	check(queue.start(callback) == OK, "Startup begins with cold dependencies")
	var batch := fake.statuses.keys()
	check(batch.size() > 1 and batch.size() <= queue.MAX_PENDING and !batch.has(queue.MAIN),
		"Includes are requested before the main scene")
	if batch.is_empty():
		return
	fake.statuses[batch[0]] = ResourceLoader.THREAD_LOAD_FAILED
	queue.poll()
	check(received.is_empty() and queue.start(callback) == ERR_BUSY, "A failed batch drains before retry")
	for path in fake.statuses.keys():
		fake.statuses[path] = ResourceLoader.THREAD_LOAD_LOADED
	queue.poll()
	check(received == [[queue.MAIN, null]] and queue._held.is_empty() and fake.gets.size() == batch.size(),
		"One failure releases every result and reports once")
	received.clear()
	check(queue.start(callback) == OK, "Retry after failure starts fresh")
	var pending := queue.pending_count()
	var owner: WeakRef = weakref(queue)
	queue.cancel()
	queue = null
	for path in fake.statuses.keys():
		fake.statuses[path] = ResourceLoader.THREAD_LOAD_LOADED
	await get_tree().process_frame
	await get_tree().process_frame
	check(owner.get_ref() == null and received.is_empty() and fake.statuses.is_empty()
		and fake.gets.size() == batch.size() + pending, "Cancellation drains once without retaining the owner")

func run() -> void:
	if quit_with_requests:
		ThemeAssetCache.prewarm()
		check(ThemeAssetCache._loads.pending_count() == 20, "Shutdown starts with uncollected icon tasks")
		print("RESOURCE_LOADING checks=%d failures=%d" % [checks, failures])
		get_tree().quit(1 if failures else 0)
		return
	await check_event_textures()
	await check_startup_queue()
	var queue := QUEUE.new()
	var fake := FakeLoader.new()
	queue.loader = fake
	check(queue.request("ready", "", completed) == OK, "Request is accepted")
	queue.request("ready", "", completed)
	queue.poll()
	check(fake.gets.is_empty() and queue.pending_count() == 1, "Duplicate requests share a task and polling never waits")
	fake.statuses.ready = ResourceLoader.THREAD_LOAD_LOADED
	await get_tree().process_frame
	check(fake.gets == ["ready"] and received.size() == 1 and queue.pending_count() == 0, "Frame polling retrieves unused ready results exactly once")
	check(!get_tree().process_frame.is_connected(queue.poll), "Idle queue disconnects frame polling")
	queue.request("failed", "", completed)
	fake.statuses.failed = ResourceLoader.THREAD_LOAD_FAILED
	queue.poll()
	check(fake.gets.has("failed") and received.back()[1] == null, "Failed tasks are retrieved and notified")
	queue.request("invalid", "", completed)
	fake.statuses.erase("invalid")
	queue.poll()
	check(!fake.gets.has("invalid") and queue.pending_count() == 0, "Invalid tasks release bookkeeping without an invalid get")
	fake.rejected = true
	check(queue.request("rejected", "", completed) != OK and queue.pending_count() == 0, "Rejected requests have no pending task")
	fake.rejected = false
	queue.request("shutdown", "", completed)
	queue.finish()
	check(fake.gets.has("shutdown") and queue.pending_count() == 0, "Shutdown retrieves even an unfinished task")
	check(!get_tree().root.tree_exiting.is_connected(queue.finish), "Completed queue releases shutdown subscription")
	# The synchronous icon fallback must collect its existing task as well.
	fake = FakeLoader.new()
	ThemeAssetCache._loads.loader = fake
	ThemeAssetCache.prewarm()
	check(ThemeAssetCache._requests.size() == 20, "Both icon catalogs are requested")
	var icon := ThemeAssetCache.get_icon(1)
	var path: String = ThemeAssetCache.COLOR_ICON_PATHS[1]
	check(icon != null and fake.gets == [path] and !ThemeAssetCache._requests.has(path), "Immediate icon access retrieves the unfinished request instead of abandoning it")
	for pending: String in fake.statuses.keys():
		fake.statuses[pending] = ResourceLoader.THREAD_LOAD_LOADED
	await get_tree().process_frame
	check(ThemeAssetCache._requests.is_empty() and ThemeAssetCache._cache.size() == 20, "Unused icon requests finish without any screen owner")
	ThemeAssetCache._loads.loader = ResourceLoader
	ThemeAssetCache._cache.clear()
	ThemeAssetCache.prewarm()
	await wait_for_requests()
	check(ThemeAssetCache._requests.is_empty() and ThemeAssetCache._cache.size() == 20, "Real icon prewarm completes without opening category pages")
	print("RESOURCE_LOADING checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)

func wait_for_requests() -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while !ThemeAssetCache._requests.is_empty():
		if Time.get_ticks_msec() >= deadline:
			check(false, "Background requests complete within timeout")
			return
		await get_tree().process_frame
