class_name CityLarkfield
extends City
## Larkfield: where the game starts. The open ground around the start (the old test
## arena), the town block, the safe house, the raiders' camp to the east, a junk wreck
## on the road, and the road north out of town toward Marrow Bay.

const JUNK_AT := Vector3(-62, 0, -128)
const EXIT := Vector3(Arena.ROAD_X, 0, -270)

func _init() -> void:
	id = "larkfield"
	title = "Larkfield"

func build(main: Node) -> void:
	arena = Arena.new()
	arena.name = "Arena"
	add_child(arena)
	town = Town.new()
	town.name = "Town"
	add_child(town)
	# the road from the town street north through the gap in the wall
	var road := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(9, 116)
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.3, 0.31, 0.33)
	pm.material = rm
	road.mesh = pm
	road.position = Vector3(Arena.ROAD_X, 0.012, -226)
	add_child(road)
	safe_house = SafeHouse.new()
	safe_house.name = "SafeHouse"
	add_child(safe_house)
	junk = JunkWreck.new()
	junk.name = "JunkWreck"
	junk.position = JUNK_AT
	junk.rotation.y = 0.4
	add_child(junk)
	raiders = Raiders.new()
	raiders.name = "Raiders"
	raiders.main = main
	add_child(raiders)
	exits = [{"pos": EXIT, "radius": 10.0, "to": "marrow", "label": "Marrow Bay", "flag": ""}]
	# arriving back from Marrow Bay: just inside the wall, heading south into town
	arrive = {"marrow": Transform3D(Basis(Vector3.UP, PI), Vector3(Arena.ROAD_X, 1.0, -248))}
	outrider_xf = Transform3D(Basis.IDENTITY, Vector3(-6, 1.0, 1.0))

func bake() -> void:
	town.bake_nav()
