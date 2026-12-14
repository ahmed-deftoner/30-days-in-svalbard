# Ghouls of Svalbard — Days 1-5

Survival horror set in Svartbyen, a fictional coal town on Svalbard, during the polar night.
Thirty days until the sun reaches the old hospital steps.

Greybox prototype to answer one question: is hiding from a vampire in the dark fun?
Everything is built in code (no art assets yet), so layout and tuning are fast to change.

## Deploying to testers

See `DEPLOY.md`: private itch.io page, cloud saves with Supabase, and `.\deploy.ps1 -Version x.y.z` for every update.

## Run

Open the project in Godot 4.8 and press **F5**. The game opens on the home screen
(Continue / New game / Select day / Settings / Quit). New game plays the narrated
intro, then Day 1. Progress saves automatically at the start of each day. Esc in game
opens the pause menu.

The game starts at Day 1; finishing a day
and pressing ENTER goes to the next. In debug runs, **F1-F5** jump straight to any day
(with default survivors/flags so it is playable on its own).

| Day | Title | Objective |
| --- | --- | --- |
| 1 | Last Light | Find 3 fuses, restart the power station. Optional: the kennel yard clue |
| 2 | The Stranger | Arrest the Stranger at the gas station, escort him to the sheriff's cell. Optional: warn Marta |
| 3 | The Diner | Reach the diner, board 3 windows, keep the group quiet while the pack passes. Optional: rescue Pete and June |
| 4 | Boarded Up | Lead the group through the back lots to the attic house. Optional: find Jonah on Elm Street |
| 5 | Hush | Hide in the attic while the pack searches the house. Hold V to hold your breath, E to calm people |

Survivors and choices carry from day to day (`scripts/game_state.gd`).

## Controls

| Key | Action |
| --- | --- |
| WASD / arrows | Move |
| Mouse | Look |
| Shift | Sprint (loud, drains stamina) |
| Ctrl or C | Crouch (quiet, harder to see) |
| F | Flashlight on/off (you see more, they see you from 3x farther) |
| E | Take / use (some actions: hold E) |
| Q | Group: wait here / follow me |
| V | Hold your breath (Day 5) |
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
| `scripts/title_screen.gd`, `scripts/intro.gd` | Home screen and the narrated opening |
| `scripts/aurora.gd`, `scripts/fire_light.gd` | Northern lights; fire light |
| `scripts/town.gd` | Builds the shared town; landmarks; `make_enterable()` turns a house into an interior |
| `scripts/day_base.gd` | Frame every day extends: briefing, map, vampires, win/fail, next day |
| `scripts/days/day_0N.gd` | One script per day (plus `day0N_*.gd` helpers) |
| `scripts/survivor.gd` | Townsperson NPC: follow/wait/hide, panic, permanent death |
| `scripts/game_state.gd` | Autoload: survivors, flags, food/fuel carried between days |
| `scripts/main.gd` | Old Day 1 script, now an empty stub (safe to delete) |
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

## The town

A street grid (Front Street, Second Street, East Lane, Elm Street, Ice Road) with
storefronts on Front Street, houses on pilings, empty fenced lots, sheds, the church,
school, gas station, town square, water tower and the power station. Layout is
generated from a fixed seed (`rng.seed` in `main.gd`); change it for a different town.

## Vampires

Eight turned townspeople in their own clothes. Each one senses you within 3.5 m
whichever way it faces, hunts immediately if it hears a footstep right beside it,
shrieks when it starts hunting, and calls others within 30 m to join.

## Tuning knobs

- Vampire speeds, FOV, damage: constants at the top of `vampire.gd`
- Sight range: `4 + 26 * visibility` in `vampire.gd` `_can_see_player()`
- Noise radii (crouch 2 m, walk 7 m, sprint 16 m): top of `player.gd`
- Battery drain: `0.4` per second in `player.gd`
- Number and position of vampires: `VAMPIRE_SPAWNS` in `main.gd`
- Close-range sense and pack radius: `PROXIMITY`, `PACK_RADIUS` in `vampire.gd`

## Set dressing

Every time a day loads, `Town.scatter_dressing()` places a random number of blood
splatters, small fires (burning drums and debris) and frozen bodies, avoiding objectives
and the start. Ranges per day are `dressing_blood`, `dressing_fires`, `dressing_corpses`
in `day_base.gd` (a day can override them). About one night in three has northern lights.

## Audio

Vampire shrieks and growls (`shriek_1-4`, `growl_1-4`, `snarl`, `snarl_2`) are cut from
the two recordings supplied for the game. Clicks, footsteps, hits, fire crackle and the
day-specific sounds are synthesised placeholders.
