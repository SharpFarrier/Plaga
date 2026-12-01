extends Node
## All driving-feel numbers, editable live from the tuning panel (Tab / Start).
## Ported 1:1 from the browser prototype (Heist M1.1), whose values were tuned by hand.
## Units: metres, kilograms, newtons, seconds.

const SAVE_PATH := "user://tuning_v1.json"

const DEFAULTS := {
	# Engine & drivetrain
	"power_kw": 190.0,          # constant-power model above the traction cap
	"max_drive_force": 11500.0, # N at the wheels at low speed (launch punch)
	"drive_front": 0.25,        # 0 = RWD, 1 = FWD
	"brake_force": 16000.0,     # N total
	"brake_front": 0.65,
	"reverse_force": 5000.0,
	"traction_control": 0.8,    # 0 off .. 1 full
	# Tyres
	"grip": 0.98,               # mu; x (1 + extra_gravity) ~ 1.4 g cornering
	"rear_grip": 1.04,
	"peak_slip_deg": 6.5,
	"slide_falloff": 0.18,
	"handbrake_grip": 0.42,
	# Suspension (per wheel)
	"spring_k": 42000.0,
	"damper_bump": 4300.0,
	"damper_rebound": 5800.0,
	"anti_roll": 9000.0,
	"rest_length": 0.32,
	# Steering
	"steer_max_deg": 34.0,
	"steer_high_speed_deg": 6.0,
	"steer_speed": 7.0,
	"steer_assist": 1.0,
	# Body
	"mass": 1350.0,
	"com_height": -0.2,
	"downforce": 2.0,
	"drag_cda": 0.78,
	"extra_gravity": 0.45,
	# Camera
	"cam_distance": 4.6,
	"cam_height": 1.65,
	# Combat feel (on foot)
	"swing_interval": 0.38,   # seconds between swings when clicking fast
	"swing_speed": 1.0,       # animation speed multiplier
	"hit_stop_ms": 70.0,      # freeze on every hit
	"kill_stop_ms": 140.0,    # longer freeze on kills
	"hit_shake": 1.0,         # screen shake strength
	"knockback": 5.5,         # m/s a torso hit pushes an infected
	"down_time": 1.4,         # seconds a shoved infected stays on the ground
	"mouse_sens": 1.0,        # mouse look multiplier
	"day_minutes": 16.0,      # real minutes in one full day and night
	"drain": 1.0,             # hunger/water drain speed (0 = off)
	"fuel_use": 1.0,          # Rig fuel use multiplier
	"raid_chance": 1.0,       # raider raid chance multiplier (0 = no raids)
	"winter_day": 10.0,       # the day winter (and the wave) arrives
}

## [key, label, min, max, step] for the tuning panel
const SLIDERS := [
	["steer_assist", "Steering assist", 0.0, 1.0, 0.05],
	["steer_speed", "Steering speed", 1.0, 14.0, 0.25],
	["steer_max_deg", "Steer lock (deg)", 15.0, 45.0, 1.0],
	["grip", "Tyre grip", 0.5, 2.0, 0.01],
	["rear_grip", "Rear grip balance", 0.6, 1.4, 0.01],
	["peak_slip_deg", "Peak slip angle (deg)", 3.0, 16.0, 0.5],
	["slide_falloff", "Slide grip falloff", 0.0, 0.6, 0.01],
	["traction_control", "Traction control", 0.0, 1.0, 0.05],
	["handbrake_grip", "Handbrake rear grip", 0.1, 1.0, 0.01],
	["extra_gravity", "Extra gravity (g)", 0.0, 1.5, 0.05],
	["spring_k", "Spring stiffness", 12000.0, 90000.0, 500.0],
	["damper_bump", "Damper bump", 500.0, 10000.0, 100.0],
	["damper_rebound", "Damper rebound", 500.0, 10000.0, 100.0],
	["anti_roll", "Anti-roll bar", 0.0, 30000.0, 500.0],
	["power_kw", "Power (kW)", 60.0, 450.0, 5.0],
	["max_drive_force", "Launch force (N)", 4000.0, 22000.0, 250.0],
	["drive_front", "Drive split front (0=RWD)", 0.0, 1.0, 0.05],
	["brake_force", "Brake force (N)", 5000.0, 30000.0, 500.0],
	["mass", "Mass (kg)", 700.0, 3000.0, 25.0],
	["com_height", "Centre of mass height", -0.4, 0.3, 0.01],
	["downforce", "Downforce", 0.0, 6.0, 0.1],
	["swing_interval", "Combat: time between swings", 0.2, 0.8, 0.02],
	["swing_speed", "Combat: swing animation speed", 0.5, 2.0, 0.05],
	["hit_stop_ms", "Combat: hit freeze (ms)", 0.0, 200.0, 5.0],
	["kill_stop_ms", "Combat: kill freeze (ms)", 0.0, 300.0, 5.0],
	["hit_shake", "Combat: screen shake", 0.0, 3.0, 0.1],
	["knockback", "Combat: knockback (m/s)", 0.0, 12.0, 0.5],
	["down_time", "Combat: knocked down (s)", 0.3, 4.0, 0.1],
	["mouse_sens", "Mouse sensitivity", 0.2, 3.0, 0.05],
	["day_minutes", "Survival: day length (min)", 4.0, 40.0, 1.0],
	["drain", "Survival: hunger/water drain", 0.0, 4.0, 0.1],
	["fuel_use", "Survival: Rig fuel use", 0.0, 4.0, 0.1],
	["raid_chance", "Raiders: raid chance", 0.0, 5.0, 0.1],
	["winter_day", "Winter arrives on day", 3.0, 40.0, 1.0],
	["cam_distance", "Camera distance", 3.0, 10.0, 0.1],
	["cam_height", "Camera height", 0.8, 4.0, 0.05],
]

signal changed(key: String)

var values: Dictionary = {}

func _ready() -> void:
	values = DEFAULTS.duplicate()
	load_saved()

func g(key: String) -> float:
	return float(values.get(key, DEFAULTS.get(key, 0.0)))

func set_value(key: String, v: float) -> void:
	values[key] = v
	changed.emit(key)
	save()

func reset_defaults() -> void:
	values = DEFAULTS.duplicate()
	for k in values.keys():
		changed.emit(k)
	save()

func save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(values, "  "))

func load_saved() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) == TYPE_DICTIONARY:
		for k in data.keys():
			if DEFAULTS.has(k):
				values[k] = float(data[k])

func as_json() -> String:
	return JSON.stringify(values, "  ")
