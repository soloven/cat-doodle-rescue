extends Node2D

const INK := Color("#232323")
const SHADOW := Color(0.15, 0.15, 0.15, 0.12)
const BG_TEX_PATH := "res://assets/sprites/bg/courtyard_bg.png"

# 等距圍欄內的安全四邊形頂點（確保貓咪永遠只在圍欄裡面自由玩耍）
const YARD_TOP := Vector2(442, 445)
const YARD_RIGHT := Vector2(640, 580)
const YARD_BOTTOM := Vector2(535, 855)
const YARD_LEFT := Vector2(145, 625)

# 3 件家具在等距庭院中的固定擺放位置
const SLOT_POSITIONS := {
	FurnitureData.SlotType.HIGH: Vector2(448, 505),   # 彩虹貓跳台
	FurnitureData.SlotType.FLOOR: Vector2(285, 635),  # 溫暖紙箱
	FurnitureData.SlotType.RUG: Vector2(520, 745)     # 軟綿綿睡墊
}

const DRAG_THRESHOLD := 10.0
const MAGNET_RADIUS := 145.0 # 寬鬆兒童友善磁吸判定範圍

var anim_clock: float = 0.0
var toast_timer: float = 0.0
var bg_texture: Texture2D = null
var tex_cache: Dictionary = {}

# 圍欄裡的貓咪實體陣列（含完整狀態機與分層微動畫狀態）
var roaming_cats: Array[Dictionary] = []
# 漂浮特效粒子（愛心 ♥、星星 ✨、打盹 Zzz）
var fx_particles: Array[Dictionary] = []

# 單一觸控／滑鼠手勢分流狀態（防止點擊、摸頭、拖曳衝突）
var active_pointer_down: bool = false
var active_cat_index: int = -1
var gesture_mode: String = "none" # "none" | "pending" | "pet" | "drag"
var press_start_pos: Vector2 = Vector2.ZERO
var last_pointer_pos: Vector2 = Vector2.ZERO
var pressed_on_head: bool = false
var pet_rub_accum: float = 0.0
var pet_heart_cooldown: float = 0.0
var hover_magnet_slot: int = -1

@onready var purr_audio: PurrAudio = $PurrAudio
@onready var fish_label: Label = $UI/TopBar/Margin/HBox/FishLabel
@onready var dex_count_label: Label = $UI/TopBar/Margin/HBox/DexCountLabel
@onready var mute_button: Button = $UI/TopBar/Margin/HBox/MuteButton
@onready var toast_panel: PanelContainer = $UI/ToastPanel
@onready var toast_label: Label = $UI/ToastPanel/Margin/ToastLabel
@onready var shop_panel: PanelContainer = $UI/ShopPanel
@onready var shop_list: VBoxContainer = $UI/ShopPanel/Margin/VBox/Scroll/ItemList
@onready var dex_panel: PanelContainer = $UI/DexPanel
@onready var dex_list: VBoxContainer = $UI/DexPanel/Margin/VBox/Scroll/CatList

func _ready() -> void:
	randomize()
	bg_texture = _get_texture(BG_TEX_PATH)
	GameManager.fish_changed.connect(_on_fish_changed)
	GameManager.furniture_changed.connect(_on_home_updated)
	GameManager.resident_cats_changed.connect(_sync_roaming_cats)
	shop_panel.visible = false
	dex_panel.visible = false
	toast_panel.visible = false
	_sync_roaming_cats()
	_refresh_hud()
	if roaming_cats.is_empty():
		_show_toast("打開「家具商店」買家具，吸引貓咪入住吧！")
	queue_redraw()

func _get_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if tex_cache.has(path):
		return tex_cache[path]
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		tex_cache[path] = tex
		return tex
	return null

func _random_yard_point() -> Vector2:
	var u: float = randf_range(0.08, 0.92)
	var v: float = randf_range(0.08, 0.92)
	var top_edge: Vector2 = YARD_TOP.lerp(YARD_RIGHT, u)
	var bottom_edge: Vector2 = YARD_LEFT.lerp(YARD_BOTTOM, u)
	return top_edge.lerp(bottom_edge, v)

func _clamp_to_safe_yard(p: Vector2) -> Vector2:
	# 投影到安全圍欄四邊形內部，確保放開貓咪後平滑落回地板安全區
	var cx: float = clampf(p.x, 175.0, 615.0)
	var min_y: float = 470.0 + absf(cx - 442.0) * 0.42
	var max_y: float = 835.0 - absf(cx - 505.0) * 0.45
	var cy: float = clampf(p.y, min_y, maxf(min_y + 20.0, max_y))
	return Vector2(cx, cy)

func _sync_roaming_cats() -> void:
	var resident_ids := GameManager.get_resident_cat_ids()
	var existing_ids: Array[String] = []
	for rc in roaming_cats:
		existing_ids.append(String(rc["cat_id"]))

	for cid in resident_ids:
		if not existing_ids.has(cid):
			var start_pos := _random_yard_point()
			roaming_cats.append({
				"cat_id": cid,
				"pos": start_pos,
				"target": _random_yard_point(),
				"state": "walk", # walk | roll | sleep | go_furniture | interact_box | jump_tower | interact_tower | dragged | petted | fall_back
				"state_timer": randf_range(3.0, 5.5),
				"speed": randf_range(66.0, 88.0),
				"facing_right": randf() < 0.5,
				"walk_phase": randf() * TAU,
				# 翻滾 / 跳躍 / 落回用參數
				"roll_progress": 0.0,
				"jump_start": start_pos,
				"jump_end": start_pos,
				"jump_t": 0.0,
				# 家具互動紀錄
				"target_slot": -1,
				"interact_kind": "",
				# 分層微動畫：尾巴、自動眨眼、隨機單耳抖動
				"tail_phase": randf() * TAU,
				"blink_cooldown": randf_range(2.5, 5.0),
				"blink_timer": 0.0,
				"ear_cooldown": randf_range(3.0, 6.0),
				"ear_twitch_timer": 0.0,
				"ear_twitch_side": 0, # -1 左耳, 1 右耳
				# 氣泡與特效計時
				"zzz_timer": randf_range(0.6, 1.4),
				"look_timer": randf_range(1.2, 2.5),
				"drag_sway": 0.0,
				"speech_text": "",
				"speech_timer": 0.0
			})

func _process(delta: float) -> void:
	anim_clock += delta
	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0:
			toast_panel.visible = false

	_update_cats(delta)
	_update_fx_particles(delta)
	queue_redraw()

# ==============================================================================
# 行為狀態機與自然微動畫更新
# ==============================================================================
func _update_cats(delta: float) -> void:
	for i in range(roaming_cats.size()):
		var rc: Dictionary = roaming_cats[i]
		var state: String = String(rc["state"])

		# 1. 對話氣泡倒數
		if float(rc["speech_timer"]) > 0.0:
			rc["speech_timer"] = maxf(0.0, float(rc["speech_timer"]) - delta)

		# 2. 自然微動畫（不需點擊也會自動運作）
		var tail_speed: float = 3.2
		if state in ["roll", "petted", "interact_tower"]:
			tail_speed = 7.5
		elif state == "sleep":
			tail_speed = 1.4
		rc["tail_phase"] = float(rc["tail_phase"]) + delta * tail_speed

		# 每 2.5～5 秒自動眨眼（約 150ms）
		if float(rc["blink_timer"]) > 0.0:
			rc["blink_timer"] = maxf(0.0, float(rc["blink_timer"]) - delta)
		else:
			rc["blink_cooldown"] = float(rc["blink_cooldown"]) - delta
			if float(rc["blink_cooldown"]) <= 0.0:
				rc["blink_timer"] = 0.15
				rc["blink_cooldown"] = randf_range(2.5, 5.0)

		# 每 3～6 秒隨機抖動單側耳朵
		if float(rc["ear_twitch_timer"]) > 0.0:
			rc["ear_twitch_timer"] = maxf(0.0, float(rc["ear_twitch_timer"]) - delta)
		else:
			rc["ear_cooldown"] = float(rc["ear_cooldown"]) - delta
			if float(rc["ear_cooldown"]) <= 0.0:
				rc["ear_twitch_timer"] = 0.24
				rc["ear_twitch_side"] = -1 if randf() < 0.5 else 1
				rc["ear_cooldown"] = randf_range(3.0, 6.0)

		# 3. 狀態機行為執行
		match state:
			"walk":
				var pos: Vector2 = rc["pos"]
				var target: Vector2 = rc["target"]
				var diff: Vector2 = target - pos
				var dist: float = diff.length()
				if dist <= 10.0:
					_choose_next_auto_state(rc)
				else:
					var dir: Vector2 = diff / dist
					rc["pos"] = pos + dir * float(rc["speed"]) * delta
					rc["walk_phase"] = float(rc["walk_phase"]) + delta * 8.5
					if absf(dir.x) > 0.05:
						rc["facing_right"] = dir.x > 0.0
					rc["state_timer"] = float(rc["state_timer"]) - delta
					if float(rc["state_timer"]) <= 0.0:
						_choose_next_auto_state(rc)

			"roll":
				rc["roll_progress"] = float(rc["roll_progress"]) + delta / 0.85
				if float(rc["roll_progress"]) >= 1.0:
					rc["roll_progress"] = 0.0
					rc["state"] = "walk"
					rc["target"] = _random_yard_point()
					rc["state_timer"] = randf_range(3.0, 5.5)

			"sleep":
				rc["zzz_timer"] = float(rc["zzz_timer"]) - delta
				if float(rc["zzz_timer"]) <= 0.0:
					var p: Vector2 = rc["pos"]
					_spawn_fx(p + Vector2(24, -46), "Zzz", Color("#5c6b73"), 20.0, Vector2(18, -36), 1.35)
					rc["zzz_timer"] = randf_range(1.1, 1.7)
				rc["state_timer"] = float(rc["state_timer"]) - delta
				if float(rc["state_timer"]) <= 0.0:
					rc["target_slot"] = -1
					rc["interact_kind"] = ""
					_choose_next_auto_state(rc)

			"go_furniture":
				var slot_key: int = int(rc["target_slot"])
				if not SLOT_POSITIONS.has(slot_key):
					_choose_next_auto_state(rc)
					continue
				var furn_pos: Vector2 = SLOT_POSITIONS[slot_key]
				var pos: Vector2 = rc["pos"]
				var diff: Vector2 = furn_pos - pos
				var dist: float = diff.length()
				if dist <= 18.0:
					_enter_furniture_interaction(rc, slot_key)
				else:
					var dir: Vector2 = diff / dist
					rc["pos"] = pos + dir * (float(rc["speed"]) * 1.15) * delta
					rc["walk_phase"] = float(rc["walk_phase"]) + delta * 9.0
					if absf(dir.x) > 0.05:
						rc["facing_right"] = dir.x > 0.0

			"interact_box":
				# 躲在紙箱裡只露出貓頭左右張望
				rc["look_timer"] = float(rc["look_timer"]) - delta
				if float(rc["look_timer"]) <= 0.0:
					rc["facing_right"] = not bool(rc["facing_right"])
					rc["look_timer"] = randf_range(1.1, 2.2)
				rc["state_timer"] = float(rc["state_timer"]) - delta
				if float(rc["state_timer"]) <= 0.0:
					rc["target_slot"] = -1
					rc["interact_kind"] = ""
					rc["state"] = "walk"
					rc["target"] = _random_yard_point()
					rc["state_timer"] = randf_range(3.0, 5.5)

			"jump_tower":
				# 以拋物線跳上貓跳台頂端
				rc["jump_t"] = float(rc["jump_t"]) + delta / 0.52
				var t: float = clampf(float(rc["jump_t"]), 0.0, 1.0)
				var start_p: Vector2 = rc["jump_start"]
				var end_p: Vector2 = rc["jump_end"]
				var linear_p: Vector2 = start_p.lerp(end_p, t)
				var arc_h: float = sin(t * PI) * 86.0
				rc["pos"] = linear_p - Vector2(0, arc_h)
				if t >= 1.0:
					rc["pos"] = end_p
					rc["state"] = "interact_tower"
					rc["state_timer"] = randf_range(4.0, 6.0)
					rc["look_timer"] = randf_range(1.2, 2.4)

			"interact_tower":
				# 在跳台頂端悠閒晃尾巴、左右看
				rc["look_timer"] = float(rc["look_timer"]) - delta
				if float(rc["look_timer"]) <= 0.0:
					rc["facing_right"] = not bool(rc["facing_right"])
					rc["look_timer"] = randf_range(1.4, 2.6)
				rc["state_timer"] = float(rc["state_timer"]) - delta
				if float(rc["state_timer"]) <= 0.0:
					# 輕盈跳回地板
					rc["target_slot"] = -1
					rc["interact_kind"] = ""
					rc["jump_start"] = rc["pos"]
					rc["jump_end"] = _random_yard_point()
					rc["jump_t"] = 0.0
					rc["state"] = "fall_back"

			"fall_back":
				rc["jump_t"] = float(rc["jump_t"]) + delta / 0.42
				var t: float = clampf(float(rc["jump_t"]), 0.0, 1.0)
				var start_p: Vector2 = rc["jump_start"]
				var end_p: Vector2 = rc["jump_end"]
				var ease_t: float = 1.0 - pow(1.0 - t, 2.0)
				rc["pos"] = start_p.lerp(end_p, ease_t) - Vector2(0, sin(t * PI) * 28.0)
				if t >= 1.0:
					rc["pos"] = end_p
					rc["state"] = "walk"
					rc["target"] = _random_yard_point()
					rc["state_timer"] = randf_range(3.0, 5.5)

			"dragged":
				rc["drag_sway"] = sin(anim_clock * 9.0) * 0.14

			"petted":
				if pet_heart_cooldown > 0.0:
					pet_heart_cooldown -= delta

func _choose_next_auto_state(rc: Dictionary) -> void:
	var placed_slots: Array[int] = _get_placed_slot_keys()
	var roll: float = randf()

	if not placed_slots.is_empty() and roll < 0.34:
		var chosen_slot: int = placed_slots[randi() % placed_slots.size()]
		rc["target_slot"] = chosen_slot
		rc["state"] = "go_furniture"
		rc["state_timer"] = 6.0
	elif roll < 0.56:
		_trigger_cat_roll(rc, false)
	elif roll < 0.76:
		rc["state"] = "sleep"
		rc["state_timer"] = randf_range(3.5, 6.0)
		rc["zzz_timer"] = 0.4
	else:
		rc["state"] = "walk"
		rc["target"] = _random_yard_point()
		rc["state_timer"] = randf_range(3.0, 5.5)

func _trigger_cat_roll(rc: Dictionary, from_click: bool) -> void:
	rc["target_slot"] = -1
	rc["interact_kind"] = ""
	rc["state"] = "roll"
	rc["roll_progress"] = 0.0
	var p: Vector2 = rc["pos"]
	_spawn_burst(p + Vector2(0, -34), 6 if from_click else 4, not from_click)

func _enter_furniture_interaction(rc: Dictionary, slot_key: int) -> void:
	var f: FurnitureData = GameManager.get_equipped_furniture(slot_key as FurnitureData.SlotType)
	if f == null:
		rc["state"] = "walk"
		rc["target"] = _random_yard_point()
		return

	var furn_pos: Vector2 = SLOT_POSITIONS[slot_key]
	rc["target_slot"] = slot_key
	rc["interact_kind"] = f.id

	match f.id:
		"warm_box":
			# 躲進紙箱中心、只露出一顆頭左右張望
			rc["pos"] = furn_pos + Vector2(0, -14)
			rc["state"] = "interact_box"
			rc["state_timer"] = randf_range(4.0, 6.0)
			rc["look_timer"] = 1.0
			rc["speech_text"] = "喵～紙箱裡面最舒服了！"
			rc["speech_timer"] = 2.4
		"rainbow_tower":
			# 以拋物線跳上貓跳台頂端
			rc["jump_start"] = rc["pos"]
			rc["jump_end"] = furn_pos + Vector2(6, -104)
			rc["jump_t"] = 0.0
			rc["state"] = "jump_tower"
			rc["speech_text"] = "喵！跳高高看風景！"
			rc["speech_timer"] = 2.4
		"soft_cushion":
			# 在軟綿綿睡墊正上方直接進入滿足打盹
			rc["pos"] = furn_pos + Vector2(0, -6)
			rc["state"] = "sleep"
			rc["state_timer"] = randf_range(4.5, 6.5)
			rc["zzz_timer"] = 0.35
			rc["speech_text"] = "呼嚕嚕～軟綿綿好想睡…"
			rc["speech_timer"] = 2.5
		_:
			rc["state"] = "sleep"
			rc["state_timer"] = 4.0

func _get_placed_slot_keys() -> Array[int]:
	var res: Array[int] = []
	for slot_type in SLOT_POSITIONS.keys():
		if GameManager.get_equipped_furniture(slot_type) != null:
			res.append(int(slot_type))
	return res

func _find_nearest_placed_slot(pos: Vector2) -> int:
	var best_slot: int = -1
	var best_dist: float = MAGNET_RADIUS
	for slot_type in SLOT_POSITIONS.keys():
		if GameManager.get_equipped_furniture(slot_type) == null:
			continue
		var d: float = pos.distance_to(SLOT_POSITIONS[slot_type])
		if d <= best_dist:
			best_dist = d
			best_slot = int(slot_type)
	return best_slot

# ==============================================================================
# 三手勢分流防衝突：點擊翻滾 / 摸頭撫摸呼嚕 / 抓起拖曳與家具磁吸
# ==============================================================================
func _unhandled_input(event: InputEvent) -> void:
	if shop_panel.visible or dex_panel.visible:
		return

	# 統一處理滑鼠與觸控事件（因已開啟 emulate_touch_from_mouse，只接滑鼠即可避免雙重觸發）
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var m_pos: Vector2 = event.position
		if event.pressed:
			_on_pointer_down(m_pos)
		else:
			_on_pointer_up(m_pos)
	elif event is InputEventMouseMotion and active_pointer_down:
		_on_pointer_move(event.position)

func _on_pointer_down(pos: Vector2) -> void:
	if pos.y < 110.0 or pos.y > 1135.0:
		return

	# 1. 從前景往後景找是否按到貓咪
	for i in range(roaming_cats.size() - 1, -1, -1):
		var rc: Dictionary = roaming_cats[i]
		var cat_center: Vector2 = rc["pos"] + Vector2(0, -28)
		if pos.distance_to(cat_center) <= 72.0:
			active_pointer_down = true
			active_cat_index = i
			gesture_mode = "pending"
			press_start_pos = pos
			last_pointer_pos = pos
			pet_rub_accum = 0.0
			# 判斷是否按在「貓咪頭部範圍內」（頭部中心偏上）
			var head_offset_x: float = 14.0 if bool(rc["facing_right"]) else -14.0
			var head_center: Vector2 = rc["pos"] + Vector2(head_offset_x, -42)
			pressed_on_head = pos.distance_to(head_center) <= 44.0 or String(rc["state"]) == "interact_box"
			return

	# 2. 若沒按到貓咪，檢查是否點到空家具槽位
	for slot_type in SLOT_POSITIONS.keys():
		if GameManager.get_equipped_furniture(slot_type) == null:
			if pos.distance_to(SLOT_POSITIONS[slot_type]) <= 72.0:
				_open_shop_panel()
				return

func _on_pointer_move(pos: Vector2) -> void:
	if active_cat_index < 0 or active_cat_index >= roaming_cats.size():
		return

	var rc: Dictionary = roaming_cats[active_cat_index]
	var move_dist: float = pos.distance_to(press_start_pos)
	var step_delta: Vector2 = pos - last_pointer_pos
	last_pointer_pos = pos

	if gesture_mode == "pending":
		if pressed_on_head:
			# 在頭部範圍內左右輕滑 -> 進入「摸頭撫摸」模式；若直接往外拉遠則轉為「抓起拖曳」
			var head_offset_x: float = 14.0 if bool(rc["facing_right"]) else -14.0
			var head_center: Vector2 = rc["pos"] + Vector2(head_offset_x, -42)
			var dist_from_head: float = pos.distance_to(head_center)
			if move_dist > 7.0 and dist_from_head <= 68.0 and absf(step_delta.x) >= absf(step_delta.y) * 0.6:
				gesture_mode = "pet"
				rc["state"] = "petted"
				rc["speech_text"] = "呼嚕嚕～好舒服…"
				rc["speech_timer"] = 1.6
				purr_audio.set_purring(true)
			elif move_dist > DRAG_THRESHOLD and dist_from_head > 68.0:
				_begin_drag(rc, pos)
		else:
			# 按住身體且移動超過 10px -> 進入「抓起拖曳」模式
			if move_dist > DRAG_THRESHOLD:
				_begin_drag(rc, pos)

	elif gesture_mode == "pet":
		var head_center: Vector2 = rc["pos"] + Vector2(0, -38)
		if pos.distance_to(head_center) > 105.0:
			# 手指拉遠離開貓咪，平滑結束撫摸
			_end_petting(rc)
			return
		pet_rub_accum += absf(step_delta.x) + absf(step_delta.y) * 0.4
		rc["speech_text"] = "呼嚕嚕～"
		rc["speech_timer"] = 1.0
		purr_audio.set_purring(true)
		if pet_rub_accum >= 28.0 and pet_heart_cooldown <= 0.0:
			pet_rub_accum = 0.0
			pet_heart_cooldown = 0.22
			var p: Vector2 = rc["pos"]
			_spawn_fx(p + Vector2(randf_range(-24, 24), -58), "♥", Color("#ff6b81"), randf_range(20, 28), Vector2(randf_range(-22, 22), -75), 0.95)

	elif gesture_mode == "drag":
		rc["pos"] = pos + Vector2(0, 24)
		hover_magnet_slot = _find_nearest_placed_slot(rc["pos"])

func _begin_drag(rc: Dictionary, pos: Vector2) -> void:
	gesture_mode = "drag"
	rc["state"] = "dragged"
	rc["target_slot"] = -1
	rc["interact_kind"] = ""
	rc["pos"] = pos + Vector2(0, 24)
	rc["speech_text"] = "喵？！飛高高！"
	rc["speech_timer"] = 2.0
	hover_magnet_slot = _find_nearest_placed_slot(rc["pos"])

func _end_petting(rc: Dictionary) -> void:
	purr_audio.set_purring(false)
	GameManager.interact_with_cat(String(rc["cat_id"]))
	rc["state"] = "walk"
	rc["target"] = _random_yard_point()
	rc["state_timer"] = randf_range(3.0, 5.5)
	gesture_mode = "none"
	active_pointer_down = false
	active_cat_index = -1

func _on_pointer_up(_pos: Vector2) -> void:
	if not active_pointer_down:
		return

	if active_cat_index >= 0 and active_cat_index < roaming_cats.size():
		var rc: Dictionary = roaming_cats[active_cat_index]
		match gesture_mode:
			"pending":
				# 移動 <= 10px：觸發原本的「點擊翻滾一圈＋愛心＋溫柔短句」
				var line := GameManager.interact_with_cat(String(rc["cat_id"]))
				_trigger_cat_roll(rc, true)
				rc["speech_text"] = line if randf() < 0.6 else "呼嚕嚕～好舒服！"
				rc["speech_timer"] = 2.6
			"pet":
				_end_petting(rc)
				return
			"drag":
				var snap_slot: int = _find_nearest_placed_slot(rc["pos"])
				if snap_slot != -1:
					_enter_furniture_interaction(rc, snap_slot)
					var target_p: Vector2 = SLOT_POSITIONS[snap_slot]
					_spawn_burst(target_p + Vector2(0, -45), 8, false)
				else:
					# 空地放開：平滑落回圍欄安全區並恢復自由散步
					rc["jump_start"] = rc["pos"]
					rc["jump_end"] = _clamp_to_safe_yard(rc["pos"])
					rc["jump_t"] = 0.0
					rc["state"] = "fall_back"
					rc["speech_text"] = "喵～安全降落！"
					rc["speech_timer"] = 1.6

	hover_magnet_slot = -1
	gesture_mode = "none"
	active_pointer_down = false
	active_cat_index = -1

# ==============================================================================
# 粒子特效工具
# ==============================================================================
func _spawn_fx(pos: Vector2, symbol: String, color: Color, size: float, vel: Vector2, life: float) -> void:
	fx_particles.append({
		"pos": pos,
		"vel": vel,
		"symbol": symbol,
		"color": color,
		"size": size,
		"life": life,
		"max_life": life
	})

func _spawn_burst(pos: Vector2, count: int, include_sparkles: bool) -> void:
	var colors := [Color("#ff6b81"), Color("#ff99ac"), Color("#ffd166")]
	for i in range(count):
		var sym := "✨" if (include_sparkles and i % 2 == 0) else "♥"
		_spawn_fx(
			pos + Vector2(randf_range(-26, 26), randf_range(-18, 12)),
			sym,
			colors[i % colors.size()],
			randf_range(20, 28),
			Vector2(randf_range(-48, 48), randf_range(-105, -55)),
			randf_range(0.75, 1.15)
		)

func _update_fx_particles(delta: float) -> void:
	for i in range(fx_particles.size() - 1, -1, -1):
		var p: Dictionary = fx_particles[i]
		p["pos"] = p["pos"] + p["vel"] * delta
		p["life"] = float(p["life"]) - delta
		if float(p["life"]) <= 0.0:
			fx_particles.remove_at(i)

# ==============================================================================
# 商店、圖鑑、音效按鈕與 HUD（完整保留原有功能）
# ==============================================================================
func _open_shop_panel() -> void:
	for child in shop_list.get_children():
		child.queue_free()

	for f in GameManager.get_all_furnitures_sorted():
		var card := PanelContainer.new()
		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 16)
		margin.add_theme_constant_override("margin_right", 16)
		margin.add_theme_constant_override("margin_top", 14)
		margin.add_theme_constant_override("margin_bottom", 14)
		card.add_child(margin)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 16)
		margin.add_child(hbox)

		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(96, 96)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = _get_texture(f.texture_path)
		hbox.add_child(icon)

		var vbox := VBoxContainer.new()
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_theme_constant_override("separation", 6)
		hbox.add_child(vbox)

		var name_lbl := Label.new()
		name_lbl.text = "%s  （%d 魚乾）" % [f.display_name, f.price]
		name_lbl.add_theme_font_size_override("font_size", 24)
		vbox.add_child(name_lbl)

		var desc_lbl := Label.new()
		desc_lbl.text = f.description
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_font_size_override("font_size", 18)
		desc_lbl.add_theme_color_override("font_color", Color("#555555"))
		vbox.add_child(desc_lbl)

		var btn := Button.new()
		btn.add_theme_font_size_override("font_size", 22)
		if GameManager.is_furniture_owned(f.id):
			btn.text = "已擺放在家園中"
			btn.disabled = true
		else:
			btn.text = "花費 %d 魚乾購買" % f.price
			btn.disabled = GameManager.fish_count < f.price
			btn.pressed.connect(_on_buy_furniture.bind(f.id))
		vbox.add_child(btn)

		shop_list.add_child(card)

	shop_panel.visible = true

func _on_buy_furniture(furniture_id: String) -> void:
	var res := GameManager.buy_and_place_furniture(furniture_id)
	if res.get("ok", false):
		var f: FurnitureData = res["furniture"]
		var new_cats: Array = res.get("new_cats", [])
		shop_panel.visible = false
		_sync_roaming_cats()
		if not new_cats.is_empty():
			var c: CatData = new_cats[0]
			_show_toast("擺放「%s」成功！%s 入住家園並解鎖圖鑑啦！" % [f.display_name, c.display_name])
		else:
			_show_toast("已將「%s」擺放到家園中！" % f.display_name)
		_refresh_hud()
	else:
		_show_toast("小魚乾不夠，快去玩「貓掌拍飛魚」賺取吧！")

func _open_dex_panel() -> void:
	for child in dex_list.get_children():
		child.queue_free()

	for c in GameManager.cats.values():
		var is_collected := GameManager.collected_cats.has(c.id)
		var card := PanelContainer.new()
		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 16)
		margin.add_theme_constant_override("margin_right", 16)
		margin.add_theme_constant_override("margin_top", 14)
		margin.add_theme_constant_override("margin_bottom", 14)
		card.add_child(margin)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 16)
		margin.add_child(hbox)

		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(92, 92)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = _get_texture(c.texture_path)
		if not is_collected:
			icon.modulate = Color(0.15, 0.15, 0.15, 0.35)
		hbox.add_child(icon)

		var vbox := VBoxContainer.new()
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_theme_constant_override("separation", 6)
		hbox.add_child(vbox)

		var title_lbl := Label.new()
		title_lbl.add_theme_font_size_override("font_size", 24)
		if is_collected:
			var pets: int = int(GameManager.collected_cats[c.id])
			title_lbl.text = "%s（已入住）  互動次數：%d" % [c.display_name, pets]
		else:
			title_lbl.text = "???（尚未入住）"
			title_lbl.add_theme_color_override("font_color", Color("#777777"))
		vbox.add_child(title_lbl)

		var info_lbl := Label.new()
		info_lbl.add_theme_font_size_override("font_size", 18)
		info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info_lbl.add_theme_color_override("font_color", Color("#555555"))
		if is_collected:
			info_lbl.text = c.description
		else:
			var req_fid: String = c.required_tags[0] if c.required_tags.size() > 0 else ""
			var req_name: String = "特定家具"
			if GameManager.furnitures.has(req_fid):
				var req_furn: FurnitureData = GameManager.furnitures[req_fid]
				req_name = req_furn.display_name
			info_lbl.text = "入住條件：在商店購買並擺放「%s」" % req_name
		vbox.add_child(info_lbl)

		dex_list.add_child(card)

	dex_panel.visible = true

func _refresh_hud() -> void:
	fish_label.text = "小魚乾：%d" % GameManager.fish_count
	dex_count_label.text = "圖鑑：%d / %d" % [GameManager.collected_cats.size(), GameManager.cats.size()]

func _show_toast(msg: String) -> void:
	toast_label.text = msg
	toast_panel.visible = true
	toast_timer = 3.2

func _on_fish_changed(_new_amount: int) -> void:
	_refresh_hud()

func _on_home_updated() -> void:
	_refresh_hud()
	queue_redraw()

func _on_mute_button_pressed() -> void:
	purr_audio.set_muted(not purr_audio.is_muted)
	mute_button.text = "音效：關" if purr_audio.is_muted else "音效：開"

func _on_play_button_pressed() -> void:
	purr_audio.set_purring(false)
	get_tree().change_scene_to_file("res://scenes/minigames/paw_fish/paw_fish.tscn")

func _on_shop_button_pressed() -> void:
	_open_shop_panel()

func _on_dex_button_pressed() -> void:
	_open_dex_panel()

func _on_shop_close_pressed() -> void:
	shop_panel.visible = false

func _on_dex_close_pressed() -> void:
	dex_panel.visible = false

# ==============================================================================
# 主繪製流程（Y 軸景深排序＋分層微動畫貓咪＋磁吸高亮）
# ==============================================================================
func _draw() -> void:
	if bg_texture != null:
		draw_texture_rect(bg_texture, Rect2(0, 0, 720, 1280), false)
	else:
		draw_rect(Rect2(0, 0, 720, 1280), Color("#f7f7f4"))

	var font := ThemeDB.fallback_font

	# 1. 空槽位提示
	for slot_type in SLOT_POSITIONS.keys():
		if GameManager.get_equipped_furniture(slot_type) == null:
			_draw_empty_slot(SLOT_POSITIONS[slot_type], font)

	# 2. 合併家具與貓咪進行 Y 軸景深排序（被拖曳、跳台上的貓排在最前層）
	var draw_queue: Array[Dictionary] = []
	for slot_type in SLOT_POSITIONS.keys():
		var f := GameManager.get_equipped_furniture(slot_type)
		if f != null:
			draw_queue.append({
				"kind": "furniture",
				"y": SLOT_POSITIONS[slot_type].y,
				"slot_key": int(slot_type),
				"pos": SLOT_POSITIONS[slot_type],
				"data": f
			})

	for rc in roaming_cats:
		var state: String = String(rc["state"])
		var sort_y: float = float(rc["pos"].y)
		if state == "dragged":
			sort_y = 2000.0
		elif state in ["interact_box", "interact_tower", "jump_tower"]:
			var sk: int = int(rc["target_slot"])
			if SLOT_POSITIONS.has(sk):
				sort_y = SLOT_POSITIONS[sk].y + 8.0
		draw_queue.append({"kind": "cat", "y": sort_y, "data": rc})

	draw_queue.sort_custom(func(a, b) -> bool: return float(a["y"]) < float(b["y"]))

	for entry in draw_queue:
		if entry["kind"] == "furniture":
			var is_magnet: bool = (int(entry["slot_key"]) == hover_magnet_slot and gesture_mode == "drag")
			_draw_furniture(entry["pos"], entry["data"], is_magnet, font)
		else:
			_draw_layered_doodle_cat(entry["data"], font)

	# 3. 氣泡與粒子特效（最上層）
	for rc in roaming_cats:
		if float(rc["speech_timer"]) > 0.0:
			var p: Vector2 = rc["pos"]
			_draw_speech_bubble(p + Vector2(0, -104), String(rc["speech_text"]), font)

	for p in fx_particles:
		var alpha: float = clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		var col: Color = p["color"]
		col.a = alpha
		draw_string(font, p["pos"] + Vector2(-18, 10), String(p["symbol"]), HORIZONTAL_ALIGNMENT_CENTER, 36, int(p["size"]), col)

func _draw_empty_slot(pos: Vector2, font: Font) -> void:
	var diamond := PackedVector2Array([
		pos + Vector2(0, -26),
		pos + Vector2(54, 0),
		pos + Vector2(0, 26),
		pos + Vector2(-54, 0)
	])
	draw_colored_polygon(diamond, Color(1, 1, 1, 0.85))
	var outline := diamond.duplicate()
	outline.append(diamond[0])
	draw_polyline(outline, Color(0.2, 0.2, 0.2, 0.4), 2.5, true)
	draw_string(font, pos + Vector2(-46, 6), "+ 買家具", HORIZONTAL_ALIGNMENT_CENTER, 92, 17, Color("#444444"))

func _draw_furniture(pos: Vector2, f: FurnitureData, is_magnet: bool, font: Font) -> void:
	# 拖曳靠近家具時，顯示發光提示光環並微微放大
	if is_magnet:
		var pulse: float = 1.0 + sin(anim_clock * 12.0) * 0.06
		draw_set_transform(pos + Vector2(0, 10), 0.0, Vector2(1.0, 0.55))
		draw_circle(Vector2.ZERO, 88.0 * pulse, Color(1.0, 0.86, 0.42, 0.35))
		draw_arc(Vector2.ZERO, 88.0 * pulse, 0, TAU, 32, Color("#f4a261"), 4.0, true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	draw_set_transform(pos + Vector2(0, 26), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, 56, SHADOW)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	var tex := _get_texture(f.texture_path)
	if tex != null:
		var tex_sz := tex.get_size()
		var target_max: float = 172.0 if f.slot_type == FurnitureData.SlotType.HIGH else 138.0
		if is_magnet:
			target_max *= 1.09
		var scale_factor: float = target_max / maxf(tex_sz.x, tex_sz.y)
		var draw_sz := tex_sz * scale_factor
		var draw_pos := pos - Vector2(draw_sz.x * 0.5, draw_sz.y * 0.68)
		var tint := Color(1.05, 1.02, 0.92, 1.0) if is_magnet else Color.WHITE
		draw_texture_rect(tex, Rect2(draw_pos, draw_sz), false, tint)

	draw_string(font, pos + Vector2(-72, 54), f.display_name, HORIZONTAL_ALIGNMENT_CENTER, 144, 17, INK)

# ==============================================================================
# 分層繪製塗鴉貓咪（身體、尾巴、頭、左右耳、眼睛表情各自獨立控制）
# ==============================================================================
func _draw_layered_doodle_cat(rc: Dictionary, font: Font) -> void:
	var cid: String = String(rc["cat_id"])
	var c: CatData = GameManager.cats.get(cid, null)
	if c == null:
		return

	var state: String = String(rc["state"])
	var pos: Vector2 = rc["pos"]
	var facing: float = 1.0 if bool(rc["facing_right"]) else -1.0

	# 1. 躲進紙箱模式：只露出一顆可愛貓頭左右張望！
	if state == "interact_box":
		var peek_bob: float = sin(anim_clock * 3.2) * 2.5
		draw_set_transform(pos + Vector2(0, -18 + peek_bob), 0.0, Vector2(facing, 1.0))
		_draw_cat_head_and_ears(rc, c, state)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_string(font, pos + Vector2(-42, 46), c.display_name, HORIZONTAL_ALIGNMENT_CENTER, 84, 16, INK)
		return

	# 2. 計算姿態變形（無單調彈跳！改為走路輕搖、翻滾旋轉、打盹壓扁、拖曳拉長）
	var rot: float = 0.0
	var sc: Vector2 = Vector2(1.0, 1.0)
	var body_y_offset: float = 0.0

	match state:
		"walk", "go_furniture":
			rot = sin(float(rc["walk_phase"])) * 0.08
			var step_stretch: float = sin(float(rc["walk_phase"]) * 2.0) * 0.03
			sc = Vector2(1.0 + step_stretch, 1.0 - step_stretch)
		"roll":
			var rp: float = float(rc["roll_progress"])
			rot = rp * TAU * facing
			var squish: float = sin(rp * PI * 2.0) * 0.12
			sc = Vector2(1.0 + squish, 1.0 - squish)
			body_y_offset = -10.0 * sin(rp * PI)
		"sleep":
			var breathe: float = sin(anim_clock * 2.2) * 0.04
			sc = Vector2(1.14 + breathe, 0.78 - breathe * 0.7)
			body_y_offset = 6.0
		"petted":
			var purr_heave: float = sin(anim_clock * 6.5) * 0.05
			sc = Vector2(1.06 + purr_heave, 0.94 - purr_heave)
		"dragged":
			rot = float(rc["drag_sway"])
			sc = Vector2(0.86, 1.24) # 被拎起來稍微垂直拉長的軟萌感
			body_y_offset = -6.0
		_:
			var idle_b: float = sin(anim_clock * 3.4 + pos.x * 0.01) * 0.025
			sc = Vector2(1.0 - idle_b, 1.0 + idle_b)

	# 腳下淡淡陰影（拖曳時略縮小淡化）
	var sh_scale: float = 0.72 if state == "dragged" else 1.0
	draw_set_transform(pos + Vector2(0, 6), 0.0, Vector2(sh_scale, 0.42 * sh_scale))
	draw_circle(Vector2.ZERO, 36.0, SHADOW)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 進入貓咪局部座標（以中心為翻滾與縮放軸心）
	var pivot := pos + Vector2(0, -28 + body_y_offset)
	draw_set_transform(pivot, rot, Vector2(sc.x * facing, sc.y))

	# 分層 A：獨立搖擺尾巴（以尾根為軸心）
	_draw_cat_tail(rc, c)

	# 分層 B：圓滾滾豆子身體＋斑紋＋小腳腳
	_draw_cat_body_and_paws(rc, c, state)

	# 分層 C：頭部＋獨立抖動左右耳＋自動眨眼／表情臉部
	draw_set_transform(pivot + Vector2(12.0 * facing * sc.x, -12.0 * sc.y).rotated(rot), rot, Vector2(sc.x * facing, sc.y))
	_draw_cat_head_and_ears(rc, c, state)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 名牌（被拖曳時隱藏以免干擾視覺）
	if state != "dragged":
		draw_string(font, pos + Vector2(-42, 28), c.display_name, HORIZONTAL_ALIGNMENT_CENTER, 84, 16, INK)

func _draw_cat_tail(rc: Dictionary, c: CatData) -> void:
	var sway: float = sin(float(rc["tail_phase"])) * 14.0
	var root := Vector2(-26, 2)
	var mid := Vector2(-42, -10 + sway * 0.45)
	var tip := Vector2(-38 + sway * 0.4, -30 + sway * 0.35)
	var pts := PackedVector2Array([root, mid, tip])
	draw_polyline(pts, INK, 15.0, true)
	draw_polyline(pts, c.primary_color, 8.5, true)
	draw_circle(tip, 4.5, c.primary_color)

func _draw_cat_body_and_paws(rc: Dictionary, c: CatData, state: String) -> void:
	var cid: String = c.id
	var stride: float = sin(float(rc["walk_phase"])) * 4.5 if state in ["walk", "go_furniture"] else 0.0
	var dangle: float = 8.0 if state == "dragged" else 0.0

	# 四隻小腳腳（先畫後腳）
	var paw_col: Color = c.secondary_color if cid == "black" else c.primary_color
	for paw_pos in [
		Vector2(-16 - stride, 22 + dangle),
		Vector2(14 + stride, 22 + dangle)
	]:
		draw_circle(paw_pos, 8.5, paw_col)
		draw_arc(paw_pos, 8.5, 0, TAU, 16, INK, 3.2, true)

	# 圓潤塗鴉豆子身體
	var body_rect := Rect2(-30, -14, 58, 36)
	draw_circle(Vector2(-12, 4), 19, c.primary_color)
	draw_circle(Vector2(10, 4), 19, c.primary_color)
	draw_rect(Rect2(-12, -15, 22, 38), c.primary_color)

	# 花色細節
	if cid == "orange":
		draw_circle(Vector2(4, 12), 11, c.secondary_color)
		draw_line(Vector2(-18, -12), Vector2(-14, -2), Color("#d97736"), 4.0, true)
		draw_line(Vector2(-8, -13), Vector2(-5, -3), Color("#d97736"), 4.0, true)
	elif cid == "calico":
		draw_circle(Vector2(-16, -2), 9, Color("#f4a261"))
		draw_circle(Vector2(-6, 8), 6.5, Color("#495057"))
	elif cid == "black":
		draw_circle(Vector2(14, 10), 12, Color.WHITE)

	# 身體外框線（俐落黑線塗鴉感）
	draw_arc(Vector2(-12, 4), 19, PI * 0.5, PI * 1.5, 18, INK, 3.5, true)
	draw_arc(Vector2(10, 4), 19, -PI * 0.5, PI * 0.5, 18, INK, 3.5, true)
	draw_line(Vector2(-12, -15), Vector2(10, -15), INK, 3.5, true)
	draw_line(Vector2(-12, 23), Vector2(10, 23), INK, 3.5, true)

	# 前腳
	for paw_pos in [
		Vector2(-10 + stride, 24 + dangle),
		Vector2(18 - stride, 24 + dangle)
	]:
		draw_circle(paw_pos, 8.5, paw_col)
		draw_arc(paw_pos, 8.5, 0, TAU, 16, INK, 3.2, true)
	# 防止未使用變數警告
	if body_rect.size.x < 0:
		pass

func _draw_cat_head_and_ears(rc: Dictionary, c: CatData, state: String) -> void:
	var cid: String = c.id
	var ear_t: float = float(rc["ear_twitch_timer"])
	var twitch_side: int = int(rc["ear_twitch_side"])
	var twitch_angle: float = sin((ear_t / 0.24) * PI) * 0.34 if ear_t > 0.0 else 0.0

	# 左耳（以耳根為旋轉支點）
	var l_angle: float = -twitch_angle if twitch_side == -1 else 0.0
	var l_ear_col: Color = Color("#f4a261") if cid == "calico" else c.primary_color
	_draw_single_ear(Vector2(-15, -16), l_angle, -1.0, l_ear_col)

	# 右耳（以耳根為旋轉支點）
	var r_angle: float = twitch_angle if twitch_side == 1 else 0.0
	var r_ear_col: Color = Color("#495057") if cid == "calico" else c.primary_color
	_draw_single_ear(Vector2(15, -16), r_angle, 1.0, r_ear_col)

	# 圓圓塗鴉頭
	draw_circle(Vector2.ZERO, 24.0, c.primary_color)
	if cid == "orange":
		draw_line(Vector2(-4, -22), Vector2(-3, -12), Color("#d97736"), 3.5, true)
		draw_line(Vector2(3, -22), Vector2(3, -13), Color("#d97736"), 3.5, true)
	elif cid == "black":
		draw_colored_polygon(PackedVector2Array([Vector2(0, -4), Vector2(-16, 18), Vector2(16, 18)]), Color.WHITE)
	draw_arc(Vector2.ZERO, 24.0, 0, TAU, 28, INK, 3.6, true)

	# 臉頰腮紅（撫摸、滿足打盹或翻滾時微微泛紅）
	var blush_alpha: float = 0.65 if state in ["petted", "roll"] else (0.45 if state == "sleep" else 0.22)
	draw_circle(Vector2(-13, 5), 5.0, Color(1.0, 0.58, 0.66, blush_alpha))
	draw_circle(Vector2(13, 5), 5.0, Color(1.0, 0.58, 0.66, blush_alpha))

	# 眼睛分層（依狀態與自動眨眼切換）
	var is_blinking: bool = float(rc["blink_timer"]) > 0.0
	if state == "petted" or (state == "sleep" and String(rc["interact_kind"]) == "soft_cushion"):
		# 開心彎彎瞇眼 (^ ^)
		draw_arc(Vector2(-8, 0), 5.0, PI + 0.3, TAU - 0.3, 12, INK, 3.0, true)
		draw_arc(Vector2(9, 0), 5.0, PI + 0.3, TAU - 0.3, 12, INK, 3.0, true)
	elif state == "sleep" or is_blinking:
		# 閉眼微笑弧線 (u u)
		draw_arc(Vector2(-8, -2), 4.5, 0.25, PI - 0.25, 10, INK, 2.8, true)
		draw_arc(Vector2(9, -2), 4.5, 0.25, PI - 0.25, 10, INK, 2.8, true)
	elif state == "dragged":
		# 被抓起時可愛的驚訝圓眼
		draw_circle(Vector2(-8, -2), 4.8, Color.WHITE)
		draw_circle(Vector2(9, -2), 4.8, Color.WHITE)
		draw_arc(Vector2(-8, -2), 4.8, 0, TAU, 14, INK, 2.6, true)
		draw_arc(Vector2(9, -2), 4.8, 0, TAU, 14, INK, 2.6, true)
		draw_circle(Vector2(-8, -2), 2.0, INK)
		draw_circle(Vector2(9, -2), 2.0, INK)
	else:
		# 經典極簡黑豆豆眼＋高光
		draw_circle(Vector2(-8, -2), 3.6, INK)
		draw_circle(Vector2(9, -2), 3.6, INK)
		draw_circle(Vector2(-9.2, -3.2), 1.3, Color.WHITE)
		draw_circle(Vector2(7.8, -3.2), 1.3, Color.WHITE)

	# 可愛貓咪小嘴 (w) 與小鬍鬚
	draw_arc(Vector2(-2.5, 4), 3.2, 0.1, PI - 0.1, 8, INK, 2.4, true)
	draw_arc(Vector2(3.5, 4), 3.2, 0.1, PI - 0.1, 8, INK, 2.4, true)
	draw_line(Vector2(-21, 1), Vector2(-31, -1), INK, 2.2, true)
	draw_line(Vector2(-21, 6), Vector2(-30, 8), INK, 2.2, true)
	draw_line(Vector2(21, 1), Vector2(31, -1), INK, 2.2, true)
	draw_line(Vector2(21, 6), Vector2(30, 8), INK, 2.2, true)

func _draw_single_ear(root: Vector2, rot_angle: float, side: float, fill_col: Color) -> void:
	var pts := PackedVector2Array([
		Vector2(-7.0 * side, 4.0).rotated(rot_angle) + root,
		Vector2(2.0 * side, -16.0).rotated(rot_angle) + root,
		Vector2(9.0 * side, 5.0).rotated(rot_angle) + root
	])
	draw_colored_polygon(pts, fill_col)
	draw_polyline(pts, INK, 3.4, true)

func _draw_speech_bubble(pos: Vector2, text: String, font: Font) -> void:
	var box_w: float = clampf(text.length() * 21.0 + 36.0, 170.0, 360.0)
	var box_h: float = 52.0
	var bx: float = clampf(pos.x - box_w * 0.5, 18.0, 702.0 - box_w)
	var by: float = clampf(pos.y - box_h, 126.0, 1020.0)
	var rect := Rect2(bx, by, box_w, box_h)

	draw_rect(rect, Color.WHITE)
	draw_rect(rect, INK, false, 3.0, true)
	draw_string(font, Vector2(bx + 12, by + 34), text, HORIZONTAL_ALIGNMENT_CENTER, box_w - 24, 19, INK)
