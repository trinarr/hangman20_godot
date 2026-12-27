extends CanvasLayer
## Own the launch splash until the initial screen can draw.
signal prepared
signal screen_revealed

var preparing: bool = true
var entrance_pending: bool = true
var splash_managed_by_loader: bool = false
var _logo: Control
var _cover: ColorRect
var _native: Object
var _screen: Control
var _warmup: Control
var campaign: RefCounted

func _ready() -> void:
	layer = 1000
	set_process(false)
	_cover = ColorRect.new()
	# Also cover exports without the optional native gate with Home's base color.
	_cover.color = preload("res://scripts/ui/ui_palette.gd").UI_BLUE
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_cover)
	if !splash_managed_by_loader and Engine.has_singleton("AndroidRuntime"):
		var runtime: Object = Engine.get_singleton("AndroidRuntime")
		var activity: Object = runtime.getActivity()
		if activity != null and activity.has_java_method("finishHomeStartup") and activity.has_java_method("isHomeStartupSplashDismissed"):
			_native = activity

func prepare_home(logo: Control, home: Control, after_entrance: Callable) -> void:
	_logo = logo
	_screen = home
	logo.set("defer_entrance", true)
	logo.entrance_finished.connect(func(): entrance_pending = false, CONNECT_ONE_SHOT)
	logo.entrance_finished.connect(after_entrance, CONNECT_ONE_SHOT)
	home.tree_exiting.connect(_cancel, CONNECT_ONE_SHOT)
	_release.call_deferred()

func prepare_screen(screen: Control, warmup: Control = null) -> void:
	_screen = screen
	if splash_managed_by_loader:
		_warmup = warmup
	screen.tree_exiting.connect(_cancel, CONNECT_ONE_SHOT)
	_release.call_deferred()

func finish_warm_up() -> void:
	if is_instance_valid(_warmup):
		_warmup.finish_warm_up()
	_warmup = null

func _release() -> void:
	if !preparing or !is_instance_valid(_screen):
		return
	# Submit the real screen, including mandatory consent, before native release.
	_cover.hide()
	if splash_managed_by_loader:
		# The loader has already submitted the campaign viewport. Let the
		# first page draw before priming the tutorial overlays.
		if is_instance_valid(_warmup):
			await RenderingServer.frame_post_draw
			if !preparing or !is_instance_valid(_screen):
				return
			if is_instance_valid(_warmup):
				_warmup.warm_up()
		_complete_preparation()
		return
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if !preparing or !is_instance_valid(_screen):
		return
	if _native != null:
		_native.finishHomeStartup()
		while preparing and !_native.isHomeStartupSplashDismissed():
			await get_tree().process_frame
	if !preparing or !is_instance_valid(_screen):
		return
	_complete_preparation()

func _complete_preparation() -> void:
	if campaign == null or campaign.level >= 0:
		Database.request_debug_database_summary()
	preparing = false
	set_process(false)
	if is_instance_valid(_logo):
		_logo.call("_start_entrance")
	prepared.emit()
	_cover.queue_free()
	if !splash_managed_by_loader:
		reveal_screen()

func reveal_screen() -> void:
	if !entrance_pending or is_instance_valid(_logo) or !is_instance_valid(_screen):
		return
	entrance_pending = false
	screen_revealed.emit()

func _cancel() -> void:
	finish_warm_up()
	preparing = false
	entrance_pending = false
	set_process(false)
	if _native != null:
		_native.finishHomeStartup()
	if is_instance_valid(_cover):
		_cover.queue_free()

func _exit_tree() -> void:
	_cancel()
