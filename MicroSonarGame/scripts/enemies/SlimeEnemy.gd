## SlimeEnemy.gd
## Dungeon slime enemy with radar aggro, timed chase, and return-to-home AI.
## Uses Slime1, Slime2, or Slime3 spritesheets (4 rows: down, up, left, right).
class_name SlimeEnemy
extends CharacterBody2D

enum AIState {
	IDLE,
	CHASE,
	RETURN,
}

const FRAME_SIZE: Vector2i = Vector2i(64, 64)
## Slime sheets order rows as: down (0), up (1), left (2), right (3).
const DIR_ROW_NAMES: Array[String] = ["down", "up", "left", "right"]

const SLIME_SHEETS: Dictionary = {
	"slime1": {
		"idle": "res://assets/characters/enemies/Slime1/With_shadow/Slime1_Idle_with_shadow.png",
		"walk": "res://assets/characters/enemies/Slime1/With_shadow/Slime1_Walk_with_shadow.png",
		"run":  "res://assets/characters/enemies/Slime1/With_shadow/Slime1_Run_with_shadow.png",
	},
	"slime2": {
		"idle": "res://assets/characters/enemies/Slime2/With_shadow/Slime2_Idle_with_shadow.png",
		"walk": "res://assets/characters/enemies/Slime2/With_shadow/Slime2_Walk_with_shadow.png",
		"run":  "res://assets/characters/enemies/Slime2/With_shadow/Slime2_Run_with_shadow.png",
	},
	"slime3": {
		"idle": "res://assets/characters/enemies/Slime3/With_shadow/Slime3_Idle_with_shadow.png",
		"walk": "res://assets/characters/enemies/Slime3/With_shadow/Slime3_Walk_with_shadow.png",
		"run":  "res://assets/characters/enemies/Slime3/With_shadow/Slime3_Run_with_shadow.png",
	},
}

@export var enemy_variant: String = "slime1"
@export var radar_radius: float = 78.0
@export var leash_radius: float = 136.0
@export var chase_duration: float = 3.5
@export var reaggro_cooldown: float = 2.5
@export var chase_speed: float = 54.0
@export var return_speed: float = 48.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var alert_label: Label = get_node_or_null("AlertLabel")

var state: AIState = AIState.IDLE
var _home_position: Vector2 = Vector2.ZERO
var _facing: String = "down"
var _chase_timer: float = 0.0
var _cooldown_timer: float = 0.0
var _return_timer: float = 0.0
var _target_player: Node2D = null

func _ready() -> void:
	add_to_group("enemies")
	if _home_position == Vector2.ZERO:
		_home_position = global_position
	if alert_label != null:
		var rpg_font: Font = RPGTheme.get_font()
		if rpg_font != null:
			alert_label.add_theme_font_override("font", rpg_font)
		var unshaded := CanvasItemMaterial.new()
		unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		alert_label.material = unshaded
	_setup_animations()
	_update_alert_visual()

func setup(variant: String, home_pos: Vector2) -> void:
	enemy_variant = variant if SLIME_SHEETS.has(variant) else "slime1"
	_home_position = home_pos
	global_position = home_pos
	state = AIState.IDLE
	_chase_timer = 0.0
	_cooldown_timer = 0.0
	_return_timer = 0.0
	if is_node_ready():
		_setup_animations()
		_update_alert_visual()

func _physics_process(delta: float) -> void:
	if _cooldown_timer > 0.0:
		_cooldown_timer = maxf(0.0, _cooldown_timer - delta)

	var player := _get_player()
	match state:
		AIState.IDLE:
			velocity = Vector2.ZERO
			_play_anim("idle")
			if player != null and _cooldown_timer <= 0.0:
				var dist := global_position.distance_to(player.global_position)
				if dist <= radar_radius:
					_enter_chase(player)

		AIState.CHASE:
			_chase_timer -= delta
			if player == null or _chase_timer <= 0.0:
				_enter_return()
			else:
				var to_player := player.global_position - global_position
				var dist := to_player.length()
				var from_home := global_position.distance_to(_home_position)
				if from_home > leash_radius:
					_enter_return()
				elif dist <= 13.0:
					# Non-lethal bump while player combat is deferred; slime backs off to home.
					_enter_return()
				else:
					var dir := to_player / dist
					velocity = dir * chase_speed
					move_and_slide()
					_update_facing(dir)
					_play_anim("run")

		AIState.RETURN:
			_return_timer += delta
			var to_home := _home_position - global_position
			var dist_home := to_home.length()
			if dist_home <= 4.0 or _return_timer >= 6.0:
				global_position = _home_position
				velocity = Vector2.ZERO
				state = AIState.IDLE
				_play_anim("idle")
				_update_alert_visual()
			else:
				var dir := to_home / dist_home
				velocity = dir * return_speed
				move_and_slide()
				_update_facing(dir)
				_play_anim("walk")

func _enter_chase(player: Node2D) -> void:
	_target_player = player
	state = AIState.CHASE
	_chase_timer = chase_duration
	_update_alert_visual()

func _enter_return() -> void:
	state = AIState.RETURN
	_cooldown_timer = reaggro_cooldown
	_return_timer = 0.0
	_update_alert_visual()

func _get_player() -> Node2D:
	if is_instance_valid(_target_player):
		return _target_player
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return null
	_target_player = players[0] as Node2D
	return _target_player

func _update_facing(dir: Vector2) -> void:
	if absf(dir.x) > absf(dir.y):
		_facing = "right" if dir.x > 0.0 else "left"
	else:
		_facing = "down" if dir.y > 0.0 else "up"

func _play_anim(kind: String) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return
	var anim_name := "%s_%s" % [kind, _facing]
	if sprite.animation != anim_name and sprite.sprite_frames.has_animation(anim_name):
		sprite.play(anim_name)

func _update_alert_visual() -> void:
	if alert_label == null:
		return
	alert_label.visible = (state == AIState.CHASE)

func _setup_animations() -> void:
	if sprite == null:
		return
	var paths: Dictionary = SLIME_SHEETS.get(enemy_variant, SLIME_SHEETS["slime1"])
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")

	var idle_tex := load(str(paths["idle"])) as Texture2D
	var walk_tex := load(str(paths["walk"])) as Texture2D
	var run_tex := load(str(paths["run"])) as Texture2D
	if idle_tex != null:
		_add_sheet_rows(frames, "idle", idle_tex, 6, 7.0)
	if walk_tex != null:
		_add_sheet_rows(frames, "walk", walk_tex, 8, 9.0)
	if run_tex != null:
		_add_sheet_rows(frames, "run", run_tex, 8, 11.0)

	sprite.sprite_frames = frames
	if frames.has_animation("idle_" + _facing):
		sprite.play("idle_" + _facing)

func _add_sheet_rows(frames: SpriteFrames, prefix: String, tex: Texture2D, cols: int, fps: float) -> void:
	for row in range(DIR_ROW_NAMES.size()):
		var anim_name := "%s_%s" % [prefix, DIR_ROW_NAMES[row]]
		frames.add_animation(anim_name)
		frames.set_animation_speed(anim_name, fps)
		frames.set_animation_loop(anim_name, true)
		for col in range(cols):
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(col * FRAME_SIZE.x, row * FRAME_SIZE.y, FRAME_SIZE.x, FRAME_SIZE.y)
			frames.add_frame(anim_name, atlas)
