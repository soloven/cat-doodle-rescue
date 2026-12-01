extends Node2D

const INK := Color("#232323")
const TARGET_FISH_COUNT := 10
const COMPLETION_BONUS_FISH := 15
const PAW_HOME_POS := Vector2(360, 1210)
const CAT_TEX_PATH := "res://assets/sprites/cats/orange.png"

var caught_count: int = 0
var earned_fish: int = 0
var is_playing: bool = true
var anim_clock: float = 0.0
var spawn_timer: float = 0.45

# 場上物件：每個物件為 Dictionary
var items: Array[Dictionary] = []
# 特效粒子（星星、愛心、煙火）
var particles: Array[Dictionary] = []
# 漂浮文字
var floating_texts: Array[Dictionary] = []

# 貓掌伸出拍擊狀態
var paw_target: Vector2 = PAW_HOME_POS
var paw_pos: Vector2 = PAW_HOME_POS
var paw_strike_timer: float = 0.0
const PAW_STRIKE_DURATION := 0.24

# 點到干擾物時的可愛驚訝反應
var surprise_timer: float = 0.0
var surprise_text: String = ""
var cat_texture: Texture2D = null

# 過關煙火計時器
var firework_timer: float = 0.0

@onready var progress_label: Label = $UI/TopBar/Margin/VBox/HBox/ProgressLabel
@onready var fish_label: Label = $UI/TopBar/Margin/VBox/HBox/FishLabel
@onready var progress_bar: ProgressBar = $UI/TopBar/Margin/VBox/ProgressBar
@onready var back_btn_small: Button = $UI/BackSmallButton
@onready var win_panel: PanelContainer = $UI/WinPanel
@onready var win_detail: Label = $UI/WinPanel/Margin/VBox/DetailLabel

func _ready() -> void:
	randomize()
	if ResourceLoader.exists(CAT_TEX_PATH):
		cat_texture = load(CAT_TEX_PATH) as Texture2D
	_start_game()

func _start_game() -> void:
	caught_count = 0
	earned_fish = 0
	is_playing = true
	spawn_timer = 0.35
	items.clear()
	particles.clear()
	floating_texts.clear()
	paw_pos = PAW_HOME_POS
	paw_target = PAW_HOME_POS
	paw_strike_timer = 0.0
	surprise_timer = 0.0
	win_panel.visible = false
	back_btn_small.visible = true
	_update_hud()
	# 開場先生成 2 條魚讓畫面立刻熱鬧起來
	_spawn_item(true)
	_spawn_item(true)

func _unhandled_input(event: InputEvent) -> void:
	if not is_playing:
		return

	var tap_pos := Vector2(-1, -1)
	if event is InputEventScreenTouch and event.pressed:
		tap_pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		tap_pos = event.position

	if tap_pos.x < 0 or tap_pos.y < 145:
		return

	_trigger_paw_strike(tap_pos)

func _trigger_paw_strike(tap_pos: Vector2) -> void:
	paw_target = tap_pos
	paw_strike_timer = PAW_STRIKE_DURATION

	# 從最上層往回檢查是否點到物件（寬鬆友善的點擊半徑，適合小朋友）
	for i in range(items.size() - 1, -1, -1):
		var it := items[i]
		if it["bounced"]:
			continue
		var hit_r: float = it["radius"] + 28.0
		if tap_pos.distance_to(it["pos"]) <= hit_r:
			if it["is_fish"]:
				_on_hit_fish(i)
			else:
				_on_hit_distractor(i)
			return

func _on_hit_fish(index: int) -> void:
	var it := items[index]
	var pos: Vector2 = it["pos"]
	var reward: int = it["reward"]
	var is_gold: bool = (it["kind"] == "golden_tuna")
	items.remove_at(index)

	caught_count += 1
	earned_fish += reward
	_update_hud()

	# 星星與愛心特效
	_spawn_celebration_burst(pos, 12 if is_gold else 8, is_gold)
	var label_txt := "黃金鮪魚！+%d 魚乾" % reward if is_gold else "+%d 魚乾" % reward
	var label_col := Color("#d97706") if is_gold else Color("#e76f51")
	_spawn_floating_text(label_txt, pos + Vector2(0, -30), label_col)

	if caught_count >= TARGET_FISH_COUNT:
		_trigger_victory()

func _on_hit_distractor(index: int) -> void:
	var it := items[index]
	it["bounced"] = true
	it["vel"] = Vector2(randf_range(-260, 260), -420)
	it["rot_speed"] = randf_range(-9.0, 9.0)

	# 不扣分！只觸發貓咪可愛的驚訝反應
	surprise_timer = 1.65
	if it["kind"] == "cucumber":
		surprise_text = "喵！？小黃瓜嚇我一跳！"
	else:
		surprise_text = "喵嗚～破鞋不能吃啦！"
	_spawn_floating_text("嚇一跳喵！", it["pos"] + Vector2(0, -32), Color("#577590"))

func _trigger_victory() -> void:
	is_playing = false
	items.clear()
	back_btn_small.visible = false

	var total_fish := earned_fish + COMPLETION_BONUS_FISH
	GameManager.add_fish(total_fish)

	win_detail.text = "太棒了！集滿 10 條魚囉！\n\n拍魚獎勵：%d 條\n過關禮物：+%d 條\n共獲得：%d 條小魚乾！" % [
		earned_fish,
		COMPLETION_BONUS_FISH,
		total_fish
	]
	win_panel.visible = true
	firework_timer = 0.05
	_spawn_firework(Vector2(200, 320))
	_spawn_firework(Vector2(520, 360))

func _process(delta: float) -> void:
	anim_clock += delta
	_update_paw(delta)
	_update_particles(delta)
	_update_floating_texts(delta)

	if surprise_timer > 0.0:
		surprise_timer = maxf(0.0, surprise_timer - delta)

	if is_playing:
		spawn_timer -= delta
		if spawn_timer <= 0.0:
			_spawn_item(false)
			spawn_timer = randf_range(0.75, 1.15)
		_update_items(delta)
	else:
		# 過關煙火與愛心持續慶祝
		firework_timer -= delta
		if firework_timer <= 0.0:
			_spawn_firework(Vector2(randf_range(120, 600), randf_range(200, 560)))
			firework_timer = randf_range(0.45, 0.85)

	queue_redraw()

func _update_paw(delta: float) -> void:
	if paw_strike_timer > 0.0:
		paw_strike_timer = maxf(0.0, paw_strike_timer - delta)
		var t := 1.0 - (paw_strike_timer / PAW_STRIKE_DURATION)
		var strike_curve := sin(t * PI) # 0 -> 1 -> 0 快速伸出再縮回
		paw_pos = PAW_HOME_POS.lerp(paw_target, strike_curve)
	else:
		var sway := sin(anim_clock * 3.0) * 26.0
		paw_pos = PAW_HOME_POS + Vector2(sway, 0)

func _spawn_item(force_fish: bool) -> void:
	var roll := randf()
	var kind := "dried_fish"
	var is_fish := true
	var reward := 3
	var radius := 42.0

	if not force_fish and roll > 0.78:
		is_fish = false
		reward = 0
		kind = "cucumber" if randf() < 0.5 else "old_shoe"
		radius = 40.0
	elif roll < 0.25:
		kind = "golden_tuna"
		reward = 6
		radius = 48.0

	# 一半從上方緩慢飄落，一半從左右側可愛跳出
	var from_side := randf() < 0.45
	var pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var gravity := 0.0

	if from_side:
		var from_left := randf() < 0.5
		pos = Vector2(-30 if from_left else 750, randf_range(420, 760))
		vel = Vector2(randf_range(170, 250) * (1.0 if from_left else -1.0), randf_range(-420, -320))
		gravity = 420.0
	else:
		pos = Vector2(randf_range(95, 625), 140)
		vel = Vector2(randf_range(-35, 35), randf_range(125, 195))
		gravity = 0.0

	items.append({
		"kind": kind,
		"is_fish": is_fish,
		"reward": reward,
		"radius": radius,
		"pos": pos,
		"vel": vel,
		"gravity": gravity,
		"sway_seed": randf() * TAU,
		"rot": 0.0,
		"rot_speed": randf_range(-1.2, 1.2),
		"bounced": false
	})

func _update_items(delta: float) -> void:
	for i in range(items.size() - 1, -1, -1):
		var it := items[i]
		if it["bounced"]:
			it["vel"].y += 980.0 * delta
		elif it["gravity"] > 0.0:
			it["vel"].y += it["gravity"] * delta
		else:
			it["pos"].x += sin(anim_clock * 2.5 + it["sway_seed"]) * 38.0 * delta

		it["pos"] += it["vel"] * delta
		it["rot"] += it["rot_speed"] * delta

		if it["pos"].y > 1340 or it["pos"].x < -120 or it["pos"].x > 840:
			items.remove_at(i)

func _spawn_celebration_burst(pos: Vector2, count: int, is_gold: bool) -> void:
	var palette := [Color("#ffd166"), Color("#ff6b81"), Color("#f4a261")] if is_gold else [Color("#ff6b81"), Color("#ffd166"), Color("#74c0fc")]
	for i in range(count):
		var angle := (TAU / count) * i + randf_range(-0.2, 0.2)
		var speed := randf_range(120, 260)
		particles.append({
			"pos": pos,
			"vel": Vector2(cos(angle), sin(angle)) * speed,
			"shape": "heart" if (i % 2 == 0) else "star",
			"color": palette[i % palette.size()],
			"size": randf_range(14, 22),
			"life": randf_range(0.55, 0.9),
			"max_life": 0.9
		})

func _spawn_firework(pos: Vector2) -> void:
	var palette := [Color("#ff6b81"), Color("#ffd166"), Color("#74c0fc"), Color("#80ed99"), Color("#c77dff")]
	var count := 16
	for i in range(count):
		var angle := (TAU / count) * i + randf_range(-0.15, 0.15)
		var speed := randf_range(140, 320)
		particles.append({
			"pos": pos,
			"vel": Vector2(cos(angle), sin(angle)) * speed,
			"shape": "heart" if (i % 3 == 0) else "star",
			"color": palette[i % palette.size()],
			"size": randf_range(14, 24),
			"life": randf_range(0.75, 1.15),
			"max_life": 1.15
		})

func _spawn_floating_text(text: String, pos: Vector2, color: Color) -> void:
	floating_texts.append({
		"text": text,
		"pos": pos,
		"color": color,
		"life": 0.95
	})

func _update_particles(delta: float) -> void:
	for i in range(particles.size() - 1, -1, -1):
		var p := particles[i]
		p["vel"].y += 220.0 * delta
		p["pos"] += p["vel"] * delta
		p["life"] -= delta
		if p["life"] <= 0.0:
			particles.remove_at(i)

func _update_floating_texts(delta: float) -> void:
	for i in range(floating_texts.size() - 1, -1, -1):
		var ft := floating_texts[i]
		ft["pos"].y -= 70.0 * delta
		ft["life"] -= delta
		if ft["life"] <= 0.0:
			floating_texts.remove_at(i)

func _update_hud() -> void:
	progress_label.text = "拍魚進度：%d / %d" % [caught_count, TARGET_FISH_COUNT]
	fish_label.text = "已獲魚乾：%d" % earned_fish
	progress_bar.max_value = TARGET_FISH_COUNT
	progress_bar.value = caught_count

func _draw() -> void:
	# 1. 白紙極簡塗鴉天空／池塘背景
	draw_rect(Rect2(0, 0, 720, 1280), Color("#f8f8f5"))
	# 柔和塗鴉波浪線裝飾
	for wy in [320, 620, 920]:
		var pts := PackedVector2Array()
		for x in range(0, 760, 40):
			pts.append(Vector2(x, wy + sin(x * 0.02 + anim_clock * 1.5 + wy) * 8.0))
		draw_polyline(pts, Color(0.2, 0.2, 0.2, 0.07), 3.0, true)

	# 2. 繪製空中飄落／跳出的魚與干擾物
	for it in items:
		_draw_game_item(it)

	# 3. 繪製下方伸出的可愛塗鴉貓掌
	_draw_cat_paw()

	# 4. 繪製干擾物驚訝貓咪反應泡泡
	if surprise_timer > 0.0:
		_draw_surprise_cat()

	# 5. 繪製星星／愛心／煙火特效
	var font := ThemeDB.fallback_font
	for p in particles:
		var alpha: float = clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		var col: Color = p["color"]
		col.a = alpha
		var sym := "♥" if p["shape"] == "heart" else "★"
		draw_string(font, p["pos"] + Vector2(-12, 8), sym, HORIZONTAL_ALIGNMENT_CENTER, 24, int(p["size"]), col)

	# 6. 漂浮分數文字
	for ft in floating_texts:
		draw_string(font, ft["pos"] + Vector2(-120, 0), ft["text"], HORIZONTAL_ALIGNMENT_CENTER, 240, 28, ft["color"])

func _draw_game_item(it: Dictionary) -> void:
	var pos: Vector2 = it["pos"]
	var kind: String = it["kind"]
	draw_set_transform(pos, it["rot"], Vector2.ONE)

	match kind:
		"dried_fish":
			# 可愛塗鴉小魚乾（淡藍白底黑線）
			draw_colored_polygon(PackedVector2Array([Vector2(-32, 0), Vector2(-48, -16), Vector2(-48, 16)]), Color("#d8ecf8"))
			draw_polyline(PackedVector2Array([Vector2(-32, 0), Vector2(-48, -16), Vector2(-48, 16), Vector2(-32, 0)]), INK, 3.0, true)
			draw_set_transform(pos, it["rot"], Vector2(1.4, 0.85))
			draw_circle(Vector2.ZERO, 26, Color("#e8f4fc"))
			draw_arc(Vector2.ZERO, 26, 0, TAU, 24, INK, 3.2, true)
			draw_set_transform(pos, it["rot"], Vector2.ONE)
			draw_circle(Vector2(18, -5), 4.2, INK)
			draw_arc(Vector2(14, 4), 6, 0.2, PI - 0.2, 10, INK, 2.2, true)

		"golden_tuna":
			# 閃亮黃金鮪魚
			var glow := 1.0 + sin(anim_clock * 10.0) * 0.08
			draw_circle(Vector2.ZERO, 54 * glow, Color(1.0, 0.85, 0.3, 0.28))
			draw_colored_polygon(PackedVector2Array([Vector2(-38, 0), Vector2(-58, -22), Vector2(-58, 22)]), Color("#ffd166"))
			draw_polyline(PackedVector2Array([Vector2(-38, 0), Vector2(-58, -22), Vector2(-58, 22), Vector2(-38, 0)]), INK, 3.5, true)
			draw_set_transform(pos, it["rot"], Vector2(1.45, 0.92))
			draw_circle(Vector2.ZERO, 30, Color("#ffd166"))
			draw_arc(Vector2.ZERO, 30, 0, TAU, 28, INK, 3.5, true)
			draw_set_transform(pos, it["rot"], Vector2.ONE)
			draw_circle(Vector2(22, -6), 5.0, INK)
			draw_circle(Vector2(20, -8), 1.8, Color.WHITE)
			draw_line(Vector2(-8, -10), Vector2(4, 10), Color("#f4a261"), 3.5, true)

		"cucumber":
			# 趣味小黃瓜
			draw_set_transform(pos, it["rot"], Vector2(1.65, 0.62))
			draw_circle(Vector2.ZERO, 28, Color("#95d5b2"))
			draw_arc(Vector2.ZERO, 28, 0, TAU, 24, INK, 3.2, true)
			draw_set_transform(pos, it["rot"], Vector2.ONE)
			draw_circle(Vector2(-16, -4), 3.0, Color("#52b788"))
			draw_circle(Vector2(4, 5), 3.0, Color("#52b788"))
			draw_circle(Vector2(20, -3), 3.0, Color("#52b788"))

		"old_shoe":
			# 趣味破鞋
			var shoe := PackedVector2Array([
				Vector2(-34, 14), Vector2(36, 14), Vector2(34, -4),
				Vector2(6, -6), Vector2(-6, -24), Vector2(-32, -20)
			])
			draw_colored_polygon(shoe, Color("#d6ccc2"))
			var out := shoe.duplicate()
			out.append(shoe[0])
			draw_polyline(out, INK, 3.2, true)
			draw_line(Vector2(-34, 10), Vector2(36, 10), Color.WHITE, 4.0, true)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_cat_paw() -> void:
	# 貓咪手臂（從畫面底部延伸至貓掌位置）
	var arm_base := Vector2(360, 1340)
	var dir := (paw_pos - arm_base).normalized()
	var perp := Vector2(-dir.y, dir.x) * 34.0
	var arm_poly := PackedVector2Array([
		arm_base - perp,
		arm_base + perp,
		paw_pos + perp * 0.85,
		paw_pos - perp * 0.85
	])
	draw_colored_polygon(arm_poly, Color("#f4a261"))
	draw_line(arm_base - perp, paw_pos - perp * 0.85, INK, 4.0, true)
	draw_line(arm_base + perp, paw_pos + perp * 0.85, INK, 4.0, true)

	# 圓滾滾貓掌＋粉嫩肉球
	draw_circle(paw_pos, 46, Color("#fff3e2"))
	draw_arc(paw_pos, 46, 0, TAU, 28, INK, 4.0, true)
	# 主肉球
	draw_circle(paw_pos + Vector2(0, 8), 16, Color("#ff99ac"))
	# 3 顆小指頭肉球
	draw_circle(paw_pos + Vector2(-20, -14), 8.5, Color("#ff99ac"))
	draw_circle(paw_pos + Vector2(0, -22), 9.0, Color("#ff99ac"))
	draw_circle(paw_pos + Vector2(20, -14), 8.5, Color("#ff99ac"))

func _draw_surprise_cat() -> void:
	var pop_y := 1090.0 + sin(anim_clock * 22.0) * 4.0
	var cat_pos := Vector2(115, pop_y)
	if cat_texture != null:
		draw_texture_rect(cat_texture, Rect2(cat_pos - Vector2(64, 54), Vector2(128, 108)), false)

	# 驚訝語氣泡泡
	var bubble := Rect2(182, 1018, 390, 68)
	draw_rect(bubble, Color.WHITE)
	draw_rect(bubble, INK, false, 3.5, true)
	var font := ThemeDB.fallback_font
	draw_string(font, bubble.position + Vector2(16, 44), surprise_text, HORIZONTAL_ALIGNMENT_LEFT, 360, 24, INK)

func _on_home_button_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/home/home_scene.tscn")

func _on_retry_button_pressed() -> void:
	_start_game()
