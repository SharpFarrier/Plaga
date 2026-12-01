class_name InventoryUI
extends Control
## The inventory screen: your pockets and backpack on the left, whatever you opened
## (a cupboard, a body, a dropped bag, the Rig's boot) on the right. The world keeps
## running while it's open, so an infected can catch you mid-search.
##
## Controller: stick / D-pad move · Cross pick up / put down · Square use ·
##             Triangle send across · Circle or Back close
## Keyboard:   arrows / WASD move · Enter or Space pick up / put down · Q use ·
##             T send across · I or Esc close
## Mouse:      click pick up / put down · right-click use · Shift-click send across

signal closed

const SLOT := 68.0
const GAP := 6.0
const INK := Color(0.086, 0.125, 0.169)
const MUTED := Color(0.365, 0.42, 0.47)
const ACCENT := Color(0.18, 0.43, 0.93)
const LINE := Color(0.875, 0.898, 0.922)
const SLOT_BG := Color(0.955, 0.962, 0.97)

var player: PlayerFP
## Which controller drives this screen: -1 = any (player 1 alone), otherwise only that
## device. `keyboard` = keyboard and mouse work here too (player 1).
var pad_device := -1
var keyboard := true
var other: Inventory = null
var rig: Node = null              # the vehicle, when the right side is the Rig's boot

var _cells: Array = []            # [{inv, idx, panel, chip, name, count}]
var _cursor := 0
var _held := {}                   # {inv, idx}
var _repeat := 0.0
var _left: VBoxContainer
var _right: VBoxContainer
var _detail: Label
var _detail_sub: Label
var _hint: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.9, 0.93, 0.96, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.border_color = LINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(20)
	sb.content_margin_left = 24; sb.content_margin_right = 24
	sb.content_margin_top = 18; sb.content_margin_bottom = 18
	sb.shadow_color = Color(0.08, 0.16, 0.24, 0.12)
	sb.shadow_size = 16
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	card.add_child(col)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 36)
	col.add_child(row)
	_left = VBoxContainer.new()
	_left.add_theme_constant_override("separation", 8)
	row.add_child(_left)
	var sep := ColorRect.new()
	sep.color = LINE
	sep.custom_minimum_size = Vector2(1, 0)
	row.add_child(sep)
	_right = VBoxContainer.new()
	_right.add_theme_constant_override("separation", 8)
	_right.custom_minimum_size = Vector2(6 * SLOT + 5 * GAP, 0)
	row.add_child(_right)
	var line := ColorRect.new()
	line.color = LINE
	line.custom_minimum_size = Vector2(0, 1)
	col.add_child(line)
	_detail = _label("", 16, INK)
	col.add_child(_detail)
	_detail_sub = _label("", 13, MUTED)
	_detail_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_sub.custom_minimum_size = Vector2(760, 0)
	col.add_child(_detail_sub)
	_hint = _label("", 12, MUTED)
	col.add_child(_hint)

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

func is_open() -> bool:
	return visible

## Open with an optional container on the right. `vehicle` = the Rig when its boot is open.
func open(p: PlayerFP, container: Inventory = null, vehicle: Node = null) -> void:
	player = p
	other = container
	rig = vehicle
	_held = {}
	_build()
	_cursor = clampi(_cursor, 0, _cells.size() - 1)
	# start on the first full slot of the container, if there is one
	if other:
		for i in _cells.size():
			if _cells[i].inv == other and other.get_slot(_cells[i].idx) != null:
				_cursor = i
				break
	visible = true

func close() -> void:
	if not visible:
		return
	visible = false
	_held = {}
	closed.emit()

func _build() -> void:
	for c in _left.get_children():
		c.queue_free()
	for c in _right.get_children():
		c.queue_free()
	_cells.clear()
	_section(_left, "Pockets", "dropped where you die", player.pockets, 4)
	_section(_left, "Backpack", "kept when you die", player.backpack, 4)
	if other:
		var sub := "never touched by your death" if rig else ""
		_section(_right, other.title, sub, other, 6)
	else:
		_right.add_child(_label("Nothing open", 15, INK))
		var l := _label("Search a cupboard, a car or a body,\nor open the Rig's boot.", 13, MUTED)
		_right.add_child(l)

func _section(parent: VBoxContainer, title: String, sub: String, inv: Inventory, cols: int) -> void:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	parent.add_child(head)
	head.add_child(_label(title, 15, INK))
	if sub != "":
		var s := _label(sub, 12, MUTED)
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(s)
	var grid := GridContainer.new()
	grid.columns = cols
	grid.add_theme_constant_override("h_separation", int(GAP))
	grid.add_theme_constant_override("v_separation", int(GAP))
	parent.add_child(grid)
	for i in inv.size():
		var panel := Panel.new()
		panel.custom_minimum_size = Vector2(SLOT, SLOT)
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		var chip := ColorRect.new()
		chip.position = Vector2(12, 9)
		chip.size = Vector2(SLOT - 24, 24)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(chip)
		var nm := _label("", 11, INK)
		nm.position = Vector2(6, 37)
		nm.size = Vector2(SLOT - 12, 16)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(nm)
		var cnt := _label("", 11, MUTED)
		cnt.position = Vector2(6, 52)
		cnt.size = Vector2(SLOT - 12, 14)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(cnt)
		grid.add_child(panel)
		var cell_i := _cells.size()
		_cells.append({"inv": inv, "idx": i, "panel": panel, "chip": chip, "name": nm, "count": cnt})
		panel.gui_input.connect(func(e): _slot_mouse(cell_i, e))

# ---------------------------------------------------------------- actions
func select() -> void:
	var c: Dictionary = _cells[_cursor]
	if _held.is_empty():
		if c.inv.get_slot(c.idx) != null:
			_held = {"inv": c.inv, "idx": c.idx}
	else:
		Inventory.move(_held.inv, _held.idx, c.inv, c.idx)
		_held = {}

func use_selected() -> bool:
	var c: Dictionary = _cells[_cursor]
	var s = c.inv.get_slot(c.idx)
	if s == null:
		return false
	var target: Node = rig if (s.id == "fuel" and rig) else null
	return player.start_use(c.inv, c.idx, target)

## Send the stack across: from the container into pockets then backpack, or from you
## into the container (or between pockets and backpack when nothing is open).
func send_across() -> bool:
	var c: Dictionary = _cells[_cursor]
	_held = {}
	if c.inv == other:
		var moved := Inventory.transfer(c.inv, c.idx, player.pockets)
		if c.inv.get_slot(c.idx) != null:
			moved = Inventory.transfer(c.inv, c.idx, player.backpack) or moved
		return moved
	var dest: Inventory = other if other else (player.backpack if c.inv == player.pockets else player.pockets)
	return Inventory.transfer(c.inv, c.idx, dest)

func move_cursor(dir: Vector2) -> void:
	var from: Vector2 = _center(_cursor)
	var best := -1
	var best_score := INF
	for i in _cells.size():
		if i == _cursor:
			continue
		var d: Vector2 = _center(i) - from
		var along := d.dot(dir)
		if along <= 1.0:
			continue
		var across := absf(d.cross(dir))
		var score := along + across * 2.5
		if score < best_score:
			best_score = score
			best = i
	if best >= 0:
		_cursor = best

func _center(i: int) -> Vector2:
	var p: Panel = _cells[i].panel
	return p.global_position + p.size / 2.0

# ---------------------------------------------------------------- input
func _slot_mouse(i: int, e: InputEvent) -> void:
	if not (e is InputEventMouseButton and e.pressed):
		return
	_cursor = i
	if e.button_index == MOUSE_BUTTON_LEFT:
		if e.shift_pressed:
			send_across()
		else:
			select()
	elif e.button_index == MOUSE_BUTTON_RIGHT:
		use_selected()

func _input(e: InputEvent) -> void:
	if not visible:
		return
	var handled := true
	if e is InputEventJoypadButton and pad_device >= 0 and e.device != pad_device:
		return
	if (e is InputEventKey or e is InputEventMouse) and not keyboard:
		return
	if e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_DPAD_LEFT: move_cursor(Vector2.LEFT)
			JOY_BUTTON_DPAD_RIGHT: move_cursor(Vector2.RIGHT)
			JOY_BUTTON_DPAD_UP: move_cursor(Vector2.UP)
			JOY_BUTTON_DPAD_DOWN: move_cursor(Vector2.DOWN)
			JOY_BUTTON_A: select()
			JOY_BUTTON_X: use_selected()
			JOY_BUTTON_Y: send_across()
			JOY_BUTTON_B, JOY_BUTTON_BACK: close()
			_: handled = false
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.physical_keycode:
			KEY_LEFT, KEY_A: move_cursor(Vector2.LEFT)
			KEY_RIGHT, KEY_D: move_cursor(Vector2.RIGHT)
			KEY_UP, KEY_W: move_cursor(Vector2.UP)
			KEY_DOWN, KEY_S: move_cursor(Vector2.DOWN)
			KEY_ENTER, KEY_SPACE, KEY_KP_ENTER: select()
			KEY_Q: use_selected()
			KEY_T: send_across()
			KEY_I, KEY_ESCAPE, KEY_TAB: close()
			_: handled = false
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	if not visible:
		return
	if player == null or not player.alive:
		close()
		return
	# left stick navigation with repeat
	var id := pad_device if pad_device >= 0 else Controls.pad_id()
	if id >= 0:
		var v := Vector2(Input.get_joy_axis(id, JOY_AXIS_LEFT_X), Input.get_joy_axis(id, JOY_AXIS_LEFT_Y))
		_repeat -= dt
		if v.length() > 0.6:
			if _repeat <= 0.0:
				move_cursor(Vector2(roundf(v.x), 0) if absf(v.x) > absf(v.y) else Vector2(0, roundf(v.y)))
				_repeat = 0.2
		else:
			_repeat = 0.0
	_refresh()

func _refresh() -> void:
	for i in _cells.size():
		var c: Dictionary = _cells[i]
		var s = c.inv.get_slot(c.idx)
		var held: bool = not _held.is_empty() and _held.inv == c.inv and _held.idx == c.idx
		var sb := StyleBoxFlat.new()
		sb.bg_color = SLOT_BG
		sb.set_corner_radius_all(12)
		sb.border_color = ACCENT if i == _cursor else LINE
		sb.set_border_width_all(3 if i == _cursor else 1)
		if held:
			sb.bg_color = Color(0.88, 0.92, 1.0)
		c.panel.add_theme_stylebox_override("panel", sb)
		c.chip.visible = s != null
		if s != null:
			var info := Items.info(s.id)
			c.chip.color = info.color
			c.name.text = info.short
			c.count.text = ("× %d" % s.n) if s.n > 1 else ""
		else:
			c.name.text = ""
			c.count.text = ""
	var cur: Dictionary = _cells[_cursor]
	var cs = cur.inv.get_slot(cur.idx)
	if cs != null:
		var info := Items.info(cs.id)
		_detail.text = "%s%s" % [info.name, (" × %d" % cs.n) if cs.n > 1 else ""]
		_detail_sub.text = info.about
	else:
		_detail.text = cur.inv.title
		_detail_sub.text = "Empty slot"
	if not player.using.is_empty():
		_detail_sub.text = "Using %s…  %d%%" % [Items.info(player.using.id).name, int(player.use_progress() * 100.0)]
	var pad := Controls.using_pad or pad_device >= 0
	if pad:
		_hint.text = "Cross: pick up / put down    Square: use    Triangle: send across    Circle: close"
	else:
		_hint.text = "Click or Enter: pick up / put down    Right-click or Q: use    Shift-click or T: send across    I / Esc: close"
	if not _held.is_empty():
		_hint.text = "Holding %s. Put it in another slot to move or swap it." % Items.info(_held.inv.get_slot(_held.idx).id).name if _held.inv.get_slot(_held.idx) != null else _hint.text
