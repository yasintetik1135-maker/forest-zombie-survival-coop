extends Node3D
## Dynamic day/night cycle, exponential forest fog, procedural sky, and rain storm particles.

enum Weather { CLEAR = 0, FOGGY = 1, RAIN = 2 }

@export var player_path: NodePath
@export var day_length_seconds: float = 480.0  # 8 real minutes per in-game day

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $SunMoonLight
@onready var rain_particles: GPUParticles3D = $RainParticles

var time_of_day: float = 6.25  # Starts at atmospheric dawn (06:15)
var weather: int = Weather.FOGGY
var _weather_timer: float = 90.0
var _player: Node3D = null
var _sky_mat: ProceduralSkyMaterial


func _ready() -> void:
	_player = get_node_or_null(player_path) as Node3D
	_setup_environment()
	_setup_rain()
	GameConfig.graphics_changed.connect(_on_graphics_changed)
	_on_graphics_changed(GameConfig.graphics_quality)
	_apply_atmosphere()


func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	_sky_mat = ProceduralSkyMaterial.new()
	sky.sky_material = _sky_mat
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.65
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.018
	env.fog_sky_affect = 0.75
	world_env.environment = env


func _setup_rain() -> void:
	rain_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain_particles.amount = 120
	rain_particles.lifetime = 0.52
	rain_particles.visibility_aabb = AABB(Vector3(-9.5, -10.5, -9.5), Vector3(19.0, 12.0, 19.0))

	var pmat := ParticleProcessMaterial.new()
	pmat.particle_flag_align_y = true
	# Hollow ring emission prevents raindrops from spawning closer than 1.65m to the player's face
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pmat.emission_ring_axis = Vector3.UP
	pmat.emission_ring_height = 0.6
	pmat.emission_ring_radius = 8.5
	pmat.emission_ring_inner_radius = 1.65
	pmat.direction = Vector3(0.10, -1.0, 0.04)
	pmat.spread = 2.0
	pmat.initial_velocity_min = 16.5
	pmat.initial_velocity_max = 20.5
	pmat.gravity = Vector3(0.0, -9.8, 0.0)
	rain_particles.process_material = pmat

	var drop := QuadMesh.new()
	drop.size = Vector2(0.0032, 0.24)
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.74, 0.80, 0.88, 0.14)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	dmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	dmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	drop.material = dmat
	rain_particles.draw_pass_1 = drop


func _on_graphics_changed(quality: int) -> void:
	match quality:
		GameConfig.GraphicsQuality.LOW:
			sun_light.shadow_enabled = false
			rain_particles.amount = 65
		GameConfig.GraphicsQuality.MEDIUM:
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			sun_light.directional_shadow_max_distance = 32.0
			rain_particles.amount = 120
		GameConfig.GraphicsQuality.HIGH:
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun_light.directional_shadow_max_distance = 46.0
			rain_particles.amount = 190


func advance_time_hours(hours: float) -> void:
	time_of_day = fposmod(time_of_day + hours, 24.0)
	_apply_atmosphere()


func cycle_weather() -> void:
	weather = (weather + 1) % 3
	_apply_atmosphere()


func get_time_string() -> String:
	var h := int(floor(time_of_day)) % 24
	var m := int(floor((time_of_day - floor(time_of_day)) * 60.0))
	return "%02d:%02d" % [h, m]


func get_weather_name() -> String:
	match weather:
		Weather.CLEAR:
			return "Açık"
		Weather.FOGGY:
			return "Yoğun Sis"
		Weather.RAIN:
			return "Yağmurlu"
	return "Açık"


func _process(delta: float) -> void:
	time_of_day = fposmod(time_of_day + (24.0 / day_length_seconds) * delta, 24.0)
	_weather_timer -= delta
	if _weather_timer <= 0.0:
		_weather_timer = randf_range(95.0, 175.0)
		weather = randi() % 3

	if _player:
		rain_particles.global_position = _player.global_position + Vector3(0.0, 8.5, 0.0)

	_apply_atmosphere()


func _apply_atmosphere() -> void:
	var env := world_env.environment
	if env == null or _sky_mat == null:
		return

	# Sun elevation factor: -1 (midnight) to +1 (noon)
	var sun_angle := ((time_of_day - 6.0) / 24.0) * TAU
	var sun_elev := sin(sun_angle)
	var day_factor := clampf((sun_elev + 0.15) / 0.65, 0.0, 1.0)

	# Rotate directional light (sun during day, moon at night)
	var pitch := -rad_to_deg(sun_angle)
	if sun_elev >= -0.05:
		sun_light.rotation_degrees = Vector3(clampf(pitch, -170.0, -10.0), 32.0, 0.0)
		sun_light.light_color = Color(1.0, 0.72, 0.48).lerp(Color(1.0, 0.96, 0.90), clampf(sun_elev * 2.0, 0.0, 1.0))
		sun_light.light_energy = lerpf(0.18, 1.35, day_factor)
	else:
		# Subtle cold moonlight
		sun_light.rotation_degrees = Vector3(-42.0, -140.0, 0.0)
		sun_light.light_color = Color(0.42, 0.56, 0.78)
		sun_light.light_energy = 0.24

	# Weather modifiers
	var fog_base := 0.0085
	var weather_dark := 1.0
	if weather == Weather.FOGGY:
		fog_base = 0.024
		weather_dark = 0.82
	elif weather == Weather.RAIN:
		fog_base = 0.019
		weather_dark = 0.65

	rain_particles.emitting = (weather == Weather.RAIN)
	sun_light.light_energy *= weather_dark

	# Sky & exponential fog color blend between night and day
	var night_sky := Color(0.03, 0.05, 0.09)
	var day_sky := Color(0.28, 0.46, 0.66) * weather_dark
	var night_horizon := Color(0.05, 0.08, 0.12)
	var day_horizon := Color(0.56, 0.64, 0.68) * weather_dark

	_sky_mat.sky_top_color = night_sky.lerp(day_sky, day_factor)
	_sky_mat.sky_horizon_color = night_horizon.lerp(day_horizon, day_factor)
	_sky_mat.ground_bottom_color = Color(0.04, 0.05, 0.04)
	_sky_mat.ground_horizon_color = _sky_mat.sky_horizon_color * 0.7

	env.ambient_light_energy = lerpf(0.22, 0.85, day_factor) * weather_dark
	env.fog_light_color = _sky_mat.sky_horizon_color
	env.fog_density = fog_base * lerpf(1.35, 1.0, day_factor)
