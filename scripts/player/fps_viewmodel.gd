extends Node3D
## First-person visible hands/arms (Sketchfab rigged FPS arms) with anti-clipping
## SubViewport layer (cull_mask = 2), exact 1:1 palm mounting for survival axe &
## Sketchfab tactical flashlight, walk/sprint bob, look sway, chop swing, and
## guarded volumetric flashlight FX (only toggles when flashlight is equipped & visible).

const ARMS_SCENE := preload("res://assets/models/fps_arms.glb")
const AXE_SCENE := preload("res://assets/models/survival_axe.glb")
const FLASHLIGHT_SCENE := preload("res://assets/models/flashlight.glb")

var _arms_root: Node3D
var _skeleton: Skeleton3D = null
var _base_pos: Vector3 = Vector3(0.0, -0.18, -0.22)
var _axe_holder: Node3D = null
var _fl_holder: Node3D = null
var _axe_model: Node3D = null
var _fl_model: Node3D = null
var _flashlight_lens_mat: StandardMaterial3D = null
var _flashlight_beam_node: MeshInstance3D = null

var _bone_indices: Dictionary = {}
var _l_wrist_base_rot: Quaternion = Quaternion.IDENTITY
var _l_wrist_idx: int = -1

var _bob_phase: float = 0.0
var _sway_offset: Vector2 = Vector2.ZERO
var _swing_timer: float = 0.0
var _swing_duration: float = 0.46
var _is_swinging: bool = false
var _flashlight_raised: float = 1.0
var _flashlight_on: bool = true


func _ready() -> void:
	_arms_root = ARMS_SCENE.instantiate() as Node3D
	_arms_root.position = _base_pos
	_arms_root.scale = Vector3.ONE
	add_child(_arms_root)

	_skeleton = _find_skeleton(_arms_root)
	if _skeleton:
		_cache_bone_indices()
		_apply_grip_pose()

	_axe_holder = Node3D.new()
	_axe_holder.name = "RightHandAxeSocket"
	_arms_root.add_child(_axe_holder)

	_axe_model = AXE_SCENE.instantiate() as Node3D
	if _axe_model:
		_axe_model.name = "SurvivalAxeModel"
		# Grip lower handle inside curled right fist; blade faces forward-inward
		_axe_model.position = Vector3(0.0, 0.16, 0.0)
		_axe_model.rotation_degrees = Vector3(0.0, 165.0, 0.0)
		_axe_model.scale = Vector3.ONE
		_axe_model.visible = true
		_axe_holder.add_child(_axe_model)

	_fl_holder = Node3D.new()
	_fl_holder.name = "LeftHandFlashlightSocket"
	_arms_root.add_child(_fl_holder)

	_fl_model = FLASHLIGHT_SCENE.instantiate() as Node3D
	if _fl_model:
		_fl_model.name = "TacticalFlashlightModel"
		# Extend front bezel & lens cleanly past the curled index finger & thumb
		_fl_model.position = Vector3(0.0, 0.0, -0.042)
		_fl_model.rotation_degrees = Vector3.ZERO
		_fl_model.scale = Vector3(1.08, 1.08, 1.08)
		_fl_model.visible = true
		_fl_holder.add_child(_fl_model)
		_setup_flashlight_fx(_fl_model)

	_sync_tool_sockets_to_skeleton()
	_apply_viewmodel_render_layer(_arms_root)
	_sync_flashlight_fx()


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for c in node.get_children():
		var found := _find_skeleton(c)
		if found:
			return found
	return null


func _cache_bone_indices() -> void:
	_bone_indices.clear()
	if _skeleton == null:
		return
	for i in range(_skeleton.get_bone_count()):
		_bone_indices[_skeleton.get_bone_name(i)] = i
	_l_wrist_idx = _bone_indices.get("L_wrist_04", -1)


func _set_bone_delta_deg(bone_name: String, euler_deg: Vector3) -> void:
	if _skeleton == null or not _bone_indices.has(bone_name):
		return
	var idx: int = _bone_indices[bone_name]
	var rest_rot: Quaternion = _skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
	var rx := Quaternion(Vector3.RIGHT, deg_to_rad(euler_deg.x))
	var ry := Quaternion(Vector3.UP, deg_to_rad(euler_deg.y))
	var rz := Quaternion(Vector3.BACK, deg_to_rad(euler_deg.z))
	var delta_q := rz * ry * rx
	_skeleton.set_bone_pose_rotation(idx, rest_rot * delta_q)


func _apply_grip_pose() -> void:
	# Left arm raised slightly & wrist turned so curled fist tunnel aims flashlight forward
	_set_bone_delta_deg("L_elbow_03", Vector3(-18.0, -4.0, 0.0))
	_set_bone_delta_deg("L_wrist_04", Vector3(10.0, 56.0, 10.0))
	if _l_wrist_idx >= 0:
		_l_wrist_base_rot = _skeleton.get_bone_pose_rotation(_l_wrist_idx)

	# Left fingers curled firmly around tactical flashlight barrel
	_set_bone_delta_deg("L_point1_09", Vector3(-46.0, 0.0, 0.0))
	_set_bone_delta_deg("L_point2_00", Vector3(-68.0, 0.0, 0.0))
	_set_bone_delta_deg("L_point3_010", Vector3(-52.0, 0.0, 0.0))
	_set_bone_delta_deg("L_middle1_012", Vector3(-50.0, 0.0, 0.0))
	_set_bone_delta_deg("L_middle2_013", Vector3(-74.0, 0.0, 0.0))
	_set_bone_delta_deg("L_middle3_014", Vector3(-55.0, 0.0, 0.0))
	_set_bone_delta_deg("L_ring1_017", Vector3(-52.0, 0.0, 0.0))
	_set_bone_delta_deg("L_ring2_018", Vector3(-74.0, 0.0, 0.0))
	_set_bone_delta_deg("L_ring3_019", Vector3(-55.0, 0.0, 0.0))
	_set_bone_delta_deg("L_pink1_021", Vector3(-54.0, 0.0, 0.0))
	_set_bone_delta_deg("L_pink2_022", Vector3(-72.0, 0.0, 0.0))
	_set_bone_delta_deg("L_pink3_023", Vector3(-52.0, 0.0, 0.0))
	_set_bone_delta_deg("L_thumb1_05", Vector3(-16.0, 22.0, -16.0))
	_set_bone_delta_deg("L_thumb2_06", Vector3(-28.0, 6.0, 0.0))
	_set_bone_delta_deg("L_thumb3_07", Vector3(-32.0, 0.0, 0.0))

	# Right arm natural survival-axe ready hold
	_set_bone_delta_deg("R_elbow_026", Vector3(-8.0, 2.0, 0.0))
	_set_bone_delta_deg("R_wrist_027", Vector3(20.0, 10.0, -10.0))

	# Right fingers curled tightly around survival axe wooden handle
	_set_bone_delta_deg("R_point1_032", Vector3(-56.0, 0.0, 0.0))
	_set_bone_delta_deg("R_point2_033", Vector3(-78.0, 0.0, 0.0))
	_set_bone_delta_deg("R_point3_034", Vector3(-58.0, 0.0, 0.0))
	_set_bone_delta_deg("R_middle1_036", Vector3(-58.0, 0.0, 0.0))
	_set_bone_delta_deg("R_middle2_037", Vector3(-82.0, 0.0, 0.0))
	_set_bone_delta_deg("R_middle3_038", Vector3(-60.0, 0.0, 0.0))
	_set_bone_delta_deg("R_ring1_041", Vector3(-60.0, 0.0, 0.0))
	_set_bone_delta_deg("R_ring2_042", Vector3(-82.0, 0.0, 0.0))
	_set_bone_delta_deg("R_ring3_043", Vector3(-60.0, 0.0, 0.0))
	_set_bone_delta_deg("R_pink1_045", Vector3(-62.0, 0.0, 0.0))
	_set_bone_delta_deg("R_pink2_046", Vector3(-78.0, 0.0, 0.0))
	_set_bone_delta_deg("R_pink3_047", Vector3(-56.0, 0.0, 0.0))
	_set_bone_delta_deg("R_thumb1_028", Vector3(-20.0, -25.0, 18.0))
	_set_bone_delta_deg("R_thumb2_029", Vector3(-34.0, -8.0, 0.0))
	_set_bone_delta_deg("R_thumb3_030", Vector3(-38.0, 0.0, 0.0))


func _bone_pos_in_arms(bone_name: String) -> Vector3:
	if _skeleton == null or not _bone_indices.has(bone_name):
		return Vector3.ZERO
	var skel_to_arms := Transform3D.IDENTITY
	var cur: Node = _skeleton
	while cur != null and cur != _arms_root:
		if cur is Node3D:
			skel_to_arms = (cur as Node3D).transform * skel_to_arms
		cur = cur.get_parent()
	var bone_pose: Transform3D = _skeleton.get_bone_global_pose(_bone_indices[bone_name])
	return (skel_to_arms * bone_pose).origin


func _sync_tool_sockets_to_skeleton() -> void:
	if _skeleton == null:
		if _axe_holder:
			_axe_holder.position = Vector3(0.165, -0.04, -0.175)
		if _fl_holder:
			_fl_holder.position = Vector3(-0.19, -0.05, -0.165)
		return

	# Left hand flashlight socket: centered inside curled fingers, -Z pointing along pinky->index tunnel
	if _fl_holder and _bone_indices.has("L_point1_09") and _bone_indices.has("L_pink1_021"):
		var l_idx_c := (_bone_pos_in_arms("L_point1_09") + _bone_pos_in_arms("L_point3_010")) * 0.5
		var l_mid_c := (_bone_pos_in_arms("L_middle1_012") + _bone_pos_in_arms("L_middle3_014")) * 0.5
		var l_pnk_c := (_bone_pos_in_arms("L_pink1_021") + _bone_pos_in_arms("L_pink3_023")) * 0.5
		var l_fwd := (l_idx_c - l_pnk_c).normalized()
		if l_fwd.length_squared() > 0.01:
			_fl_holder.position = l_mid_c
			_fl_holder.basis = Basis.looking_at(l_fwd, Vector3.UP)

	# Right hand axe socket: centered inside curled fingers, +Y aligned along pinky->index tunnel
	if _axe_holder and _bone_indices.has("R_point1_032") and _bone_indices.has("R_pink1_045"):
		var r_idx_c := (_bone_pos_in_arms("R_point1_032") + _bone_pos_in_arms("R_point3_034")) * 0.5
		var r_mid_c := (_bone_pos_in_arms("R_middle1_036") + _bone_pos_in_arms("R_middle3_038")) * 0.5
		var r_pnk_c := (_bone_pos_in_arms("R_pink1_045") + _bone_pos_in_arms("R_pink3_047")) * 0.5
		var axe_up := (r_idx_c - r_pnk_c).normalized()
		if axe_up.length_squared() > 0.01:
			var ref_fwd := Vector3(0.0, 0.0, -1.0)
			var axe_right := ref_fwd.cross(axe_up).normalized()
			if axe_right.length_squared() < 0.01:
				axe_right = Vector3.RIGHT
			var axe_back := axe_right.cross(axe_up).normalized()
			_axe_holder.position = r_mid_c
			_axe_holder.basis = Basis(axe_right, axe_up, axe_back).orthonormalized()


func is_flashlight_equipped() -> bool:
	if _fl_model == null or not is_instance_valid(_fl_model) or not _fl_model.is_inside_tree():
		return false
	if not _fl_model.visible or _fl_holder == null or not _fl_holder.visible:
		return false
	return _has_visible_mesh_on_layer(_fl_model, 2)


func _has_visible_mesh_on_layer(node: Node, layer_mask: int) -> bool:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.visible and mi.mesh != null and (mi.layers & layer_mask) != 0:
			return true
	for c in node.get_children():
		if _has_visible_mesh_on_layer(c, layer_mask):
			return true
	return false


func get_flashlight_camera_local_transform() -> Transform3D:
	if _fl_holder == null or _arms_root == null:
		return Transform3D(Basis.IDENTITY, Vector3(-0.18, -0.18, -0.35))
	var xf := _arms_root.transform * _fl_holder.transform
	if _fl_model:
		xf = xf * Transform3D(Basis.IDENTITY, _fl_model.position + Vector3(0.0, 0.0, -0.12))
	return xf


func _setup_flashlight_fx(fl_root: Node3D) -> void:
	_enhance_flashlight_materials(fl_root)

	var cone := CylinderMesh.new()
	cone.top_radius = 0.024
	cone.bottom_radius = 0.36
	cone.height = 1.65
	cone.radial_segments = 14
	cone.cap_top = false
	cone.cap_bottom = false

	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(1.0, 0.96, 0.84, 0.12)
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	cone.material = bmat

	_flashlight_beam_node = MeshInstance3D.new()
	_flashlight_beam_node.name = "FlashlightBeamCone"
	_flashlight_beam_node.mesh = cone
	_flashlight_beam_node.position = Vector3(0.0, 0.0, -0.12 - 0.825)
	_flashlight_beam_node.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	fl_root.add_child(_flashlight_beam_node)


func _enhance_flashlight_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.mesh.surface_get_material(s)
				var mname := mat.resource_name.to_lower() if mat else ""
				if "glass" in mname and _flashlight_lens_mat == null:
					var lmat := StandardMaterial3D.new()
					lmat.albedo_color = Color(1.0, 0.97, 0.88, 0.95)
					lmat.roughness = 0.08
					lmat.emission_enabled = true
					lmat.emission = Color(1.0, 0.94, 0.78)
					lmat.emission_energy_multiplier = 3.6
					mi.set_surface_override_material(s, lmat)
					_flashlight_lens_mat = lmat
				elif mat is StandardMaterial3D:
					# Subtle metallic tactical body sheen so flashlight reads clearly against matte glove
					var bcopy := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					bcopy.albedo_color = bcopy.albedo_color.lerp(Color(0.55, 0.58, 0.62), 0.25)
					bcopy.metallic = maxf(bcopy.metallic, 0.55)
					bcopy.roughness = clampf(bcopy.roughness, 0.28, 0.52)
					mi.set_surface_override_material(s, bcopy)
	for c in node.get_children():
		_enhance_flashlight_materials(c)


func _sync_flashlight_fx() -> void:
	var active := _flashlight_on and is_flashlight_equipped()
	if _flashlight_beam_node and is_instance_valid(_flashlight_beam_node):
		_flashlight_beam_node.visible = active
	if _flashlight_lens_mat:
		_flashlight_lens_mat.emission_enabled = active
		_flashlight_lens_mat.emission_energy_multiplier = 3.6 if active else 0.0
		_flashlight_lens_mat.albedo_color = Color(1.0, 0.97, 0.88, 0.95) if active else Color(0.14, 0.16, 0.18, 0.85)


func _apply_viewmodel_render_layer(node: Node) -> void:
	if node is Node3D:
		(node as Node3D).visible = true
	if node is VisualInstance3D:
		var vi := node as VisualInstance3D
		vi.layers = 2  # Render layer 2 only (drawn by dedicated ViewmodelCamera)
		if vi is GeometryInstance3D:
			(vi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in node.get_children():
		_apply_viewmodel_render_layer(c)


func apply_class_colors(_class_id: String) -> void:
	pass


func trigger_swing() -> bool:
	if _is_swinging:
		return false
	_is_swinging = true
	_swing_timer = 0.0
	return true


func set_flashlight_enabled(enabled: bool) -> void:
	_flashlight_on = enabled and is_flashlight_equipped()
	_sync_flashlight_fx()


func add_look_sway(delta_xy: Vector2) -> void:
	_sway_offset.x = clampf(_sway_offset.x - delta_xy.x * 0.016, -0.04, 0.04)
	_sway_offset.y = clampf(_sway_offset.y + delta_xy.y * 0.016, -0.03, 0.03)


func update_animation(delta: float, move_speed: float, is_sprinting: bool, is_on_floor: bool, is_crouching: bool) -> void:
	_sway_offset = _sway_offset.lerp(Vector2.ZERO, minf(1.0, delta * 9.0))

	var bob_freq := 10.5 if is_sprinting else 7.2
	var bob_amp := 0.018 if is_sprinting else 0.010
	if move_speed > 0.35 and is_on_floor:
		_bob_phase += delta * bob_freq
	else:
		_bob_phase += delta * 1.6
		bob_amp = 0.003

	var bob_x := cos(_bob_phase) * bob_amp
	var bob_y := absf(sin(_bob_phase)) * bob_amp * 1.15
	var crouch_y := -0.032 if is_crouching else 0.0

	if _arms_root:
		var target_pos := _base_pos + Vector3(bob_x + _sway_offset.x, -bob_y + _sway_offset.y + crouch_y, 0.0)
		var target_rot := Vector3.ZERO

		if _is_swinging:
			_swing_timer += delta
			var t := _swing_timer / _swing_duration
			if t >= 1.0:
				_is_swinging = false
			elif t < 0.28:
				var k := t / 0.28
				target_rot = Vector3(lerpf(0.0, 0.32, k), lerpf(0.0, -0.18, k), lerpf(0.0, -0.22, k))
				target_pos += Vector3(0.04 * k, 0.05 * k, 0.03 * k)
			elif t < 0.55:
				var k := (t - 0.28) / 0.27
				var ease_k := k * k
				target_rot = Vector3(lerpf(0.32, -0.48, ease_k), lerpf(-0.18, 0.22, ease_k), lerpf(-0.22, 0.25, ease_k))
				target_pos += Vector3(lerpf(0.04, -0.06, ease_k), lerpf(0.05, -0.04, ease_k), lerpf(0.03, -0.08, ease_k))
			else:
				var k := (t - 0.55) / 0.45
				var smooth_k := 1.0 - pow(1.0 - k, 2.0)
				target_rot = Vector3(lerpf(-0.48, 0.0, smooth_k), lerpf(0.22, 0.0, smooth_k), lerpf(0.25, 0.0, smooth_k))
				target_pos += Vector3(lerpf(-0.06, 0.0, smooth_k), lerpf(-0.04, 0.0, smooth_k), lerpf(-0.08, 0.0, smooth_k))
		elif is_sprinting and move_speed > 2.0:
			target_rot = Vector3(-0.12, 0.10, 0.06)

		_arms_root.position = _arms_root.position.lerp(target_pos, minf(1.0, delta * 18.0))
		_arms_root.rotation = _arms_root.rotation.lerp(target_rot, minf(1.0, delta * 18.0))

	# Gently tilt left wrist when flashlight is toggled OFF (still visible in palm!)
	var active := _flashlight_on and is_flashlight_equipped()
	var prev_raised := _flashlight_raised
	_flashlight_raised = lerpf(_flashlight_raised, 1.0 if active else 0.0, minf(1.0, delta * 10.0))
	if _skeleton and _l_wrist_idx >= 0 and absf(_flashlight_raised - prev_raised) > 0.0005:
		var tilt_deg := lerpf(-16.0, 0.0, _flashlight_raised)
		var tilt_q := Quaternion(Vector3.RIGHT, deg_to_rad(tilt_deg))
		_skeleton.set_bone_pose_rotation(_l_wrist_idx, _l_wrist_base_rot * tilt_q)
		_sync_tool_sockets_to_skeleton()
