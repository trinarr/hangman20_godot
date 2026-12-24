extends Node

class TestUI extends "res://scripts/main_portrait.gd":
	func _ready() -> void:
		_build_root()
		_clear()
		GameState.hearts_changed.connect(_on_hearts_changed)

var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if !ok:
		failures += 1
		push_error(message)

func _ready() -> void:
	run.call_deferred()

func _process(_delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		RenderingServer.frame_post_draw.emit()
	elif OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
		RenderingServer.force_draw(false)

func settle() -> void:
	for _i in range(6):
		await get_tree().process_frame

func coin_button(counters: Control) -> BaseButton:
	for child: Node in counters.get_children():
		if child is BaseButton:
			return child
	return null

func capture(suffix: String) -> void:
	var directory := OS.get_environment("HANGMAN_UI_CAPTURE_DIR")
	if directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(directory)
	get_viewport().get_texture().get_image().save_png(directory.path_join(suffix + ".png"))

func check_ticket_counter(main: TestUI, suffix: String) -> void:
	var bindings := main._resource_counter_state
	var count := bindings.heart_count_label
	var timer := bindings.heart_status_label
	var limit: int = GameState.MAX_HEARTS
	check(count.text == "%d / %d" % [limit - 2, limit] and timer.visible, "Home builds the ticket ratio and countdown")
	check(is_equal_approx(timer.get_global_rect().get_center().x, count.get_global_rect().get_center().x), "Countdown is centered above the ticket ratio")
	var font: Font = main.UI_FONTS.button_font()
	var coin_label := get_tree().get_first_node_in_group(&"soft_currency_balance_label") as Label
	var star_label := get_tree().get_first_node_in_group(&"stars_balance_label") as Label
	var adjacent_value_center := (coin_label.get_global_rect().get_center().x + star_label.get_global_rect().get_center().x) * 0.5
	check(
		is_equal_approx(count.get_global_rect().get_center().x, adjacent_value_center),
		"The ticket ratio uses the same horizontal alignment as the adjacent counters"
	)
	for label: Label in [coin_label, count, star_label]:
		check(label.get_theme_font("font") == font, "The counter text uses the 680-weight MSDF profile")
		var effect := label.get_node_or_null("DisplayTextShaderEffect") as DisplayTextEffect
		check(
			effect != null and effect._outline_scale == 1.0
			and effect._shadow_offset_scale == 1.0 and effect._shadow_spread_scale == 1.0,
			"The counter text uses the full heading outline and shadow"
		)
	var timer_effect := timer.get_node_or_null("DisplayTextShaderEffect") as DisplayTextEffect
	var text_style = main.BUTTON_TEXT_STYLE_SCRIPT
	check(
		timer.get_theme_font("font") == main.UI_FONTS.keyboard_font() and timer_effect != null
		and timer_effect._outline_scale == text_style.REGULAR_DISPLAY_OUTLINE_SCALE
		and timer_effect._shadow_offset_scale == text_style.REGULAR_DISPLAY_SHADOW_OFFSET_SCALE
		and timer_effect._shadow_spread_scale == text_style.REGULAR_DISPLAY_SHADOW_SPREAD_SCALE,
		"The countdown uses the 600-weight profile with the regular outline and shadow"
	)
	check(timer.get_global_rect().end.y <= count.get_global_rect().position.y, "Countdown is above the plate")
	await capture("home_tickets_recovering_" + suffix)
	GameState.hearts = limit + 2
	GameState._on_heart_tick()
	check(count.text == "%d / %d" % [limit + 2, limit] and !timer.visible, "Reward surplus shows its actual count without a timer")
	check(bindings.heart_counter_button.disabled and !bindings.heart_add_badge_visual.visible, "No refill action above the recovery limit")
	await capture("home_tickets_surplus_" + suffix)
	GameState.lose_heart(false)
	GameState.lose_heart(false)
	check(count.text == "%d / %d" % [limit, limit] and !timer.visible, "Exactly at the limit has no countdown")
	GameState.lose_heart(false)
	check(count.text == "%d / %d" % [limit - 1, limit] and timer.visible and !timer.text.is_empty(), "Spending below the limit starts the countdown")
	check(!bindings.heart_counter_button.disabled and bindings.heart_add_badge_visual.visible, "Refill re-enables on the same HUD")

func check_counter_text_updates() -> void:
	var label := Label.new()
	label.size = Vector2(180, 48)
	label.text = "11"
	add_child(label)
	DisplayTextEffect.attach(label, Color.BLUE, Color.BLACK)
	var effect := label.get_node("DisplayTextShaderEffect") as DisplayTextEffect
	await settle()
	var invalidations := [0]
	for shadow: Label in effect._shadow_labels:
		shadow.theme_changed.connect(func(): invalidations[0] += 1)
	label.text = "22"
	label.size.x += 16.0
	label.add_theme_color_override("font_color", Color.YELLOW)
	await settle()
	check(effect._main_label.text == "22" and effect._main_label.get_theme_color("font_color") == Color.YELLOW,
		"Counter updates the front glyphs and tint")
	check(effect._shadow_labels.size() == 4 and invalidations[0] == 0,
		"Changing a counter value, width and tint preserves all shadow styles")
	for shadow: Label in effect._shadow_labels:
		check(shadow.text == "22" and shadow.size == label.size, "Shadow text and bounds follow the counter")
	label.add_theme_font_size_override("font_size", 24)
	await settle()
	check(effect._shadow_labels[0].get_theme_font_size("font_size") == 24,
		"Font changes still update the shadow style")
	label.free()

func run() -> void:
	await check_counter_text_updates()
	GameState.accepted_legal_documents_version = GameState.LEGAL_DOCUMENTS_VERSION
	GameState.guided_onboarding_completed = false
	for language: String in ["ru", "en"]:
		Database.load_languages(language, language)
		GameState.interface_language = language
		for size: Vector2i in [Vector2i(960, 1600), Vector2i(690, 1536)]:
			get_window().min_size = Vector2i.ONE
			get_window().size = size
			GameState.ads_unlocked = true
			GameState.ad_personalization_choice = GameState.AdPersonalizationChoice.UNKNOWN
			GameState.ad_region_rule = "unknown"
			GameState.hearts = GameState.MAX_HEARTS - 2
			GameState.heart_recovery_at = int(Time.get_unix_time_from_system()) + 600
			var subscriptions := ConsentRegion.changed.get_connections().size()
			var main := TestUI.new()
			add_child(main)
			main.show_menu()
			await settle()
			main._home_logo_reveal.freeze_entrance()
			main._sync_home_button_entrance(1.0, 1.0, main._home_start_buttons)
			main._finish_home_button_entrance(main._home_start_buttons)
			var counters: Control = main._portrait_top_bar_content.get_node("HomeResourceCounters")
			var coin: Control = counters.get_node("CurrencyCounterVisual")
			check(!coin.has_node("ResourceAddBadgeVisual"), "Startup waits for regional permission")
			# Reproduce a successful asynchronous region lookup after Home was built.
			GameState.ad_region_rule = "automatic"
			ConsentRegion.changed.emit()
			await settle()
			coin = counters.get_node("CurrencyCounterVisual")
			var background := coin.get_node_or_null("ResourceAddBadgeVisual/ResourceAddBadgeBackground") as Control
			check(background != null and background.get("fill_color") == Color("#55C5FF"),
				"Delayed permission adds the light blue plus badge without reopening Home")
			var button := coin_button(counters)
			check(button != null and !button.disabled, "Delayed permission enables the coin counter")
			var presentation: Node = main._resource_counter_presentation
			check(presentation.state == main._resource_counter_state, "HUD has one shared typed binding state")
			for transition in range(1000):
				main._set_currency_counter_pressed(coin, main._portrait_active_currency_counter_rect, transition % 2 == 0)
			check(presentation._owned_animations.size() <= 1, "Repeated press cancellation does not retain old tweens")
			for animation: Tween in presentation._owned_animations.duplicate():
				animation.custom_step(1.0)
			await settle()
			check(presentation._owned_animations.is_empty(), "Completed press tween leaves its owner registry")
			await capture("home_coins_%s_%d" % [language, size.x])
			await check_ticket_counter(main, "%s_%d" % [language, size.x])
			if button != null:
				for pressed: bool in [true, false]:
					var event := InputEventMouseButton.new()
					event.button_index = MOUSE_BUTTON_LEFT
					event.pressed = pressed
					event.position = button.get_global_rect().get_center()
					get_viewport().push_input(event)
					await get_tree().process_frame
				await settle()
				check(get_tree().get_nodes_in_group(&"coin_refill_popup").size() == 1, "Real counter click opens exactly one coin popup")
				await get_tree().create_timer(0.6).timeout
				await capture("coin_popup_%s_%d" % [language, size.x])
				main._close_coin_store()
				await settle()
				check(coin_button(counters) != null, "Closing coin popup preserves the Home counter")
			GameState.ad_region_rule = "unknown"
			ConsentRegion.changed.emit()
			await settle()
			check(!counters.get_node("CurrencyCounterVisual").has_node("ResourceAddBadgeVisual"), "Expired regional permission removes the plus")
			GameState.ad_region_rule = "automatic"
			GameState.ads_unlocked = false
			ConsentRegion.changed.emit()
			GameState.ads_unlocked = true
			GameState.ads_became_available.emit()
			await settle()
			check(counters.get_node("CurrencyCounterVisual").has_node("ResourceAddBadgeVisual"), "Ads unlock also refreshes Home counters")
			main.queue_free()
			await settle()
			check(ConsentRegion.changed.get_connections().size() == subscriptions, "Leaving Home disconnects the permission listener")
	print("HOME_RESOURCE_COUNTERS checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)
