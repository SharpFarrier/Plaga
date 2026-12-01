# Plaga

Survival on foot and behind the wheel in a world emptied by the infected. Solo, with drop-in split-screen co-op. Godot 4.6.3, native Mac and iPad.

## Status
| Step | What | Status |
|---|---|---|
| 1 | The car in Godot (physics, chase camera, tuning, test arena) | done |
| 2 | On foot meets the car (first person, get in/out, melee, noise, 3 infected types, a town block) | done |
| 2.1 | Combat feel (instant swings, hit-stop, shake, sound, reactions, knock-downs and stomps) | done |
| 3a | Items and storage (pockets, backpack, Rig), searching, hunger, water, dirty water, fuel, death drops your pockets | done |
| 3b | The day: safe house, boiling water, rain barrel, sleeping, day and night, torch, saving | done |
| 4 | The Rig at risk: raiders drive out for a Rig left alone, take it to their camp; take it back, take their truck, or rebuild the junk wreck | done |
| 5 | Drop-in split-screen co-op (second controller, Options / Start) and the Outrider | done |
| 6 | Rafa, the local: AI companion when solo (follows, fights, rides along, teaches the basics) | done |
| 7 | Marrow Bay: a second city (outskirts, suburbs, downtown, the depot) and travel by road | done |
| 8 | Winter and the story: countdown, colder shorter days, the wave, the radio, Halvern and three endings | done |

## Layout
- `scripts/vehicle.gd` — `RaycastVehicle`: raycast suspension, slip-angle tyres, friction circle, steering assist, traction control, gearbox. Faces -Z.
- `scripts/player.gd` — `PlayerFP`: first-person movement, crouch/sprint/jump, pipe (hit zones via rays), shove, bottles, health, footstep noise.
- `scripts/infected.gd` — `Infected`: shambler / watcher / runner, sight + hearing, wander → investigate → chase → grab, hit zones, Rig hits.
- `scripts/noise_bus.gd` — autoload `NoiseBus`: every noise with its radius; `RADIUS` is the one place to tune loud vs quiet.
- `scripts/town.gd` — the town block: house with doors, street cover, navigation mesh, infected spawns.
- `scripts/door.gd`, `bottle.gd`, `corpse.gd`, `layers.gd` — doors, thrown bottles, physical corpses, physics layers.
- `scripts/arena.gd`, `chase_camera.gd`, `hud.gd`, `controls.gd`, `tune.gd`, `main.gd` — arena, cameras, HUD, input, tuning, the test scene.
- `tests/test_runner.tscn` — step 1 driving tests + parity with the browser prototype.
- `tests/step2_runner.tscn` — step 2 tests: hit zones, aiming, hearing, sight, bottles, grabs, doors and navigation, Rig vs infected, combat feel (click latency, hit-stop, queued clicks, knock-down, stomp), get in/out.
- `scripts/sfx.gd` — combat sounds synthesised in code (whoosh, thud, crack, grunt, shove, stomp).
- `scripts/items.gd` — every item in one table (stack size, use time, effect text).
- `scripts/inventory.gd` — `Inventory`: slots of stacks; add, remove, merge/swap, transfer.
- `scripts/lootable.gd` — `Lootable`: cupboards, fridges, car boots, shelves, bodies and dropped bags; seeded loot tables.
- `scripts/inventory_ui.gd` — `InventoryUI`: the inventory screen (pockets, backpack, and whatever you opened).
- `scripts/clock.gd` — autoload `Clock`: time of day (16-minute days), night factor, dawn, sleeping.
- `scripts/safe_house.gd` — `SafeHouse`: the room by the start with a door, stove, bed and rain barrel.
- `scripts/save_game.gd` — `SaveGame`: saving on sleep, loading at start (`user://save_v1.json`).
- `scripts/builder.gd` — `Builder`: walls, doors, houses, blocks, searchable spots, spawns, nav mesh (town, camp, Marrow Bay).
- `scripts/city.gd`, `city_larkfield.gd`, `city_marrow.gd` — the two places, their safe houses, exits and arrivals.
- `scripts/raiders.gd` — `Raiders`: the camp, its guards, and the raid (truck drives out, theft, escape).
- `scripts/junk_wreck.gd` — `JunkWreck`: hand over 20 scrap, a battery and two wheels, then rebuild.
- `scripts/companion.gd` — `Companion`: Rafa.
- `scripts/player_input.gd` — `PlayerInput`: input for one local player (player 2 reads their own controller).
- `scripts/story.gd` — `Story`: story beats, Rafa's tips, the wave, the endings.
- `tests/step4_8_runner.tscn` — steps 4–8 tests: raids and theft, the junk wreck, co-op, Rafa, travel and Marrow Bay, winter, the story.
- `tests/step3b_runner.tscn` — step 3b tests: clock, night senses, torch, door, stove, barrel, sleeping, save/load, waking after death.
- `tests/step3_runner.tscn` — step 3a tests: storage rules, using items, hunger/water timing, sickness, fuel, searching, the Rig's boot, death and bags.
- `tests/capture.tscn` — renders the real scene at scripted moments and saves screenshots.

## Controls
| | Controller | Keyboard + mouse |
|---|---|---|
| Move / look | Left / right stick | WASD / mouse |
| Sprint | L3 | Shift |
| Crouch (toggle) | Circle / B | Ctrl |
| Jump | Cross / A | Space |
| Swing pipe | R2 | Left click |
| Shove | L2 | Right click |
| Throw bottle | R1 | G |
| Interact: doors, get in/out of the Rig, open the Rig's boot | Square / X | E or F |
| Search (hold) | Square / X | E or F |
| Inventory | Share / Back or D-pad up | I |
| Eat / drink / bandage | D-pad left / right / down | 1 / 2 / 3 |
| Torch | R3 | L |
| Player 2 joins / leaves | Options / Start on a second controller / hold it | Tuning panel: "Player 2: join on a controller" |
| Driving | as step 1 (R2/L2, stick, Cross handbrake, Triangle reset, Circle camera) | as step 1 |
| Tuning panel | Options / Start | Tab / Esc |

## Tests
```
godot --headless --path . res://tests/test_runner.tscn --fixed-fps 120
godot --headless --path . res://tests/step2_runner.tscn --fixed-fps 120
godot --headless --path . res://tests/step3_runner.tscn --fixed-fps 120
godot --headless --path . res://tests/step3b_runner.tscn --fixed-fps 120
godot --headless --path . res://tests/step4_8_runner.tscn --fixed-fps 120
```
On a Mac `godot` is `/Applications/Godot.app/Contents/MacOS/Godot`.
