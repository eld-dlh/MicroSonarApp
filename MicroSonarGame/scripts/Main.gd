## Main.gd
## Boot scene script. Redirects to the Main Menu once the scene tree is ready.
extends Control

func _ready() -> void:
	GameManager.go_to_main_menu.call_deferred()
