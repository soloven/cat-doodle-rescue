class_name FurnitureData
extends Resource

enum SlotType {
	WINDOW,
	RUG,
	FLOOR,
	FOOD,
	HIGH,
	SOFA
}

@export var id: String = ""
@export var display_name: String = ""
@export var slot_type: SlotType = SlotType.FLOOR
@export var price: int = 30
@export var attract_tags: PackedStringArray = PackedStringArray()
@export var base_color: Color = Color.BURLYWOOD
@export var accent_color: Color = Color.SADDLE_BROWN
@export var description: String = ""
@export var texture_path: String = ""

static func get_slot_label(type: SlotType) -> String:
	match type:
		SlotType.WINDOW:
			return "窗台位"
		SlotType.RUG:
			return "地毯位"
		SlotType.FLOOR:
			return "地板位"
		SlotType.FOOD:
			return "食盆位"
		SlotType.HIGH:
			return "高處位"
		SlotType.SOFA:
			return "沙發位"
	return "槽位"
