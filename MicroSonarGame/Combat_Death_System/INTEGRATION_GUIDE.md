# Integration Guide for Codex

Give Codex the original `MicroSonarApp` repository and this complete folder.

## Required Codex instructions
1. Inspect `MicroSonarGame/project.godot`, the current player script/scene, HUD, GameManager,
   level scene, input map, enemy assets and animation resources.
2. Keep the original player movement/controller. Do not replace it with this pack's `Player.gd`.
3. Add `Player.gd` as a child component of the existing player (default parent path is `..`).
   Set `player_body_path` if the hierarchy differs. Add the player body to group `player`.
   Have the existing movement controller call `PlayerCombat.set_facing_direction(move_vector)`
   whenever it updates the player's facing direction; this avoids assuming the project's input action names.
4. Add the component's `AttackArea` and `CollisionShape2D` using `scenes/PlayerCombatComponent.tscn`,
   or merge those nodes into the existing player scene. Confirm the hitbox is disabled outside attacks.
5. Merge Enemy.gd into the project's enemy architecture, and replace placeholder visuals with the
   existing Slime1, Slime2 and Slime3 sprite/animation resources. Keep each variant's exported stats.
6. Add EnemySpawner to the active dungeon scene. Assign the three PackedScenes and optional spawn points.
7. Merge CombatHUD into the existing HUD. Do not create a second overlapping HUD.
8. Connect the player's `health_changed` and `died` signals to the health bar and Game Over screen.
9. Connect the mobile attack button signal to `Player.request_attack()`. Preserve the current virtual joystick.
10. Integrate retry with the existing GameManager/scene reload flow. If GameManager owns dungeon state,
    use its supported reset method before reloading.
11. Set collision layers/masks and enemy/player groups according to the original project.
12. Add the `attack` input action. Do not rename existing movement actions.
13. Run Godot editor import, headless parse/check where supported, then run the actual main scene.
14. Fix all errors and report exact files changed and tests performed.

## Suggested integration prompt
"Integrate the supplied Combat_Death_System folder into the existing MicroSonarApp repository.
First inspect the original Godot project and this folder. Preserve all existing gameplay, player
movement, procedural generation, GameManager, inventory, quests, crafting, HUD styling and Android
acoustic functionality. Merge the supplied combat component into the existing player rather than
overwriting its controller. Reuse the repository's actual Slime1/2/3 assets and animations. Configure
the enemy scenes, spawner, mobile attack control, health HUD, death and retry using the existing scene
tree and GameManager. Resolve all resource paths, signals, input actions, groups and collision layers.
Do not claim success until the project imports and the game runs. Provide a final diff and testing report."

## Manual Godot verification checklist
- [ ] Project opens with its repository's intended Godot 4.x version.
- [ ] No missing resource warnings.
- [ ] Existing player movement still works.
- [ ] Player attacks once per press/cooldown and hitbox is inactive between attacks.
- [ ] Each slime has its own sprite/animation and distinct stats.
- [ ] Enemies detect, chase, attack and stop after death.
- [ ] Player and enemies receive damage and knockback.
- [ ] Health bar tracks current health.
- [ ] Player death triggers Game Over once.
- [ ] Spawner stops after Game Over.
- [ ] Retry resets the level and all combat state.
- [ ] Touch attack button works without breaking the virtual joystick.
