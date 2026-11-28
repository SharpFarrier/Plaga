extends Node
## Autoload `Clock`: the time of day. One full day and night lasts Tune "day_minutes"
## real minutes (16 by default, so one game hour = 40 s). A new game starts at 08:00.
## It's dark from about 20:30 to 05:30, with dusk and dawn either side. The cold of
## the night wakes the infected: night() goes 0 → 1 and they read it.

signal dawn          # 06:00 every morning (rain barrels refill)
signal new_day(day: int)

const START_HOUR := 8.0
const WAKE_HOUR := 7.0

var day := 1
var hour := START_HOUR
## Only the game scene turns this on; tests move time by hand.
var running := false

func reset() -> void:
	day = 1
	hour = START_HOUR

func _process(dt: float) -> void:
	if running:
		advance(dt)

## Move time forward by real seconds.
func advance(seconds: float) -> void:
	advance_hours(seconds / maxf(Tune.g("day_minutes") * 60.0, 1.0) * 24.0)

func advance_hours(h: float) -> void:
	var before := hour
	hour += h
	if before < 6.0 and hour >= 6.0:
		dawn.emit()
	while hour >= 24.0:
		hour -= 24.0
		day += 1
		new_day.emit(day)
		if hour >= 6.0:
			dawn.emit()

## 0 in full daylight, 1 in the dead of night.
func night() -> float:
	return night_at(hour)

static func night_at(h: float) -> float:
	var light := smoothstep(5.5, 7.5, h) * (1.0 - smoothstep(18.5, 20.5, h))
	return 1.0 - light

## The sun's height: 1 at noon, 0 at 06:00 and 18:00, negative at night.
func sun_height() -> float:
	return sin((hour - 6.0) / 12.0 * PI)

func can_sleep() -> bool:
	return hour >= 19.0 or hour < 5.0

## Sleep until 07:00. Returns how many hours passed.
func sleep_to_morning() -> float:
	var h := WAKE_HOUR - hour
	if h <= 0.0:
		h += 24.0
	advance_hours(h)
	return h

func time_text() -> String:
	var hh := int(hour)
	var mm := int((hour - hh) * 60.0)
	return "%02d:%02d" % [hh, mm]

func part_of_day() -> String:
	if hour < 5.0 or hour >= 21.0:
		return "Night"
	if hour < 8.0:
		return "Dawn"
	if hour < 12.0:
		return "Morning"
	if hour < 17.0:
		return "Afternoon"
	return "Evening"
