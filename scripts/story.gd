class_name Story
extends Node
## Step 8: the story so far, and winter.
## You're a teenager who was away on a school trip when the outbreak hit. Your parents'
## last call came from up north. Rafa, a local, found you in Larkfield.
##   Day 1     intro
##   Day 2     Rafa: Marrow Bay's radio mast still works; if your parents are calling,
##             it's there
##   Marrow    arrival: the depot at the north end is where the signal comes from
##   Radio     found in the depot strongbox: your mother's voice, Halvern station, where
##             it started. The road to Halvern opens.
##   Winter    three days out: a warning. On the day: the wave (more of them, awake all
##             day).
##   Halvern   drive the Rig there to end the prototype. How it ends depends on how
##             ready you are and a little luck: you find them, you find a note, or the
##             snow finds you first.
## Rafa's tips (solo) teach the basics the first time they matter.

var main: Node
var flags := {}
var tips := {}
var _t := 0.0

func set_flag(f: String) -> void:
	flags[f] = true

func has(f: String) -> bool:
	return flags.get(f, false)

func speaker() -> String:
	var c: Companion = main.companion
	if c and c.state != Companion.State.AWAY and main.slots.size() == 1:
		return "Rafa: "
	return ""

## Say something once (keyed by id).
func tip(id: String, text: String) -> void:
	if tips.has(id):
		return
	tips[id] = true
	var who := speaker()
	main.toast_all((who if who != "" else "Tip: ") + text, 6.0)

func card(title: String, body: String) -> void:
	for s in main.slots:
		s.hud.show_card(title, body)

func intro() -> void:
	if has("intro"):
		return
	set_flag("intro")
	card("Larkfield", "Three weeks since the outbreak. You were away on a school trip when it started, and you've been trying to get home ever since. Your parents' last call came from up north.\n\nRafa, a local, found you on the road. \"Stick with me, keep quiet. Noise brings them.\"")

func _process(dt: float) -> void:
	if main == null or main.player == null:
		return
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.5
	var p: PlayerFP = main.player
	var car: RaycastVehicle = main.car
	# beats
	if Clock.day >= 2 and not has("day2"):
		set_flag("day2")
		card("Day %d" % Clock.day, "%sMarrow Bay's radio mast still works, people say. If your folks are calling for anyone, that's where you'd hear it. The road north out of town takes you there, but you'll need the Rig and 15 litres of fuel." % ("Rafa: " if speaker() != "" else ""))
	if main.city.id == "marrow" and not has("marrow"):
		set_flag("marrow")
		card("Marrow Bay", "Quiet outskirts, then the suburbs, then downtown. The radio signal comes from the supply depot at the north end, and that's where most of them are.")
	if not has("radio") and _has_item("radio"):
		set_flag("radio")
		card("The radio", "Static, then your mother's voice: \"...Halvern station... it started here... we're safe for now, the north platform... don't come after us, it's...\" Then nothing.\n\nThe road east of the depot leads to Halvern.")
	var dtw := Clock.days_to_winter()
	if dtw <= 3 and dtw > 0 and not has("winter_soon"):
		set_flag("winter_soon")
		card("The cold", "%sSmell that? Snow's coming. %d days, maybe. When winter hits they all wake up, day and night. Whatever you need to do, do it before then." % ["Rafa: " if speaker() != "" else "", dtw])
	if Clock.is_winter() and not has("winter"):
		set_flag("winter")
		card("Winter", "The first snow. The wave is here: more of them than you've ever seen, and the cold keeps them awake even by day.")
		main.spawn_wave()
	# tips
	if p.alive and main.slot_on_foot(0):
		for e in get_tree().get_nodes_in_group("infected"):
			if e.kind != "raider" and e.is_alive() and e.global_position.distance_to(p.global_position) < 25.0:
				tip("first_infected", "Crouch (Circle / Ctrl) and they can't hear your steps. Go for the head.")
				break
			if e.is_down() and e.global_position.distance_to(p.global_position) < 5.0:
				tip("stomp", "It's down. Hit it again while it's on the ground to finish it.")
	if p.hunger < 40.0:
		tip("hunger", "Eat something. D-pad left / 1.")
	if p.water < 40.0:
		tip("water", "Drink. Clean water first; dirty water needs the stove at the safe house.")
	if p.health < 50.0 and p.alive:
		tip("bandage", "You're bleeding. Bandage: D-pad down / 3.")
	if Clock.hour >= 17.5 and Clock.hour < 20.0 and Clock.day == 1:
		tip("dusk", "Sun's going down. The cold wakes them up. Safe house, before dark.")
	if car and car.fuel < 10.0 and not car.stolen:
		tip("fuel", "The Rig's thirsty. Car boots in town sometimes have a fuel can.")
	if car and car.stolen:
		tip("stolen", "They took the Rig to their camp in the east. Its storage is still in it. Take it back, take their truck, or fix up that wreck on the road (20 scrap, a battery, two wheels).")

func _has_item(id: String) -> bool:
	for s in main.slots:
		if s.player.pockets.count(id) + s.player.backpack.count(id) > 0:
			return true
	if main.car and main.car.storage.count(id) > 0:
		return true
	return false

## Reached Halvern: the ending. Returns the ending id ("found", "note", "snow").
func ending(rng: RandomNumberGenerator) -> String:
	var car: RaycastVehicle = main.car
	var food := car.storage.count("food") if car else 0
	var water := (car.storage.count("water") if car else 0)
	for s in main.slots:
		food += s.player.pockets.count("food") + s.player.backpack.count("food")
		water += s.player.pockets.count("water") + s.player.backpack.count("water")
	var ready := food >= 3 and water >= 3 and not Clock.is_winter()
	var roll := rng.randf()
	var id := ""
	if ready:
		id = "found" if roll < 0.6 else ("note" if roll < 0.9 else "snow")
	else:
		id = "found" if roll < 0.15 else ("note" if roll < 0.6 else "snow")
	set_flag("ended")
	flags["ending"] = id
	var texts := {
		"found": ["Halvern", "The station is ringed with wire and burned-out cars. On the north platform, a fire. Your mother sees you first.\n\nIt isn't over. It's where it started, after all. But for tonight you're not looking for anyone.\n\nThe end, for now. Thanks for playing the Plaga prototype."],
		"note": ["Halvern", "The north platform is empty. Bedrolls, a cold fire, tins, and a note in your father's handwriting, pinned where you'd see it: \"Gone further north. The coast. Follow the rail. We love you.\"\n\nYou fold it into your pocket and turn the Rig toward the rails.\n\nTo be continued. Thanks for playing the Plaga prototype."],
		"snow": ["Halvern", "The snow comes down so thick the road disappears. The Rig coughs, slides, and stops for good ten miles short.\n\nYou walk the rest. In the white, every shape could be them, or could be one of those things.\n\nYou keep walking.\n\nThe end, maybe. Thanks for playing the Plaga prototype."],
	}
	card(texts[id][0], texts[id][1])
	return id
