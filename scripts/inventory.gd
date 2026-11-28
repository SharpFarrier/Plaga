class_name Inventory
extends RefCounted
## A fixed number of slots, each empty (null) or a stack {"id": String, "n": int}.
## Used for pockets (4), the backpack (12), the Rig (24), containers and dropped bags.

signal changed

var title := ""
var slots: Array = []

func _init(size: int, name := "") -> void:
	title = name
	slots.resize(size)

func size() -> int:
	return slots.size()

func get_slot(i: int):
	return slots[i]

func is_empty() -> bool:
	for s in slots:
		if s != null:
			return false
	return true

func count(id: String) -> int:
	var n := 0
	for s in slots:
		if s != null and s.id == id:
			n += s.n
	return n

## Adds up to n items; tops up existing stacks first. Returns how many didn't fit.
func add(id: String, n := 1) -> int:
	var cap := Items.stack(id)
	for s in slots:
		if n <= 0:
			break
		if s != null and s.id == id and s.n < cap:
			var k: int = mini(n, cap - s.n)
			s.n += k
			n -= k
	for i in slots.size():
		if n <= 0:
			break
		if slots[i] == null:
			var k := mini(n, cap)
			slots[i] = {"id": id, "n": k}
			n -= k
	changed.emit()
	return n

## Removes up to n of an item, last slots first. Returns how many were removed.
func remove(id: String, n := 1) -> int:
	var took := 0
	for i in range(slots.size() - 1, -1, -1):
		if took >= n:
			break
		var s = slots[i]
		if s != null and s.id == id:
			var k: int = mini(n - took, s.n)
			s.n -= k
			took += k
			if s.n <= 0:
				slots[i] = null
	if took > 0:
		changed.emit()
	return took

## Removes one item from a specific slot.
func take_one(i: int) -> String:
	var s = slots[i]
	if s == null:
		return ""
	s.n -= 1
	if s.n <= 0:
		slots[i] = null
	changed.emit()
	return s.id

func clear() -> void:
	for i in slots.size():
		slots[i] = null
	changed.emit()

## Everything as a flat list of stacks (copies).
func stacks() -> Array:
	var out := []
	for s in slots:
		if s != null:
			out.append(s.duplicate())
	return out

## Move the stack at a[i] onto b[j]: merges if same item (overflow stays behind),
## swaps otherwise. a and b may be the same inventory.
static func move(a: Inventory, i: int, b: Inventory, j: int) -> void:
	if a == b and i == j:
		return
	var src = a.slots[i]
	if src == null:
		return
	var dst = b.slots[j]
	if dst != null and dst.id == src.id:
		var k: int = mini(src.n, Items.stack(src.id) - dst.n)
		dst.n += k
		src.n -= k
		if src.n <= 0:
			a.slots[i] = null
	else:
		a.slots[i] = dst
		b.slots[j] = src
	a.changed.emit()
	if b != a:
		b.changed.emit()

## Move as much of the stack at a[i] as fits into b. Returns true if anything moved.
static func transfer(a: Inventory, i: int, b: Inventory) -> bool:
	var src = a.slots[i]
	if src == null:
		return false
	var left := b.add(src.id, src.n)
	var moved: bool = left < src.n
	if left <= 0:
		a.slots[i] = null
	else:
		src.n = left
	a.changed.emit()
	return moved
