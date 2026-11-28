extends Node
## Renders the real game scene and saves screenshots along a scripted drive.
## Run with a display:  godot --path . res://tests/capture.tscn
## (In CI here: xvfb-run + the OpenGL renderer.)

var main: Node3D
var t := 0.0
var shots := [1.0, 4.5, 6.6, 8.4]
var taken := 0

func _ready() -> void:
	Tune.values = Tune.DEFAULTS.duplicate()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	main.set_physics_process(false) # we drive instead of the keyboard

func _physics_process(dt: float) -> void:
	t += dt
	var car: RaycastVehicle = main.car
	var inp := {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": false}
	if t > 0.5 and t < 5.0:
		inp.throttle = 1.0
	elif t >= 5.0 and t < 7.5:
		inp.throttle = 0.4
		inp.steer = 1.0
		inp.handbrake = t < 5.7
	elif t >= 7.5:
		inp.throttle = 0.8
		inp.steer = -0.3
	car.input = inp

func _process(_dt: float) -> void:
	if taken < shots.size() and t >= shots[taken]:
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png("res://tests/shot_%d.png" % taken)
		print("saved shot ", taken, " at t=", "%.1f" % t, " speed ", "%.0f" % (main.car.speed * 3.6), " km/h")
		taken += 1
		if taken == shots.size():
			get_tree().quit()
