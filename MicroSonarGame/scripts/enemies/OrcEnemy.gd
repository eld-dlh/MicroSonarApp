## OrcEnemy.gd
## Dungeon Orc enemy with radar aggro, chase, melee attack, hurt/knockback, return-to-home, and death AI.
## Uses Orc1, Orc2, or Orc3 64x64 spritesheets (row order: down, up, left, right).
class_name OrcEnemy
extends CharacterBody2D

signal health_changed(current_hp: int, max_hp: int)
signal enemy_died(enemy: OrcEnemy, world_pos: Vector2)

enum AIState {
	IDLE,
	CHASE,
	ATTACK,
	HURT,
	RETURN,
	DEAD,
}

enum AttackKind {
	SLASH,
	LUNGE,
	HEAVY,
}

const FRAME_SIZE: Vector2i = Vector2i(64, 64)
## Verified Orc sheet row order: down (0), up (1), left (2), right (3).
const DIR_ROW_NAMES: Array[String] = ["down", "up", "left", "right"]

const ORC_SHEETS: Dictionary = {
	"orc1": {
		"idle":       "res://assets/characters/enemies/Orc1/With_shadow/orc1_idle_with_shadow.png",
		"walk":       "res://assets/characters/enemies/Orc1/With_shadow/orc1_walk_with_shadow.png",
		"run":        "res://assets/characters/enemies/Orc1/With_shadow/orc1_run_with_shadow.png",
		"attack":     "res://assets/characters/enemies/Orc1/With_shadow/orc1_attack_with_shadow.png",
		"run_attack": "res://assets/characters/enemies/Orc1/With_shadow/orc1_run_attack_with_shadow.png",
		"hurt":       "res://assets/characters/enemies/Orc1/With_shadow/orc1_hurt_with_shadow.png",
		"death":      "res://assets/characters/enemies/Orc1/With_shadow/orc1_death_with_shadow.png",
	},
	"orc2": {
		"idle":       "res://assets/characters/enemies/Orc2/With_shadow/orc2_idle_with_shadow.png",
		"walk":       "res://assets/characters/enemies/Orc2/With_shadow/orc2_walk_with_shadow.png",
		"run":        "res://assets/characters/enemies/Orc2/With_shadow/orc2_run_with_shadow.png",
		"attack":     "res://assets/characters/enemies/Orc2/With_shadow/orc2_attack_with_shadow.png",
		"run_attack": "res://assets/characters/enemies/Orc2/With_shadow/orc2_run_attack_with_shadow.png",
		"hurt":       "res://assets/characters/enemies/Orc2/With_shadow/orc2_hurt_with_shadow.png",
		"death":      "res://assets/characters/enemies/Orc2/With_shadow/orc2_death_with_shadow.png",
	},
	"orc3": {
		"idle":       "res://assets/characters/enemies/Orc3/With_shadow/orc3_idle_with_shadow.png",
		"walk":       "res://assets/characters/enemies/Orc3/With_shadow/orc3_walk_with_shadow.png",
		"run":        "res://assets/characters/enemies/Orc3/With_shadow/orc3_run_with_shadow.png",
		"attack":     "res://assets/characters/enemies/Orc3/With_shadow/orc3_attack_with_shadow.png",
		"run_attack": "res://assets/characters/enemies/Orc3/With_shadow/orc3_run_attack_with_shadow.png",
		"hurt":       "res://assets/characters/enemies/Orc3/With_shadow/orc3_hurt_with_shadow.png",
		"death":      "res://assets/characters/enemies/Orc3/With_shadow/orc3_death_with_shadow.png",
	},
}

const ORC_STATS: Dictionary = {
	"orc1": {"name": "Orc Scout",  "max_health": 50, "attack_damage": 12, "chase_speed": 56.0, "radar_radius": 52.0, "disengage_radius": 82.0},
	"orc2": {"name": "Orc Raider", "max_health": 70, "attack_damage": 16, "chase_speed": 62.0, "radar_radius": 56.0, "disengage_radius": 86.0},
	"orc3": {"name": "Orc Brute",  "max_health": 95, "attack_damage": 22, "chase_speed": 50.0, "radar_radius": 60.0, "disengage_radius": 90.0},
}

@export var enemy_variant: String = "orc1"
@export var max_health: int = 50
@export var attack_damage: int = 12
@export var attack_range: float = 22.0
@export var attack_cooldown: float = 0.95
@export var radar_radius: float = 52.0
@export var disengage_radius: float = 84.0
@export var leash_radius: float = 96.0
@export var chase_duration: float = 5.0
@export var reaggro_cooldown: float = 1.6
@export var chase_speed: float = 56.0
@export var return_speed: float = 46.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var alert_label: Label = get_node_or_null("AlertLabel")

var state: AIState = AIState.IDLE
var health: int = 50
var _home_position: Vector2 = Vector2.ZERO
var _facing: String = "down"
var _chase_timer: float = 0.0
var _reaggro_cooldown_timer: float = 0.0
var _attack_cooldown_timer: float = 0.0
var _lunge_cooldown_timer: float = 0.0
var _attack_timer: float = 0.0
var _attack_hit_done: bool = false
var _current_attack: AttackKind = AttackKind.SLASH
var _attack_counter: int = 0
var _lunge_dir: Vector2 = Vector2.ZERO
var _hurt_timer: float = 0.0
var _flash_timer: float = 0.0
var _return_timer: float = 0.0
var _knockback_velocity: Vector2 = Vector2.ZERO
var _target_player: Node2D = null
var _hp_bar_bg: ColorRect = null
var _hp_bar_fill: ColorRect = null

func _ready() -> void:
	add_to_group("enemies")
	if _home_position == Vector2.ZERO:
		_home_position = global_position
	_apply_variant_stats()
	health = max_health
	if alert_label != null:
		var rpg_font: Font = RPGTheme.get_font()
		if rpg_font != null:
			alert_label.add_theme_font_override("font", rpg_font)
		var unshaded := CanvasItemMaterial.new()
		unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		alert_label.material = unshaded
	_setup_hp_bar()
	_setup_animations()
	_update_alert_visual()
	_update_hp_bar()

func setup(variant: String, home_pos: Vector2) -> void:
	enemy_variant = variant if ORC_SHEETS.has(variant) else "orc1"
	_apply_variant_stats()
	health = max_health
	_home_position = home_pos
	global_position = home_pos
	state = AIState.IDLE
	_chase_timer = 0.0
	_reaggro_cooldown_timer = 0.0
	_attack_cooldown_timer = 0.0
	_lunge_cooldown_timer = 0.0
	_attack_timer = 0.0
	_attack_hit_done = false
	_current_attack = AttackKind.SLASH
	_attack_counter = 0
	_lunge_dir = Vector2.ZERO
	_hurt_timer = 0.0
	_flash_timer = 0.0
	_return_timer = 0.0
	_knockback_velocity = Vector2.ZERO
	if is_node_ready():
		_setup_animations()
		_update_alert_visual()
		_update_hp_bar()

func _apply_variant_stats() -> void:
	var stats: Dictionary = ORC_STATS.get(enemy_variant, ORC_STATS["orc1"])
	max_health = int(stats["max_health"])
	attack_damage = int(stats["attack_damage"])
	chase_speed = float(stats["chase_speed"])
	radar_radius = float(stats["radar_radius"])
	disengage_radius = float(stats["disengage_radius"])

func is_dead() -> bool:
	return state == AIState.DEAD

func take_damage(amount: int, knockback_dir: Vector2 = Vector2.ZERO) -> bool:
	if state == AIState.DEAD or amount <= 0:
		return false
	health = maxi(0, health - amount)
	health_changed.emit(health, max_health)
	_flash_timer = 0.12
	if sprite != null:
		sprite.modulate = Color(1.0, 0.42, 0.36, 1.0)
	_spawn_damage_popup(amount)
	_update_hp_bar()

	if health <= 0:
		_die()
	else:
		state = AIState.HURT
		_hurt_timer = 0.28
		_attack_timer = 0.0
		_chase_timer = chase_duration
		_knockback_velocity = (knockback_dir.normalized() * 115.0) if knockback_dir != Vector2.ZERO else Vector2.ZERO
		if knockback_dir != Vector2.ZERO:
			_update_facing(-knockback_dir)
		_play_anim("hurt", true)
		_update_alert_visual()
	return true

func _die() -> void:
	state = AIState.DEAD
	velocity = Vector2.ZERO
	_knockback_velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 0
	remove_from_group("enemies")
	_update_alert_visual()
	_update_hp_bar()
	_play_anim("death", true)
	enemy_died.emit(self, global_position)

	if DisplayServer.get_name() != "headless":
		var tween := create_tween()
		tween.tween_interval(0.8)
		tween.tween_property(self, "modulate:a", 0.0, 0.4)
		tween.tween_callback(queue_free)

func _physics_process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
		if _flash_timer == 0.0 and sprite != null and state != AIState.DEAD:
			sprite.modulate = Color.WHITE

	if state == AIState.DEAD:
		return

	if _reaggro_cooldown_timer > 0.0:
		_reaggro_cooldown_timer = maxf(0.0, _reaggro_cooldown_timer - delta)
	if _attack_cooldown_timer > 0.0:
		_attack_cooldown_timer = maxf(0.0, _attack_cooldown_timer - delta)
	if _lunge_cooldown_timer > 0.0:
		_lunge_cooldown_timer = maxf(0.0, _lunge_cooldown_timer - delta)

	var player := _get_living_player()
	match state:
		AIState.IDLE:
			velocity = Vector2.ZERO
			_play_anim("idle")
			if player != null and _reaggro_cooldown_timer <= 0.0:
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
				if dist > disengage_radius or from_home > leash_radius:
					_enter_return()
				elif dist > attack_range and dist <= 44.0 and _attack_cooldown_timer <= 0.0 and _lunge_cooldown_timer <= 0.0:
					_enter_attack(to_player, AttackKind.LUNGE)
				elif dist <= attack_range and _attack_cooldown_timer <= 0.0:
					_attack_counter += 1
					var kind := AttackKind.HEAVY if (_attack_counter % 3 == 0) else AttackKind.SLASH
					_enter_attack(to_player, kind)
				else:
					var dir := to_player / maxf(dist, 0.001)
					velocity = dir * chase_speed
					move_and_slide()
					_update_facing(dir)
					_play_anim("run")

		AIState.ATTACK:
			_attack_timer += delta
			var hit_time: float = 0.24
			var duration: float = 0.54
			var dmg_mult: float = 1.0
			var hit_reach: float = attack_range + 8.0
			if _current_attack == AttackKind.LUNGE:
				hit_time = 0.26
				duration = 0.56
				dmg_mult = 1.25
				hit_reach = attack_range + 12.0
				if _attack_timer <= 0.28:
					velocity = _lunge_dir * (chase_speed * 1.65)
					move_and_slide()
				else:
					velocity = Vector2.ZERO
			elif _current_attack == AttackKind.HEAVY:
				velocity = Vector2.ZERO
				hit_time = 0.32
				duration = 0.66
				dmg_mult = 1.45
				hit_reach = attack_range + 14.0
			else:
				velocity = Vector2.ZERO

			if not _attack_hit_done and _attack_timer >= hit_time:
				_attack_hit_done = true
				if player != null:
					var to_player := player.global_position - global_position
					if to_player.length() <= hit_reach and player.has_method("take_damage"):
						var dmg: int = roundi(float(attack_damage) * dmg_mult)
						var kb_scale: float = 1.5 if _current_attack == AttackKind.HEAVY else 1.0
						player.call("take_damage", dmg, to_player.normalized() * kb_scale)
			if _attack_timer >= duration:
				_attack_cooldown_timer = attack_cooldown
				if _current_attack == AttackKind.LUNGE:
					_lunge_cooldown_timer = 3.2
				_current_attack = AttackKind.SLASH
				_chase_timer = chase_duration
				state = AIState.CHASE
				_update_alert_visual()

		AIState.HURT:
			_hurt_timer -= delta
			velocity = _knockback_velocity
			_knockback_velocity = _knockback_velocity.move_toward(Vector2.ZERO, 520.0 * delta)
			move_and_slide()
			if _hurt_timer <= 0.0:
				_chase_timer = chase_duration
				state = AIState.CHASE
				_update_alert_visual()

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
				var dir := to_home / maxf(dist_home, 0.001)
				velocity = dir * return_speed
				move_and_slide()
				_update_facing(dir)
				_play_anim("walk")

func _enter_chase(player: Node2D) -> void:
	_target_player = player
	state = AIState.CHASE
	_chase_timer = chase_duration
	_update_alert_visual()

func _enter_attack(to_player: Vector2, kind: AttackKind = AttackKind.SLASH) -> void:
	velocity = Vector2.ZERO
	state = AIState.ATTACK
	_current_attack = kind
	_attack_timer = 0.0
	_attack_hit_done = false
	if to_player != Vector2.ZERO:
		_lunge_dir = to_player.normalized()
		_update_facing(_lunge_dir)
	else:
		_lunge_dir = Vector2.DOWN
	var anim_kind := "run_attack" if kind == AttackKind.LUNGE else "attack"
	_play_anim(anim_kind, true)
	_update_alert_visual()

func _enter_return() -> void:
	state = AIState.RETURN
	_reaggro_cooldown_timer = reaggro_cooldown
	_return_timer = 0.0
	_update_alert_visual()

func _get_living_player() -> Node2D:
	if not is_instance_valid(_target_player):
		var players := get_tree().get_nodes_in_group("player")
		if players.is_empty():
			return null
		_target_player = players[0] as Node2D
	if _target_player != null and bool(_target_player.get("is_dead")):
		return null
	return _target_player

func _update_facing(dir: Vector2) -> void:
	if absf(dir.x) > absf(dir.y):
		_facing = "right" if dir.x > 0.0 else "left"
	else:
		_facing = "down" if dir.y > 0.0 else "up"

func _play_anim(kind: String, force_restart: bool = false) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return
	var anim_name := "%s_%s" % [kind, _facing]
	if sprite.sprite_frames.has_animation(anim_name) and (force_restart or sprite.animation != anim_name):
		sprite.play(anim_name)

func _update_alert_visual() -> void:
	if alert_label == null:
		return
	var show: bool = (state == AIState.CHASE or state == AIState.ATTACK)
	alert_label.visible = show
	if not show:
		return
	if state == AIState.ATTACK and _current_attack == AttackKind.HEAVY:
		alert_label.text = "!!"
		alert_label.add_theme_color_override("font_color", Color(1.0, 0.30, 0.25, 1.0))
	else:
		alert_label.text = "!"
		alert_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25, 1.0))

func _setup_hp_bar() -> void:
	_hp_bar_bg = ColorRect.new()
	_hp_bar_bg.name = "HPBarBG"
	_hp_bar_bg.size = Vector2(18, 3)
	_hp_bar_bg.position = Vector2(-9, -20)
	_hp_bar_bg.color = Color(0.08, 0.04, 0.04, 0.85)
	_hp_bar_bg.z_index = 18
	_hp_bar_bg.visible = false
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_hp_bar_bg.material = unshaded
	add_child(_hp_bar_bg)

	_hp_bar_fill = ColorRect.new()
	_hp_bar_fill.name = "HPBarFill"
	_hp_bar_fill.size = Vector2(16, 1)
	_hp_bar_fill.position = Vector2(1, 1)
	_hp_bar_fill.color = Color(0.88, 0.24, 0.20, 1.0)
	_hp_bar_fill.material = unshaded
	_hp_bar_bg.add_child(_hp_bar_fill)

func _update_hp_bar() -> void:
	if _hp_bar_bg == null or _hp_bar_fill == null:
		return
	var show: bool = (state != AIState.DEAD and health > 0 and health < max_health)
	_hp_bar_bg.visible = show
	if show:
		var ratio: float = clampf(float(health) / float(maxi(max_health, 1)), 0.0, 1.0)
		_hp_bar_fill.size = Vector2(16.0 * ratio, 1.0)

func _spawn_damage_popup(amount: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var host: Node = get_parent() if get_parent() != null else self
	var lbl := Label.new()
	lbl.text = "-%d" % amount
	var font: Font = RPGTheme.get_font()
	if font != null:
		lbl.add_theme_font_override("font", font)
	lbl.add_theme_font_size_override("font_size", 24)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.42, 1.0))
	lbl.add_theme_color_override("font_outline_color", Color(0.12, 0.04, 0.04, 0.95))
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.scale = Vector2(0.32, 0.32)
	lbl.z_index = 30
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	lbl.material = unshaded
	lbl.global_position = global_position + Vector2(-4.0, -24.0)
	host.add_child(lbl)
	var tween := lbl.create_tween()
	tween.tween_property(lbl, "global_position:y", lbl.global_position.y - 16.0, 0.55)
	tween.parallel().tween_property(lbl, "modulate:a", 0.0, 0.55)
	tween.tween_callback(lbl.queue_free)

func _setup_animations() -> void:
	if sprite == null:
		return
	var paths: Dictionary = ORC_SHEETS.get(enemy_variant, ORC_SHEETS["orc1"])
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")

	var specs := [
		["idle",       6,  6.0,  true],
		["walk",       6,  9.0,  true],
		["run",        8, 11.0,  true],
		["attack",     8, 14.0, false],
		["run_attack", 8, 15.0, false],
		["hurt",       6, 14.0, false],
		["death",      8, 10.0, false],
	]
	for spec in specs:
		var kind: String = str(spec[0])
		var path: String = str(paths[kind])
		var tex := load(path) as Texture2D
		if tex == null:
			continue
		var cols: int = maxi(1, int(tex.get_width() / FRAME_SIZE.x))
		_add_sheet_rows(frames, kind, tex, cols, float(spec[2]), bool(spec[3]))

	sprite.sprite_frames = frames
	if frames.has_animation("idle_" + _facing):
		sprite.play("idle_" + _facing)

func _add_sheet_rows(frames: SpriteFrames, prefix: String, tex: Texture2D, cols: int, fps: float, should_loop: bool) -> void:
	for row in range(DIR_ROW_NAMES.size()):
		var anim_name := "%s_%s" % [prefix, DIR_ROW_NAMES[row]]
		frames.add_animation(anim_name)
		frames.set_animation_speed(anim_name, fps)
		frames.set_animation_loop(anim_name, should_loop)
		for col in range(cols):
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(col * FRAME_SIZE.x, row * FRAME_SIZE.y, FRAME_SIZE.x, FRAME_SIZE.y)
			frames.add_frame(anim_name, atlas)
