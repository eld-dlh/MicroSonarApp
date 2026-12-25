## DungeonProfile.gd
## Translates an interpreted acoustic profile into concrete procedural
## generation parameters consumed by DungeonGenerator and DungeonRenderer.
## Pure data — no Node API and no raw acoustic DSP logic.
class_name DungeonProfile
extends Resource

# ---------------------------------------------------------------------------
# Interpreted acoustic metadata (for debug display only)
# ---------------------------------------------------------------------------
@export var interpreted_category: String = "UNCERTAIN"
@export var interpreted_label: String = "Uncertain / Low-confidence"
@export var confidence_score: float = 0.0
@export var confidence_tier: String = "low"
@export var quality_notes: String = ""

# ---------------------------------------------------------------------------
# Procedural generation parameters
# ---------------------------------------------------------------------------
@export var room_count: int = 7
@export var map_scale: float = 1.0
@export var corridor_width: int = 3               ## in tile units
@export var room_size_min: Vector2i = Vector2i(4, 4)
@export var room_size_max: Vector2i = Vector2i(10, 10)
@export var room_shape_variation: float = 0.10    ## 0.0 = pure rectangles, 1.0 = frequent alcoves
@export var extra_loop_chance: float = 0.15       ## probability of extra loop corridors beyond MST
@export var obstacle_density: float = 0.18
@export var obstacle_style: String = "neutral"    ## "geometric" | "organic" | "sparse" | "neutral"
@export var visual_theme: String = "uncertain"    ## "reflective" | "dampened" | "open_weak" | "uncertain"
@export_range(0.0, 1.0, 0.01) var reverb_level: float = 0.0:
	set(value):
		var safe_level := clampf(value, 0.0, 1.0)
		if is_equal_approx(reverb_level, safe_level):
			return
		reverb_level = safe_level
		emit_changed()
@export var surface_material: String = "Drywall"
@export var material_confidence: float = 0.0
@export var use_ml_material: bool = false
@export var environment_tier: String = "UNCERTAIN"
@export var environment_label: String = "Uncertain / Low-confidence"
@export var use_ml_dims: bool = false
@export var ml_aspect_ratio: float = 1.0
@export var ml_width_m: float = 0.0
@export var ml_length_m: float = 0.0
@export var ml_height_m: float = 0.0
@export var resource_spawn_weights: Dictionary = {}  ## reserved for future ResourceSpawner phase
@export var random_seed: int = 0                  ## 0 = random seed

# ---------------------------------------------------------------------------
# Factory
# ---------------------------------------------------------------------------

## Build a DungeonProfile from AcousticData via AcousticInterpreter.
static func from_acoustic_data(data: AcousticData, seed: int = 0) -> DungeonProfile:
	var params: Dictionary = AcousticInterpreter.to_dungeon_params(data)
	var profile := DungeonProfile.new()
	profile._apply_params(params)
	profile.random_seed = seed if seed != 0 else randi()
	return profile

## Build a safe neutral default profile (no acoustic data needed).
static func default_profile(seed: int = 0) -> DungeonProfile:
	var profile := DungeonProfile.new()
	profile.random_seed = seed if seed != 0 else randi()
	return profile

# ---------------------------------------------------------------------------
# Private
# ---------------------------------------------------------------------------
func _apply_params(params: Dictionary) -> void:
	interpreted_category   = params.get("interpreted_category", "UNCERTAIN")
	interpreted_label      = params.get("interpreted_label", "Uncertain / Low-confidence")
	confidence_score       = params.get("confidence_score", 0.0)
	confidence_tier        = params.get("confidence_tier", "low")
	quality_notes          = params.get("quality_notes", "")

	room_count             = params.get("room_count", 7)
	map_scale              = params.get("map_scale", 1.0)
	corridor_width         = params.get("corridor_width", 3)
	room_shape_variation   = params.get("room_shape_variation", 0.10)
	extra_loop_chance      = params.get("extra_loop_chance", 0.15)
	obstacle_density       = params.get("obstacle_density", 0.18)
	obstacle_style         = params.get("obstacle_style", "neutral")
	visual_theme           = params.get("visual_theme", "uncertain")
	reverb_level           = params.get("reverb_level", 0.0)
	surface_material       = params.get("surface_material", "Drywall")
	material_confidence    = params.get("material_confidence", 0.0)
	use_ml_material        = params.get("use_ml_material", false)
	environment_tier       = params.get("environment_tier", "UNCERTAIN")
	environment_label      = params.get("environment_label", "Uncertain / Low-confidence")
	use_ml_dims            = params.get("use_ml_dims", false)
	ml_aspect_ratio        = params.get("ml_aspect_ratio", 1.0)
	ml_width_m             = params.get("ml_width_m", 0.0)
	ml_length_m            = params.get("ml_length_m", 0.0)
	ml_height_m            = params.get("ml_height_m", 0.0)
	resource_spawn_weights = params.get("resource_spawn_weights", {}).duplicate()

	var bias: float = params.get("room_size_bias", 1.0)
	var base_min: int = roundi(4.0 * bias)
	var base_max: int = roundi(10.0 * bias)
	room_size_min = Vector2i(clampi(base_min, 3, 8),  clampi(base_min, 3, 8))
	room_size_max = Vector2i(clampi(base_max, 5, 16), clampi(base_max, 5, 16))

## Human-readable dump for debug UI & logging.
func describe() -> String:
	return (
		"DungeonProfile[\n"
		+ "  profile=%s (%.0f%% %s)\n" % [interpreted_label, confidence_score * 100.0, confidence_tier]
		+ "  rooms=%d  size=[%s..%s]  shape_var=%.2f\n" % [room_count, room_size_min, room_size_max, room_shape_variation]
		+ "  corridor_w=%d  loops=%.0f%%  obstacles=%.0f%% (%s)\n" % [corridor_width, extra_loop_chance * 100.0, obstacle_density * 100.0, obstacle_style]
		+ "  ML: mat=%s (%.0f%%, used=%s) dims=%.1fx%.1fm (used=%s)\n" % [surface_material, material_confidence * 100.0, use_ml_material, ml_width_m, ml_length_m, use_ml_dims]
		+ "  theme=%s  seed=%d\n" % [visual_theme, random_seed]
		+ "]"
	)
