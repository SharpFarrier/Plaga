class_name Builder
extends Node3D
## Shared grey-box building kit: walls (with door gaps), doors, houses, cupboards and
## other searchable spots, infected spawns, and a navigation mesh for the infected.
## The town, the raider camp and the second city are all built with it.

var nav: NavigationRegion3D
var doors: Array = []

## A navigation region baked from everything in group "navsource" inside `aabb`.
func make_nav(aabb: AABB, cell := 0.25) -> void:
	nav = NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = Layers.WORLD
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = &"navsource"
	nm.cell_size = cell
	nm.cell_height = 0.25
	nm.agent_radius = 0.25 if cell <= 0.25 else cell
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.5
	nm.filter_baking_aabb = aabb
	nav.navigation_mesh = nm
	add_child(nav)

func bake_nav() -> void:
	if nav:
		nav.bake_navigation_mesh(false)

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m

func _wall(size: Vector3, pos: Vector3, color := Color(0.62, 0.6, 0.56)) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = Layers.WORLD
	b.collision_mask = 0
	b.add_to_group("navsource")
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = _mat(color)
	mi.mesh = bm
	b.add_child(mi)
	b.position = pos - global_position
	add_child(b)
	return b

## A wall along X or Z with a door-sized gap. `axis` "x" = wall runs along X.
func _wall_with_gap(axis: String, start: float, end: float, fixed: float, gap_center: float, gap_w := 1.3, h := 3.0, th := 0.3, color := Color(0.62, 0.6, 0.56)) -> void:
	for seg in [[start, gap_center - gap_w / 2.0], [gap_center + gap_w / 2.0, end]]:
		var len_s: float = seg[1] - seg[0]
		if len_s <= 0.01:
			continue
		var mid: float = (seg[0] + seg[1]) / 2.0
		if axis == "x":
			_wall(Vector3(len_s, h, th), Vector3(mid, h / 2.0, fixed), color)
		else:
			_wall(Vector3(th, h, len_s), Vector3(fixed, h / 2.0, mid), color)
	var lh := h - 2.2
	if lh > 0.05:
		if axis == "x":
			_wall(Vector3(gap_w, lh, th), Vector3(gap_center, 2.2 + lh / 2.0, fixed), color)
		else:
			_wall(Vector3(th, lh, gap_w), Vector3(fixed, 2.2 + lh / 2.0, gap_center), color)

## A cupboard or fridge box with a lootable in front of it.
func _cupboard(at: Vector3, kind: String) -> void:
	var h := 1.8 if kind == "fridge" else 0.9
	var col := Color(0.86, 0.87, 0.86) if kind == "fridge" else Color(0.55, 0.42, 0.28)
	_wall(Vector3(0.9, h, 0.6), at + Vector3(0, h / 2.0, 0), col)
	_loot(at + Vector3(0, 0.9, 0), kind)

func _loot(at: Vector3, kind: String) -> Lootable:
	var l := Lootable.new()
	l.kind = kind
	l.position = at - global_position
	add_child(l)
	return l

func _door(hinge: Vector3, axis: String) -> Door:
	var d := Door.new()
	d.axis = axis
	d.position = hinge - global_position
	add_child(d)
	doors.append(d)
	return d

## A one-room house: w (x) by d (z), door in the middle of one side
## ("n" = -Z, "s" = +Z, "e" = +X, "w" = -X), searchable spots along the walls.
func house(c: Vector3, w: float, d: float, door_side: String, loot: Array, color := Color(0.64, 0.6, 0.55), with_door := true) -> void:
	var x0 := c.x - w / 2.0
	var x1 := c.x + w / 2.0
	var z0 := c.z - d / 2.0
	var z1 := c.z + d / 2.0
	for side in ["n", "s", "e", "w"]:
		var axis := "x" if side in ["n", "s"] else "z"
		var fixed: float = {"n": z0, "s": z1, "e": x1, "w": x0}[side]
		var a0 := x0 if axis == "x" else z0
		var a1 := x1 if axis == "x" else z1
		if side == door_side:
			var mid := (a0 + a1) / 2.0
			_wall_with_gap(axis, a0, a1, fixed, mid, 1.3, 3.0, 0.3, color)
			if with_door:
				_door(Vector3(mid, 0, fixed) if axis == "x" else Vector3(fixed, 0, mid), axis)
		else:
			var len_s := a1 - a0 + 0.3
			if axis == "x":
				_wall(Vector3(len_s, 3.0, 0.3), Vector3((a0 + a1) / 2.0, 1.5, fixed), color)
			else:
				_wall(Vector3(0.3, 3.0, len_s), Vector3(fixed, 1.5, (a0 + a1) / 2.0), color)
	var roof := _wall(Vector3(w + 0.6, 0.25, d + 0.6), Vector3(c.x, 3.1, c.z), color.darkened(0.35))
	roof.remove_from_group("navsource")
	# searchable spots in the corners away from the door
	var corners := [Vector3(x0 + 0.9, 0, z0 + 0.8), Vector3(x1 - 0.9, 0, z0 + 0.8), Vector3(x0 + 0.9, 0, z1 - 0.8), Vector3(x1 - 0.9, 0, z1 - 0.8)]
	for i in mini(loot.size(), corners.size()):
		_cupboard(corners[i], loot[i])

## A solid block (a building you can't enter).
func block(c: Vector3, size: Vector3, color := Color(0.55, 0.56, 0.58)) -> void:
	_wall(size, c + Vector3(0, size.y / 2.0, 0), color)

func spawn(kind: String, pos: Vector3) -> Infected:
	var inf := Infected.new()
	inf.kind = kind
	add_child(inf)
	inf.global_position = pos + Vector3(0, 0.1, 0)
	return inf

## Spawn a plan of [kind, position] pairs; in winter the wave adds more of them.
func spawn_plan(plan: Array, origin := Vector3.ZERO) -> void:
	var extra := Clock.is_winter()
	var i := 0
	for p in plan:
		spawn(p[0], origin + p[1])
		if extra and i % 2 == 0:
			spawn("runner" if i % 4 == 0 else "shambler", origin + p[1] + Vector3(1.6, 0, 1.2))
		i += 1

func paint_strip(c: Vector3, size: Vector2, color := Color(0.3, 0.31, 0.33)) -> void:
	var road := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	pm.material = _mat(color)
	road.mesh = pm
	road.position = c + Vector3(0, 0.012, 0) - global_position
	add_child(road)
