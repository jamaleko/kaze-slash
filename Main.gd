extends Spatial

var player: KinematicBody
var player_model: Spatial
var player_skel: Skeleton
var sword_pivot: Spatial
var slash_arc: MeshInstance
var shield_mesh: MeshInstance
var shield_ring: MeshInstance
var burst_particles: CPUParticles
var hit_particles: CPUParticles
var glow_tex: ImageTexture
var camera: Camera
var ui_layer: CanvasLayer
var hud_node: Control
var stage_banner: Label
var stage_sub: Label
var fade_rect: ColorRect

var menu_panel: ColorRect
var menu_title: Label
var menu_desc: Label
var btn_primary: Button
var btn_secondary: Button
var btn_bgm: Button
var btn_quit: Button

var game_state = "TITLE"
var bgm_enabled = true
var endless_mode = false
var manual_quit = false
var save_path = "user://kazeslash_save.dat"

var map_root: Spatial
var gate_barrier: MeshInstance
var gate_glow: MeshInstance
var gate_open = false
var transitioning = false
var fade_alpha = 0.0

var chest_node: Spatial
var chest_lid: Spatial
var chest_light: OmniLight
var chest_ready = false
var chest_opened = false
var chest_anim_t = 0.0

var player_hp = 150
var player_max_hp = 150
var bonus_atk = 0
var score = 0
var stage_num = 1
var shield_timer = 0.0
var action_timer = 0.0
var action_max_time = 0.35
var action_type = 0
var walk_cycle = 0.0
var banner_timer = 0.0
var joy_active = false
var joy_origin = Vector2.ZERO
var joy_vec = Vector2.ZERO
var joy_touch_idx = -1

var enemies = []
var projectiles = []
var pillars = []
var dmg_labels = []
var skill_cds = [0.0, 0.0, 0.0, 0.0]
var skill_max_cds = [0.3, 2.8, 4.5, 6.5]
var skill_rects = []
var skill_titles = ["SLASH", "SPIN", "NOVA", "SHIELD"]
var skill_colors = [Color(0.85, 0.35, 0.2), Color(0.95, 0.65, 0.15), Color(0.25, 0.78, 0.35), Color(0.2, 0.65, 0.95)]
var sfx_players = {}
var bgm_player: AudioStreamPlayer

func _ready():
	randomize()
	get_tree().set_auto_accept_quit(false)
	get_tree().set_quit_on_go_back(false)
	glow_tex = create_star_glow_texture()
	setup_lighting_and_camera()
	setup_player()
	setup_ui()
	setup_audio()
	load_stage(1)
	show_title_screen()

func _notification(what):
	if what == MainLoop.NOTIFICATION_WM_GO_BACK_REQUEST:
		if game_state == "PLAYING":
			open_pause_menu()
		elif game_state == "PAUSED":
			resume_game()
	elif what == MainLoop.NOTIFICATION_WM_QUIT_REQUEST:
		save_progress()
		if manual_quit:
			get_tree().quit()

func save_progress():
	if game_state == "GAMEOVER":
		var dir = Directory.new()
		if dir.file_exists(save_path):
			dir.remove(save_path)
		return
	var f = File.new()
	if f.open(save_path, File.WRITE) == OK:
		f.store_var({
			"stage": stage_num, "hp": player_hp, "max_hp": player_max_hp,
			"atk": bonus_atk, "score": score, "bgm": bgm_enabled, "endless": endless_mode
		})
		f.close()
func load_progress() -> Dictionary:
	var f = File.new()
	if f.file_exists(save_path) and f.open(save_path, File.READ) == OK:
		var data = f.get_var()
		f.close()
		if typeof(data) == TYPE_DICTIONARY:
			return data
	return {}

func create_star_glow_texture() -> ImageTexture:
	var size = 64
	var img = Image.new()
	img.create(size, size, false, Image.FORMAT_RGBA8)
	img.lock()
	var center = Vector2(size * 0.5, size * 0.5)
	for y in range(size):
		for x in range(size):
			var dx = abs(x - center.x) / (size * 0.5)
			var dy = abs(y - center.y) / (size * 0.5)
			var dist = sqrt(dx * dx + dy * dy)
			var core = pow(max(0.0, 1.0 - dist), 2.4)
			var cross_h = max(0.0, 1.0 - dy * 5.0) * max(0.0, 1.0 - dx)
			var cross_v = max(0.0, 1.0 - dx * 5.0) * max(0.0, 1.0 - dy)
			var alpha = clamp(core + (cross_h + cross_v) * 0.75, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	img.unlock()
	var tex = ImageTexture.new()
	tex.create_from_image(img)
	return tex

func load_model(path: String) -> Spatial:
	var res = load(path)
	if res != null and res is PackedScene:
		return res.instance()
	return Spatial.new()

func tint_meshes(node: Node, col: Color, emission_col: Color = Color.black, em_energy: float = 0.0):
	for c in node.get_children():
		if c is MeshInstance:
			var mat = SpatialMaterial.new()
			mat.albedo_color = col
			if em_energy > 0.0:
				mat.emission_enabled = true
				mat.emission = emission_col
				mat.emission_energy = em_energy
			c.material_override = mat
		tint_meshes(c, col, emission_col, em_energy)

func setup_lighting_and_camera():
	var light = DirectionalLight.new()
	light.rotation_degrees = Vector3(-60, 35, 0)
	light.light_color = Color(0.45, 0.52, 0.78)
	light.light_energy = 0.45
	add_child(light)

	camera = Camera.new()
	camera.projection = Camera.PROJECTION_PERSPECTIVE
	camera.fov = 46.0
	add_child(camera)
func load_stage(s_num: int):
	stage_num = s_num
	gate_open = false
	chest_ready = false
	chest_opened = false
	chest_anim_t = 0.0
	pillars.clear()
	enemies.clear()

	for pr in projectiles:
		pr["node"].queue_free()
	projectiles.clear()

	if map_root != null:
		map_root.queue_free()
	map_root = Spatial.new()
	add_child(map_root)

	var biome_idx = ((s_num - 1) % 3) + 1
	var floor_base = Color(0.17, 0.19, 0.25)
	var wall_col = Color(0.13, 0.15, 0.20)
	var torch_col = Color(1.0, 0.58, 0.18)
	var b_name = "STAGE " + str(s_num) + " - RUIN CRYPT"

	if biome_idx == 2:
		floor_base = Color(0.11, 0.22, 0.16)
		wall_col = Color(0.09, 0.17, 0.12)
		torch_col = Color(0.3, 1.0, 0.45)
		b_name = "STAGE " + str(s_num) + " - CURSED SWAMP"
	elif biome_idx == 3:
		floor_base = Color(0.24, 0.11, 0.12)
		wall_col = Color(0.18, 0.08, 0.09)
		torch_col = Color(1.0, 0.25, 0.12)
		b_name = "STAGE " + str(s_num) + " - INFERNAL THRONE"

	stage_banner.text = b_name
	stage_sub.text = "Defeat all monsters, then SLASH the Chest!"
	banner_timer = 3.2

	var floor_body = StaticBody.new()
	var col = CollisionShape.new()
	var box = BoxShape.new()
	box.extents = Vector3(14, 0.2, 16)
	col.shape = box
	col.translation.y = -0.2
	floor_body.add_child(col)
	map_root.add_child(floor_body)

	for x in range(-3, 4):
		for z in range(-4, 4):
			var tile = load_model("res://assets/floor_tile_large.gltf")
			tile.translation = Vector3(x * 4.0, rand_range(-0.03, 0.02), z * 4.0)
			tile.rotation_degrees.y = (randi() % 4) * 90
			var v = rand_range(-0.03, 0.04)
			tint_meshes(tile, Color(floor_base.r + v, floor_base.g + v, floor_base.b + v))
			map_root.add_child(tile)
	var stone_mat = SpatialMaterial.new()
	stone_mat.albedo_color = Color(floor_base.r * 0.7, floor_base.g * 0.7, floor_base.b * 0.7)
	for i in range(26):
		var rock = MeshInstance.new()
		var rm = CubeMesh.new()
		rm.size = Vector3(rand_range(0.25, 0.65), rand_range(0.06, 0.14), rand_range(0.25, 0.65))
		rm.material = stone_mat
		rock.mesh = rm
		rock.translation = Vector3(rand_range(-11.0, 11.0), 0.04, rand_range(-11.0, 11.0))
		rock.rotation_degrees.y = rand_range(0, 360)
		map_root.add_child(rock)

	for i in range(-3, 4):
		var w_bot = load_model("res://assets/wall.gltf")
		w_bot.translation = Vector3(i * 4.0, 0.0, 14.0)
		tint_meshes(w_bot, wall_col)
		map_root.add_child(w_bot)

		var w_left = load_model("res://assets/wall.gltf")
		w_left.translation = Vector3(-14.0, 0.0, i * 4.0)
		w_left.rotation_degrees.y = 90
		tint_meshes(w_left, wall_col)
		map_root.add_child(w_left)

		var w_right = load_model("res://assets/wall.gltf")
		w_right.translation = Vector3(14.0, 0.0, i * 4.0)
		w_right.rotation_degrees.y = 90
		tint_meshes(w_right, wall_col)
		map_root.add_child(w_right)

		if i != 0:
			var w_top = load_model("res://assets/wall.gltf")
			w_top.translation = Vector3(i * 4.0, 0.0, -14.0)
			tint_meshes(w_top, wall_col)
			map_root.add_child(w_top)

	for gx in [-2.2, 2.2]:
		var gp = load_model("res://assets/pillar.gltf")
		gp.translation = Vector3(gx, 0.0, -14.0)
		gp.scale = Vector3(1.25, 1.2, 1.25)
		tint_meshes(gp, wall_col)
		map_root.add_child(gp)

		var torch = load_model("res://assets/torch_mounted.gltf")
		torch.translation = Vector3(gx * 2.2, 2.2, -13.5)
		map_root.add_child(torch)
		var tl = OmniLight.new()
		tl.translation = Vector3(gx * 2.2, 2.6, -12.5)
		tl.light_color = torch_col
		tl.light_energy = 1.7
		tl.omni_range = 9.0
		map_root.add_child(tl)
	gate_barrier = MeshInstance.new()
	var bm = CubeMesh.new()
	bm.size = Vector3(3.8, 2.4, 0.3)
	var bmat = SpatialMaterial.new()
	bmat.flags_transparent = true
	bmat.flags_unshaded = true
	bmat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	bmat.albedo_color = Color(1.0, 0.15, 0.15, 0.55)
	bm.material = bmat
	gate_barrier.mesh = bm
	gate_barrier.translation = Vector3(0, 1.2, -14.0)
	map_root.add_child(gate_barrier)

	gate_glow = MeshInstance.new()
	var gm = PlaneMesh.new()
	gm.size = Vector2(3.6, 4.0)
	var gmat = SpatialMaterial.new()
	gmat.flags_transparent = true
	gmat.flags_unshaded = true
	gmat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	gmat.albedo_color = Color(0.25, 1.0, 0.55, 0.55)
	gm.material = gmat
	gate_glow.mesh = gm
	gate_glow.translation = Vector3(0, 0.05, -14.5)
	gate_glow.visible = false
	map_root.add_child(gate_glow)

	var pillar_spots = [
		Vector3(-12, 0, -12), Vector3(12, 0, -12), Vector3(-12, 0, 12), Vector3(12, 0, 12),
		Vector3(-5.5, 0, -4.5), Vector3(5.5, 0, -4.5), Vector3(-5.5, 0, 5.5), Vector3(5.5, 0, 5.5)
	]
	if biome_idx == 2:
		pillar_spots = [
			Vector3(-12, 0, -12), Vector3(12, 0, -12), Vector3(-12, 0, 12), Vector3(12, 0, 12),
			Vector3(-6.5, 0, 0.0), Vector3(6.5, 0, 0.0), Vector3(0.0, 0, -5.0)
		]
	elif biome_idx == 3:
		pillar_spots = [
			Vector3(-12, 0, -12), Vector3(12, 0, -12), Vector3(-12, 0, 12), Vector3(12, 0, 12),
			Vector3(-4.2, 0, -6.0), Vector3(4.2, 0, -6.0), Vector3(-4.2, 0, 0.0), Vector3(4.2, 0, 0.0),
			Vector3(-4.2, 0, 6.0), Vector3(4.2, 0, 6.0)
		]

	for c in pillar_spots:
		var p = load_model("res://assets/pillar.gltf")
		p.translation = c
		tint_meshes(p, wall_col)
		map_root.add_child(p)

		var p_body = StaticBody.new()
		p_body.translation = c
		var p_col = CollisionShape.new()
		var p_cyl = CylinderShape.new()
		p_cyl.radius = 0.85
		p_cyl.height = 4.0
		p_col.shape = p_cyl
		p_col.translation.y = 2.0
		p_body.add_child(p_col)
		map_root.add_child(p_body)

		pillars.append({"pos": c, "node": p, "body": p_body, "hp": 3})

	chest_node = load_model("res://assets/chest.gltf")
	chest_node.translation = Vector3(0, 0, -9.8)
	chest_node.scale = Vector3(1.15, 1.15, 1.15)
	map_root.add_child(chest_node)
	chest_lid = find_chest_lid(chest_node)

	var c_body = StaticBody.new()
	c_body.translation = Vector3(0, 0, -9.8)
	var c_col = CollisionShape.new()
	var c_box = BoxShape.new()
	c_box.extents = Vector3(1.05, 0.9, 0.8)
	c_col.shape = c_box
	c_col.translation.y = 0.9
	c_body.add_child(c_col)
	map_root.add_child(c_body)

	chest_light = OmniLight.new()
	chest_light.translation = Vector3(0, 1.8, -9.8)
	chest_light.light_color = Color(1.0, 0.75, 0.2)
	chest_light.light_energy = 0.0
	chest_light.omni_range = 6.5
	map_root.add_child(chest_light)

	player.translation = Vector3(0, 0.05, 10.5)
	player.rotation_degrees.y = 180.0
	spawn_wave(s_num, biome_idx)

func find_chest_lid(node: Node):
	for c in node.get_children():
		if "lid" in c.name.to_lower() or "top" in c.name.to_lower():
			return c
		var res = find_chest_lid(c)
		if res != null:
			return res
	return null
func make_glow_particles(amount: int, life: float, vel: float, p_size: float) -> CPUParticles:
	var cp = CPUParticles.new()
	cp.emitting = false
	cp.one_shot = true
	cp.amount = amount
	cp.lifetime = life
	cp.explosiveness = 0.92
	cp.spread = 180.0
	cp.gravity = Vector3(0, 1.2, 0)
	cp.initial_velocity = vel
	cp.scale_amount = p_size
	var quad = QuadMesh.new()
	quad.size = Vector2(0.85, 0.85)
	var mat = SpatialMaterial.new()
	mat.flags_transparent = true
	mat.flags_unshaded = true
	mat.vertex_color_use_as_albedo = true
	mat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	mat.params_billboard_mode = SpatialMaterial.BILLBOARD_ENABLED
	mat.albedo_texture = glow_tex
	quad.material = mat
	cp.mesh = quad
	return cp

func setup_player():
	player = KinematicBody.new()
	player.translation = Vector3(0, 0.05, 10.5)

	var torch_light = OmniLight.new()
	torch_light.translation = Vector3(0, 2.4, 0.5)
	torch_light.light_color = Color(1.0, 0.78, 0.52)
	torch_light.light_energy = 1.65
	torch_light.omni_range = 11.0
	player.add_child(torch_light)

	player_model = load_model("res://assets/Knight.glb")
	player_model.scale = Vector3(0.85, 0.85, 0.85)
	player.add_child(player_model)

	player_skel = find_skeleton(player_model)
	pose_character(player_skel, 0.0, 0)

	sword_pivot = Spatial.new()
	var sword = load_model("res://assets/stylized_sword.glb")
	sword.scale = Vector3(0.65, 0.65, 0.65)
	sword.rotation_degrees = Vector3(90, 0, 0)
	sword.translation = Vector3(0.0, 0.0, 0.62)
	sword_pivot.add_child(sword)

	var attached = false
	if player_skel != null:
		for i in range(player_skel.get_bone_count()):
			var bname = player_skel.get_bone_name(i).to_lower()
			if "handslot.r" in bname or "hand.r" in bname:
				var ba = BoneAttachment.new()
				ba.bone_name = player_skel.get_bone_name(i)
				player_skel.add_child(ba)
				ba.add_child(sword_pivot)
				attached = true
				break
	if not attached:
		sword_pivot.translation = Vector3(-0.68, 0.82, 0.18)
		player_model.add_child(sword_pivot)
	slash_arc = MeshInstance.new()
	var arc_mesh = CylinderMesh.new()
	arc_mesh.top_radius = 2.8
	arc_mesh.bottom_radius = 2.3
	arc_mesh.height = 0.04
	var fx_mat = SpatialMaterial.new()
	fx_mat.flags_transparent = true
	fx_mat.flags_unshaded = true
	fx_mat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	fx_mat.params_cull_mode = SpatialMaterial.CULL_DISABLED
	fx_mat.albedo_color = Color(1.0, 0.75, 0.2, 0.85)
	arc_mesh.material = fx_mat
	slash_arc.mesh = arc_mesh
	slash_arc.translation = Vector3(0, 0.85, 0.45)
	slash_arc.visible = false
	player.add_child(slash_arc)

	shield_mesh = MeshInstance.new()
	var sp = SphereMesh.new()
	sp.radius = 1.45
	sp.height = 2.8
	var s_mat = SpatialMaterial.new()
	s_mat.flags_transparent = true
	s_mat.flags_unshaded = true
	s_mat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	s_mat.albedo_color = Color(0.2, 0.65, 1.0, 0.35)
	sp.material = s_mat
	shield_mesh.mesh = sp
	shield_mesh.translation.y = 1.05
	shield_mesh.visible = false
	player.add_child(shield_mesh)

	shield_ring = MeshInstance.new()
	var r_mesh = CylinderMesh.new()
	r_mesh.top_radius = 1.65
	r_mesh.bottom_radius = 1.65
	r_mesh.height = 0.04
	var r_mat = SpatialMaterial.new()
	r_mat.flags_transparent = true
	r_mat.flags_unshaded = true
	r_mat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	r_mat.albedo_color = Color(0.35, 0.9, 1.0, 0.75)
	r_mesh.material = r_mat
	shield_ring.mesh = r_mesh
	shield_ring.translation.y = 0.08
	shield_ring.visible = false
	player.add_child(shield_ring)

	burst_particles = make_glow_particles(28, 0.55, 7.5, 1.3)
	burst_particles.translation.y = 0.85
	player.add_child(burst_particles)

	hit_particles = make_glow_particles(18, 0.35, 5.5, 1.0)
	add_child(hit_particles)

	var col = CollisionShape.new()
	var sh = SphereShape.new()
	sh.radius = 0.55
	col.shape = sh
	col.translation.y = 0.6
	player.add_child(col)
	add_child(player)

func find_skeleton(node: Node):
	if node is Skeleton:
		return node
	for c in node.get_children():
		var res = find_skeleton(c)
		if res != null:
			return res
	return null

func pose_character(skel: Skeleton, swing: float, mode: int):
	if skel == null:
		return
	for i in range(skel.get_bone_count()):
		var bname = skel.get_bone_name(i).to_lower()
		var rot = Vector3.ZERO
		if "upperarm.l" in bname:
			rot = Vector3(-130, 0, -25) if (mode == 2 or mode == 3) else Vector3(sin(swing) * 35, 0, -68)
		elif "upperarm.r" in bname:
			if mode == 1:
				rot = Vector3(lerp(-110, 80, swing), 0, -35)
			elif mode == 2 or mode == 3:
				rot = Vector3(-130, 0, 25)
			else:
				rot = Vector3(-sin(swing) * 35 - 20, 0, 62)
		elif "upperleg.l" in bname:
			rot = Vector3(-sin(swing) * 40, 0, 0)
		elif "upperleg.r" in bname:
			rot = Vector3(sin(swing) * 40, 0, 0)
		if rot != Vector3.ZERO:
			var q = Quat(Vector3(deg2rad(rot.x), deg2rad(rot.y), deg2rad(rot.z)))
			skel.set_bone_pose(i, Transform(Basis(q), Vector3.ZERO))
func spawn_wave(s_num: int, biome_idx: int):
	var count = min(14, 3 + s_num)
	var extra_stage = max(0, s_num - 3)
	for i in range(count):
		var e_body = KinematicBody.new()
		var angle = PI + ((float(i) / max(1, count - 1)) - 0.5) * 2.2
		e_body.translation = Vector3(sin(angle) * 8.5, 0.05, -2.5 + cos(angle) * 5.0)

		var is_boss = (s_num >= 2 and i == 0)
		var is_warlock = (i % 3 == 0 and not is_boss)
		var model_path = "res://assets/Mage.glb" if is_warlock else "res://assets/Rogue.glb"
		var e_model = load_model(model_path)

		var w_pivot = Spatial.new()
		w_pivot.translation = Vector3(-0.55, 0.85, 0.25)
		var w_mesh = MeshInstance.new()
		var wm = CubeMesh.new()
		if is_warlock:
			wm.size = Vector3(0.1, 0.1, 1.5)
			var wmat = SpatialMaterial.new()
			wmat.albedo_color = Color(0.55, 0.2, 0.9)
			wmat.emission_enabled = true
			wmat.emission = Color(0.65, 0.2, 1.0)
			wmat.emission_energy = 0.7
			wm.material = wmat
		else:
			wm.size = Vector3(0.12, 0.06, 1.1)
			var wmat = SpatialMaterial.new()
			wmat.albedo_color = Color(0.75, 0.78, 0.82)
			wm.material = wmat
		w_mesh.mesh = wm
		w_mesh.translation.z = 0.45
		w_pivot.add_child(w_mesh)
		e_model.add_child(w_pivot)

		if is_boss:
			var sc = 1.65 if s_num >= 3 else 1.4
			e_model.scale = Vector3(sc, sc, sc)
			tint_meshes(e_model, Color(0.9, 0.14, 0.14), Color(0.7, 0.05, 0.05), 0.45)
		elif is_warlock:
			e_model.scale = Vector3(0.82, 0.82, 0.82)
			var wc = Color(0.32, 0.15, 0.45) if biome_idx != 2 else Color(0.15, 0.45, 0.25)
			tint_meshes(e_model, wc, Color(0.35, 0.1, 0.6), 0.25)
		else:
			e_model.scale = Vector3(0.75, 0.75, 0.75)
			var mc = Color(0.22, 0.62, 0.22) if biome_idx != 3 else Color(0.65, 0.22, 0.15)
			tint_meshes(e_model, mc, Color(0.1, 0.35, 0.05), 0.2)

		e_body.add_child(e_model)
		var e_skel = find_skeleton(e_model)
		pose_character(e_skel, 0.0, 0)

		var col = CollisionShape.new()
		var sh = SphereShape.new()
		sh.radius = 0.85 if is_boss else 0.55
		col.shape = sh
		col.translation.y = 0.6
		e_body.add_child(col)
		map_root.add_child(e_body)

		var max_hp = (320 + s_num * 80 + extra_stage * 90) if is_boss else (75 + s_num * 22 + extra_stage * 28)
		var base_dmg = (18 + s_num * 4 + extra_stage * 7) if is_boss else (9 + s_num * 2 + extra_stage * 4)
		enemies.append({
			"node": e_body, "model": e_model, "skel": e_skel, "wpivot": w_pivot,
			"hp": max_hp, "max_hp": max_hp, "atk_cd": 1.4, "ranged": is_warlock,
			"speed": 2.1 if is_boss else (2.3 if is_warlock else 3.3),
			"walk": randf() * 5.0, "dmg": base_dmg
		})
func setup_ui():
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)

	var vp = get_viewport().get_visible_rect().size
	var w = vp.x
	var h = vp.y

	hud_node = Control.new()
	hud_node.rect_size = Vector2(w, h)
	hud_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_node.connect("draw", self, "_on_hud_draw")
	ui_layer.add_child(hud_node)

	stage_banner = Label.new()
	stage_banner.align = Label.ALIGN_CENTER
	stage_banner.rect_position = Vector2(0, 80)
	stage_banner.rect_scale = Vector2(1.8, 1.8)
	stage_banner.rect_size = Vector2(w / 1.8, 30)
	stage_banner.add_color_override("font_color", Color(1.0, 0.88, 0.3))
	ui_layer.add_child(stage_banner)

	stage_sub = Label.new()
	stage_sub.align = Label.ALIGN_CENTER
	stage_sub.rect_position = Vector2(0, 130)
	stage_sub.rect_scale = Vector2(1.15, 1.15)
	stage_sub.rect_size = Vector2(w / 1.15, 25)
	stage_sub.add_color_override("font_color", Color(0.85, 0.9, 1.0))
	ui_layer.add_child(stage_sub)

	var btn_w = (w - 50.0) / 4.0
	var btn_h = 98.0
	var btn_y = h - btn_h - 24.0
	for i in range(4):
		var r = Rect2(10.0 + i * (btn_w + 10.0), btn_y, btn_w, btn_h)
		skill_rects.append(r)
		var lbl = Label.new()
		lbl.text = skill_titles[i]
		lbl.align = Label.ALIGN_CENTER
		lbl.valign = Label.VALIGN_CENTER
		lbl.rect_position = r.position
		lbl.rect_scale = Vector2(1.15, 1.15)
		lbl.rect_size = r.size / 1.15
		lbl.name = "SkillLbl" + str(i)
		ui_layer.add_child(lbl)

	fade_rect = ColorRect.new()
	fade_rect.rect_size = Vector2(w, h)
	fade_rect.color = Color(0, 0, 0, 0)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(fade_rect)

	setup_centered_menus(w, h)

func setup_centered_menus(w: float, h: float):
	menu_panel = ColorRect.new()
	menu_panel.rect_size = Vector2(w, h)
	menu_panel.color = Color(0.04, 0.05, 0.08, 0.88)
	ui_layer.add_child(menu_panel)

	var box_w = w - 60.0
	var vbox = VBoxContainer.new()
	vbox.rect_position = Vector2(30.0, (h - 460.0) * 0.5)
	vbox.rect_size = Vector2(box_w, 460.0)
	vbox.alignment = BoxContainer.ALIGN_CENTER
	vbox.add_constant_override("separation", 16)
	menu_panel.add_child(vbox)

	menu_title = Label.new()
	menu_title.align = Label.ALIGN_CENTER
	menu_title.valign = Label.VALIGN_CENTER
	menu_title.rect_min_size = Vector2(box_w, 50)
	menu_title.add_color_override("font_color", Color(1.0, 0.85, 0.25))
	vbox.add_child(menu_title)

	menu_desc = Label.new()
	menu_desc.align = Label.ALIGN_CENTER
	menu_desc.valign = Label.VALIGN_CENTER
	menu_desc.autowrap = true
	menu_desc.rect_min_size = Vector2(box_w, 65)
	menu_desc.add_color_override("font_color", Color(0.88, 0.92, 1.0))
	vbox.add_child(menu_desc)

	btn_primary = make_centered_btn("MULAI PETUALANGAN")
	btn_primary.connect("pressed", self, "_on_btn_primary")
	vbox.add_child(btn_primary)

	btn_secondary = make_centered_btn("GAME BARU")
	btn_secondary.connect("pressed", self, "_on_btn_secondary")
	vbox.add_child(btn_secondary)

	btn_bgm = make_centered_btn("BGM: ON")
	btn_bgm.connect("pressed", self, "_on_btn_bgm")
	vbox.add_child(btn_bgm)

	btn_quit = make_centered_btn("KELUAR APK")
	btn_quit.connect("pressed", self, "_on_btn_quit")
	vbox.add_child(btn_quit)


func make_centered_btn(txt: String) -> Button:
	var b = Button.new()
	b.text = txt
	b.align = Button.ALIGN_CENTER
	b.focus_mode = Control.FOCUS_NONE
	b.rect_min_size = Vector2(360, 64)
	return b
func show_title_screen():
	game_state = "TITLE"
	joy_active = false
	joy_touch_idx = -1
	menu_panel.visible = true
	var saved = load_progress()
	if saved.has("bgm"):
		bgm_enabled = saved["bgm"]
		update_bgm_state()
	menu_title.text = "KAZE SLASH"
	menu_desc.text = "3D DARK DUNGEON HACK & SLASH\nTaklukkan 3 Wilayah & Kalahkan Demon Lord!"
	if saved.has("stage") and saved["stage"] >= 1:
		btn_primary.text = "LANJUTKAN (STAGE " + str(saved["stage"]) + ")"
		btn_secondary.visible = true
		btn_secondary.text = "MULAI BARU"
	else:
		btn_primary.text = "MULAI PETUALANGAN"
		btn_secondary.visible = false
	btn_bgm.visible = true
	btn_bgm.text = "BGM: ON" if bgm_enabled else "BGM: OFF"
	btn_quit.visible = true
	btn_quit.text = "KELUAR GAME"

func open_pause_menu():
	game_state = "PAUSED"
	joy_active = false
	joy_touch_idx = -1
	save_progress()
	menu_panel.visible = true
	menu_title.text = "GAME PAUSED"
	menu_desc.text = "Stage " + str(stage_num) + "  |  Skor: " + str(score) + "\nProgres otomatis tersimpan."
	btn_primary.text = "LANJUTKAN MAIN"
	btn_secondary.visible = true
	btn_secondary.text = "ULANG DARI STAGE 1"
	btn_bgm.visible = true
	btn_bgm.text = "BGM: ON" if bgm_enabled else "BGM: OFF"
	btn_quit.visible = true
	btn_quit.text = "SIMPAN & KELUAR GAME"

func show_victory_screen():
	game_state = "VICTORY"
	joy_active = false
	joy_touch_idx = -1
	save_progress()
	menu_panel.visible = true
	menu_title.text = "VICTORY - TAMAT!"
	menu_desc.text = "Selamat! Anda menaklukkan Infernal Throne!\nTotal Skor: " + str(score)
	btn_primary.text = "MAIN ULANG (STAGE 1)"
	btn_secondary.visible = true
	btn_secondary.text = "LANJUT ENDLESS MODE"
	btn_bgm.visible = false
	btn_quit.visible = true
	btn_quit.text = "KELUAR GAME"

func show_gameover_screen():
	game_state = "GAMEOVER"
	joy_active = false
	joy_touch_idx = -1
	save_progress()
	menu_panel.visible = true
	menu_title.text = "YOU DIED"
	menu_desc.text = "Gugur di Stage " + str(stage_num) + "\nTotal Skor: " + str(score)
	btn_primary.text = "COBA LAGI (STAGE 1)"
	btn_secondary.visible = false
	btn_bgm.visible = false
	btn_quit.visible = true
	btn_quit.text = "KELUAR GAME"

func resume_game():
	menu_panel.visible = false
	game_state = "PLAYING"

func start_fresh_campaign():
	player_max_hp = 150
	player_hp = 150
	bonus_atk = 0
	score = 0
	endless_mode = false
	load_stage(1)
	save_progress()
	resume_game()

func _on_btn_primary():
	if game_state == "TITLE":
		var saved = load_progress()
		if saved.has("stage") and saved["stage"] >= 1:
			player_max_hp = saved.get("max_hp", 150)
			player_hp = max(50, saved.get("hp", 150))
			bonus_atk = saved.get("atk", 0)
			score = saved.get("score", 0)
			endless_mode = saved.get("endless", false)
			load_stage(saved["stage"])
			resume_game()
		else:
			start_fresh_campaign()
	elif game_state == "PAUSED":
		resume_game()
	elif game_state == "VICTORY" or game_state == "GAMEOVER":
		start_fresh_campaign()

func _on_btn_secondary():
	if game_state == "TITLE" or game_state == "PAUSED":
		start_fresh_campaign()
	elif game_state == "VICTORY":
		endless_mode = true
		load_stage(4)
		save_progress()
		resume_game()

func _on_btn_bgm():
	bgm_enabled = not bgm_enabled
	update_bgm_state()
	btn_bgm.text = "BGM: ON" if bgm_enabled else "BGM: OFF"
	save_progress()

func update_bgm_state():
	if bgm_player:
		if bgm_enabled:
			if not bgm_player.playing:
				bgm_player.play()
		else:
			bgm_player.stop()

func _on_btn_quit():
	manual_quit = true
	save_progress()
	get_tree().quit()

func setup_audio():
	var sfx_names = ["slash", "spin", "nova", "shield", "hit", "hurt"]
	for s in sfx_names:
		var p = AudioStreamPlayer.new()
		var stream = load("res://assets/sfx/" + s + ".wav")
		if stream:
			p.stream = stream
			p.volume_db = -2.0
		add_child(p)
		sfx_players[s] = p

	bgm_player = AudioStreamPlayer.new()
	var bgm_stream = load("res://assets/sfx/bgm.wav")
	if bgm_stream:
		if bgm_stream is AudioStreamSample:
			bgm_stream.loop_mode = AudioStreamSample.LOOP_FORWARD
			bgm_stream.loop_end = int(22050 * 4.0)
		bgm_player.stream = bgm_stream
		bgm_player.volume_db = 10.0
		add_child(bgm_player)
		if bgm_enabled:
			bgm_player.play()

func play_sfx(s_name: String):
	if sfx_players.has(s_name) and sfx_players[s_name].stream != null:
		sfx_players[s_name].play()

func _input(event):
	if game_state != "PLAYING":
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			var hit_skill = false
			for i in range(4):
				if skill_rects[i].has_point(event.position):
					trigger_skill(i)
					hit_skill = true
					break
			if not hit_skill and joy_touch_idx == -1:
				joy_touch_idx = event.index
				joy_active = true
				joy_origin = event.position
				joy_vec = Vector2.ZERO
		else:
			if event.index == joy_touch_idx:
				joy_touch_idx = -1
				joy_active = false
				joy_vec = Vector2.ZERO
	elif event is InputEventScreenDrag:
		if event.index == joy_touch_idx:
			var diff = event.position - joy_origin
			joy_vec = diff.clamped(60.0) / 60.0

func _process(delta):
	camera.translation = player.translation + Vector3(0, 12.5, 9.5)
	camera.look_at(player.translation + Vector3(0, 0.5, -1.0), Vector3.UP)
	if game_state != "PLAYING":
		return

	if banner_timer > 0.0:
		banner_timer -= delta
		var a = clamp(banner_timer, 0.0, 1.0)
		stage_banner.modulate.a = a
		stage_sub.modulate.a = a
	else:
		stage_banner.modulate.a = 0.0
		stage_sub.modulate.a = 0.0

	if transitioning:
		fade_alpha = min(1.0, fade_alpha + delta * 2.5)
		fade_rect.color = Color(0, 0, 0, fade_alpha)
		if fade_alpha >= 1.0:
			transitioning = false
			load_stage(stage_num + 1)
			save_progress()
		return
	elif fade_alpha > 0.0:
		fade_alpha = max(0.0, fade_alpha - delta * 2.2)
		fade_rect.color = Color(0, 0, 0, fade_alpha)

	for i in range(4):
		var lbl = ui_layer.get_node("SkillLbl" + str(i))
		if skill_cds[i] > 0.0:
			skill_cds[i] = max(0.0, skill_cds[i] - delta)
			lbl.text = skill_titles[i] + "\n" + str(stepify(skill_cds[i], 0.1)) + "s"
		else:
			lbl.text = skill_titles[i]

	if shield_timer > 0.0:
		shield_timer -= delta
		shield_mesh.visible = shield_timer > 0.0
		shield_ring.visible = shield_timer > 0.0
		shield_ring.rotation_degrees.y += 120.0 * delta
	else:
		shield_mesh.visible = false
		shield_ring.visible = false

	var move_dir = Vector3(joy_vec.x, 0, joy_vec.y)
	var is_moving = move_dir.length() > 0.12
	if is_moving:
		player.move_and_slide(move_dir * 6.8, Vector3.UP)
		player.translation.x = clamp(player.translation.x, -12.5, 12.5)
		var min_z = -15.5 if (gate_open and abs(player.translation.x) < 1.8) else -12.5
		player.translation.z = clamp(player.translation.z, min_z, 12.5)
		if action_timer <= 0.0 or action_type != 1:
			player.rotation.y = atan2(move_dir.x, move_dir.z)
		walk_cycle += delta * 14.0
		player_model.translation.y = abs(sin(walk_cycle)) * 0.12
	else:
		player_model.translation.y = 0.0

	if gate_open and player.translation.z <= -14.2 and abs(player.translation.x) < 2.0:
		transitioning = true
		return

	if action_timer > 0.0:
		action_timer -= delta
		var prog = 1.0 - (action_timer / action_max_time)
		if action_type == 1:
			slash_arc.visible = true
			slash_arc.mesh.material.albedo_color = Color(1.0, 0.78, 0.2, 0.9 * (1.0 - prog))
			slash_arc.scale = Vector3(1.0 + prog * 0.3, 1.0, 0.55)
			slash_arc.rotation_degrees = Vector3(0, lerp(70, -70, prog), 15)
			sword_pivot.rotation_degrees = Vector3(15, lerp(95, -95, prog), 0)
			player_model.rotation_degrees.y = lerp(35, -35, prog)
			pose_character(player_skel, prog, 1)
		elif action_type == 2:
			slash_arc.visible = true
			slash_arc.mesh.material.albedo_color = Color(1.0, 0.45, 0.1, 0.9 * (1.0 - prog * 0.5))
			slash_arc.scale = Vector3(1.75, 1.0, 1.75)
			slash_arc.rotation_degrees = Vector3(0, prog * 720.0, 0)
			player_model.rotation_degrees.y = prog * 720.0
			sword_pivot.rotation_degrees = Vector3(0, 0, 0)
			pose_character(player_skel, 0.5, 1)
		elif action_type == 3:
			slash_arc.visible = true
			slash_arc.mesh.material.albedo_color = Color(0.25, 1.0, 0.45, 0.9 * (1.0 - prog))
			slash_arc.scale = Vector3(lerp(0.5, 2.7, prog), 1.0, lerp(0.5, 2.7, prog))
			slash_arc.rotation_degrees = Vector3.ZERO
			player_model.translation.y = sin(prog * PI) * 0.9
			sword_pivot.rotation_degrees = Vector3(-45, 0, 0)
			pose_character(player_skel, prog, 2)
		elif action_type == 4:
			slash_arc.visible = false
			player_model.translation.y = sin(prog * PI) * 0.4
			sword_pivot.rotation_degrees = Vector3(-20, 0, 0)
			pose_character(player_skel, prog, 3)
	else:
		slash_arc.visible = false
		player_model.rotation_degrees = Vector3.ZERO
		sword_pivot.rotation_degrees = Vector3(-25, -15, 0)
		pose_character(player_skel, walk_cycle if is_moving else 0.0, 0)

	for e in enemies:
		var to_p = player.translation - e["node"].translation
		to_p.y = 0
		var dist = to_p.length()
		var stop_dist = 6.2 if e["ranged"] else 1.45
		e["node"].rotation.y = atan2(to_p.x, to_p.z)
		if dist > stop_dist:
			e["node"].move_and_slide(to_p.normalized() * e["speed"], Vector3.UP)
			e["walk"] += delta * 12.0
			e["model"].translation.y = abs(sin(e["walk"])) * 0.1
			pose_character(e["skel"], e["walk"], 0)
		else:
			e["model"].translation.y = 0.0
			e["atk_cd"] -= delta
			if e["atk_cd"] <= 0.0:
				if e["ranged"]:
					e["atk_cd"] = 2.1
					spawn_magic_bolt(e["node"].translation + Vector3(0, 1.0, 0), to_p.normalized(), e["dmg"])
				else:
					e["atk_cd"] = 1.3
					e["wpivot"].rotation_degrees.x = 55.0
					hurt_player(e["dmg"])
			elif e["atk_cd"] < 1.0:
				e["wpivot"].rotation_degrees.x = 0.0

	for i in range(projectiles.size() - 1, -1, -1):
		var pr = projectiles[i]
		pr["life"] -= delta
		pr["node"].translation += pr["dir"] * 8.2 * delta
		var p_pos = Vector2(pr["node"].translation.x, pr["node"].translation.z)
		var k_pos = Vector2(player.translation.x, player.translation.z)
		if p_pos.distance_to(k_pos) < 0.85:
			hurt_player(pr["dmg"])
			pr["node"].queue_free()
			projectiles.remove(i)
		elif pr["life"] <= 0.0 or hit_pillar(pr["node"].translation):
			pr["node"].queue_free()
			projectiles.remove(i)

	for i in range(dmg_labels.size() - 1, -1, -1):
		var d = dmg_labels[i]
		d["life"] -= delta
		d["world_pos"].y += 1.6 * delta
		d["label"].rect_position = camera.unproject_position(d["world_pos"]) - Vector2(28, 12)
		if d["life"] <= 0.0:
			d["label"].queue_free()
			dmg_labels.remove(i)

	if enemies.empty() and not chest_ready and not chest_opened:
		chest_ready = true
		chest_light.light_energy = 2.8
		spawn_dmg_label(chest_node.translation + Vector3(0, 2.2, 0), "SLASH CHEST!", Color(1.0, 0.85, 0.2))

	if chest_ready and not chest_opened:
		chest_light.light_energy = 2.2 + sin(OS.get_ticks_msec() * 0.008) * 1.0

	if chest_opened:
		chest_anim_t += delta
		if chest_lid:
			chest_lid.rotation_degrees.x = lerp(chest_lid.rotation_degrees.x, -75.0, delta * 8.0)
		else:
			chest_node.scale = Vector3(1.15, 1.15 + sin(min(chest_anim_t * 6.0, PI)) * 0.35, 1.15)
		if stage_num == 3 and not endless_mode and chest_anim_t >= 1.3:
			show_victory_screen()
			return
		elif not gate_open and chest_anim_t >= 0.8:
			gate_open = true
			gate_barrier.visible = false
			gate_glow.visible = true
			stage_banner.text = "GATE UNLOCKED!"
			stage_sub.text = "Walk North through the gate to next Biome"
			banner_timer = 3.5

	hud_node.update()

func hit_pillar(pos: Vector3) -> bool:
	for i in range(pillars.size() - 1, -1, -1):
		var pil = pillars[i]
		if Vector2(pos.x, pos.z).distance_to(Vector2(pil["pos"].x, pil["pos"].z)) < 0.95:
			pil["hp"] -= 1
			hit_particles.translation = pil["pos"] + Vector3(0, 1.2, 0)
			hit_particles.color = Color(0.85, 0.35, 1.0)
			hit_particles.restart()
			play_sfx("hit")
			if pil["hp"] <= 0:
				spawn_dmg_label(pil["pos"] + Vector3(0, 2.0, 0), "DESTROYED!", Color(1.0, 0.55, 0.2))
				pil["node"].queue_free()
				pil["body"].queue_free()
				pillars.remove(i)
			else:
				spawn_dmg_label(pil["pos"] + Vector3(0, 2.0, 0), "CRACK! (" + str(pil["hp"]) + ")", Color(0.8, 0.6, 1.0))
			return true
	return false

func spawn_magic_bolt(pos: Vector3, dir: Vector3, dmg: int):
	var bolt = MeshInstance.new()
	var sm = SphereMesh.new()
	sm.radius = 0.28
	sm.height = 0.56
	var mat = SpatialMaterial.new()
	mat.flags_unshaded = true
	mat.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	mat.albedo_color = Color(0.85, 0.25, 1.0)
	sm.material = mat
	bolt.mesh = sm
	bolt.translation = pos
	map_root.add_child(bolt)
	projectiles.append({"node": bolt, "dir": dir, "dmg": dmg, "life": 2.4})

func hurt_player(dmg: int):
	if shield_timer <= 0.0:
		player_hp = max(0, player_hp - dmg)
		play_sfx("hurt")
		spawn_dmg_label(player.translation + Vector3(0, 2.0, 0), "-" + str(dmg), Color(1.0, 0.25, 0.25))
		if player_hp <= 0:
			show_gameover_screen()
	else:
		play_sfx("shield")
		spawn_dmg_label(player.translation + Vector3(0, 2.0, 0), "BLOCK!", Color(0.35, 0.9, 1.0))

func open_dungeon_chest():
	chest_opened = true
	chest_ready = false
	chest_anim_t = 0.0
	score += 100
	play_sfx("shield")
	hit_particles.translation = chest_node.translation + Vector3(0, 1.2, 0)
	hit_particles.color = Color(1.0, 0.85, 0.15)
	hit_particles.restart()

	var roll = randi() % 3
	if roll == 0:
		player_max_hp += 25
		player_hp = min(player_max_hp, player_hp + 60)
		spawn_dmg_label(chest_node.translation + Vector3(0, 2.4, 0), "MAX HP +25!", Color(0.3, 1.0, 0.45))
	elif roll == 1:
		bonus_atk += 12
		player_hp = min(player_max_hp, player_hp + 35)
		spawn_dmg_label(chest_node.translation + Vector3(0, 2.4, 0), "SWORD ATK +12!", Color(1.0, 0.8, 0.15))
	else:
		player_hp = player_max_hp
		spawn_dmg_label(chest_node.translation + Vector3(0, 2.4, 0), "FULL HEAL!", Color(0.35, 0.9, 1.0))
	save_progress()

func trigger_skill(idx: int):
	if skill_cds[idx] > 0.0:
		return
	skill_cds[idx] = skill_max_cds[idx]
	action_type = idx + 1
	if idx == 0:
		action_max_time = 0.28
		action_timer = 0.28
		play_sfx("slash")
		if chest_ready and not chest_opened and player.translation.distance_to(chest_node.translation) <= 3.2:
			var c_dir = chest_node.translation - player.translation
			player.rotation.y = atan2(c_dir.x, c_dir.z)
			open_dungeon_chest()
		else:
			face_nearest_enemy()
			hit_enemies(3.2, 45 + bonus_atk)
	elif idx == 1:
		action_max_time = 0.45
		action_timer = 0.45
		play_sfx("spin")
		burst_particles.color = Color(1.0, 0.55, 0.15)
		burst_particles.restart()
		hit_enemies(4.6, 85 + bonus_atk)
	elif idx == 2:
		action_max_time = 0.5
		action_timer = 0.5
		play_sfx("nova")
		burst_particles.color = Color(0.35, 1.0, 0.45)
		burst_particles.restart()
		hit_enemies(7.0, 120 + bonus_atk)
	elif idx == 3:
		action_max_time = 0.4
		action_timer = 0.4
		shield_timer = 4.5
		play_sfx("shield")
		burst_particles.color = Color(0.3, 0.85, 1.0)
		burst_particles.restart()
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
	var any_hit = false
	var last_hit_pos = Vector3.ZERO
	for i in range(enemies.size() - 1, -1, -1):
		var e = enemies[i]
		if e["node"].translation.distance_to(player.translation) <= radius:
			any_hit = true
			last_hit_pos = e["node"].translation + Vector3(0, 1.0, 0)
			e["hp"] -= dmg
			spawn_dmg_label(e["node"].translation + Vector3(0, 2.0, 0), str(dmg), Color(1.0, 0.9, 0.15))
			if e["hp"] <= 0:
				score += 25
				e["node"].queue_free()
				enemies.remove(i)
	if any_hit:
		play_sfx("hit")
		hit_particles.translation = last_hit_pos
		hit_particles.color = Color(1.0, 0.8, 0.25)
		hit_particles.restart()

func spawn_dmg_label(pos: Vector3, text: String, col: Color):
	var lbl = Label.new()
	lbl.text = text
	lbl.add_color_override("font_color", col)
	lbl.rect_scale = Vector2(1.8, 1.8)
	ui_layer.add_child(lbl)
	dmg_labels.append({"label": lbl, "world_pos": pos, "life": 0.85})

func _on_hud_draw():
	hud_node.draw_rect(Rect2(24, 28, 220, 20), Color(0.12, 0.12, 0.15))
	hud_node.draw_rect(Rect2(24, 28, 220 * (float(player_hp) / player_max_hp), 20), Color(0.2, 0.85, 0.35))

	for i in range(4):
		var r = skill_rects[i]
		var c = skill_colors[i] if skill_cds[i] <= 0.0 else Color(0.18, 0.18, 0.22)
		hud_node.draw_rect(r, c)
		hud_node.draw_rect(r, Color(1, 1, 1, 0.4), false, 2.0)

	for e in enemies:
		var scr = camera.unproject_position(e["node"].translation + Vector3(0, 2.2, 0))
		hud_node.draw_rect(Rect2(scr.x - 26, scr.y, 52, 7), Color(0.12, 0.12, 0.15))
		hud_node.draw_rect(Rect2(scr.x - 26, scr.y, 52 * (float(e["hp"]) / e["max_hp"]), 7), Color(0.95, 0.85, 0.15))

	if joy_active:
		hud_node.draw_arc(joy_origin, 55, 0, TAU, 24, Color(1, 1, 1, 0.35), 3.0)
		hud_node.draw_circle(joy_origin + joy_vec * 55, 22, Color(1, 1, 1, 0.55))
