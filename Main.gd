extends Spatial

var player: KinematicBody
var player_model: Spatial
var player_anim: AnimationPlayer
var sword_pivot: Spatial
var slash_fx: MeshInstance
var shield_mesh: MeshInstance
var camera: Camera
var ui_layer: CanvasLayer
var hud_node: Control

var player_hp = 150
var player_max_hp = 150
var score = 0
var wave = 1
var shield_timer = 0.0
var slash_timer = 0.0
var walk_bob = 0.0

var joy_active = false
var joy_origin = Vector2.ZERO
var joy_vec = Vector2.ZERO
var joy_touch_idx = -1

var enemies = []
var dmg_labels = []
var skill_cds = [0.0, 0.0, 0.0, 0.0]
var skill_max_cds = [0.35, 3.0, 5.0, 7.0]
var skill_btns = []
var skill_titles = ["SLASH", "SPIN", "NOVA", "SHIELD"]

func _ready():
	randomize()
	setup_lighting_and_camera()
	build_dungeon_arena()
	setup_player()
	setup_ui()
	spawn_wave(wave)

func load_model(path: String) -> Spatial:
	if ResourceLoader.exists(path):
		var res = load(path)
		if res:
			return res.instance()
	return Spatial.new()

func setup_lighting_and_camera():
	var light = DirectionalLight.new()
	light.rotation_degrees = Vector3(-55, 35, 0)
	light.light_energy = 1.15
	add_child(light)

	camera = Camera.new()
	camera.projection = Camera.PROJECTION_PERSPECTIVE
	camera.fov = 46.0
	add_child(camera)

func build_dungeon_arena():
	var floor_body = StaticBody.new()
	var col = CollisionShape.new()
	var box = BoxShape.new()
	box.extents = Vector3(14, 0.2, 14)
	col.shape = box
	col.translation.y = -0.2
	floor_body.add_child(col)
	add_child(floor_body)

	for x in range(-3, 4):
		for z in range(-3, 4):
			var tile = load_model("res://assets/floor_tile_large.gltf")
			tile.translation = Vector3(x * 4.0, 0.0, z * 4.0)
			add_child(tile)

	for i in range(-3, 4):
		var w_top = load_model("res://assets/wall.gltf")
		w_top.translation = Vector3(i * 4.0, 0.0, -14.0)
		add_child(w_top)
		var w_bot = load_model("res://assets/wall.gltf")
		w_bot.translation = Vector3(i * 4.0, 0.0, 14.0)
		add_child(w_bot)
		var w_left = load_model("res://assets/wall.gltf")
		w_left.translation = Vector3(-14.0, 0.0, i * 4.0)
		w_left.rotation_degrees.y = 90
		add_child(w_left)
		var w_right = load_model("res://assets/wall.gltf")
		w_right.translation = Vector3(14.0, 0.0, i * 4.0)
		w_right.rotation_degrees.y = 90
		add_child(w_right)

	for c in [Vector3(-12, 0, -12), Vector3(12, 0, -12), Vector3(-12, 0, 12), Vector3(12, 0, 12)]:
		var p = load_model("res://assets/pillar.gltf")
		p.translation = c
		add_child(p)

	var chest = load_model("res://assets/chest.gltf")
	chest.translation = Vector3(0, 0, -11.5)
	add_child(chest)
func setup_player():
	player = KinematicBody.new()
	player.translation = Vector3(0, 0.05, 2.0)

	player_model = load_model("res://assets/Knight.glb")
	player_model.scale = Vector3(0.85, 0.85, 0.85)
	player.add_child(player_model)

	player_anim = find_anim_player(player_model)
	play_anim_keyword(player_anim, ["idle", "stand"], true)

	sword_pivot = Spatial.new()
	sword_pivot.translation = Vector3(0, 0.9, 0)
	var sword = load_model("res://assets/sword_1handed.gltf")
	sword.translation = Vector3(0.55, 0.0, 0.5)
	sword.rotation_degrees = Vector3(90, 0, 0)
	sword_pivot.add_child(sword)
	player.add_child(sword_pivot)

	slash_fx = MeshInstance.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = 2.4
	cyl.bottom_radius = 2.4
	cyl.height = 0.08
	var fx_mat = SpatialMaterial.new()
	fx_mat.flags_transparent = true
	fx_mat.flags_unshaded = true
	fx_mat.albedo_color = Color(1.0, 0.88, 0.25, 0.55)
	cyl.material = fx_mat
	slash_fx.mesh = cyl
	slash_fx.translation = Vector3(0, 0.95, 0.4)
	slash_fx.visible = false
	player.add_child(slash_fx)

	shield_mesh = MeshInstance.new()
	var sp = SphereMesh.new()
	sp.radius = 1.3
	sp.height = 2.6
	var s_mat = SpatialMaterial.new()
	s_mat.flags_transparent = true
	s_mat.albedo_color = Color(0.25, 0.85, 1.0, 0.32)
	sp.material = s_mat
	shield_mesh.mesh = sp
	shield_mesh.translation.y = 1.0
	shield_mesh.visible = false
	player.add_child(shield_mesh)

	var col = CollisionShape.new()
	var sh = SphereShape.new()
	sh.radius = 0.55
	col.shape = sh
	col.translation.y = 0.6
	player.add_child(col)
	add_child(player)

func find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var res = find_anim_player(child)
		if res:
			return res
	return null

func play_anim_keyword(anim: AnimationPlayer, keywords: Array, loop_anim: bool):
	if not anim:
		return
	var list = anim.get_animation_list()
	for kw in keywords:
		for a_name in list:
			if kw in a_name.to_lower():
				var a_res = anim.get_animation(a_name)
				if a_res:
					a_res.loop = loop_anim
				if anim.current_animation != a_name or not anim.is_playing():
					anim.play(a_name)
				return

func spawn_wave(w: int):
	var count = 3 + w
	for i in range(count):
		var e_body = KinematicBody.new()
		var angle = (TAU / count) * i + randf()
		e_body.translation = Vector3(cos(angle) * 9.0, 0.05, sin(angle) * 9.0)

		var is_mage = (i % 3 == 0)
		var model_path = "res://assets/Mage.glb" if is_mage else "res://assets/Rogue.glb"
		var e_model = load_model(model_path)
		e_model.scale = Vector3(0.8, 0.8, 0.8)
		e_body.add_child(e_model)

		var e_anim = find_anim_player(e_model)
		play_anim_keyword(e_anim, ["run", "walk", "idle"], true)

		var col = CollisionShape.new()
		var sh = SphereShape.new()
		sh.radius = 0.55
		col.shape = sh
		col.translation.y = 0.6
		e_body.add_child(col)
		add_child(e_body)

		var max_hp = 80 + (w * 20)
		enemies.append({
			"node": e_body, "model": e_model, "anim": e_anim,
			"hp": max_hp, "max_hp": max_hp, "atk_cd": 1.2,
			"speed": 2.4 if is_mage else 3.2, "bob": randf() * 5.0
		})

func setup_ui():
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)

	hud_node = Control.new()
	hud_node.rect_size = Vector2(540, 960)
	hud_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_node.connect("draw", self, "_on_hud_draw")
	ui_layer.add_child(hud_node)

	for i in range(4):
		var btn = Button.new()
		btn.text = skill_titles[i]
		btn.focus_mode = Control.FOCUS_NONE
		btn.rect_position = Vector2(28 + i * 124, 815)
		btn.rect_size = Vector2(112, 100)
		btn.connect("button_down", self, "_on_skill_pressed", [i])
		ui_layer.add_child(btn)
		skill_btns.append(btn)
func _input(event):
	if event is InputEventScreenTouch:
		if event.pressed and event.position.y < 800 and joy_touch_idx == -1:
			joy_touch_idx = event.index
			joy_active = true
			joy_origin = event.position
			joy_vec = Vector2.ZERO
		elif not event.pressed and event.index == joy_touch_idx:
			joy_touch_idx = -1
			joy_active = false
			joy_vec = Vector2.ZERO
	elif event is InputEventScreenDrag and event.index == joy_touch_idx:
		var diff = event.position - joy_origin
		joy_vec = diff.clamped(60.0) / 60.0

func _process(delta):
	for i in range(4):
		if skill_cds[i] > 0.0:
			skill_cds[i] = max(0.0, skill_cds[i] - delta)
			skill_btns[i].text = skill_titles[i] + "\n" + str(stepify(skill_cds[i], 0.1)) + "s"
		else:
			skill_btns[i].text = skill_titles[i]

	if shield_timer > 0.0:
		shield_timer -= delta
		shield_mesh.visible = shield_timer > 0.0

	if slash_timer > 0.0:
		slash_timer -= delta
		slash_fx.visible = true
		sword_pivot.rotation_degrees.y = lerp(-120, 120, 1.0 - (slash_timer / 0.35))
		player_model.rotation_degrees.x = 18.0
	else:
		slash_fx.visible = false
		sword_pivot.rotation_degrees.y = -25.0
		player_model.rotation_degrees.x = 0.0

	var move_dir = Vector3(joy_vec.x, 0, joy_vec.y)
	if move_dir.length() > 0.12:
		player.move_and_slide(move_dir * 6.8, Vector3.UP)
		player.translation.x = clamp(player.translation.x, -12.5, 12.5)
		player.translation.z = clamp(player.translation.z, -12.5, 12.5)
		player.rotation.y = atan2(move_dir.x, move_dir.z)
		walk_bob += delta * 14.0
		player_model.translation.y = abs(sin(walk_bob)) * 0.14
		if slash_timer <= 0.0:
			play_anim_keyword(player_anim, ["run", "walk"], true)
	else:
		player_model.translation.y = 0.0
		if slash_timer <= 0.0:
			play_anim_keyword(player_anim, ["idle", "stand"], true)

	camera.translation = player.translation + Vector3(0, 12.5, 9.5)
	camera.look_at(player.translation + Vector3(0, 0.5, -1.0), Vector3.UP)

	for e in enemies:
		var to_p = player.translation - e["node"].translation
		to_p.y = 0
		if to_p.length() > 1.4:
			e["node"].move_and_slide(to_p.normalized() * e["speed"], Vector3.UP)
			e["node"].rotation.y = atan2(to_p.x, to_p.z)
			e["bob"] += delta * 12.0
			e["model"].translation.y = abs(sin(e["bob"])) * 0.12
		else:
			e["model"].translation.y = 0.0
			e["atk_cd"] -= delta
			if e["atk_cd"] <= 0.0:
				e["atk_cd"] = 1.3
				play_anim_keyword(e["anim"], ["attack", "slice", "shoot"], false)
				if shield_timer <= 0.0:
					player_hp = max(0, player_hp - 10)
					spawn_dmg_label(player.translation + Vector3(0, 2.0, 0), "-10", Color(1.0, 0.3, 0.3))
					if player_hp <= 0:
						player_hp = player_max_hp
						wave = 1

	for i in range(dmg_labels.size() - 1, -1, -1):
		var d = dmg_labels[i]
		d["life"] -= delta
		d["world_pos"].y += 1.6 * delta
		d["label"].rect_position = camera.unproject_position(d["world_pos"]) - Vector2(24, 12)
		if d["life"] <= 0.0:
			d["label"].queue_free()
			dmg_labels.remove(i)

	if enemies.empty():
		wave += 1
		player_hp = min(player_max_hp, player_hp + 25)
		spawn_wave(wave)

	hud_node.update()

func _on_skill_pressed(idx: int):
	if skill_cds[idx] > 0.0:
		return
	skill_cds[idx] = skill_max_cds[idx]
	if idx == 0:
		slash_timer = 0.35
		slash_fx.scale = Vector3(1.0, 1.0, 1.0)
		face_nearest_enemy()
		play_anim_keyword(player_anim, ["attack", "slice", "chop"], false)
		hit_enemies(3.2, 45)
	elif idx == 1:
		slash_timer = 0.45
		slash_fx.scale = Vector3(1.5, 1.0, 1.5)
		play_anim_keyword(player_anim, ["spin", "slice", "attack"], false)
		hit_enemies(4.5, 85)
	elif idx == 2:
		slash_timer = 0.45
		slash_fx.scale = Vector3(2.3, 1.0, 2.3)
		play_anim_keyword(player_anim, ["cast", "cheer", "attack"], false)
		hit_enemies(7.0, 120)
	elif idx == 3:
		shield_timer = 4.5
		spawn_dmg_label(player.translation + Vector3(0, 2.2, 0), "SHIELD!", Color(0.3, 0.9, 1.0))

func face_nearest_enemy():
	var best_d = 999.0
	var target = null
	for e in enemies:
		var d = e["node"].translation.distance_to(player.translation)
		if d < best_d:
			best_d = d
			target = e["node"]
	if target and best_d < 6.0:
		var dir = target.translation - player.translation
		player.rotation.y = atan2(dir.x, dir.z)

func hit_enemies(radius: float, dmg: int):
	for i in range(enemies.size() - 1, -1, -1):
		var e = enemies[i]
		if e["node"].translation.distance_to(player.translation) <= radius:
			e["hp"] -= dmg
			spawn_dmg_label(e["node"].translation + Vector3(0, 2.0, 0), str(dmg), Color(1.0, 0.9, 0.15))
			if e["hp"] <= 0:
				score += 10
				e["node"].queue_free()
				enemies.remove(i)

func spawn_dmg_label(pos: Vector3, text: String, col: Color):
	var lbl = Label.new()
	lbl.text = text
	lbl.add_color_override("font_color", col)
	lbl.rect_scale = Vector2(1.8, 1.8)
	ui_layer.add_child(lbl)
	dmg_labels.append({"label": lbl, "world_pos": pos, "life": 0.75})

func _on_hud_draw():
	hud_node.draw_rect(Rect2(24, 28, 220, 20), Color(0.15, 0.15, 0.15))
	hud_node.draw_rect(Rect2(24, 28, 220 * (float(player_hp) / player_max_hp), 20), Color(0.2, 0.85, 0.35))

	for e in enemies:
		var scr = camera.unproject_position(e["node"].translation + Vector3(0, 2.2, 0))
		hud_node.draw_rect(Rect2(scr.x - 26, scr.y, 52, 7), Color(0.15, 0.15, 0.15))
		hud_node.draw_rect(Rect2(scr.x - 26, scr.y, 52 * (float(e["hp"]) / e["max_hp"]), 7), Color(0.95, 0.85, 0.15))

	if joy_active:
		hud_node.draw_arc(joy_origin, 55, 0, TAU, 24, Color(1, 1, 1, 0.35), 3.0)
		hud_node.draw_circle(joy_origin + joy_vec * 55, 22, Color(1, 1, 1, 0.55))
