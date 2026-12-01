class_name Arena
extends Node3D
## Grey test arena, same layout as the browser prototype: kicker ramps, a plateau,
## speed bumps + rumble strip, pillars, a drift ring, slalom cones, a crate pyramid,
## a barrel line and a long straight. Built in code so tests can use it headless.

const HALF := 260.0
const ROAD_X := -155.0      # the road north out of Larkfield passes the wall here

var props: Array = []   # [{body, home: Transform3D}]

func _ready() -> void:
	_build()

func _mat(c: Color, rough := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _static(shape: Shape3D, mesh: Mesh, pos: Vector3, rot := Vector3.ZERO, order := EULER_ORDER_YXZ) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = RaycastVehicle.LAYER_WORLD
	b.collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.8
	pm.bounce = 0.05
	b.physics_material_override = pm
	var cs := CollisionShape3D.new()
	cs.shape = shape
	b.add_child(cs)
	if mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		b.add_child(mi)
	b.transform = Transform3D(Basis.from_euler(rot, order), pos)
	add_child(b)
	return b

func _box(size: Vector3, pos: Vector3, color: Color, rot := Vector3.ZERO) -> StaticBody3D:
	var s := BoxShape3D.new()
	s.size = size
	var m := BoxMesh.new()
	m.size = size
	m.material = _mat(color)
	return _static(s, m, pos, rot)

## A slab tilted so its low edge sits on the ground at (x, z), rising along `yaw` (0 = toward +Z).
func _ramp(x: float, z: float, yaw: float, length: float, width: float, angle_deg: float, color := Color(0.36, 0.55, 0.94)) -> void:
	var a := deg_to_rad(angle_deg)
	var half_t := 0.4
	var half_l := length / 2.0
	var y := sin(a) * half_l - cos(a) * half_t
	var cx := x + sin(yaw) * cos(a) * half_l
	var cz := z + cos(yaw) * cos(a) * half_l
	_box(Vector3(width, half_t * 2.0, length), Vector3(cx, y, cz), color, Vector3(-a, yaw, 0))

func _build() -> void:
	# ground with a grid texture
	var gs := BoxShape3D.new()
	gs.size = Vector3((HALF + 20) * 2, 1, (HALF + 20) * 2)
	var gm := BoxMesh.new()
	gm.size = gs.size
	var gmat := StandardMaterial3D.new()
	gmat.albedo_texture = _grid_texture()
	gmat.uv1_triplanar = true
	gmat.uv1_scale = Vector3(0.1, 0.1, 0.1)
	gmat.roughness = 1.0
	gmat.metallic_specular = 0.0
	gmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	gm.material = gmat
	var ground := _static(gs, gm, Vector3(0, -0.5, 0))
	ground.name = "Ground"
	ground.add_to_group("navsource")

	var wall := Color(0.95, 0.71, 0.27)
	_box(Vector3(HALF * 2, 3, 2), Vector3(0, 1.5, HALF), wall)
	# north wall has a gap: the road out of Larkfield (x = ROAD_X)
	var gl := ROAD_X - 8.0 + HALF
	var gr := HALF - (ROAD_X + 8.0)
	_box(Vector3(gl, 3, 2), Vector3(-HALF + gl / 2.0, 1.5, -HALF), wall)
	_box(Vector3(gr, 3, 2), Vector3(HALF - gr / 2.0, 1.5, -HALF), wall)
	_box(Vector3(2, 3, HALF * 2), Vector3(HALF, 1.5, 0), wall)
	_box(Vector3(2, 3, HALF * 2), Vector3(-HALF, 1.5, 0), wall)

	# jump ramps (north)
	_ramp(0, 50, 0, 14, 9, 13)
	_ramp(30, 50, 0, 10, 7, 18, Color(0.9, 0.33, 0.31))
	_ramp(-35, 40, 0, 22, 12, 15)
	# plateau with ramps up and down (east)
	_box(Vector3(28, 3.5, 60), Vector3(120, 1.75, 0), Color(0.72, 0.77, 0.82))
	_ramp(120, -55.76, 0, 26, 28, 7.8)
	_ramp(120, 55.76, PI, 26, 28, 7.8)

	# speed bumps + rumble strip (south-west): capsules lying across the road
	for i in 10:
		_capsule(0.16, 12.0, Vector3(-100, 0.0, -40 - i * 7), Color(0.23, 0.25, 0.27))
	for i in 24:
		_capsule(0.09, 10.0, Vector3(-140, -0.02, -40 - i * 1.6), Color(0.9, 0.33, 0.31) if i % 2 else Color(0.96, 0.96, 0.96))

	# concrete pillars (crash test)
	for p in [Vector2(60, 120), Vector2(-60, 130), Vector2(0, 170), Vector2(140, 150), Vector2(-150, 120)]:
		_cylinder(1.6, 6.0, Vector3(p.x, 3, p.y), Color(0.6, 0.65, 0.69))
	_cylinder(1.2, 2.0, Vector3(-90, 1, 90), wall)                 # drift ring post
	_paint_ring(Vector3(-90, 0.01, 90), 24, 25)
	_paint_ring(Vector3(-90, 0.01, 90), 40, 41)
	_paint_strip(Vector3(200, 0.01, 0), Vector2(0.4, 480))
	_paint_strip(Vector3(215, 0.01, 0), Vector2(0.4, 480))

	# loose props
	for i in 12:
		_prop_cone(Vector3(50, 0.4, -30 - i * 13))
	for i in 16:
		var a := float(i) / 16.0 * TAU
		_prop_cone(Vector3(-90 + cos(a) * 32.5, 0.4, 90 + sin(a) * 32.5))
	var n := 0
	for row in 4:
		for c in 4 - row:
			_prop_box(Vector3(-40 + (c - (3 - row) / 2.0) * 1.25, 0.6 + row * 1.2, -60), 0.6, 35.0, Color(0.78, 0.55, 0.31) if n % 2 else Color(0.69, 0.48, 0.26))
			n += 1
	for i in 8:
		_prop_barrel(Vector3(10 + i * 2.2, 0.55, -110), Color(0.18, 0.5, 0.93) if i % 2 else Color(0.92, 0.34, 0.34))

func _capsule(radius: float, length: float, pos: Vector3, color: Color) -> void:
	var s := CapsuleShape3D.new()
	s.radius = radius
	s.height = length + radius * 2.0
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = s.height
	m.material = _mat(color, 0.6)
	_static(s, m, pos, Vector3(0, 0, PI / 2.0))

func _cylinder(radius: float, height: float, pos: Vector3, color: Color) -> void:
	var s := CylinderShape3D.new()
	s.radius = radius
	s.height = height
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = height
	m.material = _mat(color)
	_static(s, m, pos)

func _paint_ring(pos: Vector3, inner: float, outer: float) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	tm.rings = 96
	tm.material = _mat(Color(0.36, 0.55, 0.94))
	mi.mesh = tm
	mi.scale = Vector3(1, 0.02, 1)
	mi.position = pos
	add_child(mi)

func _paint_strip(pos: Vector3, size: Vector2) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	pm.material = _mat(Color(0.95, 0.71, 0.27))
	mi.mesh = pm
	mi.position = pos
	add_child(mi)

func _prop(shape: Shape3D, mesh: Mesh, pos: Vector3, mass_kg: float) -> void:
	var b := RigidBody3D.new()
	b.collision_layer = RaycastVehicle.LAYER_PROPS
	b.collision_mask = RaycastVehicle.LAYER_WORLD | RaycastVehicle.LAYER_VEHICLES | RaycastVehicle.LAYER_PROPS
	b.mass = mass_kg
	var cs := CollisionShape3D.new()
	cs.shape = shape
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	b.add_child(mi)
	b.position = pos
	add_child(b)
	props.append({"body": b, "home": Transform3D(Basis.IDENTITY, pos)})

func _prop_cone(pos: Vector3) -> void:
	var s := CylinderShape3D.new()
	s.radius = 0.22
	s.height = 0.8
	var m := CylinderMesh.new()
	m.top_radius = 0.02
	m.bottom_radius = 0.28
	m.height = 0.8
	m.material = _mat(Color(1, 0.48, 0.1), 0.5)
	_prop(s, m, pos, 4.0)

func _prop_box(pos: Vector3, half: float, mass_kg: float, color: Color) -> void:
	var s := BoxShape3D.new()
	s.size = Vector3.ONE * half * 2.0
	var m := BoxMesh.new()
	m.size = s.size
	m.material = _mat(color, 0.6)
	_prop(s, m, pos, mass_kg)

func _prop_barrel(pos: Vector3, color: Color) -> void:
	var s := CylinderShape3D.new()
	s.radius = 0.4
	s.height = 1.1
	var m := CylinderMesh.new()
	m.top_radius = 0.4
	m.bottom_radius = 0.4
	m.height = 1.1
	m.material = _mat(color, 0.5)
	_prop(s, m, pos, 60.0)

func reset_props() -> void:
	for p in props:
		var b: RigidBody3D = p.body
		PhysicsServer3D.body_set_state(b.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, p.home)
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO

static func _grid_texture() -> ImageTexture:
	var size := 256
	var img := Image.create(size, size, true, Image.FORMAT_RGB8)
	img.fill(Color(0.46, 0.48, 0.5))
	var line := Color(0.38, 0.4, 0.42)
	var edge := Color(0.28, 0.3, 0.33)
	for i in size:
		for k in [0, 1]:
			img.set_pixel(i, k, edge)
			img.set_pixel(k, i, edge)
		for g in [64, 128, 192]:
			img.set_pixel(i, g, line)
			img.set_pixel(g, i, line)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
