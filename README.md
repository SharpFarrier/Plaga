# Plaga

Survival on foot and behind the wheel in a world emptied by the infected. Solo, with drop-in split-screen co-op. Godot 4.6.3, native Mac and iPad.

Concept doc: Wasteland Run — Game Concept (claude.ai artifact).

## Status: Step 1 — the car
The Rig's driving physics ported from the browser prototype (SharpFarrier/heist) and verified against it.

| Step | What | Status |
|---|---|---|
| 1 | The car in Godot (physics, chase camera, tuning, test arena) | done |
| 2 | On foot meets the car (first-person, enter/exit, infected by sight and sound) | next |
| 3 | One full day (base, nearby run, storage, death, hunger and water) | |
| 4 | The Rig at risk (stash, theft, raider camp) | |

## Layout
- `scripts/vehicle.gd` — `RaycastVehicle`: raycast suspension, slip-angle tyres, friction circle, steering assist, traction control, gearbox, extra gravity, air control. Car faces -Z.
- `scripts/tune.gd` — autoload `Tune`: every driving-feel number + slider definitions; saved to `user://tuning_v1.json`.
- `scripts/controls.gd` — autoload `Controls`: controller + keyboard driving input, actions registered in code, rumble.
- `scripts/arena.gd` — grey test arena (same layout as the prototype).
- `scripts/chase_camera.gd` — chase / far / bonnet camera, speed FOV, crash shake.
- `scripts/hud.gd` — speedometer, info chips, stuck hint, tuning panel.
- `scripts/main.gd` + `scenes/main.tscn` — the test scene.
- `tests/test_runner.tscn` — headless physics tests + parity table vs the prototype.
- `tests/capture.tscn` — renders the real scene on a scripted drive and saves screenshots.

## Controls
| | Controller | Keyboard |
|---|---|---|
| Accelerate | R2 / RT | W / Up |
| Brake, reverse | L2 / LT | S / Down |
| Steer | Left stick | A D / Left Right |
| Handbrake | Cross / A or R1 | Space / Shift |
| Reset car | Triangle / Y | R |
| Camera | Circle / B | C |
| Tuning panel | Options / Start | Tab / Esc |
| Reset props | Share / Back | P |

## Tests
```
godot --headless --path . res://tests/test_runner.tscn --fixed-fps 120
```
On a Mac `godot` is `/Applications/Godot.app/Contents/MacOS/Godot`.
