extends Node3D
## First-person visible hands/arms (Sketchfab rigged FPS arms) with anti-clipping
## SubViewport layer (cull_mask = 2), BoneAttachment3D weapon/flashlight mounting,
## walk/sprint bob, look sway, axe swing, and volumetric flashlight glow/beam FX.

const ARMS_SCENE := preload("res://assets/models/fps_arms.glb")
const AXE_SCENE := preload("res://assets/models/survival_axe.glb")
const FLASHLIGHT_SCENE := preload("res://assets/models/flashlight.glb")

var _arms_root: Node3D
var _base_pos: Vector3 = Vector3(0.0, -0.22, -0.22)
var _axe_holder: Node3D = null
var _fl_holder: Node3D = null
var _flashlight_lens_mat: StandardMaterial3D = null
var _flashlight_beam_node: MeshInstance3D = null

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
	add_child(_arms_root)

	var skel := _find_skeleton(_arms_root)
	if skel:
		# Attach Poly Haven survival axe to right hand bone via Godot 4.3 BoneAttachment3D
		var r_bone := _pick_bone(skel, ["R_palm_040", "R_wrist_027", "hand.R", "RightHand"])
		var r_attach := BoneAttachment3D.new()
		r_attach.name = "RightHandAttachment"
		r_attach.bone_name = r_bone
		skel.add_child(r_attach)

		_axe_holder = Node3D.new()
		_axe_holder.name = "AxeHolder"
		r_attach.add_child(_axe_holder)
		var axe := AXE_SCENE.instantiate() as Node3D
		# Offset axe cleanly in palm (origin at grip, blade facing forward -Z)
		axe.position = Vector3(0.0, 0.22, 0.02)
		axe.rotation_degrees = Vector3(-16.0, 180.0, 8.0)
		_axe_holder.add_child(axe)

		# Attach Sketchfab Tactical Flashlight to left hand bone
		var l_bone := _pick_bone(skel, ["L_palm_016", "L_wrist_04", "hand.L", "LeftHand"])
		var l_attach := BoneAttachment3D.new()
		l_attach.name = "LeftHandAttachment"
		l_attach.bone_name = l_bone
		skel.add_child(l_attach)

		_fl_holder = Node3D.new()
		_fl_holder.name = "FlashlightHolder"
		l_attach.add_child(_fl_holder)
		var fl := FLASHLIGHT_SCENE.instantiate() as Node3D
		fl.position = Vector3(0.0, 0.01, -0.02)
		fl.rotation_degrees = Vector3(0.0, 0.0, 0.0)
		_fl_holder.add_child(fl)
		_setup_flashlight_fx(fl)
	else:
		# Fallback sockets if skeleton is absent
		_axe_holder = Node3D.new()
		_axe_holder.position = Vector3(0.24, -0.04, -0.28)
		_arms_root.add_child(_axe_holder)
		var axe := AXE_SCENE.instantiate() as Node3D
		axe.position = Vector3(0.0, 0.22, 0.0)
		axe.rotation_degrees = Vector3(-14.0, 180.0, 8.0)
		_axe_holder.add_child(axe)

		_fl_holder = Node3D.new()
		_fl_holder.position = Vector3(-0.24, -0.04, -0.28)
		_arms_root.add_child(_fl_holder)
		var fl := FLASHLIGHT_SCENE.instantiate() as Node3D
		_fl_holder.add_child(fl)
		_setup_flashlight_fx(fl)

	_apply_viewmodel_render_layer(_arms_root)
	apply_class_colors(GameConfig.player_class)
	_sync_flashlight_fx()


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for c in node.get_children():
		var found := _find_skeleton(c)
		if found:
			return found
	return null


func _pick_bone(skel: Skeleton3D, candidates: Array[String]) -> String:
	for name_c in candidates:
		if skel.find_bone(name_c) != -1:
			return name_c
	# Fallback: substring match for wrist/palm/hand
	for i in range(skel.get_bone_count()):
		var bn := skel.get_bone_name(i)
		for name_c in candidates:
			if name_c.substr(0, 4).to_lower() in bn.to_lower():
				return bn
	return skel.get_bone_name(0) if skel.get_bone_count() > 0 else ""


func _setup_flashlight_fx(fl_root: Node3D) -> void:
	# Make Sketchfab flashlight's Glass lens glow when ON
	_find_and_override_glass_mat(fl_root)

	# Add subtle additive volumetric mist beam cone extending from front lens (-Z)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.022
	cone.bottom_radius = 0.42
	cone.height = 1.85
	cone.radial_segments = 16
	cone.cap_top = false
	cone.cap_bottom = false

	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(1.0, 0.96, 0.84, 0.14)
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	cone.material = bmat

	_flashlight_beam_node = MeshInstance3D.new()
	_flashlight_beam_node.name = "FlashlightBeamCone"
	_flashlight_beam_node.mesh = cone
	# Rotate cylinder so narrow top_radius starts at lens (z=-0.12) and flares forward along -Z
	_flashlight_beam_node.position = Vector3(0.0, 0.0, -0.12 - 0.925)
	_flashlight_beam_node.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	fl_root.add_child(_flashlight_beam_node)


func _find_and_override_glass_mat(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.mesh.surface_get_material(s)
				if mat and "glass" in mat.resource_name.to_lower():
					var lmat := StandardMaterial3D.new()
					lmat.albedo_color = Color(1.0, 0.97, 0.88, 0.95)
					lmat.roughness = 0.08
					lmat.emission_enabled = true
					lmat.emission = Color(1.0, 0.94, 0.78)
					lmat.emission_energy_multiplier = 3.0
					mi.set_surface_override_material(s, lmat)
					_flashlight_lens_mat = lmat
					return
	for c in node.get_children():
		_find_and_override_glass_mat(c)


func _sync_flashlight_fx() -> void:
	if _flashlight_beam_node and is_instance_valid(_flashlight_beam_node):
		_flashlight_beam_node.visible = _flashlight_on
	if _flashlight_lens_mat:
		_flashlight_lens_mat.emission_enabled = _flashlight_on
		_flashlight_lens_mat.emission_energy_multiplier = 3.0 if _flashlight_on else 0.0
		_flashlight_lens_mat.albedo_color = Color(1.0, 0.97, 0.88, 0.95) if _flashlight_on else Color(0.14, 0.16, 0.18, 0.85)


func _apply_viewmodel_render_layer(node: Node) -> void:
	if node is VisualInstance3D:
		var vi := node as VisualInstance3D
		vi.layers = 2  # Render layer 2 only (drawn by dedicated ViewmodelCamera)
		if vi is GeometryInstance3D:
			(vi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in node.get_children():
		_apply_viewmodel_render_layer(c)


func apply_class_colors(_class_id: String) -> void:
	# Preserve authentic Sketchfab PBR skin/sleeve/glove textures cleanly
	pass


func trigger_swing() -> bool:
	if _is_swinging:
		return false
	_is_swinging = true
	_swing_timer = 0.0
	return true


func set_flashlight_enabled(enabled: bool) -> void:
	_flashlight_on = enabled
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

	if _fl_holder:
		_flashlight_raised = lerpf(_flashlight_raised, 1.0 if _flashlight_on else 0.0, minf(1.0, delta * 10.0))
		_fl_holder.rotation.x = lerpf(-0.52, 0.0, _flashlight_raised)
