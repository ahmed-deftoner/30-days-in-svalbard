# 30 Days of Night — Day 1 prototype

Greybox prototype to answer one question: is hiding from a vampire in the dark fun?
Everything is built in code (no art assets yet), so layout and tuning are fast to change.

## Run

Open the project in Godot 4.8 and press **F5** (main scene: `scenes/main.tscn`).

## Controls

| Key | Action |
| --- | --- |
| WASD / arrows | Move |
| Mouse | Look |
| Shift | Sprint (loud, drains stamina) |
| Ctrl or C | Crouch (quiet, harder to see) |
| F | Flashlight on/off (you see more, they see you from 3x farther) |
| E | Take / use |
| M or Tab | Town map |
| Space | Start the day (on the briefing screen) |
| Esc | Free the mouse (click to recapture) |
| R | Restart after death or the end of the day |

## Day 1 objective

The power is out. Find 3 fuses hidden in the alleys between buildings, then reach the
breaker box at the power station at the north end of town. Houses stand on pilings:
crouch under any house (or a parked truck) to hide. The map marks rough search areas,
not exact spots.

## Files

| File | What it does |
| --- | --- |
| `scripts/main.gd` | Builds the town, bakes the navmesh, spawns everything, runs the objective |
| `scripts/player.gd` | First-person controller, stamina, battery, noise, hiding, damage |
| `scripts/vampire.gd` | Enemy AI: patrol, suspicious, search, hunt; sight scaled by your light, hearing |
| `scripts/game_hud.gd` | HUD, threat readout, vignette |
| `scripts/ambience.gd` | Procedural wind, heartbeat and shriek (placeholder audio) |
| `scripts/interactable.gd` | Things you use with E (fuses, breaker box) |
| `scripts/hide_zone.gd` | Areas that hide you while crouched |
| `scripts/flicker_light.gd` | A dying street lamp |
| `scripts/town_map.gd` | Hand-drawn paper map (briefing + M key) |
| `scripts/mats.gd` | Procedural materials: plank siding, snow, skin, blood, tattered coat |
| `scripts/sfx.gd` | Sound bank loader |
| `audio/*.wav` | Synthesised growls, clicking, snarl, shriek, snow footsteps, hit (placeholders) |

## Next art step

The vampire is built from primitive shapes and animated in code. For a real creature,
sculpt and rig one in Blender (or commission one), export as `.glb`, and swap it in for
`_build_rig()` in `vampire.gd`; the AI and sounds stay the same.

## Tuning knobs

- Vampire speeds, FOV, damage: constants at the top of `vampire.gd`
- Sight range: `4 + 26 * visibility` in `vampire.gd` `_can_see_player()`
- Noise radii (crouch 2 m, walk 7 m, sprint 16 m): top of `player.gd`
- Battery drain: `0.4` per second in `player.gd`
- Number and position of vampires: `_spawn_vampires()` in `main.gd`
