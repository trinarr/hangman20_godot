extends RefCounted
const PALETTE = preload("res://scripts/ui/ui_palette.gd")
# Published IDs are one-based; never reorder existing entries.
const FRAME_COLORS := [PALETTE.SUCCESS, PALETTE.CHALLENGE_NORMAL, PALETTE.BUTTON_BLUE, PALETTE.BUTTON_ORANGE, PALETTE.ERROR, PALETTE.YELLOW]
# Picker order. Published keys stay contiguous and one-based. Empty region uses the tutorial cat.
const AVATARS := {
	1: {"background": Color("#FFDA91"), "region": Rect2()},
	6: {"background": Color("#FFADB1"), "region": Rect2(4, 0, 504, 504)},
	2: {"background": Color("#A2EDC6"), "region": Rect2(516, 0, 504, 504)},
	3: {"background": Color("#C3A2F6"), "region": Rect2(1028, 0, 504, 504)},
	4: {"background": Color("#79C6FF"), "region": Rect2(4, 510, 504, 504)},
	5: {"background": Color("#F598AA"), "region": Rect2(516, 510, 504, 504)},
}
const DEFAULT_AVATAR_ID := 1
const DEFAULT_FRAME_ID := 4
const NAME_MAX_LENGTH := 15
const STORED_NAME_MAX_LENGTH := 18 # Existing saves, rollback snapshots and server profiles.
const NAME_MIN_LENGTH := 2

static func is_name_character(code: int) -> bool:
	return code == 32 or (code >= 48 and code <= 57) \
		or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) \
		or (code >= 0x0410 and code <= 0x044F) or code == 0x0401 or code == 0x0451

static func filter_name_input(value: String, keep_trailing_space: bool = false) -> String:
	var filtered := ""
	for index in range(value.length()):
		var code := value.unicode_at(index)
		if !is_name_character(code) or (code == 32 and (filtered.is_empty() or filtered.ends_with(" "))):
			continue
		filtered += value[index]
		if filtered.length() == NAME_MAX_LENGTH:
			break
	return filtered if keep_trailing_space else filtered.trim_suffix(" ")

static func trim_name_spaces(value: String) -> String:
	var start := 0
	var end := value.length()
	while start < end and value.unicode_at(start) == 32:
		start += 1
	while end > start and value.unicode_at(end - 1) == 32:
		end -= 1
	return value.substr(start, end - start)

# New names use the supported UI alphabets. Keep valid_name permissive when
# reading existing saves and server profiles created before these input rules.
static func valid_custom_name(value: String) -> bool:
	if value.length() > NAME_MAX_LENGTH:
		return false
	if !valid_name(value) or value.contains("  "):
		return false
	for index in range(value.length()):
		if !is_name_character(value.unicode_at(index)):
			return false
	return true

static func _valid_id(value: Variant, maximum: int) -> bool:
	return (value is int or value is float) and value >= 1 and value <= maximum and value == floorf(value)

static func valid_appearance(row: Dictionary) -> bool:
	return _valid_id(row.get("character_id"), AVATARS.size()) and _valid_id(row.get("frame_id"), FRAME_COLORS.size())

# Legacy rows may omit appearance entirely. Validate supplied IDs before converting JSON floats.
static func valid_public_appearance(row: Dictionary) -> bool:
	if (row.has("character_id") or row.has("frame_id")) and !valid_appearance(row):
		return false
	if !row.has("character_id") and row.has("avatar_id") != row.has("avatar_frame_id"):
		return false
	return (!row.has("avatar_id") or _valid_id(row.avatar_id, AVATARS.size())) \
		and (!row.has("avatar_frame_id") or _valid_id(row.avatar_frame_id, FRAME_COLORS.size()))

static func filler_appearance(identifier: String) -> Dictionary:
	# Keep these hashes in sync with migration 020.
	return {
		"character_id": 1 + ("0x" + identifier.md5_text().left(8)).hex_to_int() % AVATARS.size(),
		"frame_id": 1 + ("0x" + ("frame:" + identifier).md5_text().left(8)).hex_to_int() % FRAME_COLORS.size(),
	}

static func resolve_appearance(entry: Dictionary) -> Dictionary:
	if entry.get("is_filler", false) and !entry.has("character_id") and !entry.has("avatar_id"):
		return filler_appearance(str(entry.get("player_id", "")))
	return {
		"character_id": clampi(int(entry.get("avatar_id", entry.get("character_id", DEFAULT_AVATAR_ID))), 1, AVATARS.size()),
		"frame_id": clampi(int(entry.get("avatar_frame_id", entry.get("frame_id", DEFAULT_FRAME_ID))), 1, FRAME_COLORS.size()),
	}

static func normalize_public_appearance(row: Dictionary) -> void:
	row.merge(resolve_appearance(row), true)
	row.erase("avatar_id")
	row.erase("avatar_frame_id")

static func valid_name(value: String) -> bool:
	if value != value.strip_edges() or value.length() < NAME_MIN_LENGTH or value.length() > STORED_NAME_MAX_LENGTH:
		return false
	for index in range(value.length()):
		var code := value.unicode_at(index)
		if code < 32 or code == 127:
			return false
	return true
