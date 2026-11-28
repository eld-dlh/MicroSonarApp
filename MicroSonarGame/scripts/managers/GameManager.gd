## GameManager.gd  (AutoLoad singleton)
## Central game state machine. Owns the current scene flow and
## exposes signals that all other systems can connect to.
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------
signal game_state_changed(new_state: String)
signal dungeon_generation_requested(params: Dictionary)
signal dungeon_ready()
signal player_died()
signal game_paused(is_paused: bool)

# ---------------------------------------------------------------------------
# State enum
# ---------------------------------------------------------------------------
enum GameState {
	MAIN_MENU,
	SCAN_SCREEN,
	GENERATING_DUNGEON,
	IN_DUNGEON,
	PAUSED,
	GAME_OVER,
}

var current_state: GameState = GameState.MAIN_MENU
var previous_state: GameState = GameState.MAIN_MENU

# ---------------------------------------------------------------------------
# Scene paths  (update these when new scenes are added)
# ---------------------------------------------------------------------------
const SCENE_MAIN_MENU: String = "res://scenes/MainMenu.tscn"
const SCENE_SCAN:      String = "res://scenes/ScanScreen.tscn"
const SCENE_DUNGEON:   String = "res://scenes/Dungeon.tscn"

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------
func _ready() -> void:
	print("[GameManager] Initialised — state: MAIN_MENU")

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func go_to_main_menu() -> void:
	_set_state(GameState.MAIN_MENU)
	get_tree().change_scene_to_file(SCENE_MAIN_MENU)

func go_to_scan_screen() -> void:
	_set_state(GameState.SCAN_SCREEN)
	get_tree().change_scene_to_file(SCENE_SCAN)

func start_dungeon(params: Dictionary = {}) -> void:
	_set_state(GameState.GENERATING_DUNGEON)
	# Store params for DungeonScene to retrieve after scene change
	set_meta("pending_dungeon_params", params)
	dungeon_generation_requested.emit(params)
	get_tree().change_scene_to_file(SCENE_DUNGEON)

func notify_dungeon_ready() -> void:
	_set_state(GameState.IN_DUNGEON)
	dungeon_ready.emit()

func toggle_pause() -> void:
	var paused: bool = not get_tree().paused
	get_tree().paused = paused
	if paused:
		_set_state(GameState.PAUSED)
	else:
		_set_state(previous_state)
	game_paused.emit(paused)

func notify_player_died() -> void:
	_set_state(GameState.GAME_OVER)
	player_died.emit()

func quit_game() -> void:
	get_tree().quit()

# ---------------------------------------------------------------------------
# Private
# ---------------------------------------------------------------------------
func _set_state(new_state: GameState) -> void:
	previous_state = current_state
	current_state = new_state
	game_state_changed.emit(GameState.keys()[new_state])
	print("[GameManager] State → %s" % GameState.keys()[new_state])
