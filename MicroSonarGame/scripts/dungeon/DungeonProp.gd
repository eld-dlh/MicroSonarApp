## DungeonProp.gd
## Y-sorted world prop (crate, barrel, sack, crystal) with ground-level pivot,
## subtle elliptical contact shadow, and base-only collision for solid obstacles.
class_name DungeonProp
extends Node2D

const OBJECTS_TEX_PATH := "res://assets/tiles/Objects.png"
const PROP_ATLAS_COL := {
	"crate": 1,
	"barrel": 2,
	"sack": 3,
	"crystal": 4,
}
const SOLID_TAGS := {"crate": true, "barrel": true}

static var _objects_tex: Texture2D = null

var prop_tag: String = "crate"
var is_solid: bool = true

func setup(tag: String, world_ground_pos: Vector2) -> void:
	prop_tag = tag
	is_solid = SOLID_TAGS.has(tag)
	position = world_ground_pos
	name = "Prop_%s" % tag

	if _objects_tex == null:
		_objects_tex = load(OBJECTS_TEX_PATH) as Texture2D

	if _objects_tex != null and PROP_ATLAS_COL.has(tag):
		var col: int = int(PROP_ATLAS_COL[tag])
		var atlas := AtlasTexture.new()
		atlas.atlas = _objects_tex
		atlas.region = Rect2(col * 16, 0, 16, 16)

		var spr := Sprite2D.new()
		spr.name = "Sprite2D"
		spr.texture = atlas
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		# Lock static prop base flush onto its tight contact shadow.
		spr.position = Vector2(0, -6.0)
		add_child(spr)

	if is_solid:
		var body := StaticBody2D.new()
		body.name = "BaseBody"
		body.collision_layer = 1
		body.collision_mask = 0
		var shape_node := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		# Base-only collision footprint so the player can walk naturally behind the top
		# half of the prop (Y-sorted behind) and stand cleanly in front of its base.
		rect.size = Vector2(12, 6)
		shape_node.shape = rect
		shape_node.position = Vector2(0, -2)
		body.add_child(shape_node)
		add_child(body)

	queue_redraw()

func _draw() -> void:
	# Tight, flat contact shadow tucked directly under the prop's bottom 2-3px.
	var rx: float = 6.2 if is_solid else 5.2
	var ry: float = 1.8 if is_solid else 1.5
	var pts := PackedVector2Array()
	var segs: int = 16
	for i in range(segs):
		var a: float = TAU * float(i) / float(segs)
		pts.append(Vector2(cos(a) * rx, sin(a) * ry - 2.0))
	draw_colored_polygon(pts, Color(0.01, 0.01, 0.03, 0.40))
