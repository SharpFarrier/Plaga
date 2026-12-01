class_name City
extends Node3D
## A place you can be: Larkfield (where you start) or Marrow Bay (step 7). Each has a
## safe house, its own searchable places and infected, and road exits to other places.
## Only one city is loaded at a time; the game scene keeps what you left behind.

var id := ""
var title := ""
var safe_house: SafeHouse
var raiders: Raiders = null
var junk: JunkWreck = null
var town: Town = null
var arena: Arena = null
## Road exits: {pos: Vector3, radius: float, to: String, label: String, flag: String}
## (`flag` = a story flag that must be set before this road opens; "" = always open).
var exits: Array = []
## Where you arrive coming from another city: {from_id: Transform3D}.
var arrive := {}
## Where the Outrider waits when this city is built fresh.
var outrider_xf := Transform3D()

## Build everything. `main` is the game scene.
func build(_main: Node) -> void:
	pass

func bake() -> void:
	pass

## A big flat ground with the grid texture.
func ground(half: float, color := Color(0.46, 0.48, 0.5)) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = Layers.WORLD
	b.collision_mask = 0
	b.add_to_group("navsource")
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(half * 2.0, 1, half * 2.0)
	cs.shape = sh
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sh.size
	var m := StandardMaterial3D.new()
	m.albedo_texture = Arena._grid_texture()
	m.albedo_color = Color(color.r / 0.46, color.g / 0.48, color.b / 0.5)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.1, 0.1, 0.1)
	m.roughness = 1.0
	m.metallic_specular = 0.0
	bm.material = m
	mi.mesh = bm
	b.add_child(mi)
	b.position = Vector3(0, -0.5, 0)
	b.name = "Ground"
	add_child(b)
	return b
