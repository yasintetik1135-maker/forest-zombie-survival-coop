extends Node
## Global configuration, graphics presets, sensitivity, and class visual definitions.

signal graphics_changed(quality: int)
signal sensitivity_changed(value: float)
signal fps_visibility_changed(visible: bool)

enum GraphicsQuality { LOW = 0, MEDIUM = 1, HIGH = 2 }

const SETTINGS_PATH := "user://settings.cfg"

const CLASS_DATA := {
	"soldier": {
		"name": "Asker",
		"sleeve_color": Color(0.24, 0.30, 0.21),
		"glove_color": Color(0.15, 0.14, 0.12),
	},
	"doctor": {
		"name": "Doktor",
		"sleeve_color": Color(0.18, 0.28, 0.42),
		"glove_color": Color(0.76, 0.80, 0.82),
	},
	"engineer": {
		"name": "Mühendis",
		"sleeve_color": Color(0.45, 0.35, 0.22),
		"glove_color": Color(0.24, 0.20, 0.16),
	},
	"pilot": {
		"name": "Pilot / İzci",
		"sleeve_color": Color(0.16, 0.18, 0.22),
		"glove_color": Color(0.22, 0.14, 0.10),
	},
}

var graphics_quality: int = GraphicsQuality.MEDIUM
var show_fps: bool = true
var look_sensitivity: float = 0.0038
var player_class: String = "soldier"


func _ready() -> void:
	load_settings()
	apply_graphics_settings()


func set_graphics_quality(q: int) -> void:
	graphics_quality = clampi(q, GraphicsQuality.LOW, GraphicsQuality.HIGH)
	apply_graphics_settings()
	save_settings()
	graphics_changed.emit(graphics_quality)


func set_show_fps(enabled: bool) -> void:
	show_fps = enabled
	save_settings()
	fps_visibility_changed.emit(show_fps)


func set_look_sensitivity(val: float) -> void:
	look_sensitivity = clampf(val, 0.0012, 0.0100)
	save_settings()
	sensitivity_changed.emit(look_sensitivity)


func apply_graphics_settings() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	match graphics_quality:
		GraphicsQuality.LOW:
			vp.scaling_3d_scale = 0.72
			vp.msaa_3d = Viewport.MSAA_DISABLED
		GraphicsQuality.MEDIUM:
			vp.scaling_3d_scale = 0.88
			vp.msaa_3d = Viewport.MSAA_2X
		GraphicsQuality.HIGH:
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_4X


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "quality", graphics_quality)
	cfg.set_value("graphics", "show_fps", show_fps)
	cfg.set_value("controls", "sensitivity", look_sensitivity)
	cfg.set_value("player", "class", player_class)
	cfg.save(SETTINGS_PATH)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	graphics_quality = int(cfg.get_value("graphics", "quality", GraphicsQuality.MEDIUM))
	show_fps = bool(cfg.get_value("graphics", "show_fps", true))
	look_sensitivity = float(cfg.get_value("controls", "sensitivity", 0.0038))
	player_class = str(cfg.get_value("player", "class", "soldier"))
