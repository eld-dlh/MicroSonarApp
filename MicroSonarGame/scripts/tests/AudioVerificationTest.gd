## Headless checks for the reusable audio hooks and safe no-asset fallback.
## Run with Godot 4.7.2: --headless --path <project> --script res://scripts/tests/AudioVerificationTest.gd
extends SceneTree

var _failures: Array[String] = []

func _init() -> void:
	call_deferred("_run_checks")

func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("[AudioVerificationTest] " + message)

func _run_checks() -> void:
	await process_frame
	var audio: Node = root.get_node_or_null("AudioManager")
	_check(audio != null, "AudioManager autoload is missing")
	if audio == null:
		quit(1)
		return

	for bus_name in ["Master", "SFX", "Dungeon", "Ambience"]:
		_check(AudioServer.get_bus_index(bus_name) >= 0, "Missing audio bus: " + bus_name)
	_check(_find_reverb("Dungeon") != null, "Dungeon bus has no AudioEffectReverb")
	_check(_find_reverb("Ambience") != null, "Ambience bus has no AudioEffectReverb")

	# Fire the gameplay events with absent clips; they must fail softly.
	audio.play_sonar_ping()
	audio.play_footstep()
	audio.play_pickup()
	audio.play_crafting()
	audio.play_ui()
	audio.start_dungeon_ambience()
	audio.stop_dungeon_ambience()
	var pickup_scene := load("res://scenes/ResourceNode.tscn") as PackedScene
	if pickup_scene != null:
		var pickup := pickup_scene.instantiate() as ResourcePickup
		root.add_child(pickup)
		_check(pickup.collected.is_connected(audio._on_pickup_collected), "Pickup event is not connected to audio")
		pickup.collected.emit("test", 1)
		pickup.queue_free()
	var ui_button := Button.new()
	root.add_child(ui_button)
	_check(ui_button.pressed.is_connected(audio._on_ui_pressed), "UI button event is not connected to audio")
	ui_button.pressed.emit()
	ui_button.queue_free()

	# Scan trigger buttons must NOT play UI clicks right before microphone capture.
	var device_scan_btn := Button.new()
	device_scan_btn.name = "DeviceScanButton"
	root.add_child(device_scan_btn)
	_check(not device_scan_btn.pressed.is_connected(audio._on_ui_pressed), "DeviceScanButton should not trigger UI click audio")
	device_scan_btn.queue_free()
	var meta_suppressed_btn := Button.new()
	meta_suppressed_btn.set_meta("suppress_ui_click", true)
	root.add_child(meta_suppressed_btn)
	_check(not meta_suppressed_btn.pressed.is_connected(audio._on_ui_pressed), "suppress_ui_click button should not trigger UI click audio")
	meta_suppressed_btn.queue_free()
	var craft_mgr: Node = root.get_node_or_null("CraftingManager")
	_check(craft_mgr != null and craft_mgr.craft_succeeded.is_connected(audio._on_craft_succeeded), "Craft success event is not connected to audio")
	if craft_mgr != null:
		craft_mgr.craft_succeeded.emit("test_recipe", "test_item")

	var old_master: float = audio.master_volume
	var old_sfx: float = audio.sfx_volume
	var old_ambience: float = audio.ambience_volume
	var old_muted: bool = audio.is_muted
	audio.set_master_volume(0.62)
	audio.set_sfx_volume(0.73)
	audio.set_ambience_volume(0.41)
	_check(is_equal_approx(audio.master_volume, 0.62), "Master volume setter failed")
	_check(is_equal_approx(audio.sfx_volume, 0.73), "SFX volume setter failed")
	_check(is_equal_approx(audio.ambience_volume, 0.41), "Ambience volume setter failed")
	audio.set_muted(true)
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "Mute did not mute master bus")
	audio.set_muted(false)
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "Unmute did not restore master bus")

	# Pause silences dungeon audio while leaving UI SFX available.
	audio._on_game_paused(true)
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Dungeon")), "Pause did not mute dungeon bus")
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "Pause incorrectly muted UI SFX bus")
	audio._on_game_paused(false)
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Dungeon")), "Resume did not unmute dungeon bus")

	# Permission granted mutes Master, SFX, and Dungeon before start_scan runs; denial restores them.
	var acoustic_mgr: Node = root.get_node_or_null("AcousticManager")
	_check(acoustic_mgr != null, "AcousticManager autoload is missing")
	acoustic_mgr.permission_result.emit(true)
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "Permission grant did not mute Master bus")
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "Permission grant did not mute SFX bus")
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Dungeon")), "Permission grant did not mute Dungeon bus")
	acoustic_mgr.permission_result.emit(false)
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "Permission denial did not restore Master bus")
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "Permission denial did not restore SFX bus")
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Dungeon")), "Permission denial did not restore Dungeon bus")

	# Scan suppresses gameplay audio, then the completion event restores it.
	audio.begin_acoustic_scan()
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "Scan did not mute Master bus")
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Dungeon")), "Scan did not mute dungeon bus")
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "Scan did not mute SFX bus")
	acoustic_mgr.scan_completed.emit(AcousticData.new())
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "Scan completion did not restore Master bus")
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Dungeon")), "Scan completion did not restore dungeon bus")

	# A timeout is reported before the native capture worker is idle.
	acoustic_mgr.native_scan_started.emit()
	acoustic_mgr.scan_started.emit()
	acoustic_mgr.scan_failed.emit("SCAN_TIMEOUT", "Wait for capture cleanup.")
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Dungeon")), "Timeout restored audio before native capture became idle")
	acoustic_mgr.scan_started.emit()
	acoustic_mgr.scan_completed.emit(AcousticData.new())
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Dungeon")), "Mock fallback restored audio while native capture was still active")
	acoustic_mgr.device_scan_idle.emit()
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Dungeon")), "Native idle did not restore audio after timeout")

	# Reverb tracks DungeonProfile.reverb_level, with the documented safe cap.
	var profile := DungeonProfile.new()
	profile.reverb_level = 0.8
	audio.set_dungeon_profile(profile)
	await create_timer(0.55).timeout
	var dungeon_reverb: AudioEffectReverb = _find_reverb("Dungeon")
	if dungeon_reverb != null:
		_check(is_equal_approx(dungeon_reverb.wet, 0.096), "Profile reverb wet mix did not update")
	profile.reverb_level = 0.4
	await create_timer(0.55).timeout
	if dungeon_reverb != null:
		_check(is_equal_approx(dungeon_reverb.wet, 0.048), "Live profile change did not update reverb")
	profile.reverb_level = 0.0
	await create_timer(0.55).timeout
	if dungeon_reverb != null:
		_check(is_equal_approx(dungeon_reverb.wet, 0.0), "Zero profile reverb did not clear wet mix")

	audio.set_master_volume(old_master)
	audio.set_sfx_volume(old_sfx)
	audio.set_ambience_volume(old_ambience)
	audio.set_muted(old_muted)
	print("Audio verification: %d failure(s)" % _failures.size())
	quit(0 if _failures.is_empty() else 1)

func _find_reverb(bus_name: String) -> AudioEffectReverb:
	var bus_index := AudioServer.get_bus_index(bus_name)
	if bus_index < 0:
		return null
	for effect_index in range(AudioServer.get_bus_effect_count(bus_index)):
		var effect := AudioServer.get_bus_effect(bus_index, effect_index)
		if effect is AudioEffectReverb:
			return effect as AudioEffectReverb
	return null
