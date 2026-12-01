class_name JunkWreck
extends StaticBody3D
## An abandoned car on the road between the start and the town. Bring it 20 scrap,
## a car battery and two wheels (press Interact at it to hand over what you carry),
## then hold Interact to rebuild it. It becomes a drivable truck with 24 slots of
## storage: a new Rig if raiders took yours. Comes back with 3 L of fuel.

const NEEDS := {"scrap": 20, "battery": 1, "wheel": 2}
const REBUILD_TIME := 4.0

var have := {"scrap": 0, "battery": 0, "wheel": 0}
var restored := false

func _ready() -> void:
	collision_layer = Layers.WORLD
	collision_mask = 0
	add_to_group("junk")
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(1.85, 1.1, 4.3)
	cs.shape = sh
	cs.position.y = 0.55
	add_child(cs)
	var rust := StandardMaterial3D.new()
	rust.albedo_color = Color(0.5, 0.32, 0.2)
	rust.roughness = 1.0
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.15, 0.14, 0.13)
	_box(Vector3(1.8, 0.45, 4.3), Vector3(0, 0.45, 0), rust)
	_box(Vector3(1.5, 0.42, 2.0), Vector3(0, 0.88, 0.15), dark)
	for p in [Vector3(-0.7, 0.15, -1.3), Vector3(0.7, 0.15, -1.3), Vector3(-0.7, 0.15, 1.3), Vector3(0.7, 0.15, 1.3)]:
		_box(Vector3(0.35, 0.3, 0.35), p, dark)       # on blocks, no wheels

func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	add_child(mi)

func complete() -> bool:
	for k in NEEDS:
		if have[k] < NEEDS[k]:
			return false
	return true

func status() -> String:
	return "scrap %d/20 · battery %d/1 · wheels %d/2" % [have.scrap, have.battery, have.wheel]

## Hand over whatever the player carries that the wreck still needs. Returns how
## many items went in.
func deposit(p: PlayerFP) -> int:
	var n := 0
	for k in NEEDS:
		var want: int = NEEDS[k] - have[k]
		for inv in [p.pockets, p.backpack]:
			if want <= 0:
				break
			var took: int = inv.remove(k, want)
			have[k] += took
			want -= took
			n += took
	return n

## Turn into a drivable truck. Returns the new vehicle (the caller adds it to the world).
func rebuild() -> RaycastVehicle:
	var v := RaycastVehicle.new()
	v.configure("junk")
	v.uid = "junk_1"
	v.add_to_group("vehicles")
	v.transform = Transform3D(global_transform.basis, global_position + Vector3(0, 1.0, 0))
	restored = true
	return v
