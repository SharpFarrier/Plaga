class_name Hud
extends CanvasLayer
## Light-theme HUD: top-left info chips, bottom-right speedometer, a stuck hint,
## and the tuning panel (Tab / Start) with live sliders.

signal reset_props_pressed

var car: RaycastVehicle
var _speed: Label
var _gear: Label
var _rpm: ProgressBar
var _pad: Label
var _fps: Label
var _hint: PanelContainer
var _panel: PanelContainer
var _sliders := {}
var upside_timer := 0.0

const INK := Color(0.086, 0.125, 0.169)
const MUTED := Color(0.365, 0.42, 0.47)
const ACCENT := Color(0.18, 0.43, 0.93)
const LINE := Color(0.875, 0.898, 0.922)

func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# top-left chips
	var chips := HBoxContainer.new()
	chips.position = Vector2(14, 12)
	chips.add_theme_constant_override("separation", 6)
	root.add_child(chips)
	chips.add_child(_chip("PLAGA · Step 1 · the car", ACCENT))
	_pad = _chip_label(chips, "")
	_fps = _chip_label(chips, "")

	# speedometer
	var dash := _card(Vector2(200, 0))
	dash.anchor_left = 1.0; dash.anchor_right = 1.0; dash.anchor_top = 1.0; dash.anchor_bottom = 1.0
	dash.offset_left = -218; dash.offset_right = -18; dash.offset_top = -96; dash.offset_bottom = -18
	root.add_child(dash)
	var v := VBoxContainer.new()
	dash.add_child(v)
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
	_rpm = ProgressBar.new()
	_rpm.show_percentage = false
	_rpm.custom_minimum_size = Vector2(0, 7)
	_rpm.max_value = 7200
	var bg := StyleBoxFlat.new(); bg.bg_color = Color(0.91, 0.93, 0.95); bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new(); fg.bg_color = ACCENT; fg.set_corner_radius_all(4)
	_rpm.add_theme_stylebox_override("background", bg)
	_rpm.add_theme_stylebox_override("fill", fg)
	v.add_child(_rpm)

	# stuck hint
	_hint = _card(Vector2.ZERO)
	_hint.anchor_left = 0.5; _hint.anchor_right = 0.5; _hint.anchor_top = 0.25; _hint.anchor_bottom = 0.25
	_hint.offset_left = -170; _hint.offset_right = 170
	_hint.add_child(_label("Stuck? Press Triangle / Y or R to reset", 15, INK))
	_hint.visible = false
	root.add_child(_hint)

	_build_panel(root)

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
		sl.value_changed.connect(func(x): Tune.set_value(key, x); val_l.text = fmt.call(x))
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

func toggle_panel() -> void:
	_panel.visible = not _panel.visible

func _process(dt: float) -> void:
	if car == null:
		return
	_speed.text = str(int(round(absf(car.speed) * 3.6)))
	if car.gear == -1:
		_gear.text = "R"
	elif absf(car.speed) < 0.5 and car.throttle_applied < 0.05:
		_gear.text = "N"
	else:
		_gear.text = str(car.gear)
	_rpm.value = car.rpm
	var pn := Controls.pad_name()
	_pad.text = ("Controller: " + pn) if pn != "" else "Keyboard · connect a controller"
	_fps.text = "%d fps" % Engine.get_frames_per_second()
	upside_timer = upside_timer + dt if car.is_upside_down() else 0.0
	_hint.visible = upside_timer > 1.2
