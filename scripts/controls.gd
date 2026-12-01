extends Node
## Input for driving and for moving on foot. Controller first (DualSense / Xbox via
## Godot's SDL mapping), keyboard + mouse for testing. Actions are registered in code
## so nothing depends on a hand-edited input map.
##
## DRIVING  Controller: R2 throttle, L2 brake/reverse, left stick steer, Cross/A or R1
##          handbrake, Triangle/Y reset, Circle/B camera, Square/X get out.
##          Keyboard: W/S, A/D (or arrows), Space/Shift handbrake, R reset, C camera, E/F get out.
## ON FOOT  Controller: left stick move, right stick look, L3 sprint, Circle/B crouch,
##          Cross/A jump, R2 swing, L2 shove, R1 throw bottle, Square/X interact.
##          Keyboard: WASD, mouse look, Shift sprint, Ctrl crouch, Space jump,
##          left click swing, right click shove, G throw, E/F interact.
##          Share/Back or D-pad up / I: inventory. D-pad left/right/down or 1/2/3: eat,
##          drink, bandage. Hold Square/X or E to search. R3 or L: torch.
## Both     Options/Start or Tab/Esc: tuning panel.  P: reset props.

const DEADZONE := 0.12
const KB_STEER_RISE := 6.5
const KB_STEER_RETURN := 10.0
const MOUSE_SENS := 0.0024     # radians per pixel
const STICK_YAW := 3.2         # radians per second at full deflection
const STICK_PITCH := 2.3

var _kb := {"thr": 0.0, "brk": 0.0, "steer": 0.0}
var using_pad := false
var _mouse_delta := Vector2.ZERO
var _trig_prev := {"r2": false, "l2": false}
var _trig_edge := {"r2": false, "l2": false}
## The controller player 2 uses (-1 = nobody). Player 1 never reads it.
var p2_device := -1

func _ready() -> void:
	_add_action("reset", [KEY_R], [JOY_BUTTON_Y])
	_add_action("camera", [KEY_C], [JOY_BUTTON_B])
	_add_action("menu", [KEY_TAB, KEY_ESCAPE], [JOY_BUTTON_START])
	_add_action("reset_props", [KEY_P], [])
	_add_action("inventory", [KEY_I], [JOY_BUTTON_BACK, JOY_BUTTON_DPAD_UP])
	_add_action("q_food", [KEY_1], [JOY_BUTTON_DPAD_LEFT])
	_add_action("q_water", [KEY_2], [JOY_BUTTON_DPAD_RIGHT])
	_add_action("q_bandage", [KEY_3], [JOY_BUTTON_DPAD_DOWN])
	_add_action("torch", [KEY_L], [JOY_BUTTON_RIGHT_STICK])
	_add_action("interact", [KEY_E, KEY_F], [JOY_BUTTON_X])
	_add_action("f_jump", [KEY_SPACE], [JOY_BUTTON_A])
	_add_action("f_crouch", [KEY_CTRL], [JOY_BUTTON_B])
	_add_action("f_sprint", [KEY_SHIFT], [JOY_BUTTON_LEFT_STICK])
	_add_action("f_throw", [KEY_G], [JOY_BUTTON_RIGHT_SHOULDER])
	_add_mouse("f_attack", MOUSE_BUTTON_LEFT)
	_add_mouse("f_shove", MOUSE_BUTTON_RIGHT)

func _add_action(action: String, keys: Array, buttons: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)
	for b in buttons:
		var j := InputEventJoypadButton.new()
		j.button_index = b
		j.device = -1
		InputMap.action_add_event(action, j)

func _add_mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var m := InputEventMouseButton.new()
	m.button_index = button
	InputMap.action_add_event(action, m)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_delta += event.relative
		using_pad = false

## Player 1's controller: the first connected one that isn't player 2's.
func pad_id() -> int:
	for id in Input.get_connected_joypads():
		if id != p2_device:
			return id
	return -1

## Co-op: give player 2 a controller. Player 1's actions then only listen to their
## own controller (or none, if they're on keyboard + mouse).
func set_p2_device(id: int) -> void:
	p2_device = id
	var p1 := pad_id()
	for action in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue
		for e in InputMap.action_get_events(action):
			if e is InputEventJoypadButton:
				InputMap.action_erase_event(action, e)
				var j := InputEventJoypadButton.new()
				j.button_index = e.button_index
				j.device = -1 if id < 0 else (p1 if p1 >= 0 else 99)
				InputMap.action_add_event(action, j)

func pad_name() -> String:
	var id := pad_id()
	if id < 0:
		return ""
	var n := Input.get_joy_name(id).to_lower()
	if n.contains("dualsense") or n.contains("ps5") or n.contains("wireless controller"):
		return "DualSense"
	if n.contains("xbox"):
		return "Xbox controller"
	return "Controller"

static func shape_stick(x: float) -> float:
	var a := absf(x)
	if a < DEADZONE:
		return 0.0
	return signf(x) * pow((a - DEADZONE) / (1.0 - DEADZONE), 1.45)

func _key(codes: Array) -> bool:
	for c in codes:
		if Input.is_physical_key_pressed(c):
			return true
	return false

## Call once per physics tick before reading triggers as buttons.
func update_triggers() -> void:
	var id := pad_id()
	var r2 := id >= 0 and Input.get_joy_axis(id, JOY_AXIS_TRIGGER_RIGHT) > 0.5
	var l2 := id >= 0 and Input.get_joy_axis(id, JOY_AXIS_TRIGGER_LEFT) > 0.5
	_trig_edge.r2 = r2 and not _trig_prev.r2
	_trig_edge.l2 = l2 and not _trig_prev.l2
	_trig_prev.r2 = r2
	_trig_prev.l2 = l2
	if r2 or l2:
		using_pad = true

## Driving: {throttle 0..1, brake 0..1, steer -1..1 (+ = right), handbrake bool}
func read_drive(dt: float) -> Dictionary:
	var up := _key([KEY_W, KEY_UP])
	var down := _key([KEY_S, KEY_DOWN])
	var left := _key([KEY_A, KEY_LEFT])
	var right := _key([KEY_D, KEY_RIGHT])
	_kb.thr = clampf(_kb.thr + (6.0 if up else -10.0) * dt, 0.0, 1.0)
	_kb.brk = clampf(_kb.brk + (6.0 if down else -10.0) * dt, 0.0, 1.0)
	var st := (1.0 if right else 0.0) - (1.0 if left else 0.0)
	if st != 0.0:
		var rate := KB_STEER_RETURN if signf(_kb.steer) == -st else KB_STEER_RISE
		_kb.steer = clampf(_kb.steer + st * rate * dt, -1.0, 1.0)
	else:
		_kb.steer -= signf(_kb.steer) * minf(absf(_kb.steer), KB_STEER_RETURN * dt)
	var out := {
		"throttle": _kb.thr, "brake": _kb.brk, "steer": _kb.steer,
		"handbrake": _key([KEY_SPACE, KEY_SHIFT]),
	}
	if up or down or left or right:
		using_pad = false
	var id := pad_id()
	if id >= 0:
		var thr := Input.get_joy_axis(id, JOY_AXIS_TRIGGER_RIGHT)
		var brk := Input.get_joy_axis(id, JOY_AXIS_TRIGGER_LEFT)
		var steer := shape_stick(Input.get_joy_axis(id, JOY_AXIS_LEFT_X))
		var hb := Input.is_joy_button_pressed(id, JOY_BUTTON_A) or Input.is_joy_button_pressed(id, JOY_BUTTON_RIGHT_SHOULDER)
		if thr > 0.02 or brk > 0.02 or absf(steer) > 0.0 or hb:
			using_pad = true
		if using_pad:
			out = {"throttle": thr, "brake": brk, "steer": steer, "handbrake": hb or out.handbrake}
	return out

## On foot: movement, look delta (radians this tick), held + pressed buttons.
func read_foot(dt: float) -> Dictionary:
	var mv := Vector2(
		(1.0 if _key([KEY_D, KEY_RIGHT]) else 0.0) - (1.0 if _key([KEY_A, KEY_LEFT]) else 0.0),
		(1.0 if _key([KEY_W, KEY_UP]) else 0.0) - (1.0 if _key([KEY_S, KEY_DOWN]) else 0.0))
	var look := -_mouse_delta * MOUSE_SENS * Tune.g("mouse_sens")
	_mouse_delta = Vector2.ZERO
	var id := pad_id()
	if id >= 0:
		var lx := shape_stick(Input.get_joy_axis(id, JOY_AXIS_LEFT_X))
		var ly := -shape_stick(Input.get_joy_axis(id, JOY_AXIS_LEFT_Y))
		if absf(lx) + absf(ly) > 0.0:
			mv = Vector2(lx, ly)
			using_pad = true
		var rx := shape_stick(Input.get_joy_axis(id, JOY_AXIS_RIGHT_X))
		var ry := shape_stick(Input.get_joy_axis(id, JOY_AXIS_RIGHT_Y))
		if absf(rx) + absf(ry) > 0.0:
			look += Vector2(-rx * STICK_YAW, -ry * STICK_PITCH) * dt
			using_pad = true
	if mv.length() > 1.0:
		mv = mv.normalized()
	return {
		"move": mv, "look": look,
		"sprint": Input.is_action_pressed("f_sprint"),
		"crouch_pressed": Input.is_action_just_pressed("f_crouch"),
		"jump": Input.is_action_just_pressed("f_jump"),
		"attack": Input.is_action_just_pressed("f_attack") or _trig_edge.r2,
		"shove": Input.is_action_just_pressed("f_shove") or _trig_edge.l2,
		"throw": Input.is_action_just_pressed("f_throw"),
	}

func rumble(weak: float, strong: float, seconds: float) -> void:
	var id := pad_id()
	if id >= 0 and using_pad:
		Input.start_joy_vibration(id, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)
