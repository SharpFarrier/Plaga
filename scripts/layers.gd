class_name Layers
## Physics layers (bit values). One place so every script agrees.
const WORLD := 1       # static ground, walls, ramps, buildings, closed doors
const VEHICLES := 2
const PROPS := 4       # loose objects: cones, crates, barrels, bottles
const INFECTED := 8    # infected movement capsules
const HITBOX := 16     # infected hit-zone areas (head, torso, arms, legs)
const PLAYER := 32
const CORPSE := 64
