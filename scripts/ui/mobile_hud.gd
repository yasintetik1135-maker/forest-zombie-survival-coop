extends CanvasLayer
## Landscape mobile touch controls (virtual joystick + multi-touch look pad + action buttons),
## compass with POI tracker, FPS counter, toast notifications, and Graphics/Sensitivity settings panel.

@export var player_path: NodePath
@export var atmosphere_path: NodePath

var _player: Node = null
var _atmosphere: Node = null

# Touch tracking (independent finger IDs so move + look + buttons work simultaneously)
var _joy_touch_id: int = -1
var _joy_origin: Vector2 = Vector2.ZERO
var _joy_radius: float = 78.0
var _look_touch_id: int = -1

var _joy_base: Panel
var _joy_knob: Panel
var _fps_label: Label
var _compass_label: Label
var _poi_label: Label
var _interact_btn: Button
var _interact_prompt_label: Label
var _toast_label: Label
var _toast_timer: float = 0.0
var _settings_panel: PanelContainer
var _sens_value_label: Label
var _weather_label: Label
var _time_label: Label


func _ready() -> void:
	_player = get_node_or_null(player_path)
	_atmosphere = get_node_or_null(atmosphere_path)
	_build_hud()

	if _player:
		_player.interact_target_changed.connect(_on_interact_target_changed)
		_player.toast_requested.connect(show_toast)
	GameConfig.fps_visibility_changed.connect(func(v: bool): _fps_label.visible = v)
	_fps_label.visible = GameConfig.show_fps


func _build_hud() -> void:
	var root := Control.new()
	root.name = "HUDRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Center crosshair dot
	var cross := ColorRect.new()
	cross.size = Vector2(5, 5)
	cross.color = Color(1, 1, 1, 0.72)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.offset_left = -2.5
	cross.offset_top = -2.5
	cross.offset_right = 2.5
	cross.offset_bottom = 2.5
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)

	# Top-left FPS badge with drop shadow for sky readability
	_fps_label = Label.new()
	_fps_label.position = Vector2(18, 14)
	_fps_label.text = "FPS: 60"
	_fps_label.add_theme_font_size_override("font_size", 18)
	_fps_label.add_theme_color_override("font_color", Color(0.88, 0.98, 0.88))
	_fps_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_fps_label.add_theme_constant_override("shadow_offset_x", 1)
	_fps_label.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(_fps_label)

	# Top-center Compass + Nearest POI with semi-transparent dark backdrop pill
	var compass_panel := PanelContainer.new()
	compass_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	compass_panel.offset_left = -205
	compass_panel.offset_right = 205
	compass_panel.offset_top = 8
	compass_panel.offset_bottom = 68
	compass_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cp_style := StyleBoxFlat.new()
	cp_style.bg_color = Color(0.04, 0.07, 0.09, 0.68)
	cp_style.border_color = Color(0.75, 0.85, 0.80, 0.28)
	cp_style.set_border_width_all(1)
	cp_style.set_corner_radius_all(12)
	cp_style.set_content_margin_all(6)
	compass_panel.add_theme_stylebox_override("panel", cp_style)
	root.add_child(compass_panel)

	var compass_box := VBoxContainer.new()
	compass_box.add_theme_constant_override("separation", 2)
	compass_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	compass_panel.add_child(compass_box)

	_compass_label = Label.new()
	_compass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass_label.add_theme_font_size_override("font_size", 20)
	_compass_label.add_theme_color_override("font_color", Color(0.98, 0.98, 0.94))
	_compass_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_compass_label.add_theme_constant_override("shadow_offset_x", 1)
	_compass_label.add_theme_constant_override("shadow_offset_y", 2)
	compass_box.add_child(_compass_label)

	_poi_label = Label.new()
	_poi_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_poi_label.add_theme_font_size_override("font_size", 14)
	_poi_label.add_theme_color_override("font_color", Color(0.82, 0.94, 0.86))
	_poi_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_poi_label.add_theme_constant_override("shadow_offset_x", 1)
	_poi_label.add_theme_constant_override("shadow_offset_y", 1)
	compass_box.add_child(_poi_label)

	# Top-right Utility Bar (Book, Bag, Settings)
	var top_right := HBoxContainer.new()
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -330
	top_right.offset_right = -14
	top_right.offset_top = 12
	top_right.offset_bottom = 58
	top_right.add_theme_constant_override("separation", 8)
	root.add_child(top_right)

	var book_btn := _make_btn("Kitap", Vector2(92, 44), func(): show_toast("3D Hayatta Kalma Kitabı Faz 3'te açılacak!"))
	var bag_btn := _make_btn("Çanta", Vector2(92, 44), func(): show_toast("3D Örtü Envanter & Üretim Faz 3'te açılacak!"))
	var set_btn := _make_btn("Ayarlar", Vector2(104, 44), _toggle_settings)
	top_right.add_child(book_btn)
	top_right.add_child(bag_btn)
	top_right.add_child(set_btn)

	# Interact Prompt Label (above center-bottom)
	_interact_prompt_label = Label.new()
	_interact_prompt_label.set_anchors_preset(Control.PRESET_CENTER)
	_interact_prompt_label.offset_left = -220
	_interact_prompt_label.offset_right = 220
	_interact_prompt_label.offset_top = 42
	_interact_prompt_label.offset_bottom = 76
	_interact_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_prompt_label.add_theme_font_size_override("font_size", 18)
	_interact_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.55))
	_interact_prompt_label.visible = false
	_interact_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_interact_prompt_label)

	# Toast Banner
	_toast_label = Label.new()
	_toast_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast_label.offset_left = -300
	_toast_label.offset_right = 300
	_toast_label.offset_top = -95
	_toast_label.offset_bottom = -55
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 17)
	_toast_label.add_theme_color_override("font_color", Color(0.95, 0.98, 0.88))
	_toast_label.visible = false
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toast_label)

	# Virtual Joystick Visual (bottom-left)
	_joy_base = Panel.new()
	_joy_base.size = Vector2(_joy_radius * 2.0, _joy_radius * 2.0)
	_joy_base.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_joy_base.offset_left = 48
	_joy_base.offset_top = -210
	_joy_base.offset_right = 48 + _joy_radius * 2.0
	_joy_base.offset_bottom = -210 + _joy_radius * 2.0
	_joy_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var base_style := StyleBoxFlat.new()
	base_style.bg_color = Color(0.08, 0.12, 0.14, 0.36)
	base_style.border_color = Color(0.8, 0.9, 0.85, 0.45)
	base_style.set_border_width_all(2)
	base_style.set_corner_radius_all(int(_joy_radius))
	_joy_base.add_theme_stylebox_override("panel", base_style)
	root.add_child(_joy_base)

	_joy_knob = Panel.new()
	_joy_knob.size = Vector2(58, 58)
	_joy_knob.position = Vector2(_joy_radius - 29, _joy_radius - 29)
	_joy_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var knob_style := StyleBoxFlat.new()
	knob_style.bg_color = Color(0.85, 0.92, 0.88, 0.65)
	knob_style.set_corner_radius_all(29)
	_joy_knob.add_theme_stylebox_override("panel", knob_style)
	_joy_base.add_child(_joy_knob)

	# Bottom-Right Action Buttons
	var right_cluster := Control.new()
	right_cluster.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	right_cluster.offset_left = -290
	right_cluster.offset_top = -255
	right_cluster.offset_right = -16
	right_cluster.offset_bottom = -16
	right_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(right_cluster)

	var swing_btn := _make_btn("BALTA", Vector2(96, 96), func(): if _player: _player.trigger_attack(), Color(0.62, 0.22, 0.16, 0.72))
	swing_btn.position = Vector2(168, 128)
	right_cluster.add_child(swing_btn)

	var jump_btn := _make_btn("Zıpla", Vector2(74, 62), func(): if _player: _player.trigger_jump())
	jump_btn.position = Vector2(184, 52)
	right_cluster.add_child(jump_btn)

	var crouch_btn := _make_btn("Eğil", Vector2(74, 62), func(): if _player: _player.toggle_crouch())
	crouch_btn.position = Vector2(82, 162)
	right_cluster.add_child(crouch_btn)

	var flash_btn := _make_btn("Fener", Vector2(74, 62), func(): if _player: _player.toggle_flashlight())
	flash_btn.position = Vector2(82, 86)
	right_cluster.add_child(flash_btn)

	_interact_btn = _make_btn("Etkileş", Vector2(88, 56), func(): if _player: _player.trigger_interact(), Color(0.22, 0.50, 0.30, 0.82))
	_interact_btn.position = Vector2(0, 126)
	_interact_btn.visible = false
	right_cluster.add_child(_interact_btn)

	_build_settings_panel(root)


func _make_btn(label: String, min_sz: Vector2, callback: Callable, bg: Color = Color(0.10, 0.15, 0.18, 0.62)) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = min_sz
	btn.size = min_sz
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 16)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.8, 0.9, 0.86, 0.45)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	btn.add_theme_stylebox_override("normal", sb)
	var sb_p := sb.duplicate() as StyleBoxFlat
	sb_p.bg_color = bg.lightened(0.2)
	btn.add_theme_stylebox_override("pressed", sb_p)
	btn.pressed.connect(callback)
	return btn


func _build_settings_panel(parent: Control) -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.set_anchors_preset(Control.PRESET_CENTER)
	_settings_panel.offset_left = -250
	_settings_panel.offset_right = 250
	_settings_panel.offset_top = -195
	_settings_panel.offset_bottom = 195
	_settings_panel.visible = false

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.10, 0.12, 0.94)
	sb.border_color = Color(0.45, 0.62, 0.52, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(18)
	_settings_panel.add_theme_stylebox_override("panel", sb)
	parent.add_child(_settings_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_settings_panel.add_child(vbox)

	var title := Label.new()
	title.text = "Grafik, Hassasiyet ve Atmosfer Ayarları"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	vbox.add_child(title)

	# Quality buttons
	var q_row := HBoxContainer.new()
	q_row.alignment = BoxContainer.ALIGNMENT_CENTER
	q_row.add_theme_constant_override("separation", 10)
	vbox.add_child(q_row)
	q_row.add_child(_make_btn("Düşük", Vector2(115, 42), func(): _set_quality(GameConfig.GraphicsQuality.LOW)))
	q_row.add_child(_make_btn("Orta", Vector2(115, 42), func(): _set_quality(GameConfig.GraphicsQuality.MEDIUM)))
	q_row.add_child(_make_btn("Yüksek", Vector2(115, 42), func(): _set_quality(GameConfig.GraphicsQuality.HIGH)))

	# FPS toggle
	var fps_chk := CheckButton.new()
	fps_chk.text = "FPS Göstergesini Göster"
	fps_chk.button_pressed = GameConfig.show_fps
	fps_chk.toggled.connect(func(v: bool): GameConfig.set_show_fps(v))
	vbox.add_child(fps_chk)

	# Sensitivity slider
	var sens_row := HBoxContainer.new()
	vbox.add_child(sens_row)
	var sens_lbl := Label.new()
	sens_lbl.text = "Bakış Hassasiyeti: "
	sens_row.add_child(sens_lbl)
	_sens_value_label = Label.new()
	_sens_value_label.text = "%.1f" % (GameConfig.look_sensitivity * 1000.0)
	sens_row.add_child(_sens_value_label)

	var slider := HSlider.new()
	slider.min_value = 1.5
	slider.max_value = 9.0
	slider.step = 0.2
	slider.value = GameConfig.look_sensitivity * 1000.0
	slider.value_changed.connect(func(v: float):
		GameConfig.set_look_sensitivity(v / 1000.0)
		_sens_value_label.text = "%.1f" % v
	)
	vbox.add_child(slider)

	# Phase 1 Atmosphere Quick Test Row (Day/Night & Weather)
	var atmo_row := HBoxContainer.new()
	atmo_row.alignment = BoxContainer.ALIGNMENT_CENTER
	atmo_row.add_theme_constant_override("separation", 10)
	vbox.add_child(atmo_row)
	atmo_row.add_child(_make_btn("Saat +6s", Vector2(130, 40), func():
		if _atmosphere and _atmosphere.has_method("advance_time_hours"):
			_atmosphere.advance_time_hours(6.0)
	))
	atmo_row.add_child(_make_btn("Hava Değiştir", Vector2(150, 40), func():
		if _atmosphere and _atmosphere.has_method("cycle_weather"):
			_atmosphere.cycle_weather()
	))

	var info_row := HBoxContainer.new()
	info_row.alignment = BoxContainer.ALIGNMENT_CENTER
	info_row.add_theme_constant_override("separation", 18)
	vbox.add_child(info_row)
	_time_label = Label.new()
	_weather_label = Label.new()
	info_row.add_child(_time_label)
	info_row.add_child(_weather_label)

	var close_btn := _make_btn("Kapat", Vector2(140, 44), _toggle_settings, Color(0.24, 0.42, 0.30, 0.85))
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(close_btn)


func _set_quality(q: int) -> void:
	GameConfig.set_graphics_quality(q)
	var names := ["Düşük", "Orta", "Yüksek"]
	show_toast("Grafik Kalitesi: " + names[q])


func _toggle_settings() -> void:
	_settings_panel.visible = not _settings_panel.visible


func _on_interact_target_changed(prompt_text: String) -> void:
	var has_target := prompt_text != ""
	_interact_prompt_label.visible = has_target
	_interact_prompt_label.text = prompt_text
	_interact_btn.visible = has_target


func show_toast(msg: String) -> void:
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = 3.2


func _input(event: InputEvent) -> void:
	if _settings_panel.visible:
		return

	var vp_w := get_viewport().get_visible_rect().size.x

	if event is InputEventScreenTouch:
		var ev := event as InputEventScreenTouch
		if ev.pressed:
			# Left 42% of screen activates joystick
			if ev.position.x < vp_w * 0.42 and _joy_touch_id == -1:
				_joy_touch_id = ev.index
				_joy_origin = _joy_base.global_position + Vector2(_joy_radius, _joy_radius)
				_update_joystick(ev.position)
			elif ev.position.x >= vp_w * 0.42 and _look_touch_id == -1:
				_look_touch_id = ev.index
		else:
			if ev.index == _joy_touch_id:
				_joy_touch_id = -1
				_reset_joystick()
			elif ev.index == _look_touch_id:
				_look_touch_id = -1

	elif event is InputEventScreenDrag:
		var dv := event as InputEventScreenDrag
		if dv.index == _joy_touch_id:
			_update_joystick(dv.position)
		elif dv.index == _look_touch_id and _player:
			_player.apply_look_delta(dv.relative)


func _update_joystick(touch_pos: Vector2) -> void:
	var diff := touch_pos - _joy_origin
	var dist := diff.length()
	if dist > _joy_radius:
		diff = diff.normalized() * _joy_radius
	_joy_knob.position = Vector2(_joy_radius - 29.0, _joy_radius - 29.0) + diff
	var norm := diff / _joy_radius
	if _player:
		_player.move_input = norm
		_player.sprint_input = norm.length() > 0.82 and norm.y < -0.45


func _reset_joystick() -> void:
	_joy_knob.position = Vector2(_joy_radius - 29.0, _joy_radius - 29.0)
	if _player:
		_player.move_input = Vector2.ZERO
		_player.sprint_input = false


func _process(delta: float) -> void:
	if _fps_label.visible:
		_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_label.visible = false

	if _player:
		var yaw_deg := fposmod(-rad_to_deg(_player.rotation.y), 360.0)
		var dirs := ["K", "KD", "D", "GD", "G", "GB", "B", "KB"]
		var dir_str: String = dirs[int(round(yaw_deg / 45.0)) % 8]
		_compass_label.text = "%s  (%03d°)" % [dir_str, int(yaw_deg)]

		# Nearest POI readout
		var p2 := Vector2(_player.global_position.x, _player.global_position.z)
		var best_name := ""
		var best_dist := 99999.0
		for key in TerrainHeight.POIS:
			var poi: Dictionary = TerrainHeight.POIS[key]
			var d := p2.distance_to(poi["pos"])
			if d < best_dist:
				best_dist = d
				best_name = poi["name"]
		_poi_label.text = "En Yakın Bölge: %s • %dm" % [best_name, int(best_dist)]

	if _atmosphere and _settings_panel.visible:
		if _atmosphere.has_method("get_time_string"):
			_time_label.text = "Saat: " + _atmosphere.get_time_string()
		if _atmosphere.has_method("get_weather_name"):
			_weather_label.text = "Hava: " + _atmosphere.get_weather_name()
