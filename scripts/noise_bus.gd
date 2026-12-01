extends Node
## NoiseBus: everything loud reports here; the infected listen.
## A noise is a point with a radius (metres it carries in the open) and a loudness kind.
## Listeners ask for noises newer than the last time they checked.

const KEEP_SECONDS := 1.5

## Radii in metres. One place to tune the loud-versus-quiet pillar.
const RADIUS := {
	"step_crouch": 1.5,
	"step_walk": 6.0,
	"step_sprint": 14.0,
	"land": 8.0,
	"swing": 3.0,
	"hit": 9.0,
	"shove": 5.0,
	"bottle": 26.0,
	"door": 7.0,
	"search": 4.0,
	"stove": 6.0,
	"shout": 20.0,
	"scream": 38.0,
	"crash": 80.0,
	# engine: computed from revs, see engine_radius()
}

var events: Array = []   # [{pos, radius, kind, time, seq}]
var now := 0.0
var seq := 0             # every noise gets the next number, so a listener never misses one

func _physics_process(dt: float) -> void:
	now += dt
	while events.size() > 0 and now - events[0].time > KEEP_SECONDS:
		events.pop_front()

func emit(pos: Vector3, radius: float, kind: String) -> void:
	seq += 1
	events.append({"pos": pos, "radius": radius, "kind": kind, "time": now, "seq": seq})

func emit_kind(pos: Vector3, kind: String) -> void:
	emit(pos, RADIUS[kind], kind)

## The Rig's engine carries further the harder it revs.
static func engine_radius(rpm: float, throttle: float) -> float:
	return 22.0 + clampf(rpm / 7200.0, 0.0, 1.0) * 45.0 + throttle * 12.0

## Noises newer than the given sequence number.
func since(last_seq: int) -> Array:
	var out: Array = []
	for e in events:
		if e.seq > last_seq:
			out.append(e)
	return out

func clear() -> void:
	events.clear()
