class_name Corpse
extends RigidBody3D
## A dead infected: a physical body that falls, tumbles and can be pushed by the
## car, and can be searched for loot. Stays in the world. Oldest corpses are removed
## past MAX_CORPSES to keep the frame rate steady.

const MAX_CORPSES := 40

var kind := "shambler"
var skin := Color(0.47, 0.52, 0.45)
var cloth := Color(0.33, 0.31, 0.28)
var crawler := false

func _ready() -> void:
	add_to_group("corpse")
	collision_layer = Layers.CORPSE
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CORPSE | Layers.VEHICLES
	mass = 60.0
	linear_damp = 0.3
	angular_damp = 1.2
	var sm := StandardMaterial3D.new()
	sm.albedo_color = skin.darkened(0.2)
	var cm := StandardMaterial3D.new()
	cm.albedo_color = cloth.darkened(0.2)
	_part(Vector3(0.44, 0.6, 0.26), Vector3(0, 1.17, 0), cm)
	_part(Vector3(0.36, 0.86, 0.2), Vector3(0, 0.43, 0), cm)
	_part(Vector3(0.26, 0.26, 0.26), Vector3(0, 1.6, 0), sm)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.9, 0)
	var loot := Lootable.new()
	loot.kind = "raider" if kind == "raider" else "body"
	loot.position = Vector3(0, 0.9, 0)
	add_child(loot)
	var all := get_tree().get_nodes_in_group("corpse")
	if all.size() > MAX_CORPSES:
		all[0].queue_free()

func _part(size: Vector3, pos: Vector3, mat: Material) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = pos
	add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	add_child(mi)
