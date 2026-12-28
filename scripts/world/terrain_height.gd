class_name TerrainHeight
extends RefCounted
## Deterministic terrain height query with smooth flat plateaus for all 5 POIs.
## Scale: 1 unit = 1 meter. Playable forest spans -180..+180 on X and Z.

const WORLD_HALF_SIZE := 180.0
const WATER_LEVEL := 0.0

## 5 Main Map POIs: id -> { name, pos (Vector2 XZ), target_y, flat_radius, blend_radius }
const POIS := {
	"crash_site": {
		"name": "Uçak Enkazı",
		"pos": Vector2(0.0, 0.0),
		"target_y": 2.2,
		"flat_radius": 20.0,
		"blend_radius": 36.0,
	},
	"watchtower": {
		"name": "Gözetleme Kulesi",
		"pos": Vector2(74.0, -82.0),
		"target_y": 8.5,
		"flat_radius": 10.0,
		"blend_radius": 26.0,
	},
	"hunter_cabin": {
		"name": "Avcı Kulübesi",
		"pos": Vector2(-76.0, -60.0),
		"target_y": 3.4,
		"flat_radius": 11.0,
		"blend_radius": 24.0,
	},
	"lake_shore": {
		"name": "Göl Kenarı",
		"pos": Vector2(-64.0, 56.0),
		"target_y": -1.6,
		"flat_radius": 18.0,
		"blend_radius": 38.0,
	},
	"bunker": {
		"name": "Eski Sığınak & Jeneratör",
		"pos": Vector2(80.0, 52.0),
		"target_y": 4.2,
		"flat_radius": 12.0,
		"blend_radius": 26.0,
	},
}


static func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / maxf(0.0001, edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func get_height(x: float, z: float) -> float:
	# Multi-octave rolling forest hills
	var h := 2.6
	h += sin(x * 0.022 + 0.4) * cos(z * 0.020 - 0.3) * 3.8
	h += sin(x * 0.055 - z * 0.048) * 1.4
	h += cos(x * 0.11 + z * 0.09) * 0.45

	# Gentle perimeter mountain ridge near map border
	var edge_dist := maxf(absf(x), absf(z))
	if edge_dist > 140.0:
		var ridge := _smoothstep(140.0, 180.0, edge_dist)
		h += ridge * 16.0

	# Blend smoothly toward each POI's target elevation so structures sit flush
	var p := Vector2(x, z)
	for key in POIS:
		var poi: Dictionary = POIS[key]
		var d := p.distance_to(poi["pos"])
		var r_flat: float = poi["flat_radius"]
		var r_blend: float = poi["blend_radius"]
		if d < r_blend:
			var w := 1.0 - _smoothstep(r_flat, r_blend, d)
			h = lerpf(h, poi["target_y"], w)

	return h


static func is_in_poi_clearing(x: float, z: float, extra_margin: float = 2.0) -> bool:
	var p := Vector2(x, z)
	for key in POIS:
		var poi: Dictionary = POIS[key]
		if p.distance_to(poi["pos"]) < (float(poi["flat_radius"]) + extra_margin):
			return true
	return false
