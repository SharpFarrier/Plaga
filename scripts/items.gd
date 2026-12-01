class_name Items
## Every item in the game, in one table. Grey-box stage: items are coloured tiles in
## the inventory, no 3D models yet.
##   stack  = how many fit in one slot
##   use    = seconds it takes to use (you're slowed and can't swing meanwhile; a hit
##            interrupts it). 0 = can't be used from the inventory.

const DATA := {
	"food": {"name": "Canned food", "short": "Food", "stack": 3, "use": 1.4,
		"color": Color(0.9, 0.58, 0.25), "about": "Hunger +40"},
	"water": {"name": "Clean water", "short": "Water", "stack": 2, "use": 1.0,
		"color": Color(0.27, 0.58, 0.95), "about": "Water +45"},
	"dirty_water": {"name": "Dirty water", "short": "Dirty", "stack": 2, "use": 1.0,
		"color": Color(0.55, 0.52, 0.33), "about": "Water +45, may make you sick. Boil it first (safe house, step 3b)."},
	"bandage": {"name": "Bandage", "short": "Bandage", "stack": 5, "use": 2.0,
		"color": Color(0.88, 0.86, 0.8), "about": "Health +30"},
	"fuel": {"name": "Fuel can", "short": "Fuel", "stack": 1, "use": 2.5,
		"color": Color(0.86, 0.26, 0.22), "about": "20 L for the Rig. Use it at the Rig's boot."},
	"bottle": {"name": "Glass bottle", "short": "Bottle", "stack": 3, "use": 0.0,
		"color": Color(0.35, 0.72, 0.52), "about": "Throw it (R1 / G) to make a loud noise somewhere else."},
	"scrap": {"name": "Scrap metal", "short": "Scrap", "stack": 10, "use": 0.0,
		"color": Color(0.56, 0.58, 0.62), "about": "20 of these (with a battery and 2 wheels) bring a junk wreck back to life."},
	"battery": {"name": "Car battery", "short": "Battery", "stack": 1, "use": 0.0,
		"color": Color(0.2, 0.22, 0.26), "about": "Heavy. A junk wreck needs one to run."},
	"wheel": {"name": "Wheel", "short": "Wheel", "stack": 1, "use": 0.0,
		"color": Color(0.12, 0.12, 0.13), "about": "A junk wreck needs two."},
	"radio": {"name": "Hand radio", "short": "Radio", "stack": 1, "use": 0.0,
		"color": Color(0.75, 0.25, 0.55), "about": "Your mother's voice is on it. Halvern station, where it all started."},
}

const HUNGER_FOOD := 40.0
const WATER_DRINK := 45.0
const HEAL_BANDAGE := 30.0
const FUEL_CAN_L := 20.0
const SICK_CHANCE := 0.4

static func info(id: String) -> Dictionary:
	return DATA[id]

static func stack(id: String) -> int:
	return DATA[id].stack
