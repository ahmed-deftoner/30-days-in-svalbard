# Ghouls of Svalbard: Handoff

Everything needed to pick this project up later and build Days 6–30. Written 14 Dec 2026, after v0.1.0 (Days 1–5) shipped to itch.io.

If you're starting a new chat with Claude, attach or point it at this file first, then say which day to build.

---

## 1. The game in one paragraph

**Ghouls of Svalbard** is a first-person survival-horror game in Godot 4.8. Vampires come down on **Svartbyen**, a fictional coal town on Svalbard, at the start of the polar night. There are 30 levels, one per day. Each day has one main objective, 1–2 optional tasks that pay off later, and one new mechanic or twist. You survive by stealth: torch, noise, crouching, hiding under houses on pilings. Survivors and story flags carry from day to day.

It started from the film *30 Days of Night* and was rebranded so it has its own identity. **IP rule:** keep all characters, creatures, names, dialogue and scenes original. Don't use film character names, likenesses, lines or specific scenes.

**Design doc:** "30 Days of Night — Game Design Plan" (a Claude Doc). Its **Day-by-day objectives** tab has the full 30-day plan. Section 9 below gives a short version, mapped to the names the built game actually uses.

---

## 2. Where things live

| What | Where |
|---|---|
| Project folder | `C:\Users\OTS\Documents\30-days-of-night` |
| Godot 4.8 | `C:\Users\OTS\Downloads\Godot_v4.8-stable_win64.exe\` (a **folder**; the editor and `_console.exe` are inside it) |
| butler | `C:\Users\OTS\Downloads\butler-windows-amd64\butler.exe` |
| itch page | `https://ahmed-deftoner.itch.io/ghouls-of-svalbard` (Restricted, password), channel `windows` |
| Supabase project | `https://aotkvsyzgyptszjsdsoc.supabase.co` |
| Deploy | `.\deploy.ps1 -Version 0.x.y` (finds Godot and butler by itself) |

Settings in `project.godot`: Forward+ renderer, Jolt physics, d3d12, fullscreen (`window/size/mode=3`). The main scene is `res://scenes/title.tscn`.

---

## 3. Project layout

```
project.godot          autoloads: Cloud, GameState
export_presets.cfg     "Windows Desktop" preset, embedded pck
deploy.ps1             version stamp → export → butler push
DEPLOY.md              first-time setup for Supabase / itch / butler
supabase/schema.sql    saves table + RLS (already run)
audio/                 all .wav sounds (see §7)
scenes/                title, intro, day_01..05 (.tscn), main (stub → day_01)
scripts/
  game_state.gd        autoload: progress, survivors, flags, food/fuel, saves, settings, input map
  cloud.gd             autoload: Supabase sign-up/in, session refresh, save push/pull
  cloud_config.gd      Supabase URL + publishable key (key is safe to ship)
  title_screen.gd      home screen, login panel, menus, settings
  intro.gd             narrated caption intro (Space/Esc/E skips)
  day_base.gd          base class every day extends (see §5)
  town.gd              builds the shared town, landmarks, props, dressing
  player.gd            FPS controller, torch, crouch, step-up, Q group command
  vampire.gd           AI: senses, awareness, hunt, shriek + pack alert
  survivor.gd          NPC follower: FOLLOW / WAIT / HOLD, panic, hiding
  game_hud.gd          HUD, briefing screen with map, pause menu, meters
  town_map.gd          drawn map for the briefing and M key
  interactable.gd      "E" prompt areas, optional hold time and hold noise
  hide_zone.gd         area that marks bodies inside as hidden
  mats.gd / sfx.gd     shared materials/shaders; sound lookup by name
  ambience.gd, aurora.gd, fire_light.gd, flicker_light.gd
  days/day_01..05.gd   one script per day
  days/day02_stranger.gd, day03_puppet.gd, day04_patrol.gd, day05_searcher.gd
                       day-specific helper actors
```

Everything is built **in code**: procedural meshes, shaders and audio wiring. There are no imported 3D models. The scene files are one-node stubs that point at a script.

---

## 4. Adding a new day (checklist)

1. **Script.** Create `scripts/days/day_06.gd` with `extends DayBase` (template in §5).
2. **Scene.** Create `scenes/day_06.tscn` with this content:
   ```
   [gd_scene load_steps=2 format=3]

   [ext_resource type="Script" path="res://scripts/days/day_06.gd" id="1_day"]

   [node name="Day06" type="Node3D"]
   script = ExtResource("1_day")
   ```
3. **Unlock it.** In `scripts/game_state.gd`, raise `const LAST_DAY := 5` to the new last day. `goto_day` and `complete_day` won't go past `LAST_DAY`.
4. **Defaults.** In `GameState.ensure_defaults(for_day)`, add whatever a player who jumps straight to this day must have (survivors, flags, food/fuel). This is what makes **Select day** and the F-key debug jumps work.
5. **Debug keys.** `day_base.gd` maps F1–F5 to days 1–5 (`k <= KEY_F5`). Extend the range or add a debug day picker.
6. **Title screen.** The "Select day" menu in `title_screen.gd` loops over `LAST_DAY`, with labels from a `titles` array. Add the new day's title to that array.
7. **Test.** Play it in the editor (F6 on the scene). Test through **Continue** after finishing the previous day too, so you know the carry-over works.
8. **Ship.** Run `.\deploy.ps1 -Version 0.2.0`, raising the version each time.

---

## 5. DayBase: the level API

`DayBase._ready()` runs in this order:
1. Build the environment.
2. `town.build()`.
3. **`setup_day()`** (your hook).
4. Scatter random dressing: blood, fires, frozen bodies, maybe an aurora.
5. Bake the navmesh.
6. Spawn the player.
7. Build the HUD and ambience.
8. **`after_setup()`** (your hook).
9. Show the briefing (game paused).
10. When the briefing closes, sync the navmesh, then spawn vampires from `vampire_spawns` and call **`on_vampires_spawned()`**, then **`on_day_started()`**.

**Set in `_init()`:**

| Var | Meaning |
|---|---|
| `day_number`, `day_title`, `subtitle` | Header and briefing title |
| `briefing` | Body text on the briefing screen (tasks, controls line) |
| `player_start`, `player_yaw` | Spawn point. Yaw 0 faces north (-Z) |
| `vampire_spawns` | Array of `Vector3`. Defaults to `Town.VAMPIRE_SPAWNS` (8) |
| `map_marks`, `map_legend` | Red circles on the map: `[{pos: Vector2(x,z), radius, label}]` |
| `use_snow` | Falling snow particles |
| `dressing_blood/fires/corpses` | `Vector2i(min,max)` ranges for random set dressing |
| `aurora_chance` | 0–1 |

**Hooks to override:**

| Hook | When it runs |
|---|---|
| `setup_day()` | Build the level-specific stuff |
| `after_setup()` | Runs once player and HUD exist |
| `on_vampires_spawned()`, `on_day_started()` | After the briefing closes |
| `day_process(delta)` | Every frame while the day is running |
| `on_player_died()` | Default: `fail_day(...)` |

**Helpers:**

| Helper | What it does |
|---|---|
| `objective(text)` | Sets the HUD objective line |
| `hint(text, seconds)` | Shows a timed hint |
| `spawn_vampire(pos, home)` | Spawns one vampire. `vampires()` lists them |
| `spawn_survivor(name, pos, outfit)` | Spawns a survivor. `survivors()` / `alive_survivors()` list them |
| `add_interactable(pos, prompt, radius, hold_time)` | Returns an `Interactable`; connect `.interacted`. Set `.hold_noise` to make holding E loud |
| `add_glow_pickup(pos, prompt, color)` | Glowing item you pick up with E |
| `add_light(...)` | Adds a light |
| `add_box(size, pos, mat, collide, parent)` | Adds a box |
| `complete_day(summary)` | Saves `day+1` and shows "DAY N SURVIVED" |
| `fail_day(reason)` | Shows the fail screen; R retries from the snapshot taken at the start of the day |

**The noise system:** anything loud calls
`get_tree().call_group("vampires", "hear_noise", position, radius)`.
Footsteps, survivors, hold-E actions and screams all do this. Custom actors (`day03_puppet`, `day05_searcher`) take part by having a `hear_noise(pos, radius)` method and joining the `vampires` group.

**Prey:** the player and survivors are in the `prey` group and have `is_hidden()`, `get_visibility()`, `eye_position()` and `take_damage()`. Vampires target anything in `prey`.

**Survivors:** the `Order` enum is `FOLLOW`, `WAIT` and `HOLD`. Q toggles follow/wait; `HOLD` is scripted and ignores Q (set `hold_point`). A survivor's `panic` rises with `panic_rate` and is lowered with `calm()`. `_die()` removes them from `GameState.survivors` for good.

**Template:**
```gdscript
extends DayBase
## Day 6 - Cold: carry two jerrycans of fuel from the gas station to the attic.

func _init() -> void:
	day_number = 6
	day_title = "COLD"
	subtitle = "11 February. The stove is out."
	briefing = """...story...

YOUR TASK
•  ...

WASD move  ·  Shift sprint  ·  Ctrl/C crouch  ·  F torch  ·  E use  ·  Q group  ·  M map"""
	player_start = Vector3(-41, 0.1, 0)

func setup_day() -> void:
	GameState.ensure_defaults(day_number)
	var gas: Dictionary = town.landmarks["GAS"]
	map_marks = [{"pos": Vector2(gas.pos.x, gas.pos.z), "radius": 8.0, "label": "FUEL"}]
	var pump := add_interactable(gas.pumps, "E  -  pump fuel", 1.8, 6.0)
	pump.hold_noise = 12.0
	pump.interacted.connect(func(_s): objective("Carry the can home"))

func day_process(delta: float) -> void:
	pass
```

---

## 6. The town (`town.gd`)

Everything is in world coordinates. `Town.WORLD = Rect2(-66, -92, 132, 174)`. North is -Z.

**Streets:**

| Street | Runs | Rect |
|---|---|---|
| FRONT STREET | N–S, the main street | x -6..6 |
| SECOND STREET | N–S | x ≈ -46..-37 |
| EAST LANE | N–S | x ≈ 36..45 |
| ELM STREET | E–W | z ≈ 26..35 |
| ICE ROAD | E–W | z ≈ -24..-15 |

**Landmarks:** `town.landmarks["NAME"]` returns a dictionary with at least `pos`, `yaw`, `door` and `footprint`.
- Stores on Front Street: `POLICE`, `DINER`, `GENERAL STORE`, `RADIO`, `PHARMACY`, `HOTEL`, `HARDWARE`, `POST OFFICE`, `BAR`, `LAUNDROMAT`.
- `ATTIC HOUSE` (Second Street).
- `CHURCH`, `SCHOOL`, `TOWN SQUARE`, `WATER TOWER`.
- `GAS` (also has `pumps` and `kiosk`).
- `POWER STATION` (at z ≈ -72, with `breaker`).

**Houses** sit on pilings with a crawlspace 1.2 m high (`FLOOR_Y`). Each crawlspace is a hide zone.

**Useful helpers:**

| Helper | What it does |
|---|---|
| `make_enterable(info)` | Turns a landmark into an enterable interior. Days 3 and 5 use it for the diner and attic house |
| `fits(rect)` / `reserve(rect)` | Checks / claims space before placing your own props |
| `make_blood_texture(seed)` | Blood decal texture |
| `wire(parent, a, b)` | Draws a wire between two points |
| `scatter_dressing(seed, blood, fires, corpses, avoid)` | Random set dressing; called by DayBase |

**Svalbard props:** polar-bear warning signs, the "VELKOMMEN TIL SVARTBYEN" sign, snowmobiles, colourful houses and a mountain backdrop.

**Map pieces from the plan that aren't built yet:** kennel yard by the station (built in Day 1's script only; Day 11 needs it), the utilidor tunnels, the beach, rooftop routes, burned-house variants, and interiors for the store, pharmacy, school, police and hotel.

---

## 7. Audio

All sounds are in `audio/` as .wav. Play them by name with `Sfx.get_stream("name")`, or with `Sfx.pick([...])` for a random choice.

| Sounds | Source |
|---|---|
| `shriek_1–4` (alias `shriek` picks one), `growl_1–4`, `snarl`, `snarl_2` | Cut from Ahmed's own mp3s |
| `fire_crackle`, `step_1–4`, `hit`, `clicks_1–2` | Shared |
| `day01_generator`, `day02_laugh`, `day05_gasp/scrape/sniff` | Day-specific |

To add a new sound, drop a .wav in `audio/`. The export preset's `include_filter="audio/*.wav"` ships it automatically.

---

## 8. Progress, saves and accounts

**`GameState`** holds:
- `day` and `unlocked`.
- `survivors: Array[String]`, `flags: Dictionary`, `food := 6`, `fuel := 2`.
- `VERSION`, which `deploy.ps1` stamps.

**Save files:**
- Local save: `user://save_<username>.json`, or `user://save.json` when playing offline.
- `save_progress(resume_day)` writes it and calls `Cloud.push_save()`.
- `begin_day()` snapshots state so **R/retry** restores it.

**Accounts (Supabase):**
- The username is turned into the fake email `username@players.ghouls-of-svalbard.game`. "Confirm email" must stay OFF.
- The `saves` table holds one row per user (`data jsonb`), protected by RLS.
- On sign-in, the cloud save wins if its `unlocked` ≥ the local one.
- The refresh token is kept in `user://session.json`, so returning players are signed in automatically.
- **Play offline** skips Cloud entirely.
- Only the publishable key ships in the game. Never put the secret key or the database password in it.

**Flags and survivors set so far:**

| Flag / state | Set on | Meaning |
|---|---|---|
| `saw_kennels` | Day 1 optional | Looked at the dead sled dogs |
| `stranger_jailed` | Day 2 | The Stranger is in a cell at POLICE |
| `marit_warned` | Day 2 optional | Told Marit at the diner to lock up |
| `diner_survivors` | Day 3 | Who made it into the diner |
| survivors `Per`, `Sunniva` | Day 3 optional | Added when rescued |
| `jonas_joined`, survivor `Jonas` | Day 4 optional | Picked up Jonas from under the porch on Elm Street |
| `has_rifle` | Day 4 optional | Picked up the family hunting rifle |
| `attic_safehouse` | Day 5 | The attic house is now the safehouse |

Default group for days ≥ 4: **Marit, Henrik, Ingrid, Ruiz** (plus Jonas on days ≥ 5). Survivor deaths are permanent.

---

## 9. Days 6–30 plan (from the design doc)

**Cast in the built game vs. the doc:**

| In the game | In the doc |
|---|---|
| Marit | Marta (diner) |
| Jonas | Jonah (brother) |
| Ruiz | Ruiz (medic) |
| Henrik, Ingrid | Henley/Kip-type roles; assign as needed |
| POLICE | sheriff's office |

The player is the town's police chief. Unbuilt characters from the doc: Ana (deputy and ex-partner), Kip (mechanic), Nell and Sam (children), Ada, the Kowalski family, the Elder (pack leader). Give any of these Norwegian/Svalbard names to match the setting.

**Act II, The Long Dark (Days 6–18).** The game becomes a loop out of the attic: go out, bring something back. Supplies count down between days.

- **6 Cold:** hand-pump and carry 2 jerrycans from GAS to the attic before the warmth timer runs out. *New:* heavy carrying, supply countdown.
- **7 Dead Air:** collect radio parts from HARDWARE, POST OFFICE and POLICE and broadcast from RADIO. Parts spawn randomly from a pool. Optional: the shotgun with 4 shells.
- **8 Bitten:** a survivor is turning. Kill them, lock them in the shed, or try the pharmacy. *First moral choice;* locking them in the shed pays off on Day 26.
- **9 Bait:** a survivor (Ada) is tied up screaming in TOWN SQUARE as a lure. Get to SCHOOL. Optional: free her (it's an ambush).
- **10 Pharmacy:** you start bleeding and leave a blood trail that vampires follow. Get antibiotics and bandages. Optional: painkillers (faster stamina regeneration for 3 days).
- **11 The Last Dog:** follow whimpering to the sled dog under CHURCH. *New:* dog companion that growls when a vampire is near but unseen.
- **12 The Long Night:** hold the attic through a 10-minute sweep. Keep the stove low (smoke draws them) and the dog quiet. No killing.
- **13 Lost Children:** find Nell and Sam at SCHOOL. They scream if your torch hits them, and you can't hold their hands and use the torch at once.
- **14 Smoke:** the pack burns East Lane houses. Rescue a family. Smoke hides you; firelight exposes you. The houses stay burned.
- **15 The Elder:** at the WATER TOWER, the boss stalker appears. Scripted chase home; he can't be fought.
- **16 High Ground:** rooftop route over Front Street to GENERAL STORE. Optional: the HOTEL den clue.
- **17 No One Is Coming:** fix the antenna on the water tower in wind. Help can't come until sunrise.
- **18 Whiteout:** blizzard; sight range is 6 m for everyone. Move the group to GENERAL STORE in under 7 minutes.

**Act III, Sunrise (Days 19–30).** No safehouse anymore; everything learned is tested.

- **19 Stranded:** decoy radio plus the crawlspace hatch to escape the surrounded store.
- **20 Diversion:** reverse stealth; be seen and lead the pack away.
- **21 Under the Truck:** play as Ana, hidden with Sam. A second playable character.
- **22 The Plough:** on-rails snowplough set piece; Kip is lost.
- **23 Armory:** at POLICE, collect shells, flares and a UV lamp (stuns for 3 s, drains battery).
- **24 Below:** get into the utilidor through the POWER STATION. Tunnels have their own map.
- **25 Heat:** restart the tunnel generator; lit corridors are safe but loud.
- **26 They Smell Us:** hunted underground. Bulkheads and steam vents. Twist from Day 8's choice.
- **27 Burn It Down:** the town burns; save survivors from 3 houses and get them to CHURCH.
- **28 Ash:** cross the burning town to POWER STATION with every system at once. The exam.
- **29 The Trap:** lure the Elder into the fuel hall and ignite it. Sacrifice ending if the ignition fails.
- **30 Sunrise:** hold the beach until the sun clears the horizon. The epilogue comes from survivors and choices.

**New systems needed, in order:**
1. Carrying and supply countdown (6).
2. Random part pools (7).
3. Choice and flag UI (8).
4. Blood trail (10).
5. Dog companion (11).
6. Kid NPCs that react to light (13).
7. Fire, smoke and burned-house state (14, 27–28).
8. Boss stalker (15).
9. Climbing and roofs (16–17).
10. Blizzard (18).
11. Decoys (19).
12. Second playable character (21).
13. On-rails vehicle (22).
14. UV lamp, flares and shotgun (23).
15. Tunnel level with its own map (24–26).
16. Beach and sunrise sky (30).

Build each system the first time a day needs it. Put shared ones in `scripts/` rather than inside a day file.

---

## 10. Deploying an update

```powershell
cd C:\Users\OTS\Documents\30-days-of-night
.\deploy.ps1 -Version 0.2.0
```

The script:
1. Finds Godot (it prefers `_console.exe`) and butler.
2. Stamps `VERSION` into `game_state.gd`.
3. Exports `build/windows/GhoulsOfSvalbard.exe`.
4. Pushes it to `ahmed-deftoner/ghouls-of-svalbard:windows`.

butler only uploads what changed. Your sister's itch app updates by itself. Right after a push, `butler status` may say "No channel found" for a minute while itch processes the build.

**Overrides:** `-Godot "<path to exe>"`, `-Butler "<path>"`, `-ItchTarget "user/game:channel"`.

**One-time setup** (already done for v0.1.0; see `DEPLOY.md` if a machine is rebuilt):
- Export templates in Godot: Editor → Manage Export Templates.
- `butler login`.
- In Supabase: run `schema.sql` and turn Confirm email off.
- itch page set to Restricted.

---

## 11. Known gotchas

**GDScript:**
- Don't reuse a private variable name from a base class in a subclass. `Survivor._stuck_t` clashed with the Day 2 Stranger; it's `_unstick_t` now.
- When type inference fails on values from untyped arrays/dicts, declare the type explicitly (`var x: Vampire = ...`).

**Navigation:**
- The navmesh is baked at runtime. Wait for the nav sync (DayBase does) before spawning agents or giving them paths.
- `Survivor.target_desired_distance` is 1.0. Helper actors that must stop exactly on a spot (the Day 2 Stranger) set 0.5.
- Survivors can wedge on props. `_unstick()` handles most of it, but keep 1.5 m+ clear lanes on escort routes.

**Rendering and export:**
- Fires: use the soft radial texture and keep particle colour and velocity low, or the flames blow out white.
- Forward+ gives volumetric fog. A web export would need the Compatibility renderer and lose the fog, which is why this is a Windows download.
- Keep big assets out of `test/`, `build/`, `supabase/` and `*.md`; the export preset excludes them anyway.

**Accounts:** a new Supabase project defaults to Confirm email ON, and the fake emails will never confirm. It must be switched off.

---

## 12. History of this build (short)

1. **Design and engine.** Planned 30 days in three acts and chose Godot 4.8 over three.js for atmosphere and performance.
2. **Day 1 prototype, iterated on:**
   - Vampires redesigned: pale blue skin, black hair, slanted shark-black eyes, visible clothes, 8 of them, a proximity sense, shriek plus pack alert.
   - Houses on pilings you can hide under.
   - A town grid with variety.
   - A briefing screen with a map.
3. **Days 1–5** built in parallel, then merged and tested end-to-end.
4. **Svalbard update:**
   - Renamed to Ghouls of Svalbard / Svartbyen.
   - Ahmed's shriek and growl audio added.
   - Random blood, fires and frozen bodies.
   - A home screen and a narrated intro.
5. **Release:** Supabase accounts with cloud saves, a Windows export, and `deploy.ps1` with butler. **v0.1.0** pushed to a private itch page for testing.
