extends Node

signal fish_changed(new_amount: int)
signal furniture_changed()
signal resident_cats_changed()
signal cat_unlocked(cat_data: CatData)

var furnitures: Dictionary = {} # id -> FurnitureData
var cats: Dictionary = {}       # id -> CatData

# 玩家存檔資料（初始給 30 魚乾，可直接買第一個溫暖紙箱，或先玩小遊戲賺魚乾）
var fish_count: int = 30
var owned_furnitures: Array[String] = []
# key: int (FurnitureData.SlotType), value: String (furniture_id)
var equipped_slots: Dictionary = {}
# 已入住並自動解鎖圖鑑的貓咪：cat_id -> interact_count
var collected_cats: Dictionary = {}

func _ready() -> void:
	furnitures = GameCatalog.build_furnitures()
	cats = GameCatalog.build_cats()
	_load_from_disk()
	_sync_residents_from_furniture(false)

func add_fish(amount: int) -> void:
	fish_count = max(0, fish_count + amount)
	fish_changed.emit(fish_count)
	_save_to_disk()

func spend_fish(amount: int) -> bool:
	if fish_count < amount:
		return false
	fish_count -= amount
	fish_changed.emit(fish_count)
	_save_to_disk()
	return true

func is_furniture_owned(furniture_id: String) -> bool:
	return owned_furnitures.has(furniture_id)

func buy_and_place_furniture(furniture_id: String) -> Dictionary:
	if not furnitures.has(furniture_id):
		return {"ok": false}
	var f: FurnitureData = furnitures[furniture_id]
	if not is_furniture_owned(furniture_id):
		if not spend_fish(f.price):
			return {"ok": false, "reason": "no_fish"}
		owned_furnitures.append(furniture_id)

	equipped_slots[int(f.slot_type)] = furniture_id
	furniture_changed.emit()

	var newly_unlocked: Array[CatData] = _sync_residents_from_furniture(true)
	_save_to_disk()
	return {
		"ok": true,
		"furniture": f,
		"new_cats": newly_unlocked
	}

func get_equipped_furniture(slot_type: FurnitureData.SlotType) -> FurnitureData:
	var key := int(slot_type)
	if not equipped_slots.has(key):
		return null
	var fid: String = equipped_slots[key]
	return furnitures.get(fid, null)

func get_all_furnitures_sorted() -> Array[FurnitureData]:
	var result: Array[FurnitureData] = []
	for f in furnitures.values():
		result.append(f)
	result.sort_custom(func(a: FurnitureData, b: FurnitureData) -> bool: return a.price < b.price)
	return result

func get_resident_cat_ids() -> Array[String]:
	var ids: Array[String] = []
	for cid in collected_cats.keys():
		if cats.has(cid):
			ids.append(cid)
	return ids

func interact_with_cat(cat_id: String) -> String:
	if not cats.has(cat_id):
		return ""
	collected_cats[cat_id] = int(collected_cats.get(cat_id, 0)) + 1
	_save_to_disk()
	var lines := GameCatalog.get_cat_lines(cat_id)
	return lines[randi() % lines.size()]

func _sync_residents_from_furniture(emit_events: bool) -> Array[CatData]:
	var placed_ids: Array[String] = []
	for fid in equipped_slots.values():
		placed_ids.append(str(fid))

	var newly_unlocked: Array[CatData] = []
	for c in cats.values():
		var matched := true
		for req in c.required_tags:
			if not placed_ids.has(req):
				matched = false
				break
		if matched and not collected_cats.has(c.id):
			collected_cats[c.id] = 0
			newly_unlocked.append(c)
			if emit_events:
				cat_unlocked.emit(c)

	if emit_events and not newly_unlocked.is_empty():
		resident_cats_changed.emit()
	return newly_unlocked

func _save_to_disk() -> void:
	var slots_str_keys := {}
	for k in equipped_slots.keys():
		slots_str_keys[str(k)] = equipped_slots[k]

	SaveManager.save_data({
		"schema_v2": true,
		"fish_count": fish_count,
		"owned_furnitures": owned_furnitures,
		"equipped_slots": slots_str_keys,
		"collected_cats": collected_cats
	})

func _load_from_disk() -> void:
	var data := SaveManager.load_data()
	if data.is_empty() or not bool(data.get("schema_v2", false)):
		return

	fish_count = int(data.get("fish_count", 30))

	owned_furnitures.clear()
	for fid in data.get("owned_furnitures", []):
		if furnitures.has(str(fid)):
			owned_furnitures.append(str(fid))

	equipped_slots.clear()
	var raw_slots = data.get("equipped_slots", {})
	if typeof(raw_slots) == TYPE_DICTIONARY:
		for k in raw_slots.keys():
			var fid := str(raw_slots[k])
			if furnitures.has(fid):
				equipped_slots[int(k)] = fid

	collected_cats.clear()
	var raw_cats = data.get("collected_cats", {})
	if typeof(raw_cats) == TYPE_DICTIONARY:
		for cid in raw_cats.keys():
			if cats.has(str(cid)):
				collected_cats[str(cid)] = int(raw_cats[cid])
