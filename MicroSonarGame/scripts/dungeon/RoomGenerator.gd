## RoomGenerator.gd
## Generates a list of non-overlapping rectangular rooms using BSP-lite:
## random placement with overlap rejection, within a bounded map area.
class_name RoomGenerator
extends RefCounted

var rng: RandomNumberGenerator = null

## Map bounds in tile units
const MAP_WIDTH: int = 80
const MAP_HEIGHT: int = 60
const MAX_ATTEMPTS_PER_ROOM: int = 50
const ROOM_PADDING: int = 2   ## minimum gap between rooms so wall borders stay distinct

func generate_rooms(profile: DungeonProfile) -> Array[Rect2i]:
	assert(rng != null, "RoomGenerator.rng must be set before calling generate_rooms()")

	var rooms: Array[Rect2i] = []
	var target: int = profile.room_count
	var min_w: int = profile.room_size_min.x
	var min_h: int = profile.room_size_min.y
	var max_w: int = profile.room_size_max.x
	var max_h: int = profile.room_size_max.y

	for _i in range(target):
		var placed: bool = false
		var aspect: float = maxf(profile.ml_aspect_ratio, 0.25)
		var aspect_sqrt: float = sqrt(aspect)
		for _attempt in range(MAX_ATTEMPTS_PER_ROOM):
			var raw_w: int = rng.randi_range(min_w, max_w)
			var raw_h: int = rng.randi_range(min_h, max_h)
			var w: int = clampi(roundi(float(raw_w) * aspect_sqrt), 3, 18)
			var h: int = clampi(roundi(float(raw_h) / aspect_sqrt), 3, 18)
			var x: int = rng.randi_range(1, MAP_WIDTH - w - 1)
			var y: int = rng.randi_range(1, MAP_HEIGHT - h - 1)
			var candidate := Rect2i(x, y, w, h)
			if _no_overlap(candidate, rooms):
				rooms.append(candidate)
				placed = true
				break
		if not placed:
			push_warning("[RoomGenerator] Could not place room %d after %d attempts" % [_i, MAX_ATTEMPTS_PER_ROOM])

	return rooms

func _no_overlap(candidate: Rect2i, existing: Array[Rect2i]) -> bool:
	var padded := candidate.grow(ROOM_PADDING)
	for room in existing:
		if padded.intersects(room):
			return false
	return true
