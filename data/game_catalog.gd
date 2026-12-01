class_name GameCatalog
extends RefCounted

static func build_furnitures() -> Dictionary:
	var list: Array[FurnitureData] = [
		_make_furniture(
			"warm_box", "溫暖紙箱", FurnitureData.SlotType.FLOOR, 30,
			["warm_box"], Color.WHITE, Color("#f4a261"),
			"暖呼呼的貓掌紙箱，可以吸引橘貓「大橘」入住！",
			"res://assets/sprites/furniture/cardboard_box.png"
		),
		_make_furniture(
			"soft_cushion", "軟綿綿睡墊", FurnitureData.SlotType.RUG, 40,
			["soft_cushion"], Color.WHITE, Color("#ffafcc"),
			"像雲朵一樣蓬鬆的睡墊，可以吸引三花貓「小花」入住！",
			"res://assets/sprites/furniture/round_cushion.png"
		),
		_make_furniture(
			"rainbow_tower", "彩虹貓跳台", FurnitureData.SlotType.HIGH, 50,
			["rainbow_tower"], Color.WHITE, Color("#84d2f6"),
			"可以爬高高看風景的貓跳台，可以吸引黑貓「小黑」入住！",
			"res://assets/sprites/furniture/cat_tree.png"
		)
	]

	var dict := {}
	for item in list:
		dict[item.id] = item
	return dict


static func build_cats() -> Dictionary:
	var list: Array[CatData] = [
		_make_cat(
			"orange", "大橘", CatData.Rarity.COMMON, CatData.Personality.GLUTTON,
			["warm_box"], 10.0, Color("#f4a261"), Color("#fff3e2"), Color("#1e1e1e"),
			"最喜歡窩在溫暖紙箱裡打呼嚕的圓滾滾橘貓。",
			"res://assets/sprites/cats/orange.png"
		),
		_make_cat(
			"calico", "小花", CatData.Rarity.RARE, CatData.Personality.LAZY,
			["soft_cushion"], 10.0, Color("#ffffff"), Color("#f4a261"), Color("#1e1e1e"),
			"愛在軟綿綿睡墊上翻肚皮曬太陽的溫柔三花貓。",
			"res://assets/sprites/cats/calico.png"
		),
		_make_cat(
			"black", "小黑", CatData.Rarity.LEGEND, CatData.Personality.CURIOUS,
			["rainbow_tower"], 10.0, Color("#3a3d45"), Color("#ffffff"), Color("#1e1e1e"),
			"喜歡在彩虹貓跳台上面探險、充滿好奇心的帥氣黑貓。",
			"res://assets/sprites/cats/tuxedo.png"
		)
	]

	var dict := {}
	for c in list:
		dict[c.id] = c
	return dict


static func get_cat_lines(cat_id: String) -> Array[String]:
	match cat_id:
		"orange":
			return [
				"喵～這個紙箱好舒服！",
				"呼嚕嚕～今天也有小魚乾嗎喵？",
				"紙箱就是我的秘密基地喵！"
			]
		"calico":
			return [
				"喵嗚～軟綿綿睡墊像雲朵一樣！",
				"曬太陽好溫暖喔，一起發呆喵～",
				"最喜歡你摸摸我的頭了喵！"
			]
		"black":
			return [
				"喵！從貓跳台看出去好高喔！",
				"呼呼～我在圍欄裡巡邏中喵！",
				"跟你一起玩最開心了喵！"
			]
	return ["喵～今天也是開心的一天！"]


static func _make_furniture(
	p_id: String,
	p_name: String,
	p_slot: FurnitureData.SlotType,
	p_price: int,
	p_tags: Array,
	p_base: Color,
	p_accent: Color,
	p_desc: String,
	p_tex_path: String = ""
) -> FurnitureData:
	var f := FurnitureData.new()
	f.id = p_id
	f.display_name = p_name
	f.slot_type = p_slot
	f.price = p_price
	f.attract_tags = PackedStringArray(p_tags)
	f.base_color = p_base
	f.accent_color = p_accent
	f.description = p_desc
	f.texture_path = p_tex_path
	return f


static func _make_cat(
	p_id: String,
	p_name: String,
	p_rarity: CatData.Rarity,
	p_personality: CatData.Personality,
	p_tags: Array,
	p_weight: float,
	p_primary: Color,
	p_secondary: Color,
	p_accent: Color,
	p_desc: String,
	p_tex_path: String = ""
) -> CatData:
	var c := CatData.new()
	c.id = p_id
	c.display_name = p_name
	c.rarity = p_rarity
	c.personality = p_personality
	c.required_tags = PackedStringArray(p_tags)
	c.base_weight = p_weight
	c.primary_color = p_primary
	c.secondary_color = p_secondary
	c.accent_color = p_accent
	c.description = p_desc
	c.texture_path = p_tex_path
	return c
