extends Node3D
## Builds the 360x360m forest terrain, water lake, 5 detailed GLB POIs,
## walkable 3D airplane crash site with fire/smoke/suitcases, and MultiMesh forest.

const MODEL_PATHS := {
	"plane_front": "res://assets/models/airplane_wreck_front.glb",
	"plane_tail": "res://assets/models/airplane_wreck_tail.glb",
	"plane_wing": "res://assets/models/airplane_wing_detached.glb",
	"suitcase": "res://assets/models/suitcase.glb",
	"pine_tree": "res://assets/models/pine_tree.glb",
	"rock": "res://assets/models/rock_boulder.glb",
	"watchtower": "res://assets/models/watchtower.glb",
	"hunter_cabin": "res://assets/models/hunter_cabin.glb",
	"bunker": "res://assets/models/bunker_generator.glb",
}

var _fire_lights: Array[OmniLight3D] = []
var _flicker_time: float = 0.0
var _smoke_particles: Array[GPUParticles3D] = []


func _ready() -> void:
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
			var base_e := 3.2 if i == 0 else 1.8
			light.light_energy = base_e + sin(_flicker_time * 9.5 + i * 2.1) * 0.55 + sin(_flicker_time * 17.3 + i) * 0.25


func _on_graphics_changed(quality: int) -> void:
	var shadows := quality >= GameConfig.GraphicsQuality.MEDIUM
	for light in _fire_lights:
		if is_instance_valid(light):
			light.shadow_enabled = shadows and (quality == GameConfig.GraphicsQuality.HIGH)
	for p in _smoke_particles:
		if is_instance_valid(p):
			p.amount = 14 if quality == GameConfig.GraphicsQuality.LOW else (28 if quality == GameConfig.GraphicsQuality.MEDIUM else 44)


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
	var mesh := st.commit()

	var mi := MeshInstance3D.new()
	mi.name = "ForestTerrain"
	mi.mesh = mesh

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.94
	mat.metallic = 0.0
	mi.material_override = mat
	add_child(mi)
	mi.create_trimesh_collision()


func _add_terrain_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for p in [a, b, c]:
		var col := _terrain_color_at(p)
		st.set_color(col)
		st.set_uv(Vector2(p.x * 0.1, p.z * 0.1))
		st.add_vertex(p)


func _terrain_color_at(p: Vector3) -> Color:
	# Dirt/scorched clearing at crash site
	var crash_d := Vector2(p.x, p.z).length()
	if crash_d < 16.0:
		var t := clampf(crash_d / 16.0, 0.0, 1.0)
		return Color(0.18, 0.15, 0.12).lerp(Color(0.14, 0.24, 0.12), t)
	# Sandy/muddy shore near lake
	if p.y < 0.65:
		return Color(0.28, 0.26, 0.20)
	# Rocky high ridge
	if p.y > 7.5:
		return Color(0.26, 0.27, 0.24)
	# Forest moss & pine floor variation
	var n := 0.5 + 0.5 * sin(p.x * 0.17) * cos(p.z * 0.19)
	return Color(0.11, 0.20, 0.10).lerp(Color(0.18, 0.26, 0.13), n)


func _build_lake() -> void:
	var poi: Dictionary = TerrainHeight.POIS["lake_shore"]
	var pos2: Vector2 = poi["pos"]
	var water := MeshInstance3D.new()
	water.name = "LakeWater"
	var plane := PlaneMesh.new()
	plane.size = Vector2(56.0, 56.0)
	water.mesh = plane
	water.position = Vector3(pos2.x, TerrainHeight.WATER_LEVEL, pos2.y)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.06, 0.19, 0.24, 0.84)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.12
	mat.metallic = 0.25
	water.material_override = mat
	add_child(water)


func _instantiate_glb(key: String, node_name: String, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, add_collision: bool = true) -> Node3D:
	var scene: PackedScene = load(MODEL_PATHS[key])
	if scene == null:
		push_error("Failed to load GLB model: " + MODEL_PATHS[key])
		return null
	var inst := scene.instantiate() as Node3D
	inst.name = node_name
	inst.position = pos
	inst.rotation_degrees = rot_deg
	add_child(inst)
	if add_collision:
		_add_trimesh_collisions_recursive(inst)
	return inst


func _add_trimesh_collisions_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).create_trimesh_collision()
	for child in node.get_children():
		_add_trimesh_collisions_recursive(child)


func _build_crash_site() -> void:
	var base_y := TerrainHeight.get_height(0.0, 0.0)

	# 1. Walkable Front Fuselage (cockpit + passenger cabin, torn open rear at +Z)
	var front := _instantiate_glb(
		"plane_front",
		"AirplaneWreckFront",
		Vector3(0.0, base_y + 1.12, -5.0),
		Vector3(1.8, 12.0, -2.0),
		true
	)
	if front:
		# Smooth invisible entry ramp at the torn rear opening so player walks right in without jumping
		var ramp_body := StaticBody3D.new()
		ramp_body.name = "CabinEntryRamp"
		var ramp_col := CollisionShape3D.new()
		var ramp_box := BoxShape3D.new()
		ramp_box.size = Vector3(2.4, 0.25, 2.2)
		ramp_col.shape = ramp_box
		ramp_body.add_child(ramp_col)
		ramp_body.position = Vector3(0.0, -0.95, 8.2)
		ramp_body.rotation_degrees = Vector3(-16.0, 0.0, 0.0)
		front.add_child(ramp_body)

		# Emergency flickering red cabin light inside the fuselage
		var cabin_light := OmniLight3D.new()
		cabin_light.light_color = Color(1.0, 0.24, 0.12)
		cabin_light.light_energy = 1.6
		cabin_light.omni_range = 10.0
		cabin_light.position = Vector3(0.0, 1.35, 1.5)
		front.add_child(cabin_light)
		_fire_lights.append(cabin_light)

	# 2. Broken Rear Tail Section
	_instantiate_glb(
		"plane_tail",
		"AirplaneWreckTail",
		Vector3(5.2, base_y + 1.05, 13.5),
		Vector3(-2.5, -24.0, 6.0),
		true
	)

	# 3. Detached Wing + Smoking Jet Engine
	var wing_pos := Vector3(-11.0, TerrainHeight.get_height(-11.0, 2.5) + 0.52, 2.5)
	_instantiate_glb(
		"plane_wing",
		"AirplaneWingDetached",
		wing_pos,
		Vector3(4.0, 38.0, -5.0),
		true
	)

	# Burning debris fire & rising smoke column (landmark visible across the forest)
	_spawn_fire_and_smoke(Vector3(-8.2, TerrainHeight.get_height(-8.2, 2.0) + 0.3, 2.0))
	_spawn_fire_and_smoke(Vector3(3.5, TerrainHeight.get_height(3.5, 8.2) + 0.2, 8.2))

	# 4. Lootable Suitcases scattered around & inside the crash clearing
	var suitcase_spots := [
		Vector3(3.2, 0.0, 4.6),
		Vector3(-4.2, 0.0, 5.4),
		Vector3(-2.6, 0.0, 9.2),
		Vector3(6.8, 0.0, 6.5),
		Vector3(-6.5, 0.0, -2.8),
		Vector3(4.0, 0.0, -7.2),
	]
	for i in range(suitcase_spots.size()):
		var sp: Vector3 = suitcase_spots[i]
		sp.y = TerrainHeight.get_height(sp.x, sp.z)
		var sc := _instantiate_glb("suitcase", "Suitcase_%d" % i, sp, Vector3(0.0, i * 57.0, 0.0), false)
		if sc:
			var body := StaticBody3D.new()
			body.name = "InteractBody"
			body.collision_layer = 1 | 4  # world + interactable
			body.set_meta("interact_title", "Valiz #%d" % (i + 1))
			body.set_meta("interact_action", "Erzak ara")
			body.set_meta("looted", false)
			var col := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(0.75, 0.35, 0.55)
			col.shape = box
			col.position = Vector3(0.0, 0.18, 0.0)
			body.add_child(col)
			sc.add_child(body)


func _spawn_fire_and_smoke(pos: Vector3) -> void:
	var holder := Node3D.new()
	holder.name = "CrashFire"
	holder.position = pos
	add_child(holder)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.52, 0.16)
	light.light_energy = 3.2
	light.omni_range = 16.0
	light.position = Vector3(0.0, 1.2, 0.0)
	holder.add_child(light)
	_fire_lights.append(light)

	# Rising dark smoke plume
	var smoke := GPUParticles3D.new()
	smoke.amount = 28
	smoke.lifetime = 5.5
	smoke.visibility_aabb = AABB(Vector3(-8, -1, -8), Vector3(16, 26, 16))

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 0.7
	pmat.direction = Vector3(0.15, 1.0, 0.05)
	pmat.spread = 14.0
	pmat.initial_velocity_min = 2.0
	pmat.initial_velocity_max = 3.6
	pmat.gravity = Vector3(0.3, 0.4, 0.0)
	pmat.scale_min = 0.7
	pmat.scale_max = 2.4
	pmat.color = Color(0.14, 0.14, 0.15, 0.45)
	smoke.process_material = pmat

	var draw_mesh := SphereMesh.new()
	draw_mesh.radius = 0.45
	draw_mesh.height = 0.9
	draw_mesh.radial_segments = 6
	draw_mesh.rings = 4
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.15, 0.15, 0.16, 0.45)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	draw_mesh.material = smat
	smoke.draw_pass_1 = draw_mesh

	holder.add_child(smoke)
	_smoke_particles.append(smoke)


func _build_other_pois() -> void:
	# POI #2: Watchtower
	var wt_pos: Vector2 = TerrainHeight.POIS["watchtower"]["pos"]
	_instantiate_glb(
		"watchtower",
		"ForestWatchtower",
		Vector3(wt_pos.x, TerrainHeight.get_height(wt_pos.x, wt_pos.y) - 0.15, wt_pos.y),
		Vector3(0.0, -35.0, 0.0),
		true
	)

	# POI #3: Abandoned Hunter Cabin
	var hc_pos: Vector2 = TerrainHeight.POIS["hunter_cabin"]["pos"]
	_instantiate_glb(
		"hunter_cabin",
		"HunterCabin",
		Vector3(hc_pos.x, TerrainHeight.get_height(hc_pos.x, hc_pos.y) - 0.1, hc_pos.y),
		Vector3(0.0, 28.0, 0.0),
		true
	)

	# POI #5: Bunker & Diesel Generator
	var bk_pos: Vector2 = TerrainHeight.POIS["bunker"]["pos"]
	_instantiate_glb(
		"bunker",
		"BunkerGenerator",
		Vector3(bk_pos.x, TerrainHeight.get_height(bk_pos.x, bk_pos.y) - 0.1, bk_pos.y),
		Vector3(0.0, -145.0, 0.0),
		true
	)


func _extract_first_mesh(glb_key: String) -> Mesh:
	var scene: PackedScene = load(MODEL_PATHS[glb_key])
	if scene == null:
		return null
	var tmp := scene.instantiate()
	var found := _find_mesh_recursive(tmp)
	tmp.queue_free()
	return found


func _find_mesh_recursive(node: Node) -> Mesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return (node as MeshInstance3D).mesh
	for c in node.get_children():
		var m := _find_mesh_recursive(c)
		if m != null:
			return m
	return null


func _build_forest_multimesh() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261228

	# 1. Pine Trees via MultiMeshInstance3D (batched for 60 FPS on mobile)
	var tree_mesh := _extract_first_mesh("pine_tree")
	if tree_mesh:
		var tree_transforms: Array[Transform3D] = []
		var trunk_body := StaticBody3D.new()
		trunk_body.name = "ForestTreeColliders"
		add_child(trunk_body)
		var trunk_shape := CylinderShape3D.new()
		trunk_shape.radius = 0.38
		trunk_shape.height = 5.0

		for _i in range(420):
			var x := rng.randf_range(-162.0, 162.0)
			var z := rng.randf_range(-162.0, 162.0)
			if TerrainHeight.is_in_poi_clearing(x, z, 3.0):
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL + 0.5:
				continue

			var sc := rng.randf_range(0.85, 1.42)
			var yaw := rng.randf_range(0.0, TAU)
			var basis := Basis.from_euler(Vector3(rng.randf_range(-0.04, 0.04), yaw, rng.randf_range(-0.04, 0.04)))
			basis = basis.scaled(Vector3(sc, sc * rng.randf_range(0.92, 1.15), sc))
			tree_transforms.append(Transform3D(basis, Vector3(x, y - 0.15, z)))

			var col := CollisionShape3D.new()
			col.shape = trunk_shape
			col.position = Vector3(x, y + 2.3, z)
			trunk_body.add_child(col)

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "PineForestMultiMesh"
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = tree_mesh
		mm.instance_count = tree_transforms.size()
		for i in range(tree_transforms.size()):
			mm.set_instance_transform(i, tree_transforms[i])
		mmi.multimesh = mm
		add_child(mmi)

	# 2. Forest & Shore Boulders via MultiMeshInstance3D
	var rock_mesh := _extract_first_mesh("rock")
	if rock_mesh:
		var rock_transforms: Array[Transform3D] = []
		for _i in range(130):
			var x := rng.randf_range(-155.0, 155.0)
			var z := rng.randf_range(-155.0, 155.0)
			if Vector2(x, z).length() < 18.0:
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL - 0.4:
				continue
			var sc := rng.randf_range(0.65, 2.2)
			var basis := Basis.from_euler(Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.0, TAU), rng.randf_range(-0.2, 0.2)))
			basis = basis.scaled(Vector3(sc, sc * rng.randf_range(0.65, 1.1), sc))
			rock_transforms.append(Transform3D(basis, Vector3(x, y - 0.2, z)))

		var rmmi := MultiMeshInstance3D.new()
		rmmi.name = "BoulderMultiMesh"
		var rmm := MultiMesh.new()
		rmm.transform_format = MultiMesh.TRANSFORM_3D
		rmm.mesh = rock_mesh
		rmm.instance_count = rock_transforms.size()
		for i in range(rock_transforms.size()):
			rmm.set_instance_transform(i, rock_transforms[i])
		rmmi.multimesh = rmm
		add_child(rmmi)
