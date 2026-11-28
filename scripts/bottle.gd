class_name Bottle
extends RigidBody3D
## A thrown glass bottle. Breaks on the first hard impact and makes a loud noise
## there, which pulls the infected (especially Blind Runners) toward it.

var _broken := false
var _age := 0.0

func _ready() -> void:
	collision_layer = Layers.PROPS
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CORPSE
	mass = 0.4
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 2
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.04
	sh.height = 0.28
	cs.shape = sh
	add_child(cs)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.02
	cm.bottom_radius = 0.04
	cm.height = 0.28
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.25, 0.55, 0.3, 0.8)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cm.material = m
	mi.mesh = cm
	add_child(mi)
	body_entered.connect(_on_hit)

func _physics_process(dt: float) -> void:
	_age += dt
	if _age > 8.0:
		queue_free()

func _on_hit(_body: Node) -> void:
	if _broken or _age < 0.05:
		return
	_broken = true
	NoiseBus.emit_kind(global_position, "bottle")
	queue_free()
