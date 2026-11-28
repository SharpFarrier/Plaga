class_name Door
extends AnimatableBody3D
## A hinged door. Interact (Square/X or E) to open or close it. Opening and closing
## makes a little noise. The infected can't open doors, so a closed door keeps them out.
## `axis` = which way the wall runs ("x" or "z"); the node sits at the doorway centre.

const WIDTH := 1.2
const HEIGHT := 2.15
const OPEN_DEG := 100.0

var axis := "x"
var is_open := false
var _hinge: Node3D
var _angle := 0.0

func _ready() -> void:
	collision_layer = Layers.WORLD
	collision_mask = 0
	sync_to_physics = true
	set_meta("door", self)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(WIDTH, HEIGHT, 0.08) if axis == "x" else Vector3(0.08, HEIGHT, WIDTH)
	cs.shape = sh
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sh.size
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.45, 0.32, 0.22)
	m.roughness = 0.8
	bm.material = m
	mi.mesh = bm
	# shape and mesh are offset so the body rotates around its hinge edge
	var off := Vector3(WIDTH / 2.0, HEIGHT / 2.0, 0) if axis == "x" else Vector3(0, HEIGHT / 2.0, WIDTH / 2.0)
	cs.position = off
	mi.position = off
	add_child(cs)
	add_child(mi)
	# move the node so the hinge sits on the doorway's edge
	if axis == "x":
		position.x -= WIDTH / 2.0
	else:
		position.z -= WIDTH / 2.0

func toggle() -> void:
	is_open = not is_open
	NoiseBus.emit_kind(global_position, "door")

func _physics_process(dt: float) -> void:
	var target := deg_to_rad(OPEN_DEG) if is_open else 0.0
	if absf(_angle - target) > 0.001:
		_angle = move_toward(_angle, target, dt * 4.0)
		rotation.y = _angle
