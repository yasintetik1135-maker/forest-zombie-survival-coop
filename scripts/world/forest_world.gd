extends Node3D
## Builds the 360x360m forest terrain with real CC0 PBR textures (Poly Haven),
## water lake, 5 detailed GLB POIs, smooth snag-free airplane wreck colliders,
## soft billboard smoke plumes, CC0 props, and MultiMesh conifer/fern forest.

const MODEL_PATHS := {
	"plane_front": "res://assets/models/airplane_wreck_front.glb",
	"plane_tail": "res://assets/models/airplane_wreck_tail.glb",
	"plane_wing": "res://assets/models/airplane_wing_detached.glb",
	"boeing787": "res://assets/models/boeing787_wreck.glb",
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
	"metal_barrel": "res://assets/models/metal_barrel.glb",
	"camp_lantern": "res://assets/models/camp_lantern.glb",
	"medical_box": "res://assets/models/medical_box.glb",
	"propane_tank": "res://assets/models/propane_tank.glb",
	"ammo_box": "res://assets/models/ammo_box.glb",
	"watchtower": "res://assets/models/watchtower.glb",
	"hunter_cabin": "res://assets/models/hunter_cabin.glb",
	"bunker": "res://assets/models/bunker_generator.glb",
	"stone_fire_pit": "res://assets/models/stone_fire_pit.glb",
	"military_crate": "res://assets/models/military_crate.glb",
	"wooden_crate": "res://assets/models/wooden_crate.glb",
	"camping_tent": "res://assets/models/camping_tent.glb",
	"wooden_signpost": "res://assets/models/wooden_signpost.glb",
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
			var amp: float = base_e * 0.16
			light.light_energy = base_e + sin(_flicker_time * 9.5 + i * 2.1) * amp + sin(_flicker_time * 17.3 + i) * (amp * 0.45)


func _on_graphics_changed(quality: int) -> void:
	for light in _fire_lights:
		if is_instance_valid(light):
			# Keep OmniLight3D shadows off on mobile (6-pass cubemaps tank FPS)
			light.shadow_enabled = false
	for p in _smoke_particles:
		if is_instance_valid(p):
			p.amount = 8 if quality == GameConfig.GraphicsQuality.LOW else (14 if quality == GameConfig.GraphicsQuality.MEDIUM else 20)


# ---------------------------------------------------------------------------
# Poly Haven CC0 PBR Material Loader (Albedo + Normal + Roughness)
# ---------------------------------------------------------------------------

func _get_pbr_material(tex_folder: String, tint: Color = Color.WHITE, uv_scale: Vector3 = Vector3.ONE, metallic: float = 0.0, use_vertex_color: bool = false, double_sided: bool = false) -> StandardMaterial3D:
	var cache_key := "%s_%s_%s_%.2f_%s_%s" % [tex_folder, tint.to_html(), str(uv_scale), metallic, str(use_vertex_color), str(double_sided)]
	if _pbr_cache.has(cache_key):
		return _pbr_cache[cache_key]

	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.metallic = metallic
	mat.roughness = 0.92
	mat.uv1_scale = uv_scale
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


func _apply_pbr_overrides_recursive(node: Node, overrides: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var sm := mi.mesh.surface_get_material(s)
				if sm and overrides.has(sm.resource_name):
					mi.set_surface_override_material(s, overrides[sm.resource_name])
	for c in node.get_children():
		_apply_pbr_overrides_recursive(c, overrides)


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
	# Real Poly Haven CC0 forest_floor PBR texture (albedo + normal + roughness) modulated by subtle vertex tint
	mi.material_override = _get_pbr_material("forest_floor", Color(0.95, 0.98, 0.92), Vector3(1.0, 1.0, 1.0), 0.0, true)
	add_child(mi)
	mi.create_trimesh_collision()


func _add_terrain_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for p in [a, b, c]:
		st.set_color(_terrain_tint_at(p))
		st.set_uv(Vector2(p.x * 0.22, p.z * 0.22))
		st.add_vertex(p)


func _terrain_tint_at(p: Vector3) -> Color:
	# Scorched dirt clearing at crash site
	var crash_d := Vector2(p.x, p.z).length()
	if crash_d < 17.0:
		var t := clampf(crash_d / 17.0, 0.0, 1.0)
		return Color(0.52, 0.45, 0.40).lerp(Color(0.85, 0.95, 0.80), t)
	# Damp shore near lake
	if p.y < 0.65:
		return Color(0.74, 0.72, 0.62)
	# High ridge
	if p.y > 7.5:
		return Color(0.82, 0.82, 0.78)
	# Subtle lush forest floor modulation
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

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.18, 0.23, 0.86)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.08
	mat.metallic = 0.30
	water.material_override = mat
	add_child(water)


# ---------------------------------------------------------------------------
# GLB Instantiation & Smooth Primitive Collider Helpers
# ---------------------------------------------------------------------------

func _instantiate_glb(key: String, node_name: String, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, add_trimesh: bool = false, cast_shadows: bool = true) -> Node3D:
	var scene: PackedScene = load(MODEL_PATHS[key])
	if scene == null:
		push_error("Failed to load GLB model: " + MODEL_PATHS[key])
		return null
	var inst := scene.instantiate() as Node3D
	inst.name = node_name
	inst.position = pos
	inst.rotation_degrees = rot_deg
	add_child(inst)
	if add_trimesh:
		_add_trimesh_collisions_recursive(inst)
	if not cast_shadows:
		_disable_shadows_recursive(inst)
	return inst


func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_disable_shadows_recursive(child)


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
# POI #1: Walkable 3D Airplane Crash Site (PBR Textured + Smooth Box/Capsule Colliders)
# ---------------------------------------------------------------------------

func _build_crash_site() -> void:
	var base_y := TerrainHeight.get_height(0.0, 0.0)

	var plane_pbr := {
		"TornMetal": _get_pbr_material("rust_coarse_01", Color(0.68, 0.58, 0.52), Vector3(1.5, 1.5, 1.0), 0.55, false, true),
		"SeatFabric": _get_pbr_material("denim_fabric", Color(0.24, 0.36, 0.52), Vector3(2.5, 2.5, 1.0), 0.0, false, true),
		"CabinFloor": _get_pbr_material("dirty_carpet", Color(0.38, 0.40, 0.44), Vector3(3.0, 6.0, 1.0), 0.0, false, true),
		"CabinInner": _get_pbr_material("metal_plate_02", Color(0.84, 0.82, 0.78), Vector3(2.0, 2.0, 1.0), 0.08, false, true),
		"CabinTrim": _get_pbr_material("metal_plate_02", Color(0.86, 0.84, 0.80), Vector3(1.5, 1.5, 1.0), 0.05, false, true),
	}

	# 1. Walkable Front Fuselage — Smooth Primitive Colliders (NO snagging corners!)
	var front := _instantiate_glb(
		"plane_front",
		"AirplaneWreckFront",
		Vector3(0.0, base_y + 1.12, -5.0),
		Vector3(1.8, 12.0, -2.0),
		false
	)
	if front:
		_apply_pbr_overrides_recursive(front, plane_pbr)

		var front_body := StaticBody3D.new()
		front_body.name = "FrontSmoothColliders"
		front.add_child(front_body)

		# Flat walkable cabin floor (extends cleanly into cockpit & rear break)
		_add_box_collider(front_body, "Floor", Vector3(0.0, -0.88, 0.3), Vector3(3.5, 0.24, 15.0))
		# Smooth rear entry ramp from forest ground into cabin
		_add_box_collider(front_body, "EntryRamp", Vector3(0.0, -1.04, 8.6), Vector3(2.8, 0.26, 2.8), Vector3(-14.0, 0.0, 0.0))
		# Left & Right smooth hull walls (no jagged edge snags)
		_add_box_collider(front_body, "WallLeft", Vector3(-1.86, 0.45, 0.3), Vector3(0.34, 2.9, 14.8))
		_add_box_collider(front_body, "WallRight", Vector3(1.86, 0.45, 0.3), Vector3(0.34, 2.9, 14.8))
		# Roof slab & closed nose cap
		_add_box_collider(front_body, "Roof", Vector3(0.0, 1.92, 0.3), Vector3(3.5, 0.28, 14.8))
		_add_box_collider(front_body, "NoseCap", Vector3(0.0, 0.20, -7.45), Vector3(3.2, 2.6, 2.2))
		# Smooth seat-row side blocks leaving a clean 1.12m central walkable aisle
		_add_box_collider(front_body, "SeatsLeft", Vector3(-1.14, -0.22, 0.8), Vector3(1.12, 1.02, 10.2))
		_add_box_collider(front_body, "SeatsRight", Vector3(1.14, -0.22, 0.4), Vector3(1.12, 1.02, 9.4))

		# Dim warm-amber emergency cabin light strictly contained inside fuselage (zero exterior bleed!)
		var cabin_light := OmniLight3D.new()
		cabin_light.light_color = Color(1.0, 0.56, 0.24)
		cabin_light.light_energy = 0.65
		cabin_light.omni_range = 3.2
		cabin_light.omni_attenuation = 1.8
		cabin_light.shadow_enabled = false
		cabin_light.set_meta("base_energy", 0.65)
		cabin_light.position = Vector3(0.0, 1.15, 1.2)
		front.add_child(cabin_light)
		_fire_lights.append(cabin_light)

	# 2. Broken Rear Tail Section — Smooth Primitive Colliders
	var tail := _instantiate_glb(
		"plane_tail",
		"AirplaneWreckTail",
		Vector3(5.2, base_y + 1.05, 13.5),
		Vector3(-2.5, -24.0, 6.0),
		false
	)
	if tail:
		_apply_pbr_overrides_recursive(tail, plane_pbr)
		var tail_body := StaticBody3D.new()
		tail_body.name = "TailSmoothColliders"
		tail.add_child(tail_body)
		_add_box_collider(tail_body, "TailFloor", Vector3(0.0, -0.88, -2.5), Vector3(3.2, 0.24, 5.2))
		_add_box_collider(tail_body, "TailRamp", Vector3(0.0, -1.04, -5.5), Vector3(2.6, 0.26, 2.4), Vector3(14.0, 0.0, 0.0))
		_add_box_collider(tail_body, "TailWallL", Vector3(-1.82, 0.45, -2.2), Vector3(0.34, 2.7, 5.4))
		_add_box_collider(tail_body, "TailWallR", Vector3(1.82, 0.45, -2.2), Vector3(0.34, 2.7, 5.4))
		_add_box_collider(tail_body, "TailBulkhead", Vector3(0.0, 0.55, 1.2), Vector3(3.4, 2.9, 3.0))

	# 3. Detached Wing + Sculpted Turbofan Jet Engine — Lifted naturally above terrain
	var wing_pos := Vector3(-11.0, TerrainHeight.get_height(-11.0, 2.5) + 1.65, 2.5)
	var wing := _instantiate_glb(
		"plane_wing",
		"AirplaneWingDetached",
		wing_pos,
		Vector3(2.5, 38.0, -3.5),
		false
	)
	if wing:
		_apply_pbr_overrides_recursive(wing, plane_pbr)
		var wing_body := StaticBody3D.new()
		wing_body.name = "WingSmoothColliders"
		wing.add_child(wing_body)
		# Smooth swept wing box + smooth engine capsule (player glides effortlessly around them)
		_add_box_collider(wing_body, "WingMain", Vector3(5.6, 0.05, 1.65), Vector3(11.6, 0.72, 2.7), Vector3(0.0, -16.0, 0.0))
		_add_capsule_collider(wing_body, "EngineNacelle", Vector3(3.6, -1.05, -0.3), 0.90, 2.9, Vector3(90.0, 0.0, 0.0))

	# Soft billboard smoke plumes & flickering crash fires
	_spawn_fire_and_smoke(Vector3(-8.2, TerrainHeight.get_height(-8.2, 2.0) + 0.3, 2.0))
	_spawn_fire_and_smoke(Vector3(3.5, TerrainHeight.get_height(3.5, 8.2) + 0.2, 8.2))

	# 4. CC0 Photorealistic Vintage Suitcases (Poly Haven) around crash clearing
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
		var sc := _instantiate_glb("suitcase", "Suitcase_%d" % i, sp, Vector3(0.0, i * 57.0, 0.0), false, false)
		if sc:
			var body := StaticBody3D.new()
			body.name = "InteractBody"
			body.collision_layer = 1 | 4  # world + interactable
			body.set_meta("interact_title", "Valiz #%d" % (i + 1))
			body.set_meta("interact_action", "Erzak ara")
			body.set_meta("looted", false)
			_add_box_collider(body, "SuitcaseBox", Vector3(0.0, 0.16, 0.0), Vector3(0.76, 0.32, 0.36))
			sc.add_child(body)

	# Trail signpost, military crate & Poly Haven crash props (shadows off for mobile 60 FPS)
	var sign_pos := Vector3(11.5, TerrainHeight.get_height(11.5, -10.0), -10.0)
	_instantiate_glb("wooden_signpost", "CrashSignpost", sign_pos, Vector3(0.0, -40.0, 0.0), false, false)
	var crate_pos := Vector3(-5.0, TerrainHeight.get_height(-5.0, -6.5), -6.5)
	var crate := _instantiate_glb("military_crate", "CrashMilitaryCrate", crate_pos, Vector3(0.0, 22.0, 0.0), false, false)
	if crate:
		var cbody := StaticBody3D.new()
		_add_box_collider(cbody, "CrateCol", Vector3(0.0, 0.12, 0.0), Vector3(1.15, 0.24, 0.65))
		crate.add_child(cbody)

	var med_pos := Vector3(2.8, TerrainHeight.get_height(2.8, 3.2), 3.2)
	_instantiate_glb("medical_box", "CrashMedicalBox", med_pos, Vector3(0.0, -32.0, 0.0), false, false)
	var barrel_pos := Vector3(-5.8, TerrainHeight.get_height(-5.8, -5.6), -5.6)
	var barrel := _instantiate_glb("metal_barrel", "CrashBarrel", barrel_pos, Vector3(0.0, 15.0, 0.0), false, false)
	if barrel:
		var bbody := StaticBody3D.new()
		_add_capsule_collider(bbody, "BarrelCol", Vector3(0.0, 0.46, 0.0), 0.32, 0.92)
		barrel.add_child(bbody)
	var crash_log_pos := Vector3(9.4, TerrainHeight.get_height(9.4, 3.6) + 0.22, 3.6)
	var crash_log := _instantiate_glb("fallen_log", "CrashFallenLog", crash_log_pos, Vector3(0.0, 26.0, 88.0), false, false)
	if crash_log:
		var lbody := StaticBody3D.new()
		_add_capsule_collider(lbody, "LogCol", Vector3(0.0, 1.8, 0.0), 0.28, 3.5)
		crash_log.add_child(lbody)

	# 5. Sketchfab Realistic Boeing 787 Dreamliner Crash Landmark (tilted into forest clearing)
	var b787_pos := Vector3(-20.0, TerrainHeight.get_height(-20.0, -14.5) - 0.65, -14.5)
	var b787 := _instantiate_glb("boeing787", "Boeing787CrashWreck", b787_pos, Vector3(-6.0, 44.0, -12.0), false, true)
	if b787:
		var b787_body := StaticBody3D.new()
		b787_body.name = "Boeing787SmoothColliders"
		b787.add_child(b787_body)
		_add_capsule_collider(b787_body, "FuselageCol", Vector3(0.0, 2.5, 0.0), 2.4, 24.0, Vector3(90.0, 0.0, 0.0))
		_add_box_collider(b787_body, "WingsCol", Vector3(0.0, 2.2, 1.5), Vector3(26.0, 1.4, 4.2))

	# 6. Sketchfab Game-Ready Airline Seat Rows ejected across the crash clearing
	var seat_spots := [
		{"pos": Vector3(-5.4, 0.0, 7.6), "rot": Vector3(10.0, 34.0, -8.0)},
		{"pos": Vector3(6.4, 0.0, 1.8), "rot": Vector3(-6.0, -68.0, 14.0)},
		{"pos": Vector3(1.2, 0.0, 10.6), "rot": Vector3(4.0, 142.0, -5.0)},
	]
	for si in range(seat_spots.size()):
		var sd: Dictionary = seat_spots[si]
		var sp2: Vector3 = sd["pos"]
		sp2.y = TerrainHeight.get_height(sp2.x, sp2.z)
		var seat_inst := _instantiate_glb("airline_seat", "EjectedAirlineSeat_%d" % si, sp2, sd["rot"], false, false)
		if seat_inst:
			var sbody := StaticBody3D.new()
			_add_box_collider(sbody, "SeatRowCol", Vector3(0.0, 0.55, 0.0), Vector3(1.62, 1.10, 0.68))
			seat_inst.add_child(sbody)


# ---------------------------------------------------------------------------
# Soft Radial-Gradient Billboard Smoke Plume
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
				var falloff := 1.0 - r2
				# Soft cloudy Gaussian-like radial puff
				alpha = pow(falloff, 2.2) * 0.68
			img.set_pixel(x, y, Color(0.85, 0.85, 0.88, alpha))
	return ImageTexture.create_from_image(img)


func _spawn_fire_and_smoke(pos: Vector3) -> void:
	var holder := Node3D.new()
	holder.name = "CrashFire"
	holder.position = pos
	add_child(holder)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.56, 0.20)
	light.light_energy = 2.2
	light.omni_range = 11.0
	light.shadow_enabled = false
	light.set_meta("base_energy", 2.2)
	light.position = Vector3(0.0, 1.2, 0.0)
	holder.add_child(light)
	_fire_lights.append(light)

	var smoke := GPUParticles3D.new()
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.amount = 14
	smoke.lifetime = 5.0
	smoke.visibility_aabb = AABB(Vector3(-8, -1, -8), Vector3(16, 22, 16))

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 0.55
	pmat.direction = Vector3(0.16, 1.0, 0.06)
	pmat.spread = 14.0
	pmat.initial_velocity_min = 1.6
	pmat.initial_velocity_max = 2.8
	pmat.gravity = Vector3(0.30, 0.30, 0.0)
	pmat.angular_velocity_min = -22.0
	pmat.angular_velocity_max = 22.0
	pmat.angle_min = 0.0
	pmat.angle_max = 360.0
	pmat.scale_min = 1.0
	pmat.scale_max = 1.75

	# Expand smoke smoothly as it rises
	var scale_curve := CurveTexture.new()
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.55))
	sc.add_point(Vector2(0.5, 1.25))
	sc.add_point(Vector2(1.0, 1.95))
	scale_curve.curve = sc
	pmat.scale_curve = scale_curve

	# Fade-in softly from warm ember tint -> cool gray -> transparent fade-out
	var grad := Gradient.new()
	grad.set_color(0, Color(0.28, 0.20, 0.16, 0.0))
	grad.add_point(0.12, Color(0.22, 0.21, 0.22, 0.42))
	grad.add_point(0.65, Color(0.18, 0.19, 0.20, 0.26))
	grad.set_color(grad.get_point_count() - 1, Color(0.20, 0.21, 0.22, 0.0))
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	pmat.color_ramp = grad_tex
	smoke.process_material = pmat

	var quad := QuadMesh.new()
	quad.size = Vector2(1.25, 1.25)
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
# POIs #2, #3, #4, #5 with Real CC0 PBR Textures & CC0 Environment Props
# ---------------------------------------------------------------------------

func _build_other_pois() -> void:
	var wood_pbr := {
		"Timber": _get_pbr_material("dark_wooden_planks", Color(0.85, 0.78, 0.72), Vector3(1.5, 1.5, 1.0)),
		"Plank": _get_pbr_material("dark_wooden_planks", Color(0.95, 0.90, 0.84), Vector3(2.0, 2.0, 1.0)),
		"Logs": _get_pbr_material("bark_brown_01", Color(0.88, 0.80, 0.72), Vector3(2.0, 2.0, 1.0)),
		"RoofMetal": _get_pbr_material("metal_plate_02", Color(0.36, 0.42, 0.40), Vector3(2.0, 2.0, 1.0), 0.45),
	}
	var bunker_pbr := {
		"Concrete": _get_pbr_material("dirty_concrete", Color(0.86, 0.86, 0.84), Vector3(2.0, 2.0, 1.0)),
		"SteelDoor": _get_pbr_material("rust_coarse_01", Color(0.45, 0.48, 0.50), Vector3(1.5, 1.5, 1.0), 0.65),
	}

	# POI #2: Watchtower
	var wt_pos: Vector2 = TerrainHeight.POIS["watchtower"]["pos"]
	var wt := _instantiate_glb(
		"watchtower",
		"ForestWatchtower",
		Vector3(wt_pos.x, TerrainHeight.get_height(wt_pos.x, wt_pos.y) - 0.15, wt_pos.y),
		Vector3(0.0, -35.0, 0.0),
		true
	)
	if wt:
		_apply_pbr_overrides_recursive(wt, wood_pbr)
	var wt_crate_p := Vector3(wt_pos.x - 4.2, TerrainHeight.get_height(wt_pos.x - 4.2, wt_pos.y + 2.5), wt_pos.y + 2.5)
	_instantiate_glb("wooden_crate", "WatchtowerCrate", wt_crate_p, Vector3(0.0, 18.0, 0.0), false)
	var wt_barrel_p := Vector3(wt_pos.x - 3.3, TerrainHeight.get_height(wt_pos.x - 3.3, wt_pos.y + 3.2), wt_pos.y + 3.2)
	var wt_barrel := _instantiate_glb("metal_barrel", "WatchtowerBarrel", wt_barrel_p, Vector3.ZERO, false)
	if wt_barrel:
		var wb := StaticBody3D.new()
		_add_capsule_collider(wb, "BarrelCol", Vector3(0.0, 0.46, 0.0), 0.32, 0.92)
		wt_barrel.add_child(wb)
	var wt_ammo_p := Vector3(wt_pos.x - 4.1, TerrainHeight.get_height(wt_pos.x - 4.1, wt_pos.y + 2.5) + 0.40, wt_pos.y + 2.5)
	_instantiate_glb("ammo_box", "WatchtowerAmmo", wt_ammo_p, Vector3(0.0, 42.0, 0.0), false)

	# POI #3: Abandoned Hunter Cabin + CC0 Stone Fire Pit + Camping Tent + Poly Haven Cabin Props
	var hc_pos: Vector2 = TerrainHeight.POIS["hunter_cabin"]["pos"]
	var hc := _instantiate_glb(
		"hunter_cabin",
		"HunterCabin",
		Vector3(hc_pos.x, TerrainHeight.get_height(hc_pos.x, hc_pos.y) - 0.1, hc_pos.y),
		Vector3(0.0, 28.0, 0.0),
		true
	)
	if hc:
		_apply_pbr_overrides_recursive(hc, wood_pbr)

	var fp_p := Vector3(hc_pos.x + 5.6, TerrainHeight.get_height(hc_pos.x + 5.6, hc_pos.y + 4.0), hc_pos.y + 4.0)
	_instantiate_glb("stone_fire_pit", "CabinFirePit", fp_p, Vector3.ZERO, false)
	var tent_p := Vector3(hc_pos.x - 6.8, TerrainHeight.get_height(hc_pos.x - 6.8, hc_pos.y + 3.2), hc_pos.y + 3.2)
	_instantiate_glb("camping_tent", "CabinCampTent", tent_p, Vector3(0.0, 52.0, 0.0), false)
	var hc_crate_p := Vector3(hc_pos.x + 4.4, TerrainHeight.get_height(hc_pos.x + 4.4, hc_pos.y - 2.2), hc_pos.y - 2.2)
	_instantiate_glb("wooden_crate", "CabinCrate", hc_crate_p, Vector3(0.0, -15.0, 0.0), false)
	var hc_lantern_p := Vector3(hc_pos.x + 4.4, TerrainHeight.get_height(hc_pos.x + 4.4, hc_pos.y - 2.2) + 0.40, hc_pos.y - 2.2)
	var lantern := _instantiate_glb("camp_lantern", "CabinLantern", hc_lantern_p, Vector3(0.0, 20.0, 0.0), false)
	if lantern:
		var l_light := OmniLight3D.new()
		l_light.light_color = Color(1.0, 0.68, 0.30)
		l_light.light_energy = 1.8
		l_light.omni_range = 10.0
		l_light.position = Vector3(0.0, 0.25, 0.0)
		lantern.add_child(l_light)
		_fire_lights.append(l_light)
	var hc_barrel_p := Vector3(hc_pos.x + 5.2, TerrainHeight.get_height(hc_pos.x + 5.2, hc_pos.y - 1.5), hc_pos.y - 1.5)
	var hc_barrel := _instantiate_glb("metal_barrel", "CabinBarrel", hc_barrel_p, Vector3.ZERO, false)
	if hc_barrel:
		var hbb := StaticBody3D.new()
		_add_capsule_collider(hbb, "BarrelCol", Vector3(0.0, 0.46, 0.0), 0.32, 0.92)
		hc_barrel.add_child(hbb)
	var hc_stump_p := Vector3(hc_pos.x + 6.9, TerrainHeight.get_height(hc_pos.x + 6.9, hc_pos.y + 2.6), hc_pos.y + 2.6)
	var hc_stump := _instantiate_glb("tree_stump", "CabinChoppingStump", hc_stump_p, Vector3(0.0, 35.0, 0.0), false)
	if hc_stump:
		hc_stump.scale = Vector3.ONE * 0.55
		var hsb := StaticBody3D.new()
		_add_capsule_collider(hsb, "StumpCol", Vector3(0.0, 0.45, 0.0), 0.65, 0.95)
		hc_stump.add_child(hsb)

	# POI #4: Lake Shore campsite prop
	var lk_pos: Vector2 = TerrainHeight.POIS["lake_shore"]["pos"]
	var lk_tent := Vector3(lk_pos.x + 22.0, TerrainHeight.get_height(lk_pos.x + 22.0, lk_pos.y - 6.0), lk_pos.y - 6.0)
	_instantiate_glb("camping_tent", "LakeCampTent", lk_tent, Vector3(0.0, -70.0, 0.0), false)
	var lk_log := Vector3(lk_pos.x + 19.2, TerrainHeight.get_height(lk_pos.x + 19.2, lk_pos.y - 4.0) + 0.22, lk_pos.y - 4.0)
	_instantiate_glb("fallen_log", "LakeFallenLog", lk_log, Vector3(0.0, -35.0, 88.0), false)

	# POI #5: Bunker & Diesel Generator + Military Crates, Barrels & Propane Tanks
	var bk_pos: Vector2 = TerrainHeight.POIS["bunker"]["pos"]
	var bk := _instantiate_glb(
		"bunker",
		"BunkerGenerator",
		Vector3(bk_pos.x, TerrainHeight.get_height(bk_pos.x, bk_pos.y) - 0.1, bk_pos.y),
		Vector3(0.0, -145.0, 0.0),
		true
	)
	if bk:
		_apply_pbr_overrides_recursive(bk, bunker_pbr)
	var bk_crate := Vector3(bk_pos.x - 4.8, TerrainHeight.get_height(bk_pos.x - 4.8, bk_pos.y + 3.0), bk_pos.y + 3.0)
	_instantiate_glb("military_crate", "BunkerCrate", bk_crate, Vector3(0.0, 35.0, 0.0), false)
	var bk_tank := Vector3(bk_pos.x - 3.6, TerrainHeight.get_height(bk_pos.x - 3.6, bk_pos.y + 3.6), bk_pos.y + 3.6)
	_instantiate_glb("propane_tank", "BunkerPropane", bk_tank, Vector3(0.0, 15.0, 0.0), false)
	var bk_med := Vector3(bk_pos.x - 4.8, TerrainHeight.get_height(bk_pos.x - 4.8, bk_pos.y + 3.0) + 0.20, bk_pos.y + 3.0)
	_instantiate_glb("medical_box", "BunkerMedBox", bk_med, Vector3(0.0, -20.0, 0.0), false)


# ---------------------------------------------------------------------------
# MultiMesh Forest (2 Realistic Pine Species + Poly Haven Bushes, Ferns,
# 2 Mossy Boulder Variants, Stumps & Fallen Logs with Accurate Colliders)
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


func _build_forest_multimesh() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261228

	# Shared tree trunk collider body
	var trunk_body := StaticBody3D.new()
	trunk_body.name = "ForestTreeColliders"
	add_child(trunk_body)

	# 1. Two Realistic Conifer Pine Species via MultiMeshInstance3D (Poly Haven bark + alpha-scissor needles)
	var tree_infos := [
		{"key": "pine_tree", "count": 230, "name": "TallPineMultiMesh", "trunk_r": 0.38},
		{"key": "pine_tree_alt", "count": 175, "name": "ForestPineMultiMesh", "trunk_r": 0.32},
	]
	for tinfo in tree_infos:
		var data := _extract_mesh_and_scale(tinfo["key"])
		if data.is_empty():
			continue
		var mesh: Mesh = data["mesh"]
		var local_xf: Transform3D = data["xform"]
		var transforms: Array[Transform3D] = []
		var base_r: float = float(tinfo["trunk_r"])

		for _i in range(int(tinfo["count"])):
			var x := rng.randf_range(-162.0, 162.0)
			var z := rng.randf_range(-162.0, 162.0)
			if TerrainHeight.is_in_poi_clearing(x, z, 3.2):
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL + 0.55:
				continue

			var sc := rng.randf_range(0.85, 1.30)
			var yaw := rng.randf_range(0.0, TAU)
			var basis := Basis.from_euler(Vector3(rng.randf_range(-0.03, 0.03), yaw, rng.randf_range(-0.03, 0.03)))
			basis = basis.scaled(Vector3(sc, sc * rng.randf_range(0.92, 1.12), sc))
			var world_xf := Transform3D(basis, Vector3(x, y - 0.10, z)) * local_xf
			transforms.append(world_xf)

			var t_shape := CylinderShape3D.new()
			t_shape.radius = base_r * sc
			t_shape.height = 6.5
			var col := CollisionShape3D.new()
			col.shape = t_shape
			col.position = Vector3(x, y + 3.0, z)
			trunk_body.add_child(col)

		var mmi := MultiMeshInstance3D.new()
		mmi.name = tinfo["name"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = transforms.size()
		for i in range(transforms.size()):
			mm.set_instance_transform(i, transforms[i])
		mmi.multimesh = mm
		add_child(mmi)

	# 2. CC0 Poly Haven Forest Ferns & Forest Bushes (shrub_03) via MultiMeshInstance3D
	for uinfo in [
		{"key": "forest_fern", "count": 130, "name": "ForestFernMultiMesh", "smin": 0.75, "smax": 1.35},
		{"key": "forest_bush", "count": 115, "name": "ForestBushMultiMesh", "smin": 0.85, "smax": 1.55},
	]:
		var udata := _extract_mesh_and_scale(uinfo["key"])
		if udata.is_empty():
			continue
		var umesh: Mesh = udata["mesh"]
		var u_local: Transform3D = udata["xform"]
		var u_xforms: Array[Transform3D] = []
		for _i in range(int(uinfo["count"])):
			var x := rng.randf_range(-128.0, 128.0)
			var z := rng.randf_range(-128.0, 128.0)
			if Vector2(x, z).length() < 12.0:
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL + 0.4:
				continue
			var sc := rng.randf_range(float(uinfo["smin"]), float(uinfo["smax"]))
			var basis := Basis.from_euler(Vector3(0.0, rng.randf_range(0.0, TAU), 0.0)).scaled(Vector3.ONE * sc)
			u_xforms.append(Transform3D(basis, Vector3(x, y - 0.04, z)) * u_local)

		var ummi := MultiMeshInstance3D.new()
		ummi.name = uinfo["name"]
		ummi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var umm := MultiMesh.new()
		umm.transform_format = MultiMesh.TRANSFORM_3D
		umm.mesh = umesh
		umm.instance_count = u_xforms.size()
		for i in range(u_xforms.size()):
			umm.set_instance_transform(i, u_xforms[i])
		ummi.multimesh = umm
		add_child(ummi)

	# 3. Two Photorealistic Poly Haven Mossy Forest Boulder Variants (native CC0 PBR + Solid Colliders)
	var rock_body := StaticBody3D.new()
	rock_body.name = "ForestRockColliders"
	add_child(rock_body)

	for rinfo in [
		{"key": "rock", "count": 68, "name": "MossyBoulderMultiMeshA", "col_r": 0.82, "shadows": true},
		{"key": "rock_alt", "count": 62, "name": "MossyBoulderMultiMeshB", "col_r": 0.78, "shadows": false},
	]:
		var rock_data := _extract_mesh_and_scale(rinfo["key"])
		if rock_data.is_empty():
			continue
		var rmesh: Mesh = rock_data["mesh"]
		var r_local: Transform3D = rock_data["xform"]
		var rock_transforms: Array[Transform3D] = []
		var col_r: float = float(rinfo["col_r"])

		for _i in range(int(rinfo["count"])):
			var x := rng.randf_range(-155.0, 155.0)
			var z := rng.randf_range(-155.0, 155.0)
			if Vector2(x, z).length() < 18.0:
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL - 0.4:
				continue
			var sc := rng.randf_range(0.75, 2.05)
			var sy := sc * rng.randf_range(0.75, 1.15)
			var basis := Basis.from_euler(Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(0.0, TAU), rng.randf_range(-0.15, 0.15)))
			basis = basis.scaled(Vector3(sc, sy, sc))
			rock_transforms.append(Transform3D(basis, Vector3(x, y - 0.10, z)) * r_local)

			# Solid per-boulder sphere collider matched to normalized mossy boulder dimensions
			var r_col := CollisionShape3D.new()
			var r_sphere := SphereShape3D.new()
			r_sphere.radius = col_r * sc
			r_col.shape = r_sphere
			r_col.position = Vector3(x, y + 0.36 * sy, z)
			rock_body.add_child(r_col)

		var rmmi := MultiMeshInstance3D.new()
		rmmi.name = rinfo["name"]
		if not bool(rinfo["shadows"]):
			rmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var rmm := MultiMesh.new()
		rmm.transform_format = MultiMesh.TRANSFORM_3D
		rmm.mesh = rmesh
		rmm.instance_count = rock_transforms.size()
		for i in range(rock_transforms.size()):
			rmm.set_instance_transform(i, rock_transforms[i])
		rmmi.multimesh = rmm
		add_child(rmmi)

	# 4. Scattered Poly Haven Tree Stumps & Fallen Logs around the forest with Solid Colliders
	var stump_data := _extract_mesh_and_scale("tree_stump")
	if not stump_data.is_empty():
		var smesh: Mesh = stump_data["mesh"]
		var s_local: Transform3D = stump_data["xform"]
		var s_xforms: Array[Transform3D] = []
		for _i in range(22):
			var x := rng.randf_range(-110.0, 110.0)
			var z := rng.randf_range(-110.0, 110.0)
			if TerrainHeight.is_in_poi_clearing(x, z, 2.0):
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL + 0.5:
				continue
			var sc := rng.randf_range(0.45, 0.72)
			var basis := Basis.from_euler(Vector3(0.0, rng.randf_range(0.0, TAU), 0.0)).scaled(Vector3.ONE * sc)
			s_xforms.append(Transform3D(basis, Vector3(x, y - 0.05, z)) * s_local)
			var sc_col := CollisionShape3D.new()
			var sc_cyl := CylinderShape3D.new()
			sc_cyl.radius = 0.72 * sc
			sc_cyl.height = 0.95 * sc
			sc_col.shape = sc_cyl
			sc_col.position = Vector3(x, y + 0.42 * sc, z)
			rock_body.add_child(sc_col)

		var smmi := MultiMeshInstance3D.new()
		smmi.name = "ForestStumpMultiMesh"
		smmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
		for _i in range(18):
			var x := rng.randf_range(-110.0, 110.0)
			var z := rng.randf_range(-110.0, 110.0)
			if TerrainHeight.is_in_poi_clearing(x, z, 2.0):
				continue
			var y := TerrainHeight.get_height(x, z)
			if y < TerrainHeight.WATER_LEVEL + 0.5:
				continue
			var yaw := rng.randf_range(0.0, TAU)
			var sc := rng.randf_range(0.85, 1.25)
			var basis := Basis.from_euler(Vector3(0.0, yaw, deg_to_rad(88.0))).scaled(Vector3.ONE * sc)
			l_xforms.append(Transform3D(basis, Vector3(x, y + 0.20, z)) * l_local)
			var lc := CollisionShape3D.new()
			var lcap := CapsuleShape3D.new()
			lcap.radius = 0.28 * sc
			lcap.height = 3.4 * sc
			lc.shape = lcap
			lc.position = Vector3(x, y + 0.22, z)
			lc.rotation = Vector3(0.0, yaw, deg_to_rad(88.0))
			rock_body.add_child(lc)

		var lmmi := MultiMeshInstance3D.new()
		lmmi.name = "FallenLogMultiMesh"
		lmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var lmm := MultiMesh.new()
		lmm.transform_format = MultiMesh.TRANSFORM_3D
		lmm.mesh = lmesh
		lmm.instance_count = l_xforms.size()
		for i in range(l_xforms.size()):
			lmm.set_instance_transform(i, l_xforms[i])
		lmmi.multimesh = lmm
		add_child(lmmi)
