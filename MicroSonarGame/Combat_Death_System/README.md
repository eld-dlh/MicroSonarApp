# MicroSonarApp — Combat & Death System Integration Pack

This is a **modular Godot 4.x integration pack** for the MicroSonarApp `MicroSonarGame`.
It is deliberately separated from the original project so it can be reviewed and merged by
Codex without overwriting the original player controller, GameManager, HUD, or dungeon scenes.

## Included
- `scripts/Player.gd`: player health, melee hitbox, damage, knockback, invulnerability and death.
  Attach it as a child component of the existing player; do **not** replace the existing movement script.
- `scripts/Enemy.gd`: reusable chase/attack/damage/death AI.
- `scripts/EnemySpawner.gd`: timed spawning, spawn caps, spawn points and weighted random variant selection.
- `scripts/HealthBar.gd`, `scripts/GameOverScreen.gd`, `scripts/CombatHUD.gd`: combat UI.
- `scripts/MobileDungeonControls.gd`: touchscreen attack signal bridge that does not replace the existing joystick.
- `scenes/`: reusable enemy base, three slime variants, player combat component, and UI scenes.
- `INTEGRATION_GUIDE.md`: required merge steps and checks.

## Important compatibility note
The public repository's source files and actual scene node paths were not available for local source-level validation during generation. Therefore this pack uses explicit, documented component boundaries and safe defaults. Codex must inspect the original project and adapt node paths, player group membership, animation names, collision layers, and GameManager state names before merging.

**Do not blindly overwrite** the original `Player.gd`, `HUD.tscn`, or GameManager. Merge the combat component into the existing architecture. The player component is a child `Node` and expects the existing player body to be its parent by default.

## Godot version
Written for Godot 4.x GDScript. Open the original `.godot` project with the version used by the repository. Do not upgrade the project just to use this pack.

## Basic setup
1. Copy this folder beside the original repository (not inside `MicroSonarGame` yet).
2. Give Codex both the original repository and this folder.
3. Use the integration prompt in `INTEGRATION_GUIDE.md`.
4. In Godot, verify all resource paths and run the main scene.
5. Replace the placeholder Polygon2D slime visuals with the repository's real Slime1/2/3 sprites and animations.
6. Configure collision layers/masks to match the original game.
7. Test keyboard and touch input on the target device.

## Input actions
The component listens to `attack` and optionally `ui_accept`. Add `attack` in Project Settings > Input Map (for example bind Space / left mouse). Existing movement actions are not modified.
