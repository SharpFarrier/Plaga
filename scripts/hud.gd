class_name Hud
extends CanvasLayer
## Light-theme HUD.
## Driving: speedometer (speed, gear, revs).
## On foot: crosshair, health / hunger / water bars, a noise meter (how far your last
## sound carried), bottles, interaction prompt, a progress bar for searching and using,
## markers for bags you dropped, a red flash when hurt, and the death notice.
## Driving: also a fuel gauge.
## Both: info chips (day, time, winter countdown), stuck hint, tuning panel (Tab /
## Options), story cards, and markers: your Rig, raiders on the move, Rafa when down,
## dropped bags, and the roads out of town.
## In split screen each player has their own HUD inside their half.

signal reset_props_pressed
signal new_game_pressed
signal p2_pressed

var car: RaycastVehicle
var player: PlayerFP
var on_foot := true
var prompt := ""
var progress := -1.0              # 0..1 shows the progress bar; < 0 hides it
var progress_label := ""
var game: Node = null              # the game scene (markers need it)
var slot_index := 0
var seat := ""
var drive_cam: Camera3D = null     # this player's chase camera
var view_cam: Camera3D = null      # split screen: the camera that draws this half
var _card_box: PanelContainer
var _card_title: Label
var _card_body: Label
var _card_t := 0.0
var _winter: Label
var _slot_chip: Label

var _speed: Label
var _gear: Label
var _rpm: ProgressBar
var _dash: PanelContainer
var _pad: Label
var _fps: Label
var _mode: Label
var _hint: PanelContainer
var _panel: PanelContainer
var _sliders := {}
var _foot: Control
var _health: ProgressBar
var _health_l: Label
var _bottles: Label
var _noise: ProgressBar
var _prompt: Label
var _prompt_box: PanelContainer
var _cross: Control
var _flash: ColorRect
var _dead: PanelContainer
var upside_timer := 0.0
var _hunger: ProgressBar
var _water: ProgressBar
var _sick: Label
var _fuel: ProgressBar
var _fuel_l: Label
var _prog_box: PanelContainer
var _prog: ProgressBar
var _prog_l: Label
var _toast: PanelContainer
var _toast_l: Label
var _toast_t := 0.0
var _bags: Control
var _clock: Label
var _sleep_fade: ColorRect
var _marker := 0.0
var _marker_kill := false

const INK := Color(0.086, 0.125, 0.169)
const MUTED := Color(0.365, 0.42, 0.47)
const ACCENT := Color(0.18, 0.43, 0.93)
const LINE := Color(0.875, 0.898, 0.922)
const DANGER := Color(0.9, 0.28, 0.3)

func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(DANGER.r, DANGER.g, DANGER.b, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_flash)

	# top-left chips
	var chips := HBoxContainer.new()
	chips.position = Vector2(14, 12)
	chips.add_theme_constant_override("separation", 6)
	root.add_child(chips)
	chips.add_child(_chip("PLAGA · Prototype", ACCENT))
	_slot_chip = _chip_label(chips, "")
	_clock = _chip_label(chips, "")
	_winter = _chip_label(chips, "")
	_mode = _chip_label(chips, "")
	_pad = _chip_label(chips, "")
	_fps = _chip_label(chips, "")

	# speedometer (driving)
	_dash = _card(Vector2(200, 0))
	_dash.anchor_left = 1.0; _dash.anchor_right = 1.0; _dash.anchor_top = 1.0; _dash.anchor_bottom = 1.0
	_dash.offset_left = -218; _dash.offset_right = -18; _dash.offset_top = -132; _dash.offset_bottom = -18
	root.add_child(_dash)
	var v := VBoxContainer.new()
	_dash.add_child(v)
	var row := HBoxContainer.new()
	v.add_child(row)
	_speed = _label("0", 44, INK)
	row.add_child(_speed)
	var unit := _label("km/h", 13, MUTED)
	unit.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(unit)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	_gear = _label("N", 26, ACCENT)
	row.add_child(_gear)
	_rpm = _bar(ACCENT, 7200)
	v.add_child(_rpm)
	var frow := HBoxContainer.new()
	v.add_child(frow)
	var fl := _label("Fuel", 12, MUTED)
	fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frow.add_child(fl)
	_fuel_l = _label("", 12, INK)
	frow.add_child(_fuel_l)
	_fuel = _bar(Color(0.86, 0.26, 0.22), 60)
	v.add_child(_fuel)

	# on-foot widgets
	_foot = Control.new()
	_foot.set_anchors_preset(Control.PRESET_FULL_RECT)
	_foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_foot)
	_cross = Control.new()
	_cross.set_anchors_preset(Control.PRESET_CENTER)
	_cross.draw.connect(func():
		_cross.draw_circle(Vector2.ZERO, 3.0, Color(1, 1, 1, 0.9))
		_cross.draw_arc(Vector2.ZERO, 4.5, 0, TAU, 20, Color(0, 0, 0, 0.35), 1.2)
		if _marker > 0.0:
			# hit marker: four short slashes, red on a kill
			var col := (DANGER if _marker_kill else Color.WHITE)
			col.a = clampf(_marker * 4.0, 0.0, 1.0)
			var r0 := 9.0 + (1.0 - _marker) * 6.0
			for a in [PI / 4, 3 * PI / 4, 5 * PI / 4, 7 * PI / 4]:
				var d := Vector2(cos(a), sin(a))
				_cross.draw_line(d * r0, d * (r0 + 8.0), Color(0, 0, 0, col.a * 0.4), 4.0)
				_cross.draw_line(d * r0, d * (r0 + 8.0), col, 2.0))
	_foot.add_child(_cross)
	var stats := _card(Vector2(240, 0))
	stats.anchor_top = 1.0; stats.anchor_bottom = 1.0
	stats.offset_left = 18; stats.offset_right = 258; stats.offset_top = -192; stats.offset_bottom = -18
	_foot.add_child(stats)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 6)
	stats.add_child(sv)
	var hrow := HBoxContainer.new()
	sv.add_child(hrow)
	var hl := _label("Health", 13, MUTED)
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(hl)
	_health_l = _label("100", 13, INK)
	hrow.add_child(_health_l)
	_health = _bar(Color(0.2, 0.65, 0.4), 100)
	sv.add_child(_health)
	var hu := HBoxContainer.new()
	sv.add_child(hu)
	var hul := _label("Hunger", 13, MUTED)
	hul.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hu.add_child(hul)
	_sick = _label("Sick", 13, DANGER)
	hu.add_child(_sick)
	_hunger = _bar(Color(0.9, 0.58, 0.25), 100)
	sv.add_child(_hunger)
	sv.add_child(_label("Water", 13, MUTED))
	_water = _bar(Color(0.27, 0.58, 0.95), 100)
	sv.add_child(_water)
	var nrow := HBoxContainer.new()
	sv.add_child(nrow)
	var nl := _label("Noise", 13, MUTED)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nrow.add_child(nl)
	_bottles = _label("Bottles 5", 13, INK)
	nrow.add_child(_bottles)
	_noise = _bar(Color(0.95, 0.6, 0.2), 26)
	sv.add_child(_noise)
	_prompt_box = _card(Vector2.ZERO)
	_prompt_box.anchor_left = 0.5; _prompt_box.anchor_right = 0.5; _prompt_box.anchor_top = 0.62; _prompt_box.anchor_bottom = 0.62
	_prompt_box.offset_left = -130; _prompt_box.offset_right = 130
	_prompt = _label("", 15, INK)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_box.add_child(_prompt)
	root.add_child(_prompt_box)

	_prog_box = _card(Vector2.ZERO)
	_prog_box.anchor_left = 0.5; _prog_box.anchor_right = 0.5; _prog_box.anchor_top = 0.69; _prog_box.anchor_bottom = 0.69
	_prog_box.offset_left = -110; _prog_box.offset_right = 110
	var pv := VBoxContainer.new()
	_prog_box.add_child(pv)
	_prog_l = _label("", 13, MUTED)
	_prog_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(_prog_l)
	_prog = _bar(ACCENT, 1.0)
	_prog.step = 0.0
	pv.add_child(_prog)
	root.add_child(_prog_box)

	_toast = _card(Vector2.ZERO)
	_toast.anchor_left = 0.5; _toast.anchor_right = 0.5; _toast.anchor_top = 0.14; _toast.anchor_bottom = 0.14
	_toast.offset_left = -230; _toast.offset_right = 230
	_toast_l = _label("", 14, INK)
	_toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.add_child(_toast_l)
	_toast.visible = false
	root.add_child(_toast)

	# markers for bags you dropped when you died
	_bags = Control.new()
	_bags.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bags.draw.connect(_draw_markers)
	root.add_child(_bags)

	_card_box = _card(Vector2.ZERO)
	_card_box.anchor_left = 0.5; _card_box.anchor_right = 0.5; _card_box.anchor_top = 0.08; _card_box.anchor_bottom = 0.08
	_card_box.offset_left = -270; _card_box.offset_right = 270
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	_card_box.add_child(cv)
	_card_title = _label("", 20, INK)
	cv.add_child(_card_title)
	_card_body = _label("", 14, INK)
	_card_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_body.custom_minimum_size = Vector2(500, 0)
	cv.add_child(_card_body)
	_card_box.visible = false
	root.add_child(_card_box)

	_hint = _card(Vector2.ZERO)
	_hint.anchor_left = 0.5; _hint.anchor_right = 0.5; _hint.anchor_top = 0.25; _hint.anchor_bottom = 0.25
	_hint.offset_left = -170; _hint.offset_right = 170
	_hint.add_child(_label("Stuck? Press Triangle / Y or R to reset", 15, INK))
	_hint.visible = false
	root.add_child(_hint)

	_dead = _card(Vector2.ZERO)
	_dead.anchor_left = 0.5; _dead.anchor_right = 0.5; _dead.anchor_top = 0.4; _dead.anchor_bottom = 0.4
	_dead.offset_left = -230; _dead.offset_right = 230
	var dl := _label("You died. Your pockets dropped where you fell.\nYou'll wake up in the safe house. Backpack and Rig are safe.", 15, DANGER)
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dead.add_child(dl)
	_dead.visible = false
	root.add_child(_dead)

	_build_panel(root)
	_sleep_fade = ColorRect.new()
	_sleep_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sleep_fade.color = Color(0.04, 0.05, 0.09, 0.0)
	_sleep_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_sleep_fade)
	if player:
		player.got_sick.connect(func(): toast("The water was bad. You feel sick."))
		player.hit_landed.connect(func(kind):
			_marker = 1.0 if kind == "kill" else 0.6
			_marker_kill = kind == "kill")

func _bar(color: Color, max_v: float) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(0, 7)
	b.max_value = max_v
	var bg := StyleBoxFlat.new(); bg.bg_color = Color(0.91, 0.93, 0.95); bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new(); fg.bg_color = color; fg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	return b

func _card(min_size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = min_size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.92)
	sb.border_color = LINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(16)
	sb.content_margin_left = 16; sb.content_margin_right = 16
	sb.content_margin_top = 10; sb.content_margin_bottom = 12
	sb.shadow_color = Color(0.08, 0.16, 0.24, 0.08)
	sb.shadow_size = 8
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

func _chip(text: String, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.9)
	sb.border_color = LINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 12; sb.content_margin_right = 12
	sb.content_margin_top = 5; sb.content_margin_bottom = 5
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(_label(text, 13, color))
	return p

func _chip_label(parent: Node, text: String) -> Label:
	var c := _chip(text, MUTED)
	parent.add_child(c)
	return c.get_child(0)

func _build_panel(root: Control) -> void:
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.border_color = LINE
	sb.border_width_left = 1
	sb.content_margin_left = 16; sb.content_margin_right = 16
	sb.content_margin_top = 12; sb.content_margin_bottom = 12
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.anchor_left = 1.0; _panel.anchor_right = 1.0; _panel.anchor_bottom = 1.0
	_panel.offset_left = -360
	_panel.visible = false
	root.add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var title := _label("Tuning", 17, INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_label("Tab / Options to close", 12, MUTED))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	scroll.add_child(rows)
	for s in Tune.SLIDERS:
		var key: String = s[0]
		var r := HBoxContainer.new()
		rows.add_child(r)
		var name_l := _label(s[1], 13, INK)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(name_l)
		var val_l := _label("", 13, ACCENT)
		r.add_child(val_l)
		var sl := HSlider.new()
		sl.min_value = s[2]; sl.max_value = s[3]; sl.step = s[4]
		sl.value = Tune.g(key)
		sl.custom_minimum_size = Vector2(0, 24)
		rows.add_child(sl)
		var step: float = s[4]
		var fmt := func(x: float) -> String:
			return ("%.2f" % x) if step < 0.1 else (("%.1f" % x) if step < 1.0 else ("%d" % int(round(x))))
		val_l.text = fmt.call(sl.value)
		sl.value_changed.connect(func(x):
			Tune.set_value(key, x)
			val_l.text = fmt.call(x))
		_sliders[key] = {"slider": sl, "label": val_l, "fmt": fmt}
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	col.add_child(foot)
	var b_def := Button.new(); b_def.text = "Defaults"; b_def.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b_copy := Button.new(); b_copy.text = "Copy values"; b_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b_props := Button.new(); b_props.text = "Reset props"; b_props.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(b_def); foot.add_child(b_copy); foot.add_child(b_props)
	b_def.pressed.connect(func():
		Tune.reset_defaults()
		for k in _sliders:
			_sliders[k].slider.set_value_no_signal(Tune.g(k))
			_sliders[k].label.text = _sliders[k].fmt.call(Tune.g(k)))
	b_copy.pressed.connect(func():
		DisplayServer.clipboard_set(Tune.as_json())
		b_copy.text = "Copied")
	b_props.pressed.connect(func(): reset_props_pressed.emit())
	var b_new := Button.new()
	b_new.text = "New game (deletes the save)"
	col.add_child(b_new)
	b_new.pressed.connect(func(): new_game_pressed.emit())
	var b_p2 := Button.new()
	b_p2.text = "Player 2: join on a controller"
	col.add_child(b_p2)
	b_p2.pressed.connect(func(): p2_pressed.emit())

func panel_open() -> bool:
	return _panel.visible

func toggle_panel() -> void:
	_panel.visible = not _panel.visible

## Fade the screen to dark (1) or back (0). Await it to wait for the fade.
func fade(to: float, seconds: float) -> void:
	var tw := create_tween()
	tw.tween_property(_sleep_fade, "color:a", to, seconds)
	await tw.finished

func toast(text: String, seconds := 3.0) -> void:
	_toast_l.text = text
	_toast_t = seconds

## A story card: big, near the top, stays for a while.
func show_card(title: String, body: String, seconds := 14.0) -> void:
	_card_title.text = title
	_card_body.text = body
	_card_t = seconds

func card_visible() -> bool:
	return _card_t > 0.0

## The camera this HUD's view is drawn with.
func _cam() -> Camera3D:
	if view_cam:
		return view_cam
	if on_foot or drive_cam == null:
		return player.cam
	return drive_cam

func _here() -> Vector3:
	if not on_foot and car:
		return car.global_position
	return player.global_position

func _draw_markers() -> void:
	if player == null:
		return
	var cam := _cam()
	if cam == null or not cam.is_inside_tree():
		return
	var here := _here()
	for b in get_tree().get_nodes_in_group("bag"):
		_marker_at(cam, b.global_position + Vector3(0, 0.6, 0), "Your bag · %d m" % int(here.distance_to(b.global_position)), Color(0.95, 0.5, 0.15))
	if game == null:
		return
	var rig: RaycastVehicle = game.car
	if rig and is_instance_valid(rig) and rig.is_inside_tree() and (on_foot or car != rig):
		var d := here.distance_to(rig.global_position)
		if d > 12.0:
			var label := ("Rig (stolen) · %d m" if rig.stolen else ("Rig (raiders!) · %d m" if rig.ai else "Rig · %d m")) % int(d)
			_marker_at(cam, rig.global_position + Vector3(0, 2.2, 0), label, DANGER if (rig.stolen or rig.ai) else ACCENT)
	var r: Raiders = game.raiders
	if r and r.phase != "" and is_instance_valid(r.truck):
		_marker_at(cam, r.truck.global_position + Vector3(0, 4.6, 0), "Raiders · %d m" % int(here.distance_to(r.truck.global_position)), DANGER)
	var c: Companion = game.companion
	if c and c.is_down():
		_marker_at(cam, c.global_position + Vector3(0, 1.0, 0), "Rafa is down · %d m" % int(here.distance_to(c.global_position)), DANGER)
	if game.city:
		for e in game.city.exits:
			if e.flag != "" and not game.story.has(e.flag):
				continue
			var d2 := here.distance_to(e.pos)
			if d2 < 180.0:
				_marker_at(cam, e.pos + Vector3(0, 3.0, 0), "Road to %s · %d m" % [e.label, int(d2)], Color(0.2, 0.6, 0.4))

func _marker_at(cam: Camera3D, at: Vector3, txt: String, col: Color) -> void:
	if cam.is_position_behind(at):
		return
	var sp := cam.unproject_position(at)
	var font := ThemeDB.fallback_font
	var pts := PackedVector2Array([sp + Vector2(0, -9), sp + Vector2(7, 0), sp + Vector2(0, 9), sp + Vector2(-7, 0)])
	_bags.draw_colored_polygon(pts, col)
	_bags.draw_polyline(pts + PackedVector2Array([pts[0]]), Color.WHITE, 1.5)
	_bags.draw_string(font, sp + Vector2(-90, -16), txt, HORIZONTAL_ALIGNMENT_CENTER, 180, 12, INK)

func flash_damage(amount: float) -> void:
	_flash.color.a = clampf(_flash.color.a + amount / 40.0, 0.0, 0.55)

func _process(dt: float) -> void:
	_fps.text = "%d fps" % Engine.get_frames_per_second()
	_clock.text = "Day %d · %s · %s" % [Clock.day, Clock.time_text(), Clock.part_of_day()]
	_clock.add_theme_color_override("font_color", DANGER if Clock.night() > 0.5 else MUTED)
	var pn := Controls.pad_name()
	_pad.text = ("Controller: " + pn) if pn != "" else "Keyboard + mouse"
	if on_foot:
		_mode.text = "On foot"
	elif seat == "passenger":
		_mode.text = "Riding along"
	else:
		_mode.text = "Driving " + (car.display_name.to_lower() if car else "")
	_slot_chip.get_parent().visible = view_cam != null
	_slot_chip.text = "Player %d" % (slot_index + 1)
	var dtw := Clock.days_to_winter()
	_winter.text = "Winter" if Clock.is_winter() else ("Winter in %d day%s" % [dtw, "" if dtw == 1 else "s"])
	_winter.add_theme_color_override("font_color", DANGER if dtw <= 3 else MUTED)
	_card_t -= dt / maxf(Engine.time_scale, 0.0001)
	_card_box.visible = _card_t > 0.0
	_bags.queue_redraw()
	var rdt := dt / maxf(Engine.time_scale, 0.0001)   # HUD runs in real time (hit freezes)
	_flash.color.a = maxf(0.0, _flash.color.a - rdt * 0.9)
	_marker = maxf(0.0, _marker - rdt * 3.0)
	_dash.visible = not on_foot
	_foot.visible = on_foot
	_prompt_box.visible = prompt != ""
	_prog_box.visible = progress >= 0.0
	if progress >= 0.0:
		_prog.value = clampf(progress, 0.0, 1.0)
		_prog_l.text = progress_label
	_toast_t -= rdt
	_toast.visible = _toast_t > 0.0
	_prompt.text = prompt
	if car and not on_foot:
		_speed.text = str(int(round(absf(car.speed) * 3.6)))
		_fuel.value = car.fuel
		_fuel_l.text = ("%.0f L" % car.fuel) if car.fuel > 0.0 else "Empty"
		_fuel_l.add_theme_color_override("font_color", DANGER if car.fuel < 8.0 else INK)
		if car.gear == -1:
			_gear.text = "R"
		elif absf(car.speed) < 0.5 and car.throttle_applied < 0.05:
			_gear.text = "N"
		else:
			_gear.text = str(car.gear)
		_rpm.value = car.rpm
		upside_timer = upside_timer + dt if car.is_upside_down() else 0.0
	else:
		upside_timer = 0.0
	_hint.visible = upside_timer > 1.2
	if player:
		_health.value = player.health
		_health_l.text = str(int(ceil(player.health)))
		_noise.value = player.noise_level
		_bottles.text = "Bottles %d" % player.bottles
		_hunger.value = player.hunger
		_water.value = player.water
		_sick.visible = player.sick > 0.0
		_dead.visible = not player.alive
		_cross.queue_redraw()
