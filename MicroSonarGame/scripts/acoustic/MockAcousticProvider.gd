## MockAcousticProvider.gd
## Supplies pre-defined AcousticData instances for development and testing.
## Loads profiles from data/acoustic_profiles.json.
## Usage:
##   var data: AcousticData = MockAcousticProvider.get_profile("standard_room")
##
## Available profile keys: "tight_corridor", "standard_room", "large_hall",
##                         "vast_cavern", "failed_scan", "low_confidence"
class_name MockAcousticProvider
extends RefCounted

const PROFILES_PATH: String = "res://data/acoustic_profiles.json"

static var _cache: Dictionary = {}

## Load all profiles from JSON on first call (lazy singleton cache).
static func _ensure_loaded() -> void:
	if not _cache.is_empty():
		return
	var file := FileAccess.open(PROFILES_PATH, FileAccess.READ)
	if file == null:
		push_error("MockAcousticProvider: cannot open %s" % PROFILES_PATH)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("MockAcousticProvider: JSON root must be an object")
		return
	var profiles: Dictionary = parsed.get("profiles", {})
	for key in profiles:
		var data := AcousticData.new()
		if data.from_dict(profiles[key]):
			_cache[key] = data
		else:
			push_warning("MockAcousticProvider: failed to parse profile '%s'" % key)

## Return a named profile. Returns a default failed-scan profile if key not found.
static func get_profile(profile_key: String) -> AcousticData:
	_ensure_loaded()
	if _cache.has(profile_key):
		return _cache[profile_key]
	push_warning("MockAcousticProvider: unknown profile '%s', returning failed scan" % profile_key)
	return _make_fallback()

## List all available profile keys.
static func available_profiles() -> Array[String]:
	_ensure_loaded()
	var keys: Array[String] = []
	for k in _cache.keys():
		keys.append(str(k))
	return keys

## Minimal safe fallback when profiles.json is unavailable.
static func _make_fallback() -> AcousticData:
	var d := AcousticData.new()
	d.outcome = "failure"
	d.failure_reason = "UNKNOWN_ERROR"
	d.failure_message = "MockAcousticProvider could not load acoustic_profiles.json"
	return d
