extends Node
## Headless driving tests + parity check against the browser prototype.
## Run:  godot --headless --path . res://tests/test_runner.tscn --fixed-fps 120
## Each awaited physics frame = one 1/120 s physics tick.

const DT := 1.0 / 120.0

# Numbers measured in the browser prototype (Heist M1.1, same tuning) with the same scripted inputs.
const PROTOTYPE := {
	"t100": 4.29, "brake_m": 64.2, "yaw_rate": 32.5, "lat_g": 1.41,
	"spin_drift": 2.4, "airtime": 1.09, "jump_peak": 4.9, "bounces": 1,
}

var results: Array = []
var parity: Array = []
var _kb := {"thr": 0.0, "steer": 0.0}

func _ready() -> void:
	Tune.values = Tune.DEFAULTS.duplicate()
	Companion.enabled = false   # these tests are about you alone
	Raiders.enabled = false
	SaveGame.path = "user://test_no_save.json"   # never load a real save in tests
	SaveGame.erase()   # tests never use saved slider values
	print("Physics engine: ", ProjectSettings.get_setting("physics/3d/physics_engine"), " · ticks/s ", Engine.physics_ticks_per_second)
	await _run_all()
	print("")
	print("PARITY vs browser prototype (same tuning, same inputs)")
	print("%-34s %10s %10s %8s" % ["metric", "prototype", "godot", "diff"])
	for p in parity:
		var diff: float = (p.godot - p.proto) / maxf(absf(p.proto), 0.001) * 100.0
		print("%-34s %10.2f %10.2f %7.0f%%" % [p.name, p.proto, p.godot, diff])
	var failed := results.filter(func(r): return not r.ok).size()
	print("\n%d/%d passed" % [results.size() - failed, results.size()])
	get_tree().quit(1 if failed > 0 else 0)

func check(name: String, ok: bool, info: String) -> void:
	results.append({"name": name, "ok": ok})
	print("%s  %s  %s" % ["PASS" if ok else "FAIL", name, info])

func compare(name: String, proto: float, godot: float, tol_pct: float) -> bool:
	parity.append({"name": name, "proto": proto, "godot": godot})
	return absf(godot - proto) <= absf(proto) * tol_pct / 100.0

# ---------------------------------------------------------------- helpers
var _world: Node3D

func setup(spawns: Array) -> Array:
	if _world:
		_world.queue_free()
		await get_tree().physics_frame
	_world = Node3D.new()
	add_child(_world)
	_world.add_child(Arena.new())
	var cars: Array = []
	for s in spawns:
		var c := RaycastVehicle.new()
		c.player_controlled = false
		# browser yaw (0 = facing +Z) -> Godot cars face -Z, so add PI
		c.transform = Transform3D(Basis(Vector3.UP, s[3] + PI), Vector3(s[0], s[1], s[2]))
		_world.add_child(c)
		cars.append(c)
	_kb = {"thr": 0.0, "steer": 0.0}
	return cars

func idle() -> Dictionary:
	return {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": false}

## Run `secs` of physics. `inp` = Callable(t) -> input dict, `each` = Callable(t) or null.
func run(car: RaycastVehicle, secs: float, inp: Callable, each = null) -> void:
	var n := int(round(secs / DT))
	for i in n:
		var t := i * DT
		car.input = inp.call(t)
		await get_tree().physics_frame
		if each != null:
			each.call(t)
		var p := car.global_position
		if is_nan(p.x) or is_nan(p.y) or is_nan(p.z):
			push_error("NaN position")
			return

## Keyboard emulation (same ramp rates as Controls / the prototype)
func kb(up: bool, steer: float) -> Dictionary:
	_kb.thr = clampf(_kb.thr + (6.0 if up else -10.0) * DT, 0.0, 1.0)
	if steer != 0.0:
		_kb.steer = clampf(_kb.steer + steer * 6.5 * DT, -1.0, 1.0)
	else:
		_kb.steer -= signf(_kb.steer) * minf(absf(_kb.steer), 10.0 * DT)
	return {"throttle": _kb.thr, "brake": 0.0, "steer": _kb.steer, "handbrake": false}

func yaw_of(c: RaycastVehicle) -> float:
	var f := -c.global_transform.basis.z
	return atan2(f.x, f.z)

func beta(c: RaycastVehicle) -> float:
	var v := c.linear_velocity
	var hv := Vector3(v.x, 0, v.z)
	if hv.length() < 3.0:
		return 0.0
	var f := -c.global_transform.basis.z
	return rad_to_deg(hv.normalized().angle_to(Vector3(f.x, 0, f.z).normalized()))

func kmh(c: RaycastVehicle) -> String:
	return "%.1f" % (c.speed * 3.6)

# ---------------------------------------------------------------- tests
func _run_all() -> void:
	# 1. settle on four wheels
	var c: RaycastVehicle = (await setup([[0, 1.2, -200, 0.0]]))[0]
	await run(c, 3.0, func(_t): return idle())
	var comp := c.wheels.map(func(w): return "%.3f" % w.compression)
	check("settles on 4 wheels", c.grounded_count == 4 and absf(c.linear_velocity.y) < 0.05, "y=%.3f compression=%s" % [c.global_position.y, str(comp)])

	# 2. 0-100, straight line, braking
	c = (await setup([[207, 1.2, -240, 0.0]]))[0]
	await run(c, 1.0, func(_t): return idle())
	var st := {"t100": -1.0}
	await run(c, 9.0, func(_t): return {"throttle": 1.0, "brake": 0.0, "steer": 0.0, "handbrake": false},
		func(t): if st.t100 < 0.0 and c.speed >= 27.78: st.t100 = t)
	var drift_x := c.global_position.x - 207.0
	check("0-100 km/h within 10% of prototype", compare("0-100 km/h (s)", PROTOTYPE.t100, st.t100, 10.0), "t100=%.2fs, after 9 s %s km/h, gear %d" % [st.t100, kmh(c), c.gear])
	check("runs straight", absf(drift_x) < 1.5, "lateral drift %.2f m" % drift_x)
	var v0 := c.speed
	var bs := {"dist": 0.0, "last": c.global_position.z, "t": 0.0}
	await run(c, 6.0, func(_t): return {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": false},
		func(t):
			var z := c.global_position.z
			if c.speed > 0.3:
				bs.dist += z - bs.last
				bs.t = t
			bs.last = z)
	check("braking distance within 12% of prototype", compare("braking from 145 km/h (m)", PROTOTYPE.brake_m, bs.dist, 12.0) and c.speed < 0.5, "from %.0f km/h stopped in %.1f m / %.2f s" % [v0 * 3.6, bs.dist, bs.t])

	# 3. steady corner at ~60 km/h stays planted
	c = (await setup([[0, 1.2, -200, PI / 2.0]]))[0]
	await run(c, 1.0, func(_t): return idle())
	await run(c, 4.0, func(_t): return {"throttle": 0.6, "brake": 0.0, "steer": 0.0, "handbrake": false})
	var tr := {"roll": 0.0, "beta": 0.0}
	await run(c, 5.0, func(_t): return {"throttle": 0.35, "brake": 0.0, "steer": 0.5, "handbrake": false},
		func(_t):
			tr.roll = maxf(tr.roll, absf(rad_to_deg(asin(clampf(c.global_transform.basis.x.y, -1, 1)))))
			tr.beta = maxf(tr.beta, beta(c)))
	check("steady turn stays planted", c.grounded_count == 4 and not c.is_upside_down() and tr.beta < 20.0, "now %s km/h, body roll max %.1f deg, slip max %.1f deg" % [kmh(c), tr.roll, tr.beta])

	# 4. steering direction: facing +Z, the car's right is -X
	c = (await setup([[0, 1.2, -200, 0.0]]))[0]
	await run(c, 1.0, func(_t): return idle())
	await run(c, 2.0, func(_t): return {"throttle": 0.5, "brake": 0.0, "steer": 0.0, "handbrake": false})
	var x0 := c.global_position.x
	await run(c, 1.2, func(_t): return {"throttle": 0.3, "brake": 0.0, "steer": 1.0, "handbrake": false})
	check("steer right turns right", c.global_position.x < x0 - 0.5, "x %.2f -> %.2f" % [x0, c.global_position.x])

	# 5. handbrake flick at speed: tail comes out, car stays upright
	c = (await setup([[0, 1.2, -220, 0.0]]))[0]
	await run(c, 1.0, func(_t): return idle())
	await run(c, 5.0, func(_t): return {"throttle": 1.0, "brake": 0.0, "steer": 0.0, "handbrake": false})
	var entry := c.speed
	var hb := {"beta": 0.0}
	await run(c, 1.6, func(t): return {"throttle": 0.2, "brake": 0.0, "steer": 1.0, "handbrake": t < 0.8},
		func(_t): hb.beta = maxf(hb.beta, beta(c)))
	check("handbrake kicks the tail out", hb.beta > 20.0 and not c.is_upside_down(), "entry %.0f km/h, max drift angle %.0f deg" % [entry * 3.6, hb.beta])

	# 6. kicker jump: airtime and landing
	c = (await setup([[0, 1.0, -20, 0.0]]))[0]
	await run(c, 1.0, func(_t): return idle())
	var jp := {"air": 0.0, "y": 0.0}
	await run(c, 9.0, func(_t): return {"throttle": 1.0, "brake": 0.0, "steer": 0.0, "handbrake": false},
		func(_t):
			jp.air = maxf(jp.air, c.air_time)
			jp.y = maxf(jp.y, c.global_position.y))
	var ok_air := compare("kicker jump airtime (s)", PROTOTYPE.airtime, jp.air, 20.0)
	compare("kicker jump peak height (m)", PROTOTYPE.jump_peak, jp.y, 25.0)
	check("jump airtime within 20% and lands on wheels", ok_air and not c.is_upside_down(), "airtime %.2f s, peak %.1f m, grounded %d" % [jp.air, jp.y, c.grounded_count])

	# 7. pillar crash
	c = (await setup([[60, 1.2, 80, 0.0]]))[0]
	await run(c, 1.0, func(_t): return idle())
	var cr := {"jolt": 0.0}
	await run(c, 6.0, func(_t): return {"throttle": 1.0, "brake": 0.0, "steer": 0.0, "handbrake": false},
		func(_t): cr.jolt = maxf(cr.jolt, c.jolt_kmh))
	check("pillar crash stays sane", c.global_position.z < 120.0 and cr.jolt > 20.0, "stopped at z=%.1f (pillar face 118.4), crash jolt %.0f km/h" % [c.global_position.z, cr.jolt])

	# 8. speed bumps
	c = (await setup([[-100, 1.2, -20, PI]]))[0]
	await run(c, 1.0, func(_t): return idle())
	var sb := {"comp": 0.0}
	await run(c, 6.0, func(_t): return {"throttle": 0.45, "brake": 0.0, "steer": 0.0, "handbrake": false},
		func(_t):
			for w in c.wheels:
				sb.comp = maxf(sb.comp, w.compression))
	check("speed bumps", not c.is_upside_down() and absf(c.global_position.x + 100.0) < 2.5, "max compression %.3f m, z=%.1f" % [sb.comp, c.global_position.z])

	# 9. reverse
	c = (await setup([[0, 1.2, -200, 0.0]]))[0]
	await run(c, 1.0, func(_t): return idle())
	await run(c, 3.0, func(_t): return {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": false})
	check("reverses on brake from standstill", c.speed < -2.0 and c.gear == -1, "speed %s km/h gear %d" % [kmh(c), c.gear])

	# ---- feel metrics with keyboard-style input (same as prototype test/feel.mjs)
	# A. turn rate at 80 km/h, full steer
	c = (await setup([[207, 1.0, -240, 0.0]]))[0]
	await run(c, 1.0, func(_t): return kb(false, 0.0))
	await run(c, 8.0, func(_t): return kb(c.speed < 22.2, 0.0))
	var yr: Array = []
	await run(c, 2.5, func(_t): return kb(c.speed < 22.2, 1.0), func(_t): yr.append(absf(c.angular_velocity.y)))
	var steady := 0.0
	for i in range(yr.size() - 60, yr.size()):
		steady += yr[i]
	steady = rad_to_deg(steady / 60.0)
	check("turn rate at 80 km/h within 20%", compare("turn rate at 80 km/h (deg/s)", PROTOTYPE.yaw_rate, steady, 20.0), "%.1f deg/s" % steady)

	# B. flooring it while turning from 60 km/h: no spin
	c = (await setup([[0, 1.0, -200, PI / 2.0]]))[0]
	await run(c, 1.0, func(_t): return kb(false, 0.0))
	await run(c, 4.0, func(_t): return kb(c.speed < 16.7, 0.0))
	var sl := {"max": 0.0}
	await run(c, 3.0, func(_t): return kb(true, 1.0), func(_t): sl.max = maxf(sl.max, beta(c)))
	parity.append({"name": "drift angle flooring it mid-turn (deg)", "proto": PROTOTYPE.spin_drift, "godot": sl.max})
	check("flooring it mid-corner does not spin", sl.max < 15.0, "max drift angle %.1f deg" % sl.max)

	# C. cornering grip: peak lateral g at ~60 km/h
	c = (await setup([[0, 1.0, -200, PI / 2.0]]))[0]
	await run(c, 1.0, func(_t): return kb(false, 0.0))
	await run(c, 4.0, func(_t): return kb(c.speed < 16.7, 0.0))
	var lg := {"g": 0.0}
	await run(c, 3.0, func(_t): return kb(c.speed < 16.7, 1.0),
		func(_t):
			var v := c.linear_velocity
			lg.g = maxf(lg.g, absf(c.angular_velocity.y) * Vector2(v.x, v.z).length() / 9.81))
	check("peak cornering grip within 15%", compare("peak cornering grip (g)", PROTOTYPE.lat_g, lg.g, 15.0), "%.2f g" % lg.g)

	# D. bounce after a 0.6 m drop
	c = (await setup([[0, 1.6, -200, 0.0]]))[0]
	var ys: Array = []
	await run(c, 3.0, func(_t): return idle(), func(t): ys.append([t, c.global_position.y]))
	var final_y: float = ys[ys.size() - 1][1]
	var crossings := 0
	var prev_sign := 0.0
	var settle := 0.0
	for s in ys:
		var d: float = s[1] - final_y
		if absf(d) > 0.01:
			var sg := signf(d)
			if prev_sign != 0.0 and sg != prev_sign:
				crossings += 1
			prev_sign = sg
			settle = s[0]
	parity.append({"name": "bounces after a drop", "proto": PROTOTYPE.bounces, "godot": crossings})
	check("lands without floaty bouncing", crossings <= 2, "%d bounce(s), settled after %.2f s" % [crossings, settle])
