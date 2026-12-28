extends Node3D
## Builds the 360x360m forest terrain with real Poly Haven CC0 PBR textures,
## lake, single realistic Sketchfab Boeing 737 crash wreck (24m+ clear zone),
## Sketchfab log cabin, watchtower, weathered bunker shed, diesel generator,
## camping tents, grounded props (zero floating), MultiMesh conifer/fern/bush/rock
## forest with distance culling (visibility_range_end) for locked 55-60 FPS on mobile.

const MODEL_PATHS := {
	"plane_crash_737": "res://assets/models/airplane_crash_737.glb",
	"airline_seat": "res://assets/models/airline_seat.glb",
	"suitcase": "res://assets/models/suitcase.glb",
	"pine_tree": "res://assets/models/pine_tree.glb",
	"pine_tree_alt": "res://assets/models/pine_tree_alt.glb",
	"forest_fern": "res://assets/models/forest_fern.glb",
	"forest_bush": "res://assets/models/forest_bush.glb",
	"rock": "res://assets/models/rock_boulder.glb",
	"rock_alt": "res://assets/models/rock_boulder_alt.glb",
	"tree_stump": "res://assets/models/tree_stump.glb",
	"fallen_log": "res://assets/models/fallen_log.glb",
	"log_pile": "res://assets/models/log_pile.glb",
	"metal_barrel": "res://assets/models/metal_barrel.glb",
	"camp_lantern": "res://assets/models/camp_lantern.glb",
	"medical_box": "res://assets/models/medical_box.glb",
	"propane_tank": "res://assets/models/propane_tank.glb",
	"ammo_box": "res://assets/models/ammo_box.glb",
	"watchtower": "res://assets/models/watchtower.glb",
	"hunter_cabin": "res://assets/models/hunter_cabin.glb",
	"bunker_shed": "res://assets/models/bunker_shed.glb",
	"diesel_generator": "res://assets/models/diesel_generator.glb",
	"stone_fire_pit": "res://assets/models/stone_fire_pit.glb",
	"military_crate": "res://assets/models/military_crate.glb",
	"wooden_crate": "res://assets/models/wooden_crate.glb",
	"camping_tent": "res://assets/models/camping_tent.glb",
}

var _pbr_cache: Dictionary = {}
var _fire_lights: Array[OmniLight3D] = []
var _flicker_time: float = 0.0
var _smoke_particles: Array[GPUParticles3D] = []
var _smoke_tex: ImageTexture = null


func _ready() -> void:
	_smoke_tex = _create_soft_smoke_texture(64)
	_build_terrain()
	_build_lake()
	_build_crash_site()
	_build_other_pois()
	_build_forest_multimesh()
	GameConfig.graphics_changed.connect(_on_graphics_changed)
	_on_graphics_changed(GameConfig.graphics_quality)


func _process(delta: float) -> void:
	_flicker_time += delta
	for i in range(_fire_lights.size()):
		var light := _fire_lights[i]
		if is_instance_valid(light):
			var base_e: float = float(light.get_meta("base_energy", 1.8))
			var amp: float = base_e * 0.14
			light.light_energy = base_e + sin(_flicker_time * 9.5 + i * 2.1) * amp + sin(_flicker_time * 17.3 + i) * (amp * 0.45)


func _on_graphics_changed(quality: int) -> void:
	for light in _fire_lights:
		if is_instance_valid(light):
			light.shadow_enabled = false
	for p in _smoke_particles:
		if is_instance_valid(p):
			p.amount = 8 if quality == GameConfig.GraphicsQuality.LOW else (12 if quality == GameConfig.GraphicsQuality.MEDIUM else 18)


# ---------------------------------------------------------------------------
# Poly Haven CC0 PBR Material Loader (Terrain)
# ---------------------------------------------------------------------------

func _get_pbr_material(tex_folder: String, tint: Color = Color.WHITE, uv_scale: Vector3 = Vector3.ONE, metallic: float = 0.0, use_vertex_color: bool = false, double_sided: bool = false, triplanar: bool = false) -> StandardMaterial3D:
	var cache_key := "%s_%s_%s_%.2f_%s_%s_%s" % [tex_folder, tint.to_html(), str(uv_scale), metallic, str(use_vertex_color), str(double_sided), str(triplanar)]
	if _pbr_cache.has(cache_key):
		return _pbr_cache[cache_key]

	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.metallic = metallic
	mat.roughness = 0.92
	mat.uv1_scale = uv_scale
	mat.uv1_triplanar = triplanar
	mat.uv1_triplanar_sharpness = 2.0
	mat.vertex_color_use_as_albedo = use_vertex_color
	if double_sided:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var base := "res://assets/textures/%s/" % tex_folder
	var alb: Texture2D = load(base + "albedo.jpg")
	var nrm: Texture2D = load(base + "normal.jpg")
	var rgh: Texture2D = load(base + "roughness.jpg")
	if alb:
		mat.albedo_texture = alb
	if nrm:
		mat.normal_enabled = true
		mat.normal_texture = nrm
		mat.normal_scale = 0.85
	if rgh:
		mat.roughness_texture = rgh
		mat.roughness = 1.0

	_pbr_cache[cache_key] = mat
	return mat


# ---------------------------------------------------------------------------
# Terrain & Lake
# ---------------------------------------------------------------------------

func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var grid_res := 90
	var size := TerrainHeight.WORLD_HALF_SIZE * 2.0
	var step := size / float(grid_res)
	var start := -TerrainHeight.WORLD_HALF_SIZE

	var heights := []
	heights.resize((grid_res + 1) * (grid_res + 1))
	for gz in range(grid_res + 1):
		var z := start + gz * step
		for gx in range(grid_res + 1):
			var x := start + gx * step
			heights[gz * (grid_res + 1) + gx] = TerrainHeight.get_height(x, z)

	var idx_fn := func(gx: int, gz: int) -> int:
		return gz * (grid_res + 1) + gx

	for gz in range(grid_res):
		for gx in range(grid_res):
			var x0 := start + gx * step
			var z0 := start + gz * step
			var x1 := x0 + step
			var z1 := z0 + step

			var p00 := Vector3(x0, heights[idx_fn.call(gx, gz)], z0)
			var p10 := Vector3(x1, heights[idx_fn.call(gx + 1, gz)], z0)
			var p01 := Vector3(x0, heights[idx_fn.call(gx, gz + 1)], z1)
			var p11 := Vector3(x1, heights[idx_fn.call(gx + 1, gz + 1)], z1)

			_add_terrain_tri(st, p00, p10, p11)
			_add_terrain_tri(st, p00, p11, p01)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()

	var mi := MeshInstance3D.new()
	mi.name = "ForestTerrain"
	mi.mesh = mesh
	mi.material_override = _get_pbr_material("forest_floor", Color(0.95, 0.98, 0.92), Vector3(1.0, 1.0, 1.0), 0.0, true)
	add_child(mi)
	mi.create_trimesh_collision()


func _add_terrain_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for p in [a, b, c]:
		st.set_color(_terrain_tint_at(p))
		st.set_uv(Vector2(p.x * 0.22, p.z * 0.22))
		st.add_vertex(p)


func _terrain_tint_at(p: Vector3) -> Color:
	var crash_d := Vector2(p.x, p.z).length()
	if crash_d < 22.0:
		var t := clampf(crash_d / 22.0, 0.0, 1.0)
		return Color(0.50, 0.44, 0.39).lerp(Color(0.85, 0.95, 0.80), t)
	if p.y < 0.65:
		return Color(0.74, 0.72, 0.62)
	if p.y > 7.5:
		return Color(0.82, 0.82, 0.78)
	var n := 0.5 + 0.5 * sin(p.x * 0.14) * cos(p.z * 0.16)
	return Color(0.76, 0.90, 0.72).lerp(Color(0.92, 0.98, 0.85), n)


func _build_lake() -> void:
	var poi: Dictionary = TerrainHeight.POIS["lake_shore"]
	var pos2: Vector2 = poi["pos"]
	var water := MeshInstance3D.new()
	water.name = "LakeWater"
	var plane := PlaneMesh.new()
	plane.size = Vector2(56.0, 56.0)
	water.mesh = plane
	water.position = Vector3(pos2.x, TerrainHeight.WATER_LEVEL, pos2.y)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.18, 0.23, 0.86)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.08
	mat.metallic = 0.30
	water.material_override = mat
	add_child(water)


# ---------------------------------------------------------------------------
# Grounded GLB Instantiation, LOD Culling & Smooth Collider Helpers
# ---------------------------------------------------------------------------

func _footprint_min_height(x: float, z: float, radius: float) -> float:
	var h := TerrainHeight.get_height(x, z)
	if radius > 0.25:
		h = minf(h, TerrainHeight.get_height(x + radius, z))
		h = minf(h, TerrainHeight.get_height(x - radius, z))
		h = minf(h, TerrainHeight.get_height(x, z + radius))
		h = minf(h, TerrainHeight.get_height(x, z - radius))
	return h


func _place_grounded_glb(
	key: String,
	node_name: String,
	x: float,
	z: float,
	rot_deg: Vector3 = Vector3.ZERO,
	sink_m: float = 0.10,
	footprint_r: float = 0.0,
	add_trimesh: bool = false,
	cast_shadows: bool = true,
	vis_range_end: float = 0.0
) -> Node3D:
	var scene: PackedScene = load(MODEL_PATHS[key])
	if scene == null:
		push_error("Failed to load GLB model: " + MODEL_PATHS[key])
		return null
	var inst := scene.instantiate() as Node3D
	inst.name = node_name
	var gy := _footprint_min_height(x, z, footprint_r) - sink_m
	inst.position = Vector3(x, gy, z)
	inst.rotation_degrees = rot_deg
	add_child(inst)
	if add_trimesh:
		_add_trimesh_collisions_recursive(inst)
	_configure_visuals_recursive(inst, cast_shadows, vis_range_end)
	return inst


func _configure_visuals_recursive(node: Node, cast_shadows: bool, vis_range_end: float) -> void:
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		if not cast_shadows:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if vis_range_end > 0.0:
			gi.visibility_range_end = vis_range_end
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	for child in node.get_children():
		_configure_visuals_recursive(child, cast_shadows, vis_range_end)


func _add_trimesh_collisions_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).create_trimesh_collision()
	for child in node.get_children():
		_add_trimesh_collisions_recursive(child)


func _add_box_collider(parent: Node3D, col_name: String, pos: Vector3, size: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var col := CollisionShape3D.new()
	col.name = col_name
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	col.position = pos
	col.rotation_degrees = rot_deg
	parent.add_child(col)


func _add_capsule_collider(parent: Node3D, col_name: String, pos: Vector3, radius: float, height: float, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var col := CollisionShape3D.new()
	col.name = col_name
	var cap := CapsuleShape3D.new()
	cap.radius = radius
	cap.height = height
	col.shape = cap
	col.position = pos
	col.rotation_degrees = rot_deg
	parent.add_child(col)


# ---------------------------------------------------------------------------
# POI #1: Single Realistic Sketchfab Boeing 737 Crash Wreck (24m+ Clear Zone)
# ---------------------------------------------------------------------------

func _build_crash_site() -> void:
	# 1. SINGLE Realistic Damaged Boeing 737 Crash Wreck grounded cleanly on flat 24m clearing
	var wreck := _place_grounded_glb(
		"plane_crash_737",
		"Boeing737CrashWreck",
		0.0, -2.5,
		Vector3(0.0, 24.0, 0.0),
		0.18,
		8.0,
		false,
		true,
		0.0
	)
	if wreck:
		_style_airplane_wreck(wreck)
		var body := StaticBody3D.new()
		body.name = "Crash737SmoothColliders"
		wreck.add_child(body)
		# Smooth snag-free fuselage + wings colliders matching 20.0 x 7.5 x 26.0m wreck
		_add_capsule_collider(body, "FuselageCol", Vector3(0.0, 2.2, 0.0), 2.1, 24.0, Vector3(90.0, 0.0, 0.0))
		_add_box_collider(body, "WingsCol", Vector3(0.0, 1.8, -0.5), Vector3(19.5, 1.5, 4.2))

	# Single warm crash fire & optimized low-overdraw smoke plume beside damaged wing
	_spawn_fire_and_smoke(Vector3(-7.8, TerrainHeight.get_height(-7.8, -1.5) + 0.25, -1.5), true)
	_spawn_fire_and_smoke(Vector3(6.2, TerrainHeight.get_height(6.2, 4.5) + 0.15, 4.5), false)

	# 2. Grounded Sketchfab Airline Seats ejected around crash clearing (sunk 0.12m -> ZERO floating!)
	var seat_spots := [
		{"x": -6.2, "z": 9.5, "rot": Vector3(0.0, 34.0, 0.0)},
		{"x": 7.8, "z": 6.8, "rot": Vector3(0.0, -68.0, 0.0)},
		{"x": -2.4, "z": 12.2, "rot": Vector3(0.0, 142.0, 0.0)},
	]
	for si in range(seat_spots.size()):
		var sd: Dictionary = seat_spots[si]
		var seat_inst := _place_grounded_glb(
			"airline_seat", "EjectedAirlineSeat_%d" % si,
			float(sd["x"]), float(sd["z"]), sd["rot"],
			0.12, 0.6, false, false, 70.0
		)
		if seat_inst:
			var sbody := StaticBody3D.new()
			_add_box_collider(sbody, "SeatRowCol", Vector3(0.0, 0.52, 0.0), Vector3(1.62, 1.05, 0.68))
			seat_inst.add_child(sbody)

	# 3. Grounded Poly Haven Vintage Suitcases (exact AABB min.y grounding + 0.035m slope margin)
	var suitcase_spots := [
		Vector2(3.4, 9.6),
		Vector2(-4.8, 11.4),
		Vector2(-8.2, 6.2),
		Vector2(9.2, 1.8),
		Vector2(-9.5, -6.4),
		Vector2(5.4, -11.2),
	]
	for i in range(suitcase_spots.size()):
		var sp: Vector2 = suitcase_spots[i]
		var sc := _place_grounded_glb(
			"suitcase", "Suitcase_%d" % i, sp.x, sp.y,
			Vector3(0.0, i * 57.0, 0.0), 0.0, 0.0, false, false, 58.0
		)
		if sc:
			sc.scale = Vector3(1.35, 1.35, 1.35)
			var min_y := _compute_local_aabb_min_y(sc)
			var ground_y := TerrainHeight.get_height(sp.x, sp.y)
			sc.position.y = ground_y - (min_y * sc.scale.y) - 0.035
			var sbody := StaticBody3D.new()
			sbody.name = "InteractBody"
			sbody.collision_layer = 1 | 4
			sbody.set_meta("interact_title", "Valiz #%d" % (i + 1))
			sbody.set_meta("interact_action", "Erzak ara")
			sbody.set_meta("looted", false)
			_add_box_collider(sbody, "SuitcaseBox", Vector3(0.0, 0.16, 0.0), Vector3(0.78, 0.34, 0.38))
			sc.add_child(sbody)

	# 4. Grounded Crash Clearing Props (Military Crate, Medical Box, Barrel, Horizontal Fallen Log)
	var crate := _place_grounded_glb("military_crate", "CrashMilitaryCrate", -5.2, 13.0, Vector3(0.0, 22.0, 0.0), 0.05, 0.5, false, false, 75.0)
	if crate:
		var cbody := StaticBody3D.new()
		_add_box_collider(cbody, "CrateCol", Vector3(0.0, 0.12, 0.0), Vector3(1.15, 0.24, 0.65))
		crate.add_child(cbody)

	_place_grounded_glb("medical_box", "CrashMedicalBox", 2.8, 11.2, Vector3(0.0, -32.0, 0.0), 0.03, 0.2, false, false, 60.0)

	var barrel := _place_grounded_glb("metal_barrel", "CrashBarrel", -6.4, 12.2, Vector3(0.0, 15.0, 0.0), 0.08, 0.3, false, false, 75.0)
	if barrel:
		var bbody := StaticBody3D.new()
		_add_capsule_collider(bbody, "BarrelCol", Vector3(0.0, 0.46, 0.0), 0.32, 0.92)
		barrel.add_child(bbody)

	# Horizontally normalized fallen_log.glb (sunk 0.12m -> sits flush on forest floor!)
	var crash_log := _place_grounded_glb("fallen_log", "CrashFallenLog", 11.4, 8.6, Vector3(0.0, 26.0, 0.0), 0.12, 1.4, false, false, 85.0)
	if crash_log:
		var lbody := StaticBody3D.new()
		_add_capsule_collider(lbody, "LogCol", Vector3(0.0, 0.24, 0.0), 0.28, 3.3, Vector3(0.0, 0.0, 90.0))
		crash_log.add_child(lbody)


func _compute_local_aabb_min_y(root: Node3D) -> float:
	var min_y := 1e9
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh:
				var aabb := mi.mesh.get_aabb()
				for cx in [aabb.position.x, aabb.end.x]:
					for cy in [aabb.position.y, aabb.end.y]:
						for cz in [aabb.position.z, aabb.end.z]:
							var p := xf * Vector3(cx, cy, cz)
							if p.y < min_y:
								min_y = p.y
		for c in n.get_children():
			var cxf := xf
			if c is Node3D:
				cxf = xf * (c as Node3D).transform
			stack.append([c, cxf])
	return 0.0 if min_y > 1e8 else min_y


func _style_airplane_wreck(wreck: Node3D) -> void:
	# 1. Realistic weathered/scorched PBR materials (triplanar riveted hull, aluminum wings, navy tail, gunmetal engines, charred interior)
	var hull_mat := _get_pbr_material("airplane_hull", Color(0.92, 0.91, 0.89), Vector3(0.32, 0.32, 0.32), 0.26, false, true, true)
	hull_mat.roughness = 0.78
	var wing_mat := _get_pbr_material("airplane_hull", Color(0.76, 0.78, 0.80), Vector3(0.36, 0.36, 0.36), 0.42, false, true, true)
	wing_mat.roughness = 0.72
	var tail_mat := _get_pbr_material("airplane_hull", Color(0.24, 0.32, 0.44), Vector3(0.34, 0.34, 0.34), 0.30, false, true, true)
	tail_mat.roughness = 0.74
	var engine_mat := _get_pbr_material("metal_plate_02", Color(0.34, 0.36, 0.40), Vector3(0.55, 0.55, 0.55), 0.65, false, true, true)
	engine_mat.roughness = 0.62
	var charred_mat := _get_pbr_material("airplane_charred", Color(0.22, 0.20, 0.19), Vector3(0.45, 0.45, 0.45), 0.22, false, true, true)
	charred_mat.roughness = 0.88

	_apply_wreck_materials_recursive(wreck, hull_mat, wing_mat, tail_mat, engine_mat, charred_mat)

	# 2. Dark reflective cockpit windshield panes + charcoal frame on upper nose (z = 10.0..11.15)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.03, 0.06, 0.09)
	glass_mat.metallic = 0.85
	glass_mat.roughness = 0.08

	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.11, 0.12, 0.14)
	frame_mat.metallic = 0.45
	frame_mat.roughness = 0.62

	var cockpit_holder := Node3D.new()
	cockpit_holder.name = "CockpitWindshield"
	wreck.add_child(cockpit_holder)

	var panes := [
		{"pos": Vector3(-0.30, 2.26, 10.72), "rot": Vector3(-34.0, -24.0, -6.0), "size": Vector3(0.56, 0.42, 0.08)},
		{"pos": Vector3(0.36, 2.26, 10.72), "rot": Vector3(-34.0, 24.0, 6.0), "size": Vector3(0.56, 0.42, 0.08)},
		{"pos": Vector3(-0.74, 2.22, 10.22), "rot": Vector3(-16.0, -64.0, -8.0), "size": Vector3(0.54, 0.38, 0.08)},
		{"pos": Vector3(0.80, 2.22, 10.22), "rot": Vector3(-16.0, 64.0, 8.0), "size": Vector3(0.54, 0.38, 0.08)},
		{"pos": Vector3(-0.96, 2.18, 9.64), "rot": Vector3(-6.0, -84.0, -4.0), "size": Vector3(0.50, 0.36, 0.08)},
		{"pos": Vector3(1.02, 2.18, 9.64), "rot": Vector3(-6.0, 84.0, 4.0), "size": Vector3(0.50, 0.36, 0.08)},
	]
	for pi in range(panes.size()):
		var pd: Dictionary = panes[pi]
		var fbox := BoxMesh.new()
		fbox.size = (pd["size"] as Vector3) + Vector3(0.06, 0.06, -0.02)
		var fmi := MeshInstance3D.new()
		fmi.mesh = fbox
		fmi.material_override = frame_mat
		fmi.position = pd["pos"]
		fmi.rotation_degrees = pd["rot"]
		fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cockpit_holder.add_child(fmi)

		var gbox := BoxMesh.new()
		gbox.size = pd["size"]
		var gmi := MeshInstance3D.new()
		gmi.mesh = gbox
		gmi.material_override = glass_mat
		gmi.position = pd["pos"]
		gmi.rotation_degrees = pd["rot"]
		gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cockpit_holder.add_child(gmi)

	# 3. Airline cheatline stripes along fuselage sides (front, mid, tail)
	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.albedo_color = Color(0.48, 0.14, 0.13)
	stripe_mat.roughness = 0.78
	stripe_mat.metallic = 0.18
	for seg in [
		{"z0": 6.1, "z1": 9.1, "r": 1.29},
		{"z0": -2.95, "z1": 4.4, "r": 1.335},
		{"z0": -9.2, "z1": -5.3, "r": 1.32},
	]:
		var seg_len: float = float(seg["z1"]) - float(seg["z0"])
		var seg_mid: float = (float(seg["z0"]) + float(seg["z1"])) * 0.5
		var rad: float = float(seg["r"])
		for side in [-1.0, 1.0]:
			var sbox := BoxMesh.new()
			sbox.size = Vector3(0.04, 0.22, seg_len)
			var smi := MeshInstance3D.new()
			smi.mesh = sbox
			smi.material_override = stripe_mat
			smi.position = Vector3(0.035 + side * rad, 1.98, seg_mid)
			smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wreck.add_child(smi)

	# 4. Instanced dark reflective passenger windows along both fuselage sides (single MultiMesh draw call!)
	var win_xforms: Array[Transform3D] = []
	for z_range in [
		{"z0": 6.4, "z1": 8.8, "r": 1.30},
		{"z0": -2.6, "z1": 4.1, "r": 1.345},
		{"z0": -8.4, "z1": -5.6, "r": 1.33},
	]:
		var z := float(z_range["z0"])
		var z_end := float(z_range["z1"])
		var rad := float(z_range["r"])
		while z <= z_end:
			for side in [-1.0, 1.0]:
				var pos := Vector3(0.035 + side * rad, 2.28, z)
				win_xforms.append(Transform3D(Basis.IDENTITY, pos))
			z += 0.68

	var win_mesh := BoxMesh.new()
	win_mesh.size = Vector3(0.05, 0.28, 0.21)
	win_mesh.material = glass_mat
	var wmmi := MultiMeshInstance3D.new()
	wmmi.name = "FuselagePassengerWindows"
	wmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wmmi.visibility_range_end = 95.0
	var wmm := MultiMesh.new()
	wmm.transform_format = MultiMesh.TRANSFORM_3D
	wmm.mesh = win_mesh
	wmm.instance_count = win_xforms.size()
	for wi in range(win_xforms.size()):
		wmm.set_instance_transform(wi, win_xforms[wi])
	wmmi.multimesh = wmm
	wreck.add_child(wmmi)

	# 5. Scorched dark charred broken fuselage cross-section bulkheads (eliminates flat gray severed caps!)
	var hollow_mat := StandardMaterial3D.new()
	hollow_mat.albedo_color = Color(0.04, 0.035, 0.035)
	hollow_mat.roughness = 0.96
	for cap_z in [-3.17, -5.09]:
		var outer := CylinderMesh.new()
		outer.top_radius = 1.29
		outer.bottom_radius = 1.29
		outer.height = 0.14
		outer.radial_segments = 20
		var omi := MeshInstance3D.new()
		omi.mesh = outer
		omi.material_override = charred_mat
		omi.position = Vector3(0.035, 2.02, cap_z)
		omi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		omi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wreck.add_child(omi)

		var inner := CylinderMesh.new()
		inner.top_radius = 1.02
		inner.bottom_radius = 1.02
		inner.height = 0.17
		inner.radial_segments = 18
		var imi := MeshInstance3D.new()
		imi.mesh = inner
		imi.material_override = hollow_mat
		imi.position = Vector3(0.035, 2.02, cap_z)
		imi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		imi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wreck.add_child(imi)


func _apply_wreck_materials_recursive(node: Node, hull_mat: Material, wing_mat: Material, tail_mat: Material, engine_mat: Material, charred_mat: Material) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var nm := mi.name.to_lower()
		var target_mat: Material = hull_mat
		if "motor" in nm:
			target_mat = engine_mat
		elif "timon" in nm:
			target_mat = tail_mat
		elif "ala" in nm or "aleron" in nm or "slats" in nm or "trozo" in nm:
			target_mat = wing_mat
		elif "circle" in nm or "cylinder" in nm or "plane" in nm or "cube" in nm or "morro_1" in nm or "morro_2" in nm or "morro_3" in nm:
			target_mat = charred_mat
		mi.material_override = target_mat
	for c in node.get_children():
		_apply_wreck_materials_recursive(c, hull_mat, wing_mat, tail_mat, engine_mat, charred_mat)


func _brighten_cabin_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.mesh.surface_get_material(s)
				if mat is StandardMaterial3D:
					var sm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					var mname := sm.resource_name.to_lower()
					if "glass" in mname:
						sm.emission_enabled = true
						sm.emission = Color(0.62, 0.44, 0.22)
						sm.emission_energy_multiplier = 0.28
					else:
						# Lift dark shadow-side wood albedo & balance roughness so planks remain readable
						sm.albedo_color = Color(
							minf(sm.albedo_color.r * 1.48, 1.5),
							minf(sm.albedo_color.g * 1.42, 1.45),
							minf(sm.albedo_color.b * 1.32, 1.35),
							sm.albedo_color.a
						)
						sm.roughness = clampf(sm.roughness, 0.68, 0.84)
					mi.set_surface_override_material(s, sm)
	for c in node.get_children():
		_brighten_cabin_materials(c)


# ---------------------------------------------------------------------------
# Soft Low-Overdraw Billboard Smoke Plume
# ---------------------------------------------------------------------------

func _create_soft_smoke_texture(sz: int = 64) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half := float(sz) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var r2 := dx * dx + dy * dy
			var alpha := 0.0
			if r2 < 1.0:
				alpha = pow(1.0 - r2, 2.2) * 0.62
			img.set_pixel(x, y, Color(0.85, 0.85, 0.88, alpha))
	return ImageTexture.create_from_image(img)


func _spawn_fire_and_smoke(pos: Vector3, with_light: bool = true) -> void:
	var holder := Node3D.new()
	holder.name = "CrashFire"
	holder.position = pos
	add_child(holder)

	if with_light:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.56, 0.22)
		light.light_energy = 2.0
		light.omni_range = 10.0
		light.shadow_enabled = false
		light.set_meta("base_energy", 2.0)
		light.position = Vector3(0.0, 1.1, 0.0)
		holder.add_child(light)
		_fire_lights.append(light)

	var smoke := GPUParticles3D.new()
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.amount = 12
	smoke.lifetime = 4.8
	smoke.visibility_aabb = AABB(Vector3(-8, -1, -8), Vector3(16, 20, 16))
	smoke.visibility_range_end = 110.0

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 0.50
	pmat.direction = Vector3(0.15, 1.0, 0.05)
	pmat.spread = 14.0
	pmat.initial_velocity_min = 1.6
	pmat.initial_velocity_max = 2.7
	pmat.gravity = Vector3(0.28, 0.28, 0.0)
	pmat.angular_velocity_min = -20.0
	pmat.angular_velocity_max = 20.0
	pmat.angle_min = 0.0
	pmat.angle_max = 360.0
	pmat.scale_min = 0.95
	pmat.scale_max = 1.65

	var scale_curve := CurveTexture.new()
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.55))
	sc.add_point(Vector2(0.5, 1.20))
	sc.add_point(Vector2(1.0, 1.85))
	scale_curve.curve = sc
	pmat.scale_curve = scale_curve

	var grad := Gradient.new()
	grad.set_color(0, Color(0.28, 0.20, 0.16, 0.0))
	grad.add_point(0.12, Color(0.22, 0.21, 0.22, 0.38))
	grad.add_point(0.65, Color(0.18, 0.19, 0.20, 0.22))
	grad.set_color(grad.get_point_count() - 1, Color(0.20, 0.21, 0.22, 0.0))
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	pmat.color_ramp = grad_tex
	smoke.process_material = pmat

	var quad := QuadMesh.new()
	quad.size = Vector2(1.15, 1.15)
	var smat := StandardMaterial3D.new()
	smat.albedo_texture = _smoke_tex
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.vertex_color_use_as_albedo = true
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smat.billboard_keep_scale = true
	smat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = smat
	smoke.draw_pass_1 = quad

	holder.add_child(smoke)
	_smoke_particles.append(smoke)


# ---------------------------------------------------------------------------
# POIs #2, #3, #4, #5 — 100% Real Sketchfab & Poly Haven 3D GLB Models
# ---------------------------------------------------------------------------

func _build_other_pois() -> void:
	# POI #2: Sketchfab Wooden Watchtower
	var wt_pos: Vector2 = TerrainHeight.POIS["watchtower"]["pos"]
	var wt := _place_grounded_glb("watchtower", "ForestWatchtower", wt_pos.x, wt_pos.y, Vector3(0.0, -35.0, 0.0), 0.18, 2.5, false, true, 140.0)
	if wt:
		var wt_body := StaticBody3D.new()
		_add_box_collider(wt_body, "TowerBaseCol", Vector3(0.0, 5.2, 0.0), Vector3(4.2, 10.4, 4.2))
		wt.add_child(wt_body)

	_place_grounded_glb("wooden_crate", "WatchtowerCrate", wt_pos.x - 4.2, wt_pos.y + 2.5, Vector3(0.0, 18.0, 0.0), 0.06, 0.4, false, false, 70.0)
	var wt_barrel := _place_grounded_glb("metal_barrel", "WatchtowerBarrel", wt_pos.x - 3.3, wt_pos.y + 3.2, Vector3.ZERO, 0.08, 0.3, false, false, 70.0)
	if wt_barrel:
		var wb := StaticBody3D.new()
		_add_capsule_collider(wb, "BarrelCol", Vector3(0.0, 0.46, 0.0), 0.32, 0.92)
		wt_barrel.add_child(wb)
	_place_grounded_glb("ammo_box", "WatchtowerAmmo", wt_pos.x - 4.2, wt_pos.y + 3.6, Vector3(0.0, 42.0, 0.0), 0.03, 0.2, false, false, 55.0)

	# POI #3: Sketchfab Wooden Log Hunter Cabin + Fire Pit + Tent + Firewood Log Pile + Lantern
	var hc_pos: Vector2 = TerrainHeight.POIS["hunter_cabin"]["pos"]
	var hc := _place_grounded_glb("hunter_cabin", "HunterCabin", hc_pos.x, hc_pos.y, Vector3(0.0, 28.0, 0.0), 0.18, 3.2, false, true, 135.0)
	if hc:
		_brighten_cabin_materials(hc)
		var hc_porch_light := OmniLight3D.new()
		hc_porch_light.light_color = Color(1.0, 0.78, 0.50)
		hc_porch_light.light_energy = 0.75
		hc_porch_light.omni_range = 7.5
		hc_porch_light.shadow_enabled = false
		hc_porch_light.position = Vector3(0.0, 2.2, 2.8)
		hc.add_child(hc_porch_light)
		var hc_body := StaticBody3D.new()
		_add_box_collider(hc_body, "CabinWallCol", Vector3(0.0, 2.3, 0.0), Vector3(6.4, 4.6, 4.5))
		hc.add_child(hc_body)

	_place_grounded_glb("stone_fire_pit", "CabinFirePit", hc_pos.x + 5.6, hc_pos.y + 4.0, Vector3.ZERO, 0.08, 0.8, false, false, 75.0)
	var tent := _place_grounded_glb("camping_tent", "CabinCampTent", hc_pos.x - 6.8, hc_pos.y + 3.2, Vector3(0.0, 52.0, 0.0), 0.12, 1.4, false, false, 90.0)
	if tent:
		var tbody := StaticBody3D.new()
		_add_box_collider(tbody, "TentCol", Vector3(0.0, 0.85, 0.0), Vector3(3.0, 1.7, 2.0))
		tent.add_child(tbody)
	_place_grounded_glb("log_pile", "CabinLogPile", hc_pos.x + 4.8, hc_pos.y - 3.6, Vector3(0.0, 18.0, 0.0), 0.10, 1.0, false, false, 75.0)
	_place_grounded_glb("wooden_crate", "CabinCrate", hc_pos.x + 4.4, hc_pos.y - 1.6, Vector3(0.0, -15.0, 0.0), 0.06, 0.4, false, false, 70.0)

	var lantern := _place_grounded_glb("camp_lantern", "CabinLantern", hc_pos.x + 4.4, hc_pos.y - 1.6, Vector3(0.0, 20.0, 0.0), -0.34, 0.1, false, false, 60.0)
	if lantern:
		var l_light := OmniLight3D.new()
		l_light.light_color = Color(1.0, 0.68, 0.30)
		l_light.light_energy = 1.6
		l_light.omni_range = 9.0
		l_light.shadow_enabled = false
		l_light.set_meta("base_energy", 1.6)
		l_light.position = Vector3(0.0, 0.25, 0.0)
		lantern.add_child(l_light)
		_fire_lights.append(l_light)

	var hc_barrel := _place_grounded_glb("metal_barrel", "CabinBarrel", hc_pos.x + 5.5, hc_pos.y - 1.2, Vector3.ZERO, 0.08, 0.3, false, false, 70.0)
	if hc_barrel:
		var hbb := StaticBody3D.new()
		_add_capsule_collider(hbb, "BarrelCol", Vector3(0.0, 0.46, 0.0), 0.32, 0.92)
		hc_barrel.add_child(hbb)

	# POI #4: Lake Shore Campsite (Sketchfab Tent + Grounded Horizontal Fallen Log)
	var lk_pos: Vector2 = TerrainHeight.POIS["lake_shore"]["pos"]
	_place_grounded_glb("camping_tent", "LakeCampTent", lk_pos.x + 22.0, lk_pos.y - 6.0, Vector3(0.0, -70.0, 0.0), 0.12, 1.4, false, false, 90.0)
	_place_grounded_glb("fallen_log", "LakeFallenLog", lk_pos.x + 19.2, lk_pos.y - 4.0, Vector3(0.0, -35.0, 0.0), 0.12, 1.4, false, false, 85.0)

	# POI #5: Sketchfab Weathered Bunker Shed + Sketchfab Diesel Generator + Crates
	var bk_pos: Vector2 = TerrainHeight.POIS["bunker"]["pos"]
	var shed := _place_grounded_glb("bunker_shed", "BunkerShed", bk_pos.x, bk_pos.y, Vector3(0.0, -145.0, 0.0), 0.18, 3.0, false, true, 135.0)
	if shed:
		_brighten_cabin_materials(shed)
		var shed_porch_light := OmniLight3D.new()
		shed_porch_light.light_color = Color(1.0, 0.80, 0.54)
		shed_porch_light.light_energy = 0.82
		shed_porch_light.omni_range = 8.0
		shed_porch_light.shadow_enabled = false
		shed_porch_light.position = Vector3(0.0, 2.2, -2.8)
		shed.add_child(shed_porch_light)
		var sbody := StaticBody3D.new()
		_add_box_collider(sbody, "ShedCol", Vector3(0.0, 1.9, 0.0), Vector3(6.6, 3.8, 4.4))
		shed.add_child(sbody)

	var gen := _place_grounded_glb("diesel_generator", "BunkerDieselGenerator", bk_pos.x - 4.6, bk_pos.y - 1.2, Vector3(0.0, 25.0, 0.0), 0.10, 0.8, false, false, 90.0)
	if gen:
		var gbody := StaticBody3D.new()
		_add_box_collider(gbody, "GenCol", Vector3(0.0, 0.72, 0.0), Vector3(1.9, 1.45, 0.95))
		gen.add_child(gbody)

	_place_grounded_glb("military_crate", "BunkerCrate", bk_pos.x - 4.8, bk_pos.y + 3.0, Vector3(0.0, 35.0, 0.0), 0.06, 0.5, false, false, 70.0)
	_place_grounded_glb("propane_tank", "BunkerPropane", bk_pos.x - 3.6, bk_pos.y + 3.6, Vector3(0.0, 15.0, 0.0), 0.06, 0.3, false, false, 65.0)
	_place_grounded_glb("medical_box", "BunkerMedBox", bk_pos.x - 5.2, bk_pos.y + 2.2, Vector3(0.0, -20.0, 0.0), 0.03, 0.2, false, false, 60.0)


# ---------------------------------------------------------------------------
# MultiMesh Forest (2 Pine Species + Ferns + Bushes + 2 Mossy Boulders +
# Stumps + Horizontal Fallen Logs) with Distance Culling & Accurate Colliders
# ---------------------------------------------------------------------------

func _extract_mesh_and_scale(glb_key: String) -> Dictionary:
	var scene: PackedScene = load(MODEL_PATHS[glb_key])
	if scene == null:
		return {}
	var tmp := scene.instantiate() as Node3D
	var res := _find_mesh_with_xform(tmp, Transform3D.IDENTITY)
	tmp.queue_free()
	return res


func _find_mesh_with_xform(node: Node, parent_xf: Transform3D) -> Dictionary:
	var cur_xf := parent_xf
	if node is Node3D:
		cur_xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return {"mesh": (node as MeshInstance3D).mesh, "xform": cur_xf}
	for c in node.get_children():
		var found := _find_mesh_with_xform(c, cur_xf)
		if not found.is_empty():
			return found
	return {}


func _optimize_foliage_mesh(mesh: Mesh, scissor_threshold: float = 0.58) -> Mesh:
	var mcopy := mesh.duplicate() as Mesh
	for s in range(mcopy.get_surface_count()):
		var mat := mcopy.surface_get_material(s)
		if mat is StandardMaterial3D:
			var sm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			if sm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR or sm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
				sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				sm.alpha_scissor_threshold = scissor_threshold
				sm.normal_enabled = false  # Cuts mobile fragment ALU on dense alpha-tested needle cards
			mcopy.surface_set_material(s, sm)
	return mcopy


func _build_forest_multimesh() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261228

	var trunk_body := StaticBody3D.new()
	trunk_body.name = "ForestTreeColliders"
	add_child(trunk_body)

	# 1. Realistic Conifer Pine Species (strictly outside 24m+ crash clear zone!)
	# Mobile FPS optimization: tighter ALPHA_SCISSOR (0.58) + only primary species casts shadows
	var tree_infos := [
		{"key": "pine_tree", "count": 215, "name": "TallPineMultiMesh", "trunk_r": 0.38, "shadows": true},
		{"key": "pine_tree_alt", "count": 165, "name": "ForestPineMultiMesh", "trunk_r": 0.32, "shadows": false},
	]
	for tinfo in tree_infos:
		var data := _extract_mesh_and_scale(tinfo["key"])
		if data.is_empty():
			continue
		var mesh: Mesh = _optimize_foliage_mesh(data["mesh"], 0.58)
		var local_xf: Transform3D = data["xform"]
		var transforms: Array[Transform3D] = []
		var base_r: float = float(tinfo["trunk_r"])

		for _i in range(int(tinfo["count"])):
			var x := rng.randf_range(-162.0, 162.0)
			var z := rng.randf_range(-162.0, 162.0)
			if TerrainHeight.is_in_poi_clearing(x, z, 2.5):
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL + 0.55:
				continue

			var sc := rng.randf_range(0.85, 1.28)
			var yaw := rng.randf_range(0.0, TAU)
			var basis := Basis.from_euler(Vector3(rng.randf_range(-0.03, 0.03), yaw, rng.randf_range(-0.03, 0.03)))
			basis = basis.scaled(Vector3(sc, sc * rng.randf_range(0.92, 1.12), sc))
			transforms.append(Transform3D(basis, Vector3(x, y - 0.14, z)) * local_xf)

			var t_shape := CylinderShape3D.new()
			t_shape.radius = base_r * sc
			t_shape.height = 6.5
			var col := CollisionShape3D.new()
			col.shape = t_shape
			col.position = Vector3(x, y + 3.0, z)
			trunk_body.add_child(col)

		var mmi := MultiMeshInstance3D.new()
		mmi.name = tinfo["name"]
		if not bool(tinfo["shadows"]):
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 145.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = transforms.size()
		for i in range(transforms.size()):
			mm.set_instance_transform(i, transforms[i])
		mmi.multimesh = mm
		add_child(mmi)

	# 2. Forest Ferns & Richer Forest Bushes (shadows OFF + 36m/45m visibility culling for locked 60 FPS!)
	for uinfo in [
		{"key": "forest_fern", "count": 78, "name": "ForestFernMultiMesh", "smin": 0.75, "smax": 1.25, "vis": 36.0},
		{"key": "forest_bush", "count": 175, "name": "ForestBushMultiMesh", "smin": 0.80, "smax": 1.45, "vis": 45.0},
	]:
		var udata := _extract_mesh_and_scale(uinfo["key"])
		if udata.is_empty():
			continue
		var umesh: Mesh = _optimize_foliage_mesh(udata["mesh"], 0.55)
		var u_local: Transform3D = udata["xform"]
		var u_xforms: Array[Transform3D] = []
		for _i in range(int(uinfo["count"])):
			var x := rng.randf_range(-128.0, 128.0)
			var z := rng.randf_range(-128.0, 128.0)
			if Vector2(x, z).length() < 16.0:
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL + 0.4:
				continue
			var sc := rng.randf_range(float(uinfo["smin"]), float(uinfo["smax"]))
			var basis := Basis.from_euler(Vector3(0.0, rng.randf_range(0.0, TAU), 0.0)).scaled(Vector3.ONE * sc)
			u_xforms.append(Transform3D(basis, Vector3(x, y - 0.08, z)) * u_local)

		var ummi := MultiMeshInstance3D.new()
		ummi.name = uinfo["name"]
		ummi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ummi.visibility_range_end = float(uinfo["vis"])
		ummi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		var umm := MultiMesh.new()
		umm.transform_format = MultiMesh.TRANSFORM_3D
		umm.mesh = umesh
		umm.instance_count = u_xforms.size()
		for i in range(u_xforms.size()):
			umm.set_instance_transform(i, u_xforms[i])
		ummi.multimesh = umm
		add_child(ummi)

	# 3. Richer Poly Haven Mossy Forest Boulders (shadowless detail boulders at 45m culling + large landmark rocks)
	var rock_body := StaticBody3D.new()
	rock_body.name = "ForestRockColliders"
	add_child(rock_body)

	for rinfo in [
		{"key": "rock", "count": 72, "name": "MossyBoulderMultiMeshA", "col_r": 0.82, "shadows": false, "vis": 95.0, "smin": 0.75, "smax": 1.95},
		{"key": "rock_alt", "count": 125, "name": "MossyBoulderMultiMeshB", "col_r": 0.62, "shadows": false, "vis": 45.0, "smin": 0.45, "smax": 1.35},
	]:
		var rock_data := _extract_mesh_and_scale(rinfo["key"])
		if rock_data.is_empty():
			continue
		var rmesh: Mesh = rock_data["mesh"]
		var r_local: Transform3D = rock_data["xform"]
		var rock_transforms: Array[Transform3D] = []
		var col_r: float = float(rinfo["col_r"])

		for _i in range(int(rinfo["count"])):
			var x := rng.randf_range(-148.0, 148.0)
			var z := rng.randf_range(-148.0, 148.0)
			if TerrainHeight.is_in_poi_clearing(x, z, 2.0):
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL - 0.4:
				continue
			var sc := rng.randf_range(float(rinfo["smin"]), float(rinfo["smax"]))
			var sy := sc * rng.randf_range(0.72, 1.10)
			var basis := Basis.from_euler(Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(0.0, TAU), rng.randf_range(-0.12, 0.12)))
			basis = basis.scaled(Vector3(sc, sy, sc))
			rock_transforms.append(Transform3D(basis, Vector3(x, y - 0.14, z)) * r_local)

			if sc >= 0.75:
				var r_col := CollisionShape3D.new()
				var r_sphere := SphereShape3D.new()
				r_sphere.radius = col_r * sc
				r_col.shape = r_sphere
				r_col.position = Vector3(x, y + 0.34 * sy, z)
				rock_body.add_child(r_col)

		var rmmi := MultiMeshInstance3D.new()
		rmmi.name = rinfo["name"]
		if not bool(rinfo["shadows"]):
			rmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rmmi.visibility_range_end = float(rinfo["vis"])
		rmmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		var rmm := MultiMesh.new()
		rmm.transform_format = MultiMesh.TRANSFORM_3D
		rmm.mesh = rmesh
		rmm.instance_count = rock_transforms.size()
		for i in range(rock_transforms.size()):
			rmm.set_instance_transform(i, rock_transforms[i])
		rmmi.multimesh = rmm
		add_child(rmmi)

	# 4. Richer Grounded Tree Stumps & Horizontal Fallen Logs (shadowless + 45m culling for locked 60 FPS!)
	var stump_data := _extract_mesh_and_scale("tree_stump")
	if not stump_data.is_empty():
		var smesh: Mesh = stump_data["mesh"]
		var s_local: Transform3D = stump_data["xform"]
		var s_xforms: Array[Transform3D] = []
		for _i in range(44):
			var x := rng.randf_range(-115.0, 115.0)
			var z := rng.randf_range(-115.0, 115.0)
			if TerrainHeight.is_in_poi_clearing(x, z, 2.0):
				continue
			var y := _footprint_min_height(x, z, 0.6)
			if y < TerrainHeight.WATER_LEVEL + 0.5:
				continue
			var sc := rng.randf_range(0.45, 0.76)
			var basis := Basis.from_euler(Vector3(0.0, rng.randf_range(0.0, TAU), 0.0)).scaled(Vector3.ONE * sc)
			s_xforms.append(Transform3D(basis, Vector3(x, y - 0.12, z)) * s_local)
			var sc_col := CollisionShape3D.new()
			var sc_cyl := CylinderShape3D.new()
			sc_cyl.radius = 0.72 * sc
			sc_cyl.height = 0.95 * sc
			sc_col.shape = sc_cyl
			sc_col.position = Vector3(x, y + 0.36 * sc, z)
			rock_body.add_child(sc_col)

		var smmi := MultiMeshInstance3D.new()
		smmi.name = "ForestStumpMultiMesh"
		smmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		smmi.visibility_range_end = 45.0
		smmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		var smm := MultiMesh.new()
		smm.transform_format = MultiMesh.TRANSFORM_3D
		smm.mesh = smesh
		smm.instance_count = s_xforms.size()
		for i in range(s_xforms.size()):
			smm.set_instance_transform(i, s_xforms[i])
		smmi.multimesh = smm
		add_child(smmi)

	var log_data := _extract_mesh_and_scale("fallen_log")
	if not log_data.is_empty():
		var lmesh: Mesh = log_data["mesh"]
		var l_local: Transform3D = log_data["xform"]
		var l_xforms: Array[Transform3D] = []
		for _i in range(36):
			var x := rng.randf_range(-115.0, 115.0)
			var z := rng.randf_range(-115.0, 115.0)
			if TerrainHeight.is_in_poi_clearing(x, z, 2.0):
				continue
			var y := _footprint_min_height(x, z, 1.3)
			if y < TerrainHeight.WATER_LEVEL + 0.5:
				continue
			var yaw := rng.randf_range(0.0, TAU)
			var sc := rng.randf_range(0.85, 1.22)
			var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3.ONE * sc)
			l_xforms.append(Transform3D(basis, Vector3(x, y - 0.12, z)) * l_local)
			var lc := CollisionShape3D.new()
			var lcap := CapsuleShape3D.new()
			lcap.radius = 0.28 * sc
			lcap.height = 3.3 * sc
			lc.shape = lcap
			lc.position = Vector3(x, y + 0.16, z)
			lc.rotation = Vector3(0.0, yaw, deg_to_rad(90.0))
			rock_body.add_child(lc)

		var lmmi := MultiMeshInstance3D.new()
		lmmi.name = "FallenLogMultiMesh"
		lmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lmmi.visibility_range_end = 45.0
		lmmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		var lmm := MultiMesh.new()
		lmm.transform_format = MultiMesh.TRANSFORM_3D
		lmm.mesh = lmesh
		lmm.instance_count = l_xforms.size()
		for i in range(l_xforms.size()):
			lmm.set_instance_transform(i, l_xforms[i])
		lmmi.multimesh = lmm
		add_child(lmmi)
