class_name PlayerInput
extends RefCounted
## Input for one local player.
##   device -1 : player 1 — keyboard + mouse + their controller, through Controls and
##               the input actions.
##   device >= 0 : player 2's controller, read directly so it never moves player 1.
## Same layout for both (see Controls). Player 2 holds Options / Start to leave.

const PAD := {
	"interact": [JOY_BUTTON_X], "inventory": [JOY_BUTTON_BACK, JOY_BUTTON_DPAD_UP],
	"q_food": [JOY_BUTTON_DPAD_LEFT], "q_water": [JOY_BUTTON_DPAD_RIGHT], "q_bandage": [JOY_BUTTON_DPAD_DOWN],
	"torch": [JOY_BUTTON_RIGHT_STICK], "reset": [JOY_BUTTON_Y], "camera": [JOY_BUTTON_B], "menu": [JOY_BUTTON_START],
}

var device := -1
var _now := {}
var _prev := {}
var _phys := {"a": false, "b": false, "r2": false, "l2": false, "r1": false}
var start_held := 0.0

func _init(dev := -1) -> void:
	device = dev

## Once per frame (player 2 only): remember which buttons were down.
func poll(dt: float) -> void:
	if device < 0:
		return
	for a in PAD:
		_prev[a] = _now.get(a, false)
		var down := false
		for b in PAD[a]:
			if Input.is_joy_button_pressed(device, b):
				down = true
		_now[a] = down
	start_held = start_held + dt if _now.get("menu", false) else 0.0

func just(action: String) -> bool:
	if device < 0:
		return Input.is_action_just_pressed(action)
	return _now.get(action, false) and not _prev.get(action, false)

func held(action: String) -> bool:
	if device < 0:
		return Input.is_action_pressed(action)
	return _now.get(action, false)

func is_pad() -> bool:
	return device >= 0 or Controls.using_pad

func _edge(key: String, down: bool) -> bool:
	var e: bool = down and not _phys[key]
	_phys[key] = down
	return e

## On foot (once per physics tick).
func read_foot(dt: float) -> Dictionary:
	if device < 0:
		return Controls.read_foot(dt)
	var d := device
	var mv := Vector2(Controls.shape_stick(Input.get_joy_axis(d, JOY_AXIS_LEFT_X)), -Controls.shape_stick(Input.get_joy_axis(d, JOY_AXIS_LEFT_Y)))
	if mv.length() > 1.0:
		mv = mv.normalized()
	var rx := Controls.shape_stick(Input.get_joy_axis(d, JOY_AXIS_RIGHT_X))
	var ry := Controls.shape_stick(Input.get_joy_axis(d, JOY_AXIS_RIGHT_Y))
	return {
		"move": mv,
		"look": Vector2(-rx * Controls.STICK_YAW, -ry * Controls.STICK_PITCH) * dt,
		"sprint": Input.is_joy_button_pressed(d, JOY_BUTTON_LEFT_STICK),
		"crouch_pressed": _edge("b", Input.is_joy_button_pressed(d, JOY_BUTTON_B)),
		"jump": _edge("a", Input.is_joy_button_pressed(d, JOY_BUTTON_A)),
		"attack": _edge("r2", Input.get_joy_axis(d, JOY_AXIS_TRIGGER_RIGHT) > 0.5),
		"shove": _edge("l2", Input.get_joy_axis(d, JOY_AXIS_TRIGGER_LEFT) > 0.5),
		"throw": _edge("r1", Input.is_joy_button_pressed(d, JOY_BUTTON_RIGHT_SHOULDER)),
	}

## Driving (once per physics tick).
func read_drive(dt: float) -> Dictionary:
	if device < 0:
		return Controls.read_drive(dt)
	var d := device
	return {
		"throttle": Input.get_joy_axis(d, JOY_AXIS_TRIGGER_RIGHT),
		"brake": Input.get_joy_axis(d, JOY_AXIS_TRIGGER_LEFT),
		"steer": Controls.shape_stick(Input.get_joy_axis(d, JOY_AXIS_LEFT_X)),
		"handbrake": Input.is_joy_button_pressed(d, JOY_BUTTON_A) or Input.is_joy_button_pressed(d, JOY_BUTTON_RIGHT_SHOULDER),
	}

func rumble(weak: float, strong: float, seconds: float) -> void:
	if device < 0:
		Controls.rumble(weak, strong, seconds)
	else:
		Input.start_joy_vibration(device, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)
