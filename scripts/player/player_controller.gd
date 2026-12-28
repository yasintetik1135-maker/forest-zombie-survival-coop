extends CharacterBody3D
## First-person player controller with smooth movement, crouch, jump, flashlight,
## anti-clipping FPS viewmodel SubViewport sync, and interactable raycast.

signal interact_target_changed(prompt_text: String)
signal toast_requested(message: String)

const WALK_SPEED := 4.4
const SPRINT_SPEED := 7.0
const CROUCH_SPEED := 2.4
const JUMP_VELOCITY := 5.2
const GRAVITY := 14.5

const STAND_EYE_Y := 1.62
const CROUCH_EYE_Y := 1.02

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/WorldCamera
@onready var flashlight: SpotLight3D = $Head/FlashlightSpot
@onready var interact_ray: RayCast3D = $Head/InteractRay
@onready var collider: CollisionShape3D = $CollisionShape3D
@onready var vm_viewport: SubViewport = $ViewmodelOverlay/SubViewportContainer/SubViewport
@onready var vm_camera: Camera3D = $ViewmodelOverlay/SubViewportContainer/SubViewport/ViewmodelCamera
@onready var viewmodel: Node3D = $ViewmodelOverlay/SubViewportContainer/SubViewport/ViewmodelCamera/FPSViewmodel

var move_input: Vector2 = Vector2.ZERO
var sprint_input: bool = false
var is_crouching: bool = false
var flashlight_on: bool = true

var _pitch: float = 0.0
var _last_prompt: String = ""
var _current_interact_body: Node = null


func _ready() -> void:
	safe_margin = 0.04
	floor_max_angle = deg_to_rad(50.0)
	wall_min_slide_angle = deg_to_rad(10.0)
	floor_stop_on_slope = true
	floor_snap_length = 0.28
	max_slides = 6

	# Spawn in the flat clearing facing the single crashed Boeing 737 wreck
	var spawn_x := 0.0
	var spawn_z := 16.5
	global_position = Vector3(spawn_x, TerrainHeight.get_height(spawn_x, spawn_z) + 0.15, spawn_z)
	rotation.y = 0.0

	# Ensure world camera only draws world layer (1), viewmodel camera only draws layer (2)
	camera.cull_mask = 1
	vm_camera.cull_mask = 2
	flashlight.light_cull_mask = 1
	var equipped: bool = viewmodel.has_method("is_flashlight_equipped") and viewmodel.is_flashlight_equipped()
	flashlight_on = flashlight_on and equipped
	flashlight.visible = flashlight_on
	if viewmodel.has_method("set_flashlight_enabled"):
		viewmodel.set_flashlight_enabled(flashlight_on)

	_sync_viewmodel_viewport()
	get_viewport().size_changed.connect(_sync_viewmodel_viewport)


func _sync_viewmodel_viewport() -> void:
	if vm_viewport and get_viewport():
		vm_viewport.size = get_viewport().get_visible_rect().size


func apply_look_delta(delta_px: Vector2) -> void:
	var sens := GameConfig.look_sensitivity
	rotate_y(-delta_px.x * sens)
	_pitch = clampf(_pitch - delta_px.y * sens, deg_to_rad(-82.0), deg_to_rad(82.0))
	head.rotation.x = _pitch
	if viewmodel.has_method("add_look_sway"):
		viewmodel.add_look_sway(delta_px * sens * 18.0)


func trigger_jump() -> void:
	if is_on_floor():
		if is_crouching:
			is_crouching = false
		velocity.y = JUMP_VELOCITY


func toggle_crouch() -> void:
	is_crouching = not is_crouching


func toggle_flashlight() -> void:
	if not (viewmodel.has_method("is_flashlight_equipped") and viewmodel.is_flashlight_equipped()):
		flashlight_on = false
		flashlight.visible = false
		return
	flashlight_on = not flashlight_on
	flashlight.visible = flashlight_on
	if viewmodel.has_method("set_flashlight_enabled"):
		viewmodel.set_flashlight_enabled(flashlight_on)


func trigger_attack() -> void:
	if viewmodel.has_method("trigger_swing"):
		viewmodel.trigger_swing()


func trigger_interact() -> void:
	if _current_interact_body == null or not is_instance_valid(_current_interact_body):
		return
	if _current_interact_body.has_meta("looted"):
		var already: bool = _current_interact_body.get_meta("looted")
		if already:
			toast_requested.emit("Bu valiz zaten boş.")
		else:
			_current_interact_body.set_meta("looted", true)
			_current_interact_body.set_meta("interact_action", "Boş")
			toast_requested.emit("Valizden bez, konserve ve pil bulundu! (Faz 3'te 3D envantere eklenecek)")
			_update_interact_ray()


func _unhandled_input(event: InputEvent) -> void:
	# Desktop fallback shortcuts for testing
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		apply_look_delta((event as InputEventMouseMotion).relative)
	elif event.is_action_pressed("jump"):
		trigger_jump()
	elif event.is_action_pressed("crouch"):
		toggle_crouch()
	elif event.is_action_pressed("toggle_flashlight"):
		toggle_flashlight()
	elif event.is_action_pressed("interact"):
		trigger_interact()


func _physics_process(delta: float) -> void:
	# Combine mobile virtual joystick with optional keyboard WASD
	var kb := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var combined := move_input if move_input.length() > 0.05 else kb
	var is_sprinting := (sprint_input or Input.is_action_pressed("sprint")) and not is_crouching and combined.y < -0.35

	var target_speed := CROUCH_SPEED if is_crouching else (SPRINT_SPEED if is_sprinting else WALK_SPEED)
	var dir := (transform.basis * Vector3(combined.x, 0.0, combined.y))
	if dir.length() > 1.0:
		dir = dir.normalized()

	if is_on_floor():
		velocity.x = lerpf(velocity.x, dir.x * target_speed, minf(1.0, delta * 12.0))
		velocity.z = lerpf(velocity.z, dir.z * target_speed, minf(1.0, delta * 12.0))
	else:
		velocity.y -= GRAVITY * delta
		velocity.x = lerpf(velocity.x, dir.x * target_speed, minf(1.0, delta * 3.5))
		velocity.z = lerpf(velocity.z, dir.z * target_speed, minf(1.0, delta * 3.5))

	move_and_slide()

	# Keep inside playable forest bounds
	global_position.x = clampf(global_position.x, -172.0, 172.0)
	global_position.z = clampf(global_position.z, -172.0, 172.0)

	# Smooth eye height & capsule height for crouch
	var target_eye := CROUCH_EYE_Y if is_crouching else STAND_EYE_Y
	head.position.y = lerpf(head.position.y, target_eye, minf(1.0, delta * 10.0))
	if collider.shape is CapsuleShape3D:
		var cap := collider.shape as CapsuleShape3D
		var target_h := 1.22 if is_crouching else 1.80
		cap.height = lerpf(cap.height, target_h, minf(1.0, delta * 10.0))
		collider.position.y = cap.height * 0.5

	# Sync viewmodel camera to main camera so world lighting matches 100%
	vm_camera.global_transform = camera.global_transform
	vm_camera.fov = camera.fov

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	if viewmodel.has_method("update_animation"):
		viewmodel.update_animation(delta, horiz_speed, is_sprinting, is_on_floor(), is_crouching)

	if flashlight_on and viewmodel.has_method("get_flashlight_camera_local_transform"):
		var fl_xf: Transform3D = viewmodel.get_flashlight_camera_local_transform()
		flashlight.transform = fl_xf

	_update_interact_ray()


func _update_interact_ray() -> void:
	var prompt := ""
	_current_interact_body = null
	if interact_ray.is_colliding():
		var col := interact_ray.get_collider()
		if col and col.has_meta("interact_title"):
			_current_interact_body = col
			prompt = "%s — %s" % [str(col.get_meta("interact_title")), str(col.get_meta("interact_action"))]
	if prompt != _last_prompt:
		_last_prompt = prompt
		interact_target_changed.emit(prompt)
