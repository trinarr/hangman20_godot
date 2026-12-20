extends Node
## Run with a real renderer. Compare restored UI with the original hinted font.
const FONTS = preload("res://scripts/ui/ui_fonts.gd")
const STYLE = preload("res://scripts/ui/button_text_style.gd")
var failures := 0
var checks := 0
func check(ok: bool, message: String) -> void:
 checks += 1
 if !ok:
  failures += 1
  push_error(message)
func _ready() -> void:
 run.call_deferred()
func _process(_delta: float) -> void:
 if OS.get_environment("HANGMAN_TEST_HIDE_WINDOW") == "1":
  RenderingServer.force_draw(false)
func frame() -> Image:
 for _i in range(4):await get_tree().process_frame
 await RenderingServer.frame_post_draw
 return get_viewport().get_texture().get_image()
func reference(profile: FontVariation) -> FontVariation:
 var result := FontVariation.new()
 var source := load("res://fonts/RobotoFlex-Variable.ttf").duplicate() as FontFile
 source.multichannel_signed_distance_field = false
 source.hinting = TextServer.HINTING_LIGHT
 result.base_font = source
 result.variation_opentype = profile.variation_opentype.duplicate()
 return result
func run() -> void:
 if DisplayServer.get_name() == "headless":
  push_error("Raster UI regression requires a real renderer")
  get_tree().quit(1)
  return
 var preview_size := OS.get_environment("HANGMAN_PROFILE_PREVIEW_SIZE").split("x")
 if preview_size.size() == 2:
  get_window().min_size = Vector2i(int(preview_size[0]), int(preview_size[1]))
  get_window().size = get_window().min_size
 var background := ColorRect.new()
 background.size = get_viewport().get_visible_rect().size
 background.color = Color.BLACK
 add_child(background)
 var stage := Control.new()
 stage.scale = Vector2(2,2)
 add_child(stage)
 var raster_button := FONTS._roboto_flex_font(FONTS.ROBOTO_FLEX_BUTTON_WEIGHT,
  FONTS.ROBOTO_FLEX_BUTTON_WIDTH, FONTS.ROBOTO_FLEX_BUTTON_GRADE, FONTS.ROBOTO_FLEX_BUTTON_THIN_STROKE)
 var profiles: Array[FontVariation] = [FONTS.regular_font(), FONTS.native_input_font(), raster_button]
 var copy := ["с c G Э 469 Ы Й ё", "А−Б / Player 123", "ВКЛ ВЫКЛ ON OFF"]
 var sizes := [17,31,21]
 var labels: Array[Label] = []
 for i in range(profiles.size()):
  var font: FontVariation = profiles[i]
  check(!font.base_font.multichannel_signed_distance_field, "Fallback or input profile uses raster: %d" % i)
  check(font.base_font.hinting == TextServer.HINTING_LIGHT, "Fallback or input profile uses hinting: %d" % i)
  var label := Label.new()
  label.position = Vector2(24,12+i*84)
  label.size = Vector2(400,72)
  label.text = copy[i]
  label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  label.add_theme_font_override("font",font)
  label.add_theme_font_size_override("font_size",sizes[i])
  stage.add_child(label)
  if i<2:STYLE.apply_regular_display(label)
  else:STYLE.apply_display(label)
  labels.append(label)
 var rendered := await frame()
 for i in range(labels.size()):labels[i].add_theme_font_override("font",reference(profiles[i]))
 var expected := await frame()
 check(rendered.get_data() == expected.get_data(), "Styled UI matches original hinted variable-font rendering")
 check(FONTS.regular_font() == profiles[0], "The theme font is cached")
 check(FONTS.button_font() != raster_button, "Raster and MSDF profiles have separate caches")
 check(FONTS.button_font().spacing_glyph == 0 and raster_button.spacing_glyph == 0, "Compact native spacing is preserved")
 for width in FONTS.ROBOTO_FLEX_DISPLAY_WIDTHS:
  check(FONTS.display_font_with_width(width).base_font.multichannel_signed_distance_field, "Heading remains MSDF at width %d" % width)
 var warning_count_before := FONTS._msdf_warning_paths.size()
 for width in range(25,36):
  var expected_width := 35 if width == 35 else (32 if width >= 32 else 30)
  check(FONTS.display_font_with_width(width) == FONTS.display_font_with_width(expected_width), "Heading width %d selects a shared narrower baked profile" % width)
 check(FONTS._msdf_warning_paths.size() == warning_count_before, "Intermediate heading widths never trigger raster fallback")
 check(FONTS.button_font().base_font.multichannel_signed_distance_field, "Large button captions retain MSDF")

 var warning_count: int = FONTS._msdf_warning_paths.size()
 var missing: FontVariation = FONTS._roboto_flex_font(761, 35, -10, 90, true)
 check(!missing.base_font.multichannel_signed_distance_field, "Missing baked profile keeps a working raster fallback")
 check(FONTS._msdf_warning_paths.size() == warning_count + 1 and FONTS._roboto_flex_font(761, 35, -10, 90, true) == missing, "Missing profile is diagnosed once and cached")
 check(FONTS._load_msdf_font(FONTS.FALLBACK_DISPLAY_FONT.resource_path) == null, "Existing raster font cannot masquerade as a valid MSDF profile")
 print("FONT_RASTER_UI_RENDER checks=",checks," failures=",failures)
 get_tree().quit(1 if failures else 0)
