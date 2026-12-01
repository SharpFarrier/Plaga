extends Node
## Renders the real game scene and saves screenshots at scripted moments.
## Run with a display:  godot --path . res://tests/capture.tscn

var main: Node3D
var t := 0.0
var step := 0
const C := Town.CENTER

func _ready() -> void:
	Tune.values = Tune.DEFAULTS.duplicate()
	Companion.enabled = false   # these tests are about you alone
	Raiders.enabled = false
	SaveGame.path = "user://test_no_save.json"   # never load a real save in tests
	SaveGame.erase()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	main.set_physics_process(false)   # we drive the player instead of the keyboard

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tests/shot_%s.png" % name)
	print("saved ", name)

func _idle() -> Dictionary:
	return {"move": Vector2.ZERO, "look": Vector2.ZERO, "sprint": false, "crouch_pressed": false,
		"jump": false, "attack": false, "shove": false, "throw": false}

func _physics_process(dt: float) -> void:
	t += dt
	var p: PlayerFP = main.player
	var inp := _idle()
	if step == 0 and t > 0.5:
		# street, facing the shambler group
		p.global_position = C + Vector3(-2, 0.05, 32)
		p.rotation.y = deg_to_rad(-35)
		step = 1
	elif step == 2 and t > 2.6:
		inp.attack = true
		step = 3
	elif step == 4 and t > 3.6:
		# inside the house, west room, looking at the inner doorway
		p.global_position = C + Vector3(-4.5, 0.05, 2.5)
		p.rotation.y = deg_to_rad(-60)
		step = 5
	elif step == 6 and t > 4.6:
		main.enter_car()
		step = 7
	if main.on_foot:
		p.control(dt, inp)

func _process(_dt: float) -> void:
	if step == 1 and t > 2.4:
		step = 2
		await _shot("street")
	elif step == 3 and t > 2.75:
		step = 4
		await _shot("swing")
	elif step == 5 and t > 4.4:
		step = 6
		await _shot("house")
	elif step == 7 and t > 5.4:
		step = 8
		await _shot("rig")
		get_tree().quit()
