# Plaga

Survival on foot and behind the wheel in a world emptied by the infected. Solo, with drop-in split-screen co-op. Godot 4.6.3, native Mac and iPad.

## Status
| Step | What | Status |
|---|---|---|
| 1 | The car in Godot (physics, chase camera, tuning, test arena) | done |
| 2 | On foot meets the car (first person, get in/out, melee, noise, 3 infected types, a town block) | done |
| 2.1 | Combat feel (instant swings, hit-stop, shake, sound, reactions, knock-downs and stomps) | done |
| 3 | One full day (base, nearby run, storage, death, hunger and water) | next |
| 4 | The Rig at risk (stash, theft, raider camp) | |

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
| Interact: doors, get in/out of the Rig | Square / X | E or F |
| Driving | as step 1 (R2/L2, stick, Cross handbrake, Triangle reset, Circle camera) | as step 1 |
| Tuning panel | Options / Start | Tab / Esc |

## Tests
```
godot --headless --path . res://tests/test_runner.tscn --fixed-fps 120
godot --headless --path . res://tests/step2_runner.tscn --fixed-fps 120
```
On a Mac `godot` is `/Applications/Godot.app/Contents/MacOS/Godot`.
