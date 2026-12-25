## Player.gd
## Top-down CharacterBody2D Swordsman (lvl 1-3) controller with 4-directional animations,
## melee attack, knockback, hurt/invulnerability frames, health tracking, and death/revive.
extends CharacterBody2D

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------
signal health_changed(new_health: int, max_health: int)
signal player_died()
signal attack_performed(facing_dir: Vector2, hit_count: int)

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------
const ATMOSPHERE_SCRIPT := preload("res://scripts/dungeon/DungeonAtmosphere.gd")
const FRAME_SIZE: Vector2i = Vector2i(64, 64)
## Verified Swordsman sheet row order: down (0), left (1), right (2), up (3).
const DIR_ROW_NAMES: Array[String] = ["down", "left", "right", "up"]
## Verified Swordsman Idle frame counts per row (row 3 = up has only 4 frames).
const IDLE_ROW_COUNTS: Array[int] = [12, 12, 12, 4]
const FOOTSTEP_SPACING: float = 27.0

# ---------------------------------------------------------------------------
# Stats
# ---------------------------------------------------------------------------
@export var speed: float = 96.0                 ## pixels per second (6 tiles/sec at 16px)
@export var max_health: int = 100
@export var attack_damage: int = 25
@export var attack_range: float = 32.0
@export var attack_cooldown: float = 0.42
@export var attack_duration: float = 0.36
@export var lunge_cooldown: float = 1.6
@export var lunge_range: float = 40.0
@export var spin_cooldown: float = 2.4
@export var spin_range: float = 38.0
@export var invulnerability_duration: float = 0.65

var health: int = max_health
var is_dead: bool = false

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
var _facing: String = "down"
var _armor_tier: int = 1
var _nearby_pickups: Array[Node] = []
var _footstep_distance: float = 0.0
var _attack_timer: float = 0.0
var _attack_cooldown_timer: float = 0.0
var _lunge_cooldown_timer: float = 0.0
var _spin_cooldown_timer: float = 0.0
var _lunge_move_timer: float = 0.0
var _lunge_velocity: Vector2 = Vector2.ZERO
var _hurt_timer: float = 0.0
var _invuln_timer: float = 0.0
var _knockback_velocity: Vector2 = Vector2.ZERO

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------
func _ready() -> void:
	health = max_health
	is_dead = false
	add_to_group("player")
	_armor_tier = _compute_armor_tier()
	_setup_animations()
	_setup_torch_light()
	var inv := get_node_or_null("/root/InventoryManager")
	if inv != null and not inv.inventory_changed.is_connected(_on_inventory_changed):
		inv.inventory_changed.connect(_on_inventory_changed)
	print("[Player] Spawned — Swordsman lvl%d  health: %d/%d  dmg: %d" % [_armor_tier, health, max_health, get_effective_damage()])

func _exit_tree() -> void:
	var inv := get_node_or_null("/root/InventoryManager")
	if inv != null and inv.inventory_changed.is_connected(_on_inventory_changed):
		inv.inventory_changed.disconnect(_on_inventory_changed)

func _on_inventory_changed() -> void:
	var next_tier := _compute_armor_tier()
	if next_tier != _armor_tier:
		_armor_tier = next_tier
		_setup_animations()

func _compute_armor_tier() -> int:
	var inv := get_node_or_null("/root/InventoryManager")
	if inv == null:
		return 1
	var crafted_total: int = 0
	for k in inv.crafted_items:
		crafted_total += int(inv.crafted_items[k])
	if crafted_total >= 3:
		return 3
	if crafted_total >= 1:
		return 2
	return 1

func get_effective_damage() -> int:
	return attack_damage + (_armor_tier - 1) * 5

func _setup_torch_light() -> void:
	var light := PointLight2D.new()
	light.name = "TorchLight"
	light.texture = ATMOSPHERE_SCRIPT.create_radial_light_texture()
	light.color = Color(1.0, 0.84, 0.60, 1.0)
	light.energy = 0.85
	light.texture_scale = 2.6
	light.position = Vector2(0.0, -4.0)
	add_child(light)

func _physics_process(delta: float) -> void:
	if _attack_cooldown_timer > 0.0:
		_attack_cooldown_timer = maxf(0.0, _attack_cooldown_timer - delta)
	if _lunge_cooldown_timer > 0.0:
		_lunge_cooldown_timer = maxf(0.0, _lunge_cooldown_timer - delta)
	if _spin_cooldown_timer > 0.0:
		_spin_cooldown_timer = maxf(0.0, _spin_cooldown_timer - delta)
	if _lunge_move_timer > 0.0:
		_lunge_move_timer = maxf(0.0, _lunge_move_timer - delta)
	if _attack_timer > 0.0:
		_attack_timer = maxf(0.0, _attack_timer - delta)
	if _hurt_timer > 0.0:
		_hurt_timer = maxf(0.0, _hurt_timer - delta)
	if _invuln_timer > 0.0:
		_invuln_timer = maxf(0.0, _invuln_timer - delta)
		if sprite != null and not is_dead:
			sprite.modulate.a = 0.45 if (int(_invuln_timer * 18.0) % 2 == 0) else 1.0
	elif sprite != null and not is_dead and sprite.modulate.a != 1.0:
		sprite.modulate = Color.WHITE

	if is_dead:
		velocity = Vector2.ZERO
		return

	if _hurt_timer > 0.0:
		velocity = _knockback_velocity
		_knockback_velocity = _knockback_velocity.move_toward(Vector2.ZERO, 480.0 * delta)
		move_and_slide()
		return

	if _lunge_move_timer > 0.0:
		velocity = _lunge_velocity
		_lunge_velocity = _lunge_velocity.move_toward(Vector2.ZERO, 520.0 * delta)
		move_and_slide()
		return

	var direction := _read_input()
	var move_speed: float = speed * 0.55 if _attack_timer > 0.0 else speed
	velocity = direction * move_speed
	if direction != Vector2.ZERO:
		var previous_position: Vector2 = global_position
		move_and_slide()
		_footstep_distance += previous_position.distance_to(global_position)
		if _footstep_distance >= FOOTSTEP_SPACING:
			_footstep_distance = fmod(_footstep_distance, FOOTSTEP_SPACING)
			var audio := get_node_or_null("/root/AudioManager")
			if audio != null:
				audio.play_footstep()
	else:
		_footstep_distance = 0.0
	_update_animation(direction)

func _unhandled_input(event: InputEvent) -> void:
	if is_dead:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_E or event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			interact_nearest_pickup()
		elif event.keycode == KEY_SPACE or event.keycode == KEY_J or event.keycode == KEY_F:
			perform_attack()
		elif event.keycode == KEY_K:
			perform_lunge_attack()
		elif event.keycode == KEY_L or event.keycode == KEY_Q:
			perform_spin_attack()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			perform_attack()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			perform_lunge_attack()

# ---------------------------------------------------------------------------
# Combat
# ---------------------------------------------------------------------------
func perform_attack() -> bool:
	if is_dead or _attack_cooldown_timer > 0.0:
		return false
	_attack_timer = attack_duration
	_attack_cooldown_timer = attack_cooldown
	var move_dir := _read_input()
	if move_dir != Vector2.ZERO:
		_update_facing(move_dir)
	var anim_kind := "walk_attack" if move_dir != Vector2.ZERO else "attack"
	_play_anim(anim_kind, true)

	var facing_vec := _facing_vector()
	var eff_dmg := get_effective_damage()
	var hit_count: int = 0
	var enemies := get_tree().get_nodes_in_group("enemies")
	for node in enemies:
		if not (node is Node2D) or not is_instance_valid(node):
			continue
		var enemy := node as Node2D
		var to_enemy := enemy.global_position - global_position
		var dist := to_enemy.length()
		if dist <= attack_range:
			var kb_dir: Vector2 = to_enemy.normalized() if dist > 0.001 else facing_vec
			if dist <= 16.0 or kb_dir.dot(facing_vec) >= 0.15:
				if enemy.has_method("take_damage") and bool(enemy.call("take_damage", eff_dmg, kb_dir)):
					hit_count += 1
	attack_performed.emit(facing_vec, hit_count)
	return true

func perform_lunge_attack() -> bool:
	if is_dead or _lunge_cooldown_timer > 0.0 or _attack_timer > 0.0:
		return false
	var move_dir := _read_input()
	if move_dir != Vector2.ZERO:
		_update_facing(move_dir)
	var facing_vec := _facing_vector()
	_attack_timer = 0.42
	_attack_cooldown_timer = 0.35
	_lunge_cooldown_timer = lunge_cooldown
	_lunge_move_timer = 0.24
	_lunge_velocity = facing_vec * 165.0
	_play_anim("run_attack", true)

	var eff_dmg: int = roundi(float(get_effective_damage()) * 1.6)
	var hit_count: int = 0
	var enemies := get_tree().get_nodes_in_group("enemies")
	for node in enemies:
		if not (node is Node2D) or not is_instance_valid(node):
			continue
		var enemy := node as Node2D
		var to_enemy := enemy.global_position - global_position
		var dist := to_enemy.length()
		if dist <= lunge_range:
			var kb_dir: Vector2 = to_enemy.normalized() if dist > 0.001 else facing_vec
			if dist <= 18.0 or kb_dir.dot(facing_vec) >= 0.05:
				if enemy.has_method("take_damage") and bool(enemy.call("take_damage", eff_dmg, kb_dir * 1.45)):
					hit_count += 1
	attack_performed.emit(facing_vec, hit_count)
	return true

func perform_spin_attack() -> bool:
	if is_dead or _spin_cooldown_timer > 0.0 or _attack_timer > 0.0:
		return false
	var facing_vec := _facing_vector()
	_attack_timer = 0.38
	_attack_cooldown_timer = 0.35
	_spin_cooldown_timer = spin_cooldown
	_play_anim("walk_attack", true)
	_spawn_spin_ring()

	var eff_dmg: int = roundi(float(get_effective_damage()) * 1.25)
	var hit_count: int = 0
	var enemies := get_tree().get_nodes_in_group("enemies")
	for node in enemies:
		if not (node is Node2D) or not is_instance_valid(node):
			continue
		var enemy := node as Node2D
		var to_enemy := enemy.global_position - global_position
		var dist := to_enemy.length()
		if dist <= spin_range:
			var kb_dir: Vector2 = to_enemy.normalized() if dist > 0.001 else facing_vec
			if enemy.has_method("take_damage") and bool(enemy.call("take_damage", eff_dmg, kb_dir * 1.3)):
				hit_count += 1
	attack_performed.emit(facing_vec, hit_count)
	return true

func get_lunge_cooldown_remaining() -> float:
	return _lunge_cooldown_timer

func get_spin_cooldown_remaining() -> float:
	return _spin_cooldown_timer

func _spawn_spin_ring() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var host: Node = get_parent().get_parent() if (get_parent() != null and get_parent().get_parent() != null) else self
	var ring := Polygon2D.new()
	var pts := PackedVector2Array()
	for i in range(24):
		var a: float = TAU * float(i) / 24.0
		pts.append(Vector2(cos(a) * 16.0, sin(a) * 16.0))
	ring.polygon = pts
	ring.color = Color(1.0, 0.86, 0.34, 0.42)
	ring.z_index = 15
	ring.global_position = global_position
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	ring.material = unshaded
	host.add_child(ring)
	var tween := ring.create_tween()
	tween.tween_property(ring, "scale", Vector2(spin_range / 16.0, spin_range / 16.0), 0.24)
	tween.parallel().tween_property(ring, "modulate:a", 0.0, 0.24)
	tween.tween_callback(ring.queue_free)

func _facing_vector() -> Vector2:
	match _facing:
		"up":
			return Vector2.UP
		"left":
			return Vector2.LEFT
		"right":
			return Vector2.RIGHT
		_:
			return Vector2.DOWN

func _update_facing(dir: Vector2) -> void:
	if absf(dir.x) > absf(dir.y):
		_facing = "right" if dir.x > 0.0 else "left"
	else:
		_facing = "down" if dir.y > 0.0 else "up"

# ---------------------------------------------------------------------------
# Resource Interaction
# ---------------------------------------------------------------------------
func register_nearby_pickup(pickup: Node) -> void:
	if not pickup in _nearby_pickups:
		_nearby_pickups.append(pickup)

func unregister_nearby_pickup(pickup: Node) -> void:
	_nearby_pickups.erase(pickup)

func interact_nearest_pickup() -> bool:
	# Prune freed and queued-for-deletion pickups before choosing a target.
	_nearby_pickups = _nearby_pickups.filter(func(p): return is_instance_valid(p) and not p.is_queued_for_deletion())
	if _nearby_pickups.is_empty():
		return false
	var nearest: Node = _nearby_pickups[0]
	var best_dist: float = global_position.distance_squared_to(nearest.global_position)
	for p in _nearby_pickups:
		var d: float = global_position.distance_squared_to(p.global_position)
		if d < best_dist:
			best_dist = d
			nearest = p
	if nearest.has_method("collect"):
		var collected: bool = nearest.collect()
		if collected:
			_nearby_pickups.erase(nearest)
		return collected
	return false

# ---------------------------------------------------------------------------
# Animations (Swordsman lvl 1-3)
# ---------------------------------------------------------------------------
func _setup_animations() -> void:
	if sprite == null:
		return
	var base := "res://assets/characters/player/Swordsman_lvl%d/With_shadow/Swordsman_lvl%d" % [_armor_tier, _armor_tier]
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")

	var idle_tex := load("%s_Idle_with_shadow.png" % base) as Texture2D
	if idle_tex != null:
		_add_sheet_rows_custom(frames, "idle", idle_tex, IDLE_ROW_COUNTS, 8.0, true)

	var specs := [
		["walk",        "%s_Walk_with_shadow.png" % base,        6, 10.0, true],
		["attack",      "%s_attack_with_shadow.png" % base,      8, 18.0, false],
		["walk_attack", "%s_Walk_Attack_with_shadow.png" % base, 6, 15.0, false],
		["run_attack",  "%s_Run_Attack_with_shadow.png" % base,  8, 16.0, false],
		["hurt",        "%s_Hurt_with_shadow.png" % base,        5, 14.0, false],
		["death",       "%s_Death_with_shadow.png" % base,       7, 10.0, false],
	]
	for spec in specs:
		var tex := load(str(spec[1])) as Texture2D
		if tex != null:
			var cols: int = maxi(1, int(tex.get_width() / FRAME_SIZE.x))
			_add_sheet_rows(frames, str(spec[0]), tex, cols, float(spec[3]), bool(spec[4]))

	sprite.sprite_frames = frames
	if frames.has_animation("idle_" + _facing):
		sprite.play("idle_" + _facing)

func _add_sheet_rows_custom(frames: SpriteFrames, prefix: String, tex: Texture2D, counts: Array[int], fps: float, should_loop: bool) -> void:
	for row in range(DIR_ROW_NAMES.size()):
		var anim_name: String = "%s_%s" % [prefix, DIR_ROW_NAMES[row]]
		frames.add_animation(anim_name)
		frames.set_animation_speed(anim_name, fps)
		frames.set_animation_loop(anim_name, should_loop)
		var max_cols: int = maxi(1, int(tex.get_width() / FRAME_SIZE.x))
		var row_cols: int = mini(int(counts[row]), max_cols)
		for col in range(row_cols):
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(col * FRAME_SIZE.x, row * FRAME_SIZE.y, FRAME_SIZE.x, FRAME_SIZE.y)
			frames.add_frame(anim_name, atlas)

func _add_sheet_rows(frames: SpriteFrames, prefix: String, tex: Texture2D, cols: int, fps: float, should_loop: bool) -> void:
	var counts: Array[int] = [cols, cols, cols, cols]
	_add_sheet_rows_custom(frames, prefix, tex, counts, fps, should_loop)

func _play_anim(kind: String, force_restart: bool = false) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return
	var anim_name: String = "%s_%s" % [kind, _facing]
	if sprite.sprite_frames.has_animation(anim_name) and (force_restart or sprite.animation != anim_name):
		sprite.play(anim_name)

func _update_animation(direction: Vector2) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return
	if _attack_timer > 0.0:
		return
	if direction == Vector2.ZERO:
		_play_anim("idle")
		return
	_update_facing(direction)
	_play_anim("walk")

# ---------------------------------------------------------------------------
# Input (supports both arrow keys via ui_* and WASD)
# ---------------------------------------------------------------------------
func _read_input() -> Vector2:
	var dir := Vector2.ZERO
	dir.x = Input.get_axis("ui_left", "ui_right") + Input.get_axis("move_left", "move_right")
	dir.y = Input.get_axis("ui_up", "ui_down") + Input.get_axis("move_up", "move_down")
	if Input.is_key_pressed(KEY_A):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_W):
		dir.y -= 1.0
	if Input.is_key_pressed(KEY_S):
		dir.y += 1.0
	return dir.normalized()

# ---------------------------------------------------------------------------
# Health, Damage, Death & Revive
# ---------------------------------------------------------------------------
func take_damage(amount: int, knockback_dir: Vector2 = Vector2.ZERO) -> bool:
	if is_dead or _invuln_timer > 0.0 or amount <= 0:
		return false
	health = maxi(0, health - amount)
	health_changed.emit(health, max_health)
	_spawn_damage_popup(amount)
	if health == 0:
		_die()
	else:
		_invuln_timer = invulnerability_duration
		_hurt_timer = 0.26
		_attack_timer = 0.0
		_knockback_velocity = (knockback_dir.normalized() * 110.0) if knockback_dir != Vector2.ZERO else Vector2.ZERO
		if sprite != null:
			sprite.modulate = Color(1.0, 0.45, 0.40, 1.0)
		_play_anim("hurt", true)
	return true

func heal(amount: int) -> void:
	if is_dead or amount <= 0:
		return
	health = mini(max_health, health + amount)
	health_changed.emit(health, max_health)

func revive() -> void:
	is_dead = false
	health = max_health
	_invuln_timer = 0.0
	_hurt_timer = 0.0
	_attack_timer = 0.0
	_attack_cooldown_timer = 0.0
	_lunge_cooldown_timer = 0.0
	_spin_cooldown_timer = 0.0
	_lunge_move_timer = 0.0
	_lunge_velocity = Vector2.ZERO
	_knockback_velocity = Vector2.ZERO
	if sprite != null:
		sprite.modulate = Color.WHITE
	_facing = "down"
	_play_anim("idle", true)
	health_changed.emit(health, max_health)

func _spawn_damage_popup(amount: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var host: Node = get_parent().get_parent() if (get_parent() != null and get_parent().get_parent() != null) else self
	var lbl := Label.new()
	lbl.text = "-%d" % amount
	var font: Font = RPGTheme.get_font()
	if font != null:
		lbl.add_theme_font_override("font", font)
	lbl.add_theme_font_size_override("font_size", 24)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.36, 0.32, 1.0))
	lbl.add_theme_color_override("font_outline_color", Color(0.12, 0.03, 0.03, 0.95))
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.scale = Vector2(0.32, 0.32)
	lbl.z_index = 32
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	lbl.material = unshaded
	lbl.global_position = global_position + Vector2(-4.0, -24.0)
	host.add_child(lbl)
	var tween := lbl.create_tween()
	tween.tween_property(lbl, "global_position:y", lbl.global_position.y - 16.0, 0.55)
	tween.parallel().tween_property(lbl, "modulate:a", 0.0, 0.55)
	tween.tween_callback(lbl.queue_free)

func _die() -> void:
	is_dead = true
	velocity = Vector2.ZERO
	_knockback_velocity = Vector2.ZERO
	if sprite != null:
		sprite.modulate = Color.WHITE
	_play_anim("death", true)
	print("[Player] Died")
	player_died.emit()
	var gm: Node = get_node_or_null("/root/GameManager")
	if gm != null:
		gm.notify_player_died()
