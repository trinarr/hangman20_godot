extends Node

# Run through run_content_tests.py --suite tabbed_page_transition_render --gpu.
class TestUI extends "res://scripts/main_portrait.gd":
	func _ready() -> void:
		_build_root()
		_clear()
	func _portrait_ads_enabled() -> bool:
		return false

class NoCopyTransition extends "res://scripts/ui/tabbed_page_transition.gd":
	func _copy_home_frame() -> Texture2D:
		return null

var failures := 0
var checks := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if !value:
		failures += 1
		push_error(message)

func _ready() -> void:
	run.call_deferred()

func _process(_delta: float) -> void:
	if OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)

func rendered_frame() -> Image:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()

func check_blend(background: Image, foreground: Image, blended: Image, opacity: float, message: String) -> void:
	var worst_error := 0.0
	for y: int in range(3, blended.get_height(), 11):
		for x: int in range(3, blended.get_width(), 11):
			var expected := background.get_pixel(x, y).lerp(foreground.get_pixel(x, y), opacity)
			var actual := blended.get_pixel(x, y)
			worst_error = maxf(worst_error, maxf(absf(expected.r - actual.r), maxf(absf(expected.g - actual.g), absf(expected.b - actual.b))))
	check(worst_error < 0.025, message + "; error=" + str(worst_error))

func check_copy_failure() -> void:
	var root := Control.new()
	add_child(root)
	var home := Control.new()
	var destination := Control.new()
	root.add_child(home)
	root.add_child(destination)
	var opening := NoCopyTransition.new()
	add_child(opening)
	opening.start(home, opening.prepare_destination.bind(destination), true)
	opening._tween.pause()
	opening._tween.custom_step(opening.OPEN_SECONDS * 0.5)
	await rendered_frame()
	check(opening._home_frame == null and home.is_visible_in_tree() and !home.can_process()
		and is_equal_approx(opening._page_surface.modulate.a, 0.5), "Failed GPU copy keeps paused Home visible during fade")
	opening._tween.custom_step(opening.OPEN_SECONDS)
	await rendered_frame()
	check(!is_instance_valid(home) and !is_instance_valid(opening) and destination.get_parent() == root,
		"Failed GPU copy still hands off the live page and releases Home")
	root.queue_free()

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("This pixel regression requires a real rendering display")
		get_tree().quit(1)
		return
	var preview_size := OS.get_environment("HANGMAN_PROFILE_PREVIEW_SIZE").split("x")
	get_window().min_size = Vector2i(320, 480)
	if preview_size.size() == 2:
		get_window().size = Vector2i(int(preview_size[0]), int(preview_size[1]))
	var language := OS.get_environment("HANGMAN_PROFILE_PREVIEW_LANGUAGE")
	if !language.is_empty():
		Database.interface_language = language
		TranslationServer.set_locale(language)
	GameState.ensure_initial_player_profile()
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	await check_copy_failure()
	var gpu_copy: bool = RenderingServer.get_rendering_device() != null \
		and ProjectSettings.get_setting("rendering/driver/threads/thread_model", 1) != 2
	var main := TestUI.new()
	add_child(main)
	for page: String in ["profile", "settings", "leaderboard"]:
		main.show_menu()
		await rendered_frame()
		if page == "leaderboard":
			main._open_tabbed_page(Callable(main, "_show_leaderboard_screen"))
		elif page == "settings":
			main._open_profile_tab("settings")
		else:
			main.show_profile()
		var opening: CanvasLayer = main._home_transition
		var surface: SubViewportContainer = opening.get("_page_surface")
		var destination: Control = main.content
		var destination_parent: Control = opening.get("_destination_parent")
		var old_home: Control = opening.get("_outgoing_page")
		var home_frame: TextureRect = opening.get("_home_frame")
		if gpu_copy:
			check(is_instance_valid(home_frame) and !old_home.visible and home_frame.texture is Texture2DRD,
				page + ": GPU snapshot replaces the paused Home during opening")
		else:
			check(home_frame == null and old_home.visible, page + ": live Home remains visible without GPU copy support")
		var open_tween: Tween = opening.get("_tween")
		open_tween.pause()
		await rendered_frame()
		var output_size := Vector2(get_viewport().get_texture().get_image().get_size())
		check(surface.page_viewport.get_texture().get_size() == output_size,
			page + ": page texture matches physical output resolution")
		var logical_bounds := get_viewport().get_visible_rect()
		check(surface.get_global_rect().size.is_equal_approx(logical_bounds.size),
			page + ": physical texture preserves logical page bounds")
		# The temporary texture only exists during opening. Check its resize
		# contract before _finish hands the live controls to the root viewport.
		var previous_size := get_window().size
		get_window().size = Vector2i(Vector2(previous_size) * Vector2(0.8, 0.9))
		for _frame in range(4):
			await rendered_frame()
		check(!is_instance_valid(home_frame) and old_home.visible,
			page + ": resize restores live Home without retaining a stale frame")
		check(surface.page_viewport.get_texture().get_size() == Vector2(get_window().size),
			page + ": temporary page texture follows a live window resize")
		get_window().size = previous_size
		for _frame in range(4):
			await rendered_frame()
		for active_tween: Tween in get_tree().get_processed_tweens():
			active_tween.pause()
		var behind: Image = await rendered_frame()
		surface.modulate.a = 1.0
		var opaque_page: Image = await rendered_frame()
		open_tween.custom_step(opening.OPEN_SECONDS * 0.5)
		check(is_equal_approx(surface.modulate.a, 0.5), page + ": opening midpoint has half opacity")
		var opening_midpoint: Image = await rendered_frame()
		check_blend(behind, opaque_page, opening_midpoint, surface.modulate.a, page + ": complete page fades in uniformly")
		open_tween.custom_step(opening.OPEN_SECONDS)
		await rendered_frame()
		check(!is_instance_valid(opening), page + ": opening overlay is released")
		check(!is_instance_valid(surface) and !is_instance_valid(old_home), page + ": temporary surface and old Home are released")
		check(is_instance_valid(destination) and destination.get_parent() == destination_parent and destination.get_viewport() == get_viewport(),
			page + ": live page survives handoff to the native viewport")
		var native_page: Image = await rendered_frame()
		check_blend(opaque_page, opaque_page, native_page, 1.0, page + ": handoff preserves the fully rendered page")
		if page == "profile":
			var profile: Control = main._portrait_profile
			check(get_viewport().size_changed.is_connected(profile._layout), "Profile layout is subscribed to its native viewport after handoff")
			var previous_profile_height: float = profile.player_profile.size.y
			# A desktop may clamp the initial window height. Cross the 480:800
			# aspect threshold so the logical stage actually grows in height.
			get_window().size = Vector2i(mini(int(previous_size.x * 0.8), int(previous_size.y * 0.45)), int(previous_size.y * 0.9))
			for _frame in range(4):
				await rendered_frame()
			var resized_native: Image = await rendered_frame()
			check(resized_native.get_size() == get_window().size,
				"Native page renders at physical window resolution after resize; image=%s window=%s" % [resized_native.get_size(), get_window().size])
			check(profile.player_profile.size.y > previous_profile_height, "Live profile relayout follows the new aspect ratio after handoff")
			get_window().size = previous_size
			for _frame in range(4):
				await rendered_frame()
			# Exercise actual root-viewport pointer routing after the surface is gone.
			var button: Button = main._portrait_profile.get("_buttons")["settings"]
			var point: Vector2 = get_viewport().get_stretch_transform() * (button.get_global_transform_with_canvas() * (button.size * 0.5))
			var motion := InputEventMouseMotion.new()
			motion.position = point
			get_viewport().push_input(motion)
			for pressed: bool in [true, false]:
				var click := InputEventMouseButton.new()
				click.position = point
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = pressed
				get_viewport().push_input(click)
				await rendered_frame()
			check(main._portrait_profile.get("selected_tab") == "settings", "Pointer input reaches the live page after opening")
		if page == "leaderboard":
			check(main._portrait_leaderboard.get("_live"), "Live leaderboard survives opening")
			check(get_viewport().size_changed.is_connected(main._portrait_leaderboard._layout), "Leaderboard layout is subscribed to the native viewport after handoff")
		var before: Image = await rendered_frame()
		var old_page: Control = main.content
		var memory_before := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
		if page == "leaderboard":
			main._close_leaderboard_screen()
		else:
			main._close_profile_screen()
		var transition: CanvasLayer = main._home_transition
		if page == "leaderboard":
			main._close_leaderboard_screen()
		else:
			main._close_profile_screen()
		check(main._home_transition == transition, page + ": repeated close retains one transition")
		check(is_instance_valid(transition), page + ": frame capture creates a transition")
		if !is_instance_valid(transition):
			continue
		var snapshot: TextureRect = transition.get_node("ClosingPageSnapshot")
		var frame_ref: WeakRef = weakref(snapshot.texture)
		var frame_rid := RID()
		if gpu_copy:
			check(snapshot.texture is Texture2DRD, page + ": snapshot remains on the GPU")
			if snapshot.texture is Texture2DRD:
				frame_rid = (snapshot.texture as Texture2DRD).texture_rd_rid
		var captured: Image = snapshot.texture.get_image()
		# The native window exposes RGB8, its rendering-device texture RGBA8.
		captured.convert(before.get_format())
		check(captured.get_data() == before.get_data(), page + ": capture includes the entire last rendered frame")
		var tween: Tween = transition.get("_tween")
		tween.pause()
		tween.custom_step(transition.CLOSE_SECONDS * 0.5)
		var opacity: float = snapshot.modulate.a
		check(is_equal_approx(opacity, 0.5), page + ": midpoint has uniform half opacity")
		# Let deferred Home layout settle, then freeze decorative motion so the
		# reference frame and blended frame have the exact same underlying pixels.
		await rendered_frame()
		for active_tween: Tween in get_tree().get_processed_tweens():
			active_tween.pause()
		var memory_during := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
		snapshot.hide()
		var home: Image = await rendered_frame()
		snapshot.show()
		var blended: Image = await rendered_frame()
		check_blend(home, captured, blended, opacity, page + ": complete page fades out uniformly")
		var prior_size := get_window().size
		get_window().size = prior_size - Vector2i(16, 32)
		await rendered_frame()
		check(snapshot.size == get_viewport().get_visible_rect().size and transition._blocker.size == snapshot.size, page + ": resize keeps snapshot and input blocker aligned")
		get_window().size = prior_size
		await rendered_frame()
		tween.custom_step(transition.CLOSE_SECONDS)
		await rendered_frame()
		check(!is_instance_valid(old_page) and frame_ref.get_ref() == null, page + ": outgoing page and texture released")
		# A dead wrapper alone does not prove the device allocation was released.
		# Allow in-flight frames to retire before sampling the global counter.
		for _frame in range(6):
			await RenderingServer.frame_post_draw
		if frame_rid.is_valid():
			check(!RenderingServer.get_rendering_device().texture_is_valid(frame_rid), page + ": snapshot RID released")
		print("PAGE_MEMORY ",page," ",before.get_size()," before/during/after ",memory_before," ",memory_during," ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))
		check(!is_instance_valid(transition), page + ": overlay is released after fading")
		check(!main._tabbed_closing, page + ": input gate is released after closing")
	main.queue_free()
	await get_tree().process_frame
	print("TABBED_PAGE_TRANSITION_RENDER ", JSON.stringify({"checks": checks, "failures": [] if failures == 0 else ["%d failed checks" % failures]}))
	get_tree().quit(1 if failures > 0 else 0)
