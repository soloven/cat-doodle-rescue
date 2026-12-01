class_name CatData
extends Resource

enum Rarity {
	COMMON, # N
	RARE,   # R
	LEGEND  # SSR
}

enum Personality {
	GLUTTON, # 貪吃鬼：小遊戲小魚乾 +10%
	CURIOUS, # 好奇寶寶：吸引新貓機率提升
	LAZY,    # 懶洋洋：離線愛心收益提升
	ALOOF    # 高冷系：小遊戲連擊容錯提升
}

@export var id: String = ""
@export var display_name: String = ""
@export var rarity: Rarity = Rarity.COMMON
@export var personality: Personality = Personality.GLUTTON
@export var description: String = ""
@export var required_tags: PackedStringArray = PackedStringArray()
@export var base_weight: float = 10.0
@export var primary_color: Color = Color.ORANGE
@export var secondary_color: Color = Color.WHITE
@export var accent_color: Color = Color(0.14, 0.14, 0.14)
@export var texture_path: String = ""

func get_rarity_label() -> String:
	match rarity:
		Rarity.COMMON:
			return "N"
		Rarity.RARE:
			return "R"
		Rarity.LEGEND:
			return "SSR"
	return "N"

func get_personality_label() -> String:
	match personality:
		Personality.GLUTTON:
			return "貪吃鬼"
		Personality.CURIOUS:
			return "好奇寶寶"
		Personality.LAZY:
			return "懶洋洋"
		Personality.ALOOF:
			return "高冷系"
	return ""

func get_buff_description() -> String:
	match personality:
		Personality.GLUTTON:
			return "小遊戲魚乾產出 +10%"
		Personality.CURIOUS:
			return "稀有貓咪造訪率提升"
		Personality.LAZY:
			return "家園掛機收益提升"
		Personality.ALOOF:
			return "小遊戲結算額外加分"
	return ""
