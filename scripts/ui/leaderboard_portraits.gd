extends Node
## Rows share cached atlas regions.
const AVATAR = preload("res://scripts/ui/profile_avatar_button.gd")
const PROFILE = preload("res://scripts/core/player_profile.gd")
func create_avatar(entry: Dictionary, side: float) -> Button:
	var appearance := PROFILE.resolve_appearance(entry)
	var avatar := AVATAR.new()
	avatar.name = "PlayerAvatar"
	avatar.portrait_enabled = false
	avatar.frame_shadow_enabled = false
	avatar.size = Vector2.ONE * side
	avatar.configure_profile_appearance(side)
	avatar.set_portrait(appearance.character_id, appearance.frame_id)
	avatar.disabled = true
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return avatar
