extends TextureRect
## Owned by the bottom modal. Its children and any stacked layers stay live.
const COVER = preload("res://scripts/ui/screen_cover_transition.gd")

var _screen: Control
var _patterns: Array[Tween] = []
var _confetti: Node
var _hearts: int
var _timer_label: Control

static func attach(screen: Control, root: Control) -> void:
	if DisplayServer.get_name() == "headless" or !screen.is_visible_in_tree():
		return
	var viewport := screen.get_viewport()
	var frame := COVER.copy_gpu_frame(viewport.get_texture())
	if frame == null:
		return
	var snapshot := new()
	snapshot.name = "PopupBackdropSnapshot"
	snapshot.texture = frame
	snapshot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	snapshot.stretch_mode = TextureRect.STRETCH_SCALE
	snapshot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(snapshot)
	root.move_child(snapshot, 0)
	snapshot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	snapshot._freeze(screen)

func _freeze(screen: Control) -> void:
	_screen = screen
	# Keep the logical visibility used by clocks, ad callbacks and HUD bindings.
	RenderingServer.canvas_item_set_visible(screen.get_canvas_item(), false)
	for motion in screen.find_children("PatternMotion", "Control", true, false):
		if motion.has_meta("pattern_move_tween"):
			var tween: Tween = motion.get_meta("pattern_move_tween")
			if tween != null and tween.is_running():
				tween.pause()
				_patterns.append(tween)
	var confetti := screen.find_child("LevelRewardConfetti", true, false)
	if confetti != null and confetti.is_processing():
		_confetti = confetti
		_confetti.set_process(false)
	screen.tree_exiting.connect(release)
	screen.visibility_changed.connect(release)
	visibility_changed.connect(release)
	get_viewport().size_changed.connect(release)
	GameState.soft_currency_changed.connect(release.unbind(1))
	GameState.stars_changed.connect(release.unbind(1))
	_hearts = GameState.hearts
	_timer_label = screen.find_child("TicketRecoveryTimer", true, false) as Control
	GameState.hearts_changed.connect(_on_hearts_changed)
	GameState.ads_became_available.connect(release)
	GameState.ad_personalization_choice_changed.connect(release)
	GameState.tournament_changed.connect(release)

func _on_hearts_changed(count: int, _seconds: int) -> void:
	# A timer inside the popup stays live without invalidating the page each second.
	if count != _hearts or (is_instance_valid(_timer_label) and _timer_label.is_visible_in_tree()):
		release()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and is_inside_tree():
		release()

func release() -> void:
	if texture == null:
		return
	_restore()
	hide()
	queue_free()

func _restore() -> void:
	texture = null
	if is_instance_valid(_screen):
		RenderingServer.canvas_item_set_visible(_screen.get_canvas_item(), _screen.visible)
	_screen = null
	for tween in _patterns:
		if tween.is_valid():
			tween.play()
	_patterns.clear()
	if is_instance_valid(_confetti):
		_confetti.set_process(true)
	_confetti = null

func _exit_tree() -> void:
	_restore()
