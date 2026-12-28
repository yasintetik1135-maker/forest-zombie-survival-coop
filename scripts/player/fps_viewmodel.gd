extends Node3D
## First-person visible hands/arms (Viewmodel) with anti-clipping SubViewport layer,
## class-based sleeve/glove tinting, walk/sprint bob, look sway, axe swing, and flashlight toggle.

const ARMS_SCENE := preload("res://assets/models/fps_arms.glb")
const AXE_SCENE := preload("res://assets/models/survival_axe.glb")
const FLASHLIGHT_SCENE := preload("res://assets/models/flashlight.glb")

var _arms_root: Node3D
var _right_arm: Node3D
var _left_arm: Node3D
var _right_base_pos: Vector3
var _left_base_pos: Vector3
var _flashlight_lens_mat: StandardMaterial3D = null
var _flashlight_beam_node: Node3D = null

var _bob_phase: float = 0.0
var _sway_offset: Vector2 = Vector2.ZERO
var _swing_timer: float = 0.0
var _swing_duration: float = 0.48
var _is_swinging: bool = false
var _flashlight_raised: float = 1.0
var _flashlight_on: bool = true


func _ready() -> void:
	_arms_root = ARMS_SCENE.instantiate() as Node3D
	add_child(_arms_root)

	_right_arm = _arms_root.find_child("RightArmPivot", true, false) as Node3D
	_left_arm = _arms_root.find_child("LeftArmPivot", true, false) as Node3D

	if _right_arm:
		_right_base_pos = _right_arm.position
		var r_socket := _right_arm.find_child("RightHandSocket", true, false) as Node3D
		if r_socket:
			var axe := AXE_SCENE.instantiate() as Node3D
			axe.position = Vector3(0.0, 0.24, 0.0)
			axe.rotation_degrees = Vector3(-12.0, 180.0, 8.0)
			r_socket.add_child(axe)

	if _left_arm:
		_left_base_pos = _left_arm.position
		var l_socket := _left_arm.find_child("LeftHandSocket", true, false) as Node3D
		if l_socket:
			var fl := FLASHLIGHT_SCENE.instantiate() as Node3D
			fl.position = Vector3(0.0, 0.0, -0.01)
			fl.rotation_degrees = Vector3(2.0, -4.0, 0.0)
			l_socket.add_child(fl)
			_setup_flashlight_fx(fl)

	_apply_viewmodel_render_layer(_arms_root)
	apply_class_colors(GameConfig.player_class)
	_sync_flashlight_fx()


func _setup_flashlight_fx(fl_root: Node3D) -> void:
	var lens_mi := fl_root.find_child("FlashlightLensMesh", true, false) as MeshInstance3D
	if lens_mi and lens_mi.mesh and lens_mi.mesh.get_surface_count() > 0:
		var base_mat := lens_mi.mesh.surface_get_material(0)
		var lmat := (base_mat.duplicate() if base_mat is StandardMaterial3D else StandardMaterial3D.new()) as StandardMaterial3D
		lmat.albedo_color = Color(1.0, 0.97, 0.88, 0.95)
		lmat.roughness = 0.08
		lmat.emission_enabled = true
		lmat.emission = Color(1.0, 0.94, 0.78)
		lmat.emission_energy_multiplier = 3.2
		lens_mi.set_surface_override_material(0, lmat)
		_flashlight_lens_mat = lmat

	var beam_mi := fl_root.find_child("FlashlightBeamCone", true, false) as MeshInstance3D
	if beam_mi:
		_flashlight_beam_node = beam_mi
		if beam_mi.mesh and beam_mi.mesh.get_surface_count() > 0:
			var bm := beam_mi.mesh.surface_get_material(0)
			if bm is StandardMaterial3D:
				var bdup := bm.duplicate() as StandardMaterial3D
				bdup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				bdup.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				bdup.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				bdup.cull_mode = BaseMaterial3D.CULL_DISABLED
				bdup.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
				bdup.albedo_color = Color(1.0, 0.95, 0.82, 0.42)
				beam_mi.set_surface_override_material(0, bdup)


func _sync_flashlight_fx() -> void:
	if _flashlight_beam_node and is_instance_valid(_flashlight_beam_node):
		_flashlight_beam_node.visible = _flashlight_on
	if _flashlight_lens_mat:
		_flashlight_lens_mat.emission_enabled = _flashlight_on
		_flashlight_lens_mat.emission_energy_multiplier = 3.2 if _flashlight_on else 0.0
		_flashlight_lens_mat.albedo_color = Color(1.0, 0.97, 0.88, 0.95) if _flashlight_on else Color(0.14, 0.16, 0.18, 0.82)


func _apply_viewmodel_render_layer(node: Node) -> void:
	if node is VisualInstance3D:
		var vi := node as VisualInstance3D
		vi.layers = 2  # Render layer 2 only (drawn by dedicated ViewmodelCamera)
		if vi is GeometryInstance3D:
			(vi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in node.get_children():
		_apply_viewmodel_render_layer(c)


func apply_class_colors(class_id: String) -> void:
	var info: Dictionary = GameConfig.CLASS_DATA.get(class_id, GameConfig.CLASS_DATA["soldier"])
	_tint_materials_recursive(_arms_root, info["sleeve_color"], info["glove_color"])


func _tint_materials_recursive(node: Node, sleeve_col: Color, glove_col: Color) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.mesh.surface_get_material(s)
				if mat is StandardMaterial3D:
					var dup := mat.duplicate() as StandardMaterial3D
					if mat.resource_name == "SleeveMaterial":
						dup.albedo_color = sleeve_col.lerp(Color.WHITE, 0.25)
						mi.set_surface_override_material(s, dup)
					elif mat.resource_name == "GloveMaterial":
						dup.albedo_color = glove_col.lerp(Color.WHITE, 0.22)
						mi.set_surface_override_material(s, dup)
	for c in node.get_children():
		_tint_materials_recursive(c, sleeve_col, glove_col)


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
	_sway_offset.x = clampf(_sway_offset.x - delta_xy.x * 0.018, -0.045, 0.045)
	_sway_offset.y = clampf(_sway_offset.y + delta_xy.y * 0.018, -0.035, 0.035)


func update_animation(delta: float, move_speed: float, is_sprinting: bool, is_on_floor: bool, is_crouching: bool) -> void:
	# Smoothly decay look sway
	_sway_offset = _sway_offset.lerp(Vector2.ZERO, minf(1.0, delta * 9.0))

	# Walk / sprint bobbing
	var bob_freq := 10.5 if is_sprinting else 7.2
	var bob_amp := 0.022 if is_sprinting else 0.012
	if move_speed > 0.35 and is_on_floor:
		_bob_phase += delta * bob_freq
	else:
		_bob_phase += delta * 1.6  # subtle idle breathing
		bob_amp = 0.004

	var bob_x := cos(_bob_phase) * bob_amp
	var bob_y := absf(sin(_bob_phase)) * bob_amp * 1.2
	var crouch_y := -0.035 if is_crouching else 0.0

	# Right arm (Axe)
	if _right_arm:
		var target_pos := _right_base_pos + Vector3(bob_x + _sway_offset.x, -bob_y + _sway_offset.y + crouch_y, 0.0)
		var target_rot := Vector3(0.0, 0.0, 0.0)

		if _is_swinging:
			_swing_timer += delta
			var t := _swing_timer / _swing_duration
			if t >= 1.0:
				_is_swinging = false
			else:
				# Wind-up (0..0.28), fast chop (0.28..0.55), recovery (0.55..1.0)
				if t < 0.28:
					var k := t / 0.28
					target_rot = Vector3(lerpf(0.0, 0.65, k), lerpf(0.0, -0.25, k), lerpf(0.0, -0.35, k))
					target_pos += Vector3(0.05 * k, 0.09 * k, 0.06 * k)
				elif t < 0.55:
					var k := (t - 0.28) / 0.27
					var ease_k := k * k
					target_rot = Vector3(lerpf(0.65, -0.95, ease_k), lerpf(-0.25, 0.35, ease_k), lerpf(-0.35, 0.45, ease_k))
					target_pos += Vector3(lerpf(0.05, -0.10, ease_k), lerpf(0.09, -0.06, ease_k), lerpf(0.06, -0.14, ease_k))
				else:
					var k := (t - 0.55) / 0.45
					var smooth_k := 1.0 - pow(1.0 - k, 2.0)
					target_rot = Vector3(lerpf(-0.95, 0.0, smooth_k), lerpf(0.35, 0.0, smooth_k), lerpf(0.45, 0.0, smooth_k))
					target_pos += Vector3(lerpf(-0.10, 0.0, smooth_k), lerpf(-0.06, 0.0, smooth_k), lerpf(-0.14, 0.0, smooth_k))
		elif is_sprinting and move_speed > 2.0:
			target_rot = Vector3(-0.18, 0.28, 0.14)

		_right_arm.position = _right_arm.position.lerp(target_pos, minf(1.0, delta * 18.0))
		_right_arm.rotation = _right_arm.rotation.lerp(target_rot, minf(1.0, delta * 18.0))

	# Left arm (Flashlight)
	if _left_arm:
		_flashlight_raised = lerpf(_flashlight_raised, 1.0 if _flashlight_on else 0.0, minf(1.0, delta * 10.0))
		var lower_y := lerpf(-0.18, 0.0, _flashlight_raised)
		var lower_pitch := lerpf(-0.55, 0.04, _flashlight_raised)
		var l_pos := _left_base_pos + Vector3(-bob_x * 0.7 + _sway_offset.x, -bob_y * 0.8 + _sway_offset.y + crouch_y + lower_y, 0.0)
		var l_rot := Vector3(lower_pitch, 0.0, 0.0)
		_left_arm.position = _left_arm.position.lerp(l_pos, minf(1.0, delta * 15.0))
		_left_arm.rotation = _left_arm.rotation.lerp(l_rot, minf(1.0, delta * 15.0))
