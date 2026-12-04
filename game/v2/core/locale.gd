class_name V2Locale
extends RefCounted
## Minimal V2 localization: en/vi string tables for implemented screens.
## Original content names are never translated — only UI chrome.

const STRINGS := {
	"en": {
		"characters": "Characters", "collection": "Collection",
		"encyclopedia": "Encyclopedia", "party": "Party",
		"search": "Search…", "all": "All", "owned": "Owned",
		"unowned": "Not owned", "level": "Lv", "rarity": "Rarity",
		"role": "Role", "element": "Element", "form": "Form",
		"region": "Region", "stats": "Stats", "abilities": "Abilities",
		"active": "Active", "magic": "Magic", "heal": "Healing",
		"leader": "Leader Skill", "passive": "Passive",
		"hp": "HP", "mp": "MP", "atk": "ATK", "def": "DEF",
		"mag": "MAG", "spr": "SPR", "favorite": "Favorite",
		"lock": "Lock", "remove": "Remove", "assign": "Assign",
		"set_leader": "Set Leader", "save": "Save", "back": "Back",
		"empty_collection": "No characters yet — visit the Summon Center.",
		"no_results": "No matching characters.",
		"details": "Details", "provenance": "Provenance",
		"growth": "Growth /lv", "base": "Base",
	},
	"vi": {
		"characters": "Nhân vật", "collection": "Bộ sưu tập",
		"encyclopedia": "Bách khoa", "party": "Đội hình",
		"search": "Tìm kiếm…", "all": "Tất cả", "owned": "Đã có",
		"unowned": "Chưa có", "level": "Lv", "rarity": "Độ hiếm",
		"role": "Vai trò", "element": "Hệ", "form": "Dạng",
		"region": "Khu vực", "stats": "Chỉ số", "abilities": "Kỹ năng",
		"active": "Tấn công", "magic": "Phép", "heal": "Hồi phục",
		"leader": "Kỹ năng thủ lĩnh", "passive": "Bị động",
		"hp": "HP", "mp": "MP", "atk": "Công", "def": "Thủ",
		"mag": "Phép công", "spr": "Phép thủ",
		"favorite": "Yêu thích", "lock": "Khóa", "remove": "Gỡ",
		"assign": "Xếp vào đội", "set_leader": "Đặt đội trưởng",
		"save": "Lưu", "back": "Quay lại",
		"empty_collection": "Chưa có nhân vật — hãy đến Trung tâm Triệu hồi.",
		"no_results": "Không tìm thấy nhân vật.",
		"details": "Chi tiết", "provenance": "Nguồn gốc",
		"growth": "Tăng trưởng /lv", "base": "Cơ bản",
	},
}

var settings = null


func _init(set = null) -> void:
	settings = set


func lang() -> String:
	if settings == null:
		return "en"
	var l := str(settings.get_value(["game", "language"], "en"))
	return l if STRINGS.has(l) else "en"


func t(key: String) -> String:
	var table: Dictionary = STRINGS.get(lang(), STRINGS["en"])
	return str(table.get(key, STRINGS["en"].get(key, key)))
