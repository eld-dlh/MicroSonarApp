## Shared game audio routing, cooldowns, volume settings, and scan protection.
## All sound files are optional; missing clips are skipped safely.
extends Node

signal mute_changed(is_muted: bool)
signal volumes_changed(master: float, sfx: float, ambience: float)

const SETTINGS_PATH := "user://audio_settings.cfg"
const FOOTSTEP_DISTANCE := 25.0
const MAX_VOICES := 10
const SOUND_PATHS: Dictionary = {
	"sonar_ping": "res://assets/audio/sonar/sonar_ping.ogg",
	"footstep": "res://assets/audio/player/footstep_stone.ogg",
	"pickup": "res://assets/audio/materials/material_pickup.ogg",
	"craft": "res://assets/audio/crafting/craft_success.ogg",
	"ui": "res://assets/audio/ui/interface_click.ogg",
	"ambience": "res://assets/audio/ambience/dungeon_ambience.ogg",
}
const SOUND_COOLDOWNS: Dictionary = {
	"sonar_ping": 0.8,
	"footstep": 0.19,
	"pickup": 0.14,
	"craft": 0.18,
	"ui": 0.08,
}

var master_volume: float = 0.85
var sfx_volume: float = 0.8
var ambience_volume: float = 0.55
var is_muted: bool = false

var _streams: Dictionary = {}
var _missing_reported: Dictionary = {}
var _last_played_ms: Dictionary = {}
var _voices: Array[AudioStreamPlayer] = []
var _ambience_player: AudioStreamPlayer
var _reverbs: Array[AudioEffectReverb] = []
var _reverb_tween: Tween
var _scan_suppressed: bool = false
var _native_scan_active: bool = false
var _pending_sonar_ping: bool = false
var _game_paused: bool = false
var _ambience_requested: bool = false
var _footstep_distance: float = 0.0
var _last_profile_reverb: float = 0.0
var _active_profile: DungeonProfile = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_settings()
	for i in range(MAX_VOICES):
		var voice := AudioStreamPlayer.new()
		voice.name = "SfxVoice%d" % i
		voice.bus = "Dungeon"
		voice.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(voice)
		_voices.append(voice)
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "DungeonAmbiencePlayer"
	_ambience_player.bus = "Ambience"
	_ambience_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_ambience_player)
	_bind_reverb()
	_apply_volumes()
	_apply_bus_mutes()
	get_tree().node_added.connect(_on_node_added)
	_connect_game_signals.call_deferred()
	print("[AudioManager] Ready (sound files are optional)")

func _connect_game_signals() -> void:
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		if not gm.game_paused.is_connected(_on_game_paused):
			gm.game_paused.connect(_on_game_paused)
		if not gm.game_state_changed.is_connected(_on_game_state_changed):
			gm.game_state_changed.connect(_on_game_state_changed)
	var am := get_node_or_null("/root/AcousticManager")
	if am != null:
		if am.has_signal("permission_result") and not am.permission_result.is_connected(_on_permission_result):
			am.permission_result.connect(_on_permission_result)
		if am.has_signal("native_scan_started") and not am.native_scan_started.is_connected(_on_native_scan_started):
			am.native_scan_started.connect(_on_native_scan_started)
		if am.has_signal("device_scan_idle") and not am.device_scan_idle.is_connected(_on_device_scan_idle):
			am.device_scan_idle.connect(_on_device_scan_idle)
		if am.has_signal("scan_started") and not am.scan_started.is_connected(begin_acoustic_scan):
			am.scan_started.connect(begin_acoustic_scan)
		if am.has_signal("scan_completed") and not am.scan_completed.is_connected(_on_scan_completed):
			am.scan_completed.connect(_on_scan_completed)
		if am.has_signal("scan_failed") and not am.scan_failed.is_connected(_on_scan_failed):
			am.scan_failed.connect(_on_scan_failed)
	var cm := get_node_or_null("/root/CraftingManager")
	if cm != null and not cm.craft_succeeded.is_connected(_on_craft_succeeded):
		cm.craft_succeeded.connect(_on_craft_succeeded)

func _on_node_added(node: Node) -> void:
	if node is BaseButton and not _is_scan_trigger_button(node) and not node.pressed.is_connected(_on_ui_pressed):
		node.pressed.connect(_on_ui_pressed)
	if node is ResourcePickup and not node.collected.is_connected(_on_pickup_collected):
		node.collected.connect(_on_pickup_collected)

func _is_scan_trigger_button(node: Node) -> bool:
	return node.name == "DeviceScanButton" or bool(node.get_meta("suppress_ui_click", false))

func play_sonar_ping() -> void:
	_play_one_shot("sonar_ping", "Dungeon", -10.0, 0.9, 1.08)

func play_footstep() -> void:
	_play_one_shot("footstep", "Dungeon", -14.0, 0.94, 1.06)

func play_pickup() -> void:
	_play_one_shot("pickup", "Dungeon", -9.0, 0.96, 1.05)

func play_crafting() -> void:
	_play_one_shot("craft", "Dungeon", -10.0, 0.96, 1.04)

func play_ui() -> void:
	_play_one_shot("ui", "SFX", -13.0, 0.98, 1.02)

func start_dungeon_ambience() -> void:
	_ambience_requested = true
	if _scan_suppressed or _ambience_player == null:
		return
	var stream := _get_stream("ambience")
	if stream == null:
		return
	_ambience_player.stream = stream
	_ambience_player.volume_db = -17.0
	_ambience_player.stream_paused = _game_paused
	if not _ambience_player.playing:
		_ambience_player.play()

func stop_dungeon_ambience() -> void:
	_ambience_requested = false
	if _ambience_player != null:
		_ambience_player.stop()

## Call when profile data is applied or regenerated. Wet mix is deliberately
## capped at 0.12 so profile values cannot produce an excessive reverb tail.
func set_dungeon_profile(profile: DungeonProfile) -> void:
	if _active_profile != null and _active_profile.changed.is_connected(_on_active_profile_changed):
		_active_profile.changed.disconnect(_on_active_profile_changed)
	_active_profile = profile
	if profile == null:
		set_reverb_level(0.0)
		return
	if not profile.changed.is_connected(_on_active_profile_changed):
		profile.changed.connect(_on_active_profile_changed)
	set_reverb_level(profile.reverb_level)

func _on_active_profile_changed() -> void:
	if _active_profile != null:
		set_reverb_level(_active_profile.reverb_level)

func set_reverb_level(level: float) -> void:
	_last_profile_reverb = clampf(level, 0.0, 1.0)
	if _reverbs.is_empty():
		_bind_reverb()
	if _reverbs.is_empty():
		return
	var target_wet := _last_profile_reverb * 0.12
	var target_room := lerpf(0.2, 0.62, _last_profile_reverb)
	if _reverb_tween != null and _reverb_tween.is_running():
		_reverb_tween.kill()
	_reverb_tween = create_tween().set_parallel(true)
	for reverb in _reverbs:
		_reverb_tween.tween_property(reverb, "wet", target_wet, 0.45)
		_reverb_tween.tween_property(reverb, "room_size", target_room, 0.45)
	_reverb_tween.set_parallel(false)

func begin_acoustic_scan() -> void:
	# Call before microphone capture; game buses and active one-shots go silent.
	_scan_suppressed = true
	_apply_bus_mutes()
	if _ambience_player != null:
		_ambience_player.stream_paused = true
	for voice in _voices:
		voice.stop()

func _on_native_scan_started() -> void:
	_native_scan_active = true

func _on_permission_result(granted: bool) -> void:
	if granted:
		begin_acoustic_scan()
	elif not _native_scan_active:
		end_acoustic_scan()

func end_acoustic_scan() -> void:
	_scan_suppressed = false
	_apply_bus_mutes()
	if _ambience_requested:
		start_dungeon_ambience()
	elif _ambience_player != null and _ambience_player.playing:
		_ambience_player.stream_paused = _game_paused

func _on_device_scan_idle() -> void:
	if not _native_scan_active:
		return
	_native_scan_active = false
	end_acoustic_scan()
	if _pending_sonar_ping:
		_pending_sonar_ping = false
		play_sonar_ping()

func set_muted(muted: bool) -> void:
	is_muted = muted
	_apply_bus_mutes()
	_save_settings()
	mute_changed.emit(is_muted)

func toggle_mute() -> void:
	set_muted(not is_muted)

func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)
	_apply_volumes()
	_save_settings()
	volumes_changed.emit(master_volume, sfx_volume, ambience_volume)

func set_sfx_volume(value: float) -> void:
	sfx_volume = clampf(value, 0.0, 1.0)
	_apply_volumes()
	_save_settings()
	volumes_changed.emit(master_volume, sfx_volume, ambience_volume)

func set_ambience_volume(value: float) -> void:
	ambience_volume = clampf(value, 0.0, 1.0)
	_apply_volumes()
	_save_settings()
	volumes_changed.emit(master_volume, sfx_volume, ambience_volume)

func _on_scan_completed(_data: AcousticData) -> void:
	if _native_scan_active:
		_pending_sonar_ping = true
		return
	end_acoustic_scan()
	play_sonar_ping()

func _on_scan_failed(_reason: String, _message: String) -> void:
	if _native_scan_active:
		return
	end_acoustic_scan()

func _on_pickup_collected(_material_id: String, _quantity: int) -> void:
	play_pickup()

func _on_craft_succeeded(_object_id: String, _result_item: String) -> void:
	play_crafting()

func _on_ui_pressed() -> void:
	play_ui()

func _on_game_paused(paused: bool) -> void:
	_game_paused = paused
	_apply_bus_mutes()
	if _ambience_player != null and _ambience_player.playing:
		_ambience_player.stream_paused = paused or _scan_suppressed

func _on_game_state_changed(state: String) -> void:
	if state == "MAIN_MENU" or state == "SCAN_SCREEN":
		stop_dungeon_ambience()

func _play_one_shot(key: String, bus: String, base_db: float, pitch_min: float, pitch_max: float) -> void:
	if _scan_suppressed or is_muted:
		return
	var now := Time.get_ticks_msec()
	var cooldown_ms: int = int(float(SOUND_COOLDOWNS.get(key, 0.12)) * 1000.0)
	if now - int(_last_played_ms.get(key, -cooldown_ms)) < cooldown_ms:
		return
	var stream := _get_stream(key)
	if stream == null:
		return
	for voice in _voices:
		if not voice.playing:
			voice.stream = stream
			voice.bus = bus
			voice.volume_db = base_db
			voice.pitch_scale = randf_range(pitch_min, pitch_max)
			voice.play()
			_last_played_ms[key] = now
			return

func _get_stream(key: String) -> AudioStream:
	if _streams.has(key):
		return _streams[key]
	var path: String = str(SOUND_PATHS.get(key, ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		if not _missing_reported.has(key):
			_missing_reported[key] = true
			push_warning("[AudioManager] Optional sound is missing: %s (%s)" % [key, path])
		return null
	var stream := load(path) as AudioStream
	if stream == null:
		push_warning("[AudioManager] Could not load sound: %s" % path)
		return null
	if stream is AudioStreamOggVorbis and key == "ambience":
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV and key == "ambience":
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	_streams[key] = stream
	return stream

func _bind_reverb() -> void:
	_reverbs.clear()
	for bus_name in ["Dungeon", "Ambience"]:
		var bus_index := AudioServer.get_bus_index(bus_name)
		if bus_index < 0:
			push_warning("[AudioManager] %s audio bus is unavailable" % bus_name)
			continue
		for effect_index in range(AudioServer.get_bus_effect_count(bus_index)):
			var effect := AudioServer.get_bus_effect(bus_index, effect_index)
			if effect is AudioEffectReverb:
				var reverb := effect as AudioEffectReverb
				reverb.dry = 1.0
				reverb.wet = 0.0
				_reverbs.append(reverb)
				break
	if _reverbs.is_empty():
		push_warning("[AudioManager] AudioEffectReverb is missing from the world audio buses")
	else:
		set_reverb_level(_last_profile_reverb)

func _apply_volumes() -> void:
	_set_bus_volume("Master", master_volume)
	_set_bus_volume("SFX", sfx_volume)
	_set_bus_volume("Dungeon", sfx_volume)
	_set_bus_volume("Ambience", ambience_volume)

func _set_bus_volume(bus_name: String, value: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index >= 0:
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))
		if value <= 0.0:
			AudioServer.set_bus_mute(index, true)
		elif bus_name != "Master" or not is_muted:
			AudioServer.set_bus_mute(index, false)

func _apply_bus_mutes() -> void:
	var master_index := AudioServer.get_bus_index("Master")
	var sfx_index := AudioServer.get_bus_index("SFX")
	var dungeon_index := AudioServer.get_bus_index("Dungeon")
	var ambience_index := AudioServer.get_bus_index("Ambience")
	if master_index >= 0:
		AudioServer.set_bus_mute(master_index, is_muted or _scan_suppressed or master_volume <= 0.0)
	if sfx_index >= 0:
		AudioServer.set_bus_mute(sfx_index, is_muted or _scan_suppressed or sfx_volume <= 0.0)
	if dungeon_index >= 0:
		AudioServer.set_bus_mute(dungeon_index, is_muted or _scan_suppressed or _game_paused or sfx_volume <= 0.0)
	if ambience_index >= 0:
		AudioServer.set_bus_mute(ambience_index, is_muted or _scan_suppressed or _game_paused or ambience_volume <= 0.0)

func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	master_volume = clampf(float(config.get_value("audio", "master", master_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(config.get_value("audio", "sfx", sfx_volume)), 0.0, 1.0)
	ambience_volume = clampf(float(config.get_value("audio", "ambience", ambience_volume)), 0.0, 1.0)
	is_muted = bool(config.get_value("audio", "muted", is_muted))

func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "master", master_volume)
	config.set_value("audio", "sfx", sfx_volume)
	config.set_value("audio", "ambience", ambience_volume)
	config.set_value("audio", "muted", is_muted)
	var err := config.save(SETTINGS_PATH)
	if err != OK:
		push_warning("[AudioManager] Could not save audio preferences (%s)" % error_string(err))
