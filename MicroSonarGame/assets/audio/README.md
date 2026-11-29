# Game audio asset checklist

There are currently no audio clips in this project. The AudioManager is wired
to the paths below and safely skips a clip until a file is added. Use short,
moderate-level Ogg Vorbis clips for effects; ambience should be a seamless,
quiet loop. Keep source and license information with each added sound.

| Event | Path expected by AudioManager | Suggested sound |
| --- | --- | --- |
| Sonar scan result | `sonar/sonar_ping.ogg` | Soft, short two-tone sonar pulse with no long tail |
| Player footsteps | `player/footstep_stone.ogg` | Muted single stone step; avoid sharp high-frequency transients |
| Material pickup | `materials/material_pickup.ogg` | Small glassy/chime pickup, short and quiet |
| Craft success | `crafting/craft_success.ogg` | Gentle two-note confirmation |
| UI interaction | `ui/interface_click.ogg` | Soft button click |
| Dungeon ambience | `ambience/dungeon_ambience.ogg` | Low-level, seamless cave room tone without prominent events |

## Suggested sources

- [Kenney RPG Audio](https://kenney.nl/assets/rpg-audio) includes footsteps and
  foley and is listed as CC0. It is a good first place to look for footsteps,
  pickup, and crafting sounds.
- [Kenney Interface Sounds](https://kenney.nl/assets/interface-sounds) and
  [Kenney UI Audio](https://kenney.nl/assets/ui-audio) are listed as CC0 and
  suit interface clicks.
- For a sonar pulse or a quiet ambience loop, search [Freesound](https://freesound.org/)
  and choose a specific CC0 recording, or a CC BY recording if you can include
  its required attribution. Check each file's individual license and creator
  details before adding it; do not use CC BY-NC material for a commercial build.

No external files have been downloaded or added. A future asset commit should
include a small `assets/audio/SOURCES.md` with the clip title, creator, source
URL, license, and any required attribution.
