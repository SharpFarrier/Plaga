class_name SafeHouse
extends Node3D
## The safe house by the start: one room with a door (the infected can't open doors),
## a stove to boil dirty water, a bed to sleep through the night (sleeping saves),
## and a rain barrel outside that collects dirty water every morning.
## The door faces east, toward where the Rig is parked.

const CENTER := Vector3(-22, 0, -8)    # Larkfield's
## Where this one stands (each city has its own).
var center := CENTER
const W := 8.0      # along X
const D := 6.0      # along Z

var door: Door
var stove: Node3D
var bed: Node3D
var barrel: Lootable

func _ready() -> void:
	var c := center
	var x0 := c.x - W / 2.0
	var x1 := c.x + W / 2.0
	var z0 := c.z - D / 2.0
	var z1 := c.z + D / 2.0
	var wall := Color(0.7, 0.66, 0.58)
	_wall(Vector3(W + 0.3, 3, 0.3), Vector3(c.x, 1.5, z0), wall)
	_wall(Vector3(W + 0.3, 3, 0.3), Vector3(c.x, 1.5, z1), wall)
	_wall(Vector3(0.3, 3, D), Vector3(x0, 1.5, c.z), wall)
	# east wall with the door gap
	var gap := 1.3
	var seg := (D - gap) / 2.0
	_wall(Vector3(0.3, 3, seg), Vector3(x1, 1.5, z0 + seg / 2.0), wall)
	_wall(Vector3(0.3, 3, seg), Vector3(x1, 1.5, z1 - seg / 2.0), wall)
	_wall(Vector3(0.3, 0.8, gap), Vector3(x1, 2.6, c.z), wall)
	_wall(Vector3(W + 0.6, 0.25, D + 0.6), Vector3(c.x, 3.12, c.z), Color(0.36, 0.42, 0.4))
	# a warm lamp inside so it reads as home at night
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.78, 0.5)
	lamp.light_energy = 1.2
	lamp.omni_range = 7.0
	lamp.position = c + Vector3(0, 2.6, 0)
	add_child(lamp)

	door = Door.new()
	door.axis = "z"
	door.position = Vector3(x1, 0, c.z)
	add_child(door)

	stove = _thing(Vector3(0.9, 0.9, 0.7), Vector3(x0 + 0.6, 0.45, z0 + 0.6), Color(0.3, 0.31, 0.33), "stove")
	var flame := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(0.5, 0.03, 0.4)
	var em := StandardMaterial3D.new()
	em.albedo_color = Color(1, 0.5, 0.2)
	em.emission_enabled = true
	em.emission = Color(1, 0.45, 0.15)
	em.emission_energy_multiplier = 1.5
	fm.material = em
	flame.mesh = fm
	flame.position = Vector3(0, 0.46, 0)
	stove.add_child(flame)

	bed = _thing(Vector3(1.0, 0.5, 2.1), Vector3(x0 + 0.8, 0.25, z1 - 1.3), Color(0.55, 0.6, 0.72), "bed")

	barrel = Lootable.new()
	barrel.kind = "barrel"
	barrel.position = Vector3(x1 + 1.2, 0.6, z1 + 0.9)
	add_child(barrel)
	var bm := _mesh_cyl(0.4, 1.1, Color(0.25, 0.4, 0.55))
	bm.position = Vector3(0, -0.05, 0)
	barrel.add_child(bm)
	Clock.dawn.connect(refill_barrel)

## Where you wake up: beside the bed, facing the room.
func wake_transform() -> Transform3D:
	var p: Vector3 = bed.global_position + Vector3(1.0, -0.2, 0)
	return Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(p.x, 0.05, p.z))

## Every morning the barrel holds 2 dirty water again.
func refill_barrel() -> void:
	if is_instance_valid(barrel):
		var have := barrel.inv.count("dirty_water")
		if have < 2:
			barrel.inv.add("dirty_water", 2 - have)

func _thing(size: Vector3, pos: Vector3, color: Color, group: String) -> Node3D:
	var b := _wall(size, pos, color)
	b.add_to_group(group)
	return b

func _wall(size: Vector3, pos: Vector3, color: Color) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = Layers.WORLD
	b.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	bm.material = m
	mi.mesh = bm
	b.add_child(mi)
	b.position = pos
	add_child(b)
	return b

func _mesh_cyl(r: float, h: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	cm.material = m
	mi.mesh = cm
	return mi
