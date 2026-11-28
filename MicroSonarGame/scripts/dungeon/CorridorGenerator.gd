## CorridorGenerator.gd
## Connects a list of rooms with L-shaped corridors using Prim's Minimum Spanning Tree,
## plus optional extra loop corridors driven by DungeonProfile.extra_loop_chance.
class_name CorridorGenerator
extends RefCounted

var rng: RandomNumberGenerator = null

## Connect rooms with L-shaped corridors.
## extra_loop_chance in [0.0, 1.0] adds extra loop connections between nearby rooms.
func connect_rooms(rooms: Array[Rect2i], corridor_width: int, extra_loop_chance: float = 0.0) -> Array[Rect2i]:
	assert(rng != null, "CorridorGenerator.rng must be set before calling connect_rooms()")

	var corridors: Array[Rect2i] = []
	if rooms.size() < 2:
		return corridors

	var half_w: int = max(1, corridor_width / 2)
	var edges: Dictionary = {}   ## "u:v" (u < v) -> true

	# 1. Prim's MST over room centres
	var connected: Array[int] = [0]
	var remaining: Array[int] = []
	for i in range(1, rooms.size()):
		remaining.append(i)

	while not remaining.is_empty():
		var best_u: int = -1
		var best_v_idx: int = -1
		var best_dist_sq: int = 2147483647

		for u in connected:
			var uc: Vector2i = rooms[u].get_center()
			for v_idx in range(remaining.size()):
				var vc: Vector2i = rooms[remaining[v_idx]].get_center()
				var d_sq: int = (uc.x - vc.x) * (uc.x - vc.x) + (uc.y - vc.y) * (uc.y - vc.y)
				if d_sq < best_dist_sq:
					best_dist_sq = d_sq
					best_u = u
					best_v_idx = v_idx

		var v: int = remaining[best_v_idx]
		remaining.remove_at(best_v_idx)
		connected.append(v)

		var edge_key: String = "%d:%d" % [mini(best_u, v), maxi(best_u, v)]
		edges[edge_key] = true
		_append_l_corridor(corridors, rooms[best_u].get_center(), rooms[v].get_center(), half_w)

	# 2. Optional extra loop corridors for interconnected profiles
	if extra_loop_chance > 0.0 and rooms.size() >= 3:
		for i in range(rooms.size()):
			if rng.randf() >= extra_loop_chance:
				continue
			# Find nearest room not already directly connected to i
			var ic: Vector2i = rooms[i].get_center()
			var best_j: int = -1
			var best_d: int = 2147483647
			for j in range(rooms.size()):
				if i == j:
					continue
				var key: String = "%d:%d" % [mini(i, j), maxi(i, j)]
				if edges.has(key):
					continue
				var jc: Vector2i = rooms[j].get_center()
				var d_sq: int = (ic.x - jc.x) * (ic.x - jc.x) + (ic.y - jc.y) * (ic.y - jc.y)
				if d_sq < best_d:
					best_d = d_sq
					best_j = j
			if best_j != -1:
				var key: String = "%d:%d" % [mini(i, best_j), maxi(i, best_j)]
				edges[key] = true
				_append_l_corridor(corridors, ic, rooms[best_j].get_center(), half_w)

	return corridors

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _append_l_corridor(corridors: Array[Rect2i], a_center: Vector2i, b_center: Vector2i, half_w: int) -> void:
	if rng.randi() % 2 == 0:
		corridors.append(_h_segment(a_center.x, b_center.x, a_center.y, half_w))
		corridors.append(_v_segment(a_center.y, b_center.y, b_center.x, half_w))
	else:
		corridors.append(_v_segment(a_center.y, b_center.y, a_center.x, half_w))
		corridors.append(_h_segment(a_center.x, b_center.x, b_center.y, half_w))

func _h_segment(x1: int, x2: int, y: int, half_w: int) -> Rect2i:
	var left: int  = min(x1, x2)
	var right: int = max(x1, x2) + 1
	return Rect2i(left, y - half_w, right - left, half_w * 2 + 1)

func _v_segment(y1: int, y2: int, x: int, half_w: int) -> Rect2i:
	var top: int    = min(y1, y2)
	var bottom: int = max(y1, y2) + 1
	return Rect2i(x - half_w, top, half_w * 2 + 1, bottom - top)
