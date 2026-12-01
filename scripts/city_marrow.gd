class_name CityMarrow
extends City
## Marrow Bay (step 7): a bigger place north of Larkfield, laid out along one road.
## You arrive from the south. Going north it gets harder:
##   Outskirts (easy)   — a few houses, a few shamblers, the safe house by the road in
##   Suburbs (medium)   — two rows of houses; watchers on the corners, runners inside
##   Downtown (hard)    — tall blocks, shops to search, crowds in the street
##   Northgate Depot    — the prize: a fenced supply depot full of fuel, food and parts,
##                        and the most infected in the city. The radio signal comes from here.
## A road east of the depot leads to Halvern, once you know to go there (step 8).

const HALF := 400.0
const NAV_AABB := AABB(Vector3(-70, -2, -330), Vector3(140, 8, 560))
const DEPOT := Vector3(0, 0, -285)
const HALVERN_EXIT := Vector3(70, 0, -330)

var b: Builder

func _init() -> void:
	id = "marrow"
	title = "Marrow Bay"

func build(_main: Node) -> void:
	ground(HALF, Color(0.44, 0.45, 0.43))
	b = Builder.new()
	b.name = "Streets"
	add_child(b)
	b.make_nav(NAV_AABB, 0.3)
	# the main road, south to north, and the turn-off to Halvern
	b.paint_strip(Vector3(0, 0, 16), Vector2(10, 568))
	b.paint_strip(Vector3(37, 0, -260), Vector2(66, 8))
	b.paint_strip(Vector3(70, 0, -296), Vector2(8, 72))
	safe_house = SafeHouse.new()
	safe_house.center = Vector3(24, 0, 246)
	safe_house.name = "SafeHouse"
	add_child(safe_house)
	_outskirts()
	_suburbs()
	_downtown()
	_depot()
	exits = [
		{"pos": Vector3(0, 0, 312), "radius": 10.0, "to": "larkfield", "label": "Larkfield", "flag": ""},
		{"pos": HALVERN_EXIT, "radius": 10.0, "to": "halvern", "label": "Halvern", "flag": "radio"},
	]
	arrive = {"larkfield": Transform3D(Basis.IDENTITY, Vector3(-3, 1.0, 285))}
	outrider_xf = Transform3D(Basis.IDENTITY, Vector3(-8, 1.0, 262))

func bake() -> void:
	b.bake_nav()

func _outskirts() -> void:
	b.house(Vector3(-26, 0, 190), 10, 8, "e", ["cupboard", "fridge", "cupboard"])
	b.house(Vector3(28, 0, 160), 10, 8, "w", ["cupboard", "cupboard"])
	b.house(Vector3(-30, 0, 125), 10, 8, "e", ["fridge", "cupboard", "cupboard"])
	b.house(Vector3(30, 0, 105), 9, 8, "w", ["cupboard", "fridge"])
	b._wall(Vector3(1.9, 1.3, 4.4), Vector3(-6, 0.65, 140), Color(0.36, 0.33, 0.3))
	b._loot(Vector3(-6, 0.9, 142.6), "car")
	b.spawn_plan([["shambler", Vector3(-12, 0, 175)], ["shambler", Vector3(14, 0, 130)],
		["shambler", Vector3(-20, 0, 110)], ["watcher", Vector3(20, 0, 95)]])

func _suburbs() -> void:
	var zs := [50.0, 20.0, -10.0, -40.0]
	for i in zs.size():
		var z: float = zs[i]
		b.house(Vector3(-24, 0, z), 10, 9, "e", ["cupboard", "fridge", "cupboard"] if i % 2 == 0 else ["cupboard", "cupboard"])
		b.house(Vector3(24, 0, z), 10, 9, "w", ["fridge", "cupboard"] if i % 2 == 0 else ["cupboard", "cupboard", "fridge"])
	b._wall(Vector3(4.4, 1.3, 1.9), Vector3(6, 0.65, 5), Color(0.3, 0.34, 0.36))
	b._loot(Vector3(8.6, 0.9, 5), "car")
	b._wall(Vector3(1.9, 1.3, 4.4), Vector3(-7, 0.65, -55), Color(0.4, 0.3, 0.28))
	b._loot(Vector3(-7, 0.9, -52.4), "car")
	b.spawn_plan([
		["shambler", Vector3(-6, 0, 40)], ["shambler", Vector3(4, 0, 35)], ["shambler", Vector3(-3, 0, 12)],
		["shambler", Vector3(7, 0, -5)], ["shambler", Vector3(-8, 0, -25)], ["shambler", Vector3(5, 0, -30)],
		["shambler", Vector3(2, 0, -48)], ["shambler", Vector3(-4, 0, -62)],
		["watcher", Vector3(-15, 0, 62)], ["watcher", Vector3(15, 0, -52)],
		["runner", Vector3(-24, 0, 20)], ["runner", Vector3(24, 0, -10)], ["runner", Vector3(24, 0, 50)],
	])

func _downtown() -> void:
	# tall blocks either side of the road, with cross streets at z -135 and -195
	var col := Color(0.52, 0.53, 0.56)
	for side in [-1.0, 1.0]:
		b.block(Vector3(side * 26, 0, -110), Vector3(30, 14, 22), col)
		b.block(Vector3(side * 30, 0, -165), Vector3(22, 20, 34), col.darkened(0.1))
		b.block(Vector3(side * 28, 0, -225), Vector3(26, 11, 30), col.lightened(0.05))
	# shops you can go into
	b.house(Vector3(-16, 0, -143), 12, 8, "e", ["store", "store", "store"], Color(0.7, 0.62, 0.5))
	b.house(Vector3(16, 0, -187), 12, 8, "w", ["store", "store", "fridge"], Color(0.62, 0.66, 0.58))
	b.house(Vector3(-16, 0, -203), 12, 8, "e", ["store", "store"], Color(0.66, 0.58, 0.6))
	for p in [Vector3(-5, 0, -125), Vector3(6, 0, -170), Vector3(-4, 0, -240)]:
		b._wall(Vector3(1.9, 1.3, 4.4), p + Vector3(0, 0.65, 0), Color(0.36, 0.33, 0.3))
		b._loot(p + Vector3(0, 0.9, 2.6), "car")
	b.spawn_plan([
		["shambler", Vector3(-3, 0, -100)], ["shambler", Vector3(4, 0, -105)], ["shambler", Vector3(0, 0, -118)],
		["shambler", Vector3(-6, 0, -132)], ["shambler", Vector3(5, 0, -140)], ["shambler", Vector3(2, 0, -155)],
		["shambler", Vector3(-4, 0, -168)], ["shambler", Vector3(7, 0, -180)], ["shambler", Vector3(-2, 0, -196)],
		["shambler", Vector3(3, 0, -210)], ["shambler", Vector3(-6, 0, -222)], ["shambler", Vector3(4, 0, -235)],
		["runner", Vector3(-16, 0, -143)], ["runner", Vector3(16, 0, -187)], ["runner", Vector3(-16, 0, -203)],
		["runner", Vector3(0, 0, -250)],
		["watcher", Vector3(-9, 0, -95)], ["watcher", Vector3(9, 0, -195)],
	])

func _depot() -> void:
	var c := DEPOT
	var fence := Color(0.5, 0.52, 0.5)
	# fenced yard 50 x 34, gate in the middle of the south side
	b._wall(Vector3(50, 2.6, 0.4), c + Vector3(0, 1.3, -17), fence)
	b._wall(Vector3(0.4, 2.6, 34), c + Vector3(-25, 1.3, 0), fence)
	b._wall(Vector3(0.4, 2.6, 34), c + Vector3(25, 1.3, 0), fence)
	b._wall(Vector3(21, 2.6, 0.4), c + Vector3(-14.5, 1.3, 17), fence)
	b._wall(Vector3(21, 2.6, 0.4), c + Vector3(14.5, 1.3, 17), fence)
	# the warehouse: shelves of supplies and the strongbox with the radio
	b.house(c + Vector3(0, 0, -5), 24, 14, "s", [], Color(0.6, 0.6, 0.56))
	for x in [-9.0, -3.0, 3.0, 9.0]:
		b._wall(Vector3(1.0, 2.0, 0.6), c + Vector3(x, 1.0, -11), Color(0.45, 0.4, 0.32))
		b._loot(c + Vector3(x, 0.9, -10.2), "depot")
	b._wall(Vector3(0.8, 0.6, 0.6), c + Vector3(10, 0.3, -2), Color(0.25, 0.27, 0.3))
	b._loot(c + Vector3(10, 0.9, -1.2), "strongbox")
	# fuel drums in the yard
	b._wall(Vector3(2.0, 1.1, 1.0), c + Vector3(-18, 0.55, 10), Color(0.7, 0.25, 0.2))
	b._loot(c + Vector3(-18, 0.9, 11.2), "crate")
	b.spawn_plan([
		["shambler", Vector3(-10, 0, 8)], ["shambler", Vector3(-4, 0, 11)], ["shambler", Vector3(6, 0, 9)],
		["shambler", Vector3(14, 0, 12)], ["shambler", Vector3(-16, 0, 4)], ["shambler", Vector3(18, 0, 3)],
		["shambler", Vector3(0, 0, 22)], ["shambler", Vector3(-6, 0, 25)],
		["runner", Vector3(-6, 0, -6)], ["runner", Vector3(4, 0, -4)], ["runner", Vector3(8, 0, -8)], ["runner", Vector3(-9, 0, -2)],
		["watcher", Vector3(-22, 0, 14)], ["watcher", Vector3(22, 0, -14)],
	], c)
