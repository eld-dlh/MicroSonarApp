## AcousticInterpreter.gd
## Evaluates raw AcousticData quality and confidence, then maps reliable
## measurements into provisional gameplay categories:
##   - REFLECTIVE
##   - DAMPENED
##   - OPEN_WEAK   (Open / Weak-response — does NOT claim a large physical room)
##   - UNCERTAIN   (Low-confidence / unreliable — falls back to neutral defaults)
##
## These are fictional game-generation rules, not scientifically validated
## room-material or room-size classifications.
class_name AcousticInterpreter
extends RefCounted

const CATEGORY_REFLECTIVE: String = "REFLECTIVE"
const CATEGORY_DAMPENED:   String = "DAMPENED"
const CATEGORY_OPEN_WEAK:  String = "OPEN_WEAK"
const CATEGORY_UNCERTAIN:  String = "UNCERTAIN"

const PROVISIONAL_DISCLAIMER: String = "Provisional gameplay profile (not a scientific room measurement)."

const CATEGORY_LABELS: Dictionary = {
	CATEGORY_REFLECTIVE: "Reflective",
	CATEGORY_DAMPENED:   "Dampened",
	CATEGORY_OPEN_WEAK:  "Open / Weak-response",
	CATEGORY_UNCERTAIN:  "Uncertain / Low-confidence",
}

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Evaluate measurement quality and map raw AcousticData to an interpreted
## gameplay profile, keeping raw DSP values separate from game parameters.
static func interpret(data: AcousticData) -> Dictionary:
	if data == null or data.is_failed() or not data.is_valid():
		var reason: String = "No scan data"
		if data != null and data.is_failed():
			reason = "Scan failed (%s)" % data.failure_reason
		elif data != null and not data.is_reliable:
			reason = "Unreliable RT60 (%s)" % data.rt60_status
		return {
			"category":         CATEGORY_UNCERTAIN,
			"category_label":   CATEGORY_LABELS[CATEGORY_UNCERTAIN],
			"confidence_score": 0.0,
			"confidence_tier":  "low",
			"quality_notes":    reason,
			"disclaimer":       PROVISIONAL_DISCLAIMER,
		}

	var score: float = _compute_confidence_score(data)
	var notes: Array[String] = []
	if data.clipping_percent > 1.0:
		notes.append("clipping %.1f%%" % data.clipping_percent)
	if data.peak_is_at_start:
		notes.append("peak near start")
	if data.rt60_clipped:
		notes.append("RT60 tail truncated")
	if not data.warnings.is_empty():
		notes.append("%d warning(s)" % data.warnings.size())

	var category: String = CATEGORY_UNCERTAIN
	if score < 0.40:
		category = CATEGORY_UNCERTAIN
		notes.append("low confidence")
	elif data.mic_peak_amplitude < 0.08 or data.correlation_peak_amplitude < 35.0:
		# Weak response does NOT imply a large physical room; map to Open / Weak-response.
		category = CATEGORY_OPEN_WEAK
		notes.append("weak acoustic response")
	elif data.rt60_seconds >= 0.70:
		category = CATEGORY_REFLECTIVE
	else:
		category = CATEGORY_DAMPENED

	var tier: String = "high" if score >= 0.75 else ("medium" if score >= 0.40 else "low")
	return {
		"category":         category,
		"category_label":   CATEGORY_LABELS[category],
		"confidence_score": score,
		"confidence_tier":  tier,
		"quality_notes":    ", ".join(notes) if not notes.is_empty() else "clean signal",
		"disclaimer":       PROVISIONAL_DISCLAIMER,
	}

## Derive dungeon generation parameters from AcousticData via interpret().
## High-confidence scans exert full profile influence; lower confidence blends
## parameters smoothly toward neutral defaults.
static func to_dungeon_params(data: AcousticData) -> Dictionary:
	var interp: Dictionary = interpret(data)
	var category: String = interp["category"]
	var confidence: float = interp["confidence_score"]
	var neutral: Dictionary = _default_dungeon_params()

	# Experimental ML room dimension & surface material integration.
	# Even when RT60 decay is unreliable (CATEGORY_UNCERTAIN) on short mobile scans,
	# a non-failed scan with plausible ONNX dimensions or confident material still shapes the dungeon.
	var can_use_ml: bool = data != null and not data.is_failed() and data.mic_peak_amplitude >= 0.005
	var use_ml_dims: bool = can_use_ml and data.dims_plausible
	var use_ml_material: bool = can_use_ml and data.material_confidence >= 0.35
	var ml_size_factor: float = 1.0
	var ml_aspect_ratio: float = 1.0
	var ml_room_offset: int = 0
	if use_ml_dims:
		var area_m2: float = data.width_m * data.length_m
		ml_size_factor = clampf((data.width_m + data.length_m) / 10.0, 0.75, 1.50)
		ml_aspect_ratio = clampf(data.width_m / maxf(data.length_m, 0.5), 0.60, 1.65)
		if area_m2 >= 45.0:
			ml_room_offset = 2
		elif area_m2 >= 24.0:
			ml_room_offset = 1
		elif area_m2 <= 9.0:
			ml_room_offset = -1

	if category == CATEGORY_UNCERTAIN:
		neutral["interpreted_category"] = CATEGORY_UNCERTAIN
		neutral["interpreted_label"]    = interp["category_label"]
		neutral["confidence_score"]     = confidence
		neutral["confidence_tier"]      = interp["confidence_tier"]
		neutral["quality_notes"]        = interp["quality_notes"]
		if use_ml_dims:
			neutral["use_ml_dims"]      = true
			neutral["ml_width_m"]       = data.width_m
			neutral["ml_length_m"]      = data.length_m
			neutral["ml_height_m"]      = data.height_m
			neutral["ml_aspect_ratio"]  = lerpf(1.0, ml_aspect_ratio, 0.75)
			neutral["room_size_bias"]   = lerpf(1.0, ml_size_factor, 0.45)
			neutral["room_count"]       = clampi(int(neutral["room_count"]) + ml_room_offset, 4, 15)
		if use_ml_material:
			neutral["use_ml_material"]     = true
			neutral["surface_material"]    = data.dominant_material
			neutral["material_confidence"] = data.material_confidence
		return neutral

	var target: Dictionary = _target_params_for_category(category)
	# Weight influence by confidence in [0.35 .. 1.0] so low-medium scans soften extremes
	var weight: float = clampf((confidence - 0.35) / 0.65, 0.25, 1.0)

	var base_bias: float = lerpf(neutral["room_size_bias"], target["room_size_bias"], weight)
	var final_bias: float = lerpf(base_bias, base_bias * ml_size_factor, 0.45 * weight) if use_ml_dims else base_bias
	var base_rooms: int = roundi(lerpf(float(neutral["room_count"]), float(target["room_count"]), weight))
	var final_rooms: int = clampi(base_rooms + roundi(float(ml_room_offset) * weight), 4, 16) if use_ml_dims else base_rooms

	return {
		"interpreted_category":    category,
		"interpreted_label":       interp["category_label"],
		"confidence_score":        confidence,
		"confidence_tier":         interp["confidence_tier"],
		"quality_notes":           interp["quality_notes"],
		"room_count":              final_rooms,
		"map_scale":               lerpf(neutral["map_scale"], target["map_scale"], weight),
		"corridor_width":          roundi(lerpf(float(neutral["corridor_width"]), float(target["corridor_width"]), weight)),
		"room_size_bias":          final_bias,
		"ml_aspect_ratio":         lerpf(1.0, ml_aspect_ratio, weight) if use_ml_dims else 1.0,
		"room_shape_variation":    lerpf(neutral["room_shape_variation"], target["room_shape_variation"], weight),
		"extra_loop_chance":       lerpf(neutral["extra_loop_chance"], target["extra_loop_chance"], weight),
		"obstacle_density":        lerpf(neutral["obstacle_density"], target["obstacle_density"], weight),
		"obstacle_style":          target["obstacle_style"] if weight >= 0.45 else "neutral",
		"visual_theme":            target["visual_theme"] if weight >= 0.45 else "uncertain",
		"reverb_level":            data.suggested_audio_reverb_level * weight,
		"surface_material":        data.dominant_material if use_ml_material else "Drywall",
		"material_confidence":     data.material_confidence if use_ml_material else 0.0,
		"use_ml_material":         use_ml_material,
		"use_ml_dims":             use_ml_dims,
		"ml_width_m":              data.width_m,
		"ml_length_m":             data.length_m,
		"ml_height_m":             data.height_m,
		"resource_spawn_weights":  target["resource_spawn_weights"],
		"environment_label":       "%s (%s conf.)" % [interp["category_label"], interp["confidence_tier"].capitalize()],
		"environment_tier":        category,
	}

## Return a concise summary for UI display.
static func environment_description(data: AcousticData) -> String:
	var interp: Dictionary = interpret(data)
	return "Profile: %s | Confidence: %.0f%% (%s)\n%s\n%s" % [
		interp["category_label"],
		interp["confidence_score"] * 100.0,
		interp["confidence_tier"],
		interp["quality_notes"],
		interp["disclaimer"],
	]

# ---------------------------------------------------------------------------
# Private helpers
# ---------------------------------------------------------------------------

static func _compute_confidence_score(data: AcousticData) -> float:
	var score: float = 1.0
	if data.clipping_percent > 1.0:
		score -= clampf(data.clipping_percent * 0.08, 0.10, 0.45)
	if data.peak_is_at_start:
		score -= 0.35
	if data.rt60_clipped:
		score -= 0.20
	if data.mic_peak_amplitude < 0.02:
		score -= 0.25
	elif data.mic_peak_amplitude < 0.05:
		score -= 0.10
	score -= minf(float(data.warnings.size()) * 0.10, 0.30)
	return clampf(score, 0.0, 1.0)

static func _target_params_for_category(category: String) -> Dictionary:
	match category:
		CATEGORY_REFLECTIVE:
			return {
				"room_count":             11,
				"map_scale":              1.25,
				"corridor_width":         2,
				"room_size_bias":         1.15,
				"room_shape_variation":   0.65,  # alcoves & geometric cutouts
				"extra_loop_chance":      0.40,  # echoing interconnected loops
				"obstacle_density":       0.26,
				"obstacle_style":         "geometric",
				"visual_theme":           "reflective",
				"resource_spawn_weights": {"crystal": 0.6, "stone": 0.4},
			}
		CATEGORY_DAMPENED:
			return {
				"room_count":             6,
				"map_scale":              0.90,
				"corridor_width":         2,
				"room_size_bias":         0.80,
				"room_shape_variation":   0.20,
				"extra_loop_chance":      0.05,  # tight, linear branching
				"obstacle_density":       0.34,
				"obstacle_style":         "organic",
				"visual_theme":           "dampened",
				"resource_spawn_weights": {"wood": 0.5, "fiber": 0.5},
			}
		CATEGORY_OPEN_WEAK:
			return {
				"room_count":             8,
				"map_scale":              1.15,
				"corridor_width":         4,     # wide, open corridors (gameplay rule, not physical size claim)
				"room_size_bias":         1.25,
				"room_shape_variation":   0.15,
				"extra_loop_chance":      0.55,  # high connectivity
				"obstacle_density":       0.08,  # sparse obstacles
				"obstacle_style":         "sparse",
				"visual_theme":           "open_weak",
				"resource_spawn_weights": {"crystal": 0.3, "ore": 0.7},
			}
		_:
			return _default_dungeon_params()

static func _default_dungeon_params() -> Dictionary:
	return {
		"interpreted_category":    CATEGORY_UNCERTAIN,
		"interpreted_label":       CATEGORY_LABELS[CATEGORY_UNCERTAIN],
		"confidence_score":        0.0,
		"confidence_tier":         "low",
		"quality_notes":           "neutral fallback",
		"room_count":              7,
		"map_scale":               1.0,
		"corridor_width":          3,
		"room_size_bias":          1.0,
		"ml_aspect_ratio":         1.0,
		"room_shape_variation":    0.10,
		"extra_loop_chance":       0.15,
		"obstacle_density":        0.18,
		"obstacle_style":          "neutral",
		"visual_theme":            "uncertain",
		"reverb_level":            0.0,
		"surface_material":        "Drywall",
		"material_confidence":     0.0,
		"use_ml_material":         false,
		"use_ml_dims":             false,
		"ml_width_m":              0.0,
		"ml_length_m":             0.0,
		"ml_height_m":             0.0,
		"resource_spawn_weights":  {},
		"environment_label":       "Uncertain / Low-confidence",
		"environment_tier":        CATEGORY_UNCERTAIN,
	}
