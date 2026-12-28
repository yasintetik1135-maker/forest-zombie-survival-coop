extends CanvasLayer
## Ergonomic landscape mobile FPS HUD with spacious thumb layout, readable dark-pill
## compass & interact prompts, FPS counter, and Settings modal with Return to Main Menu.

@export var player_path: NodePath
@export var atmosphere_path: NodePath

var _player: Node = null
var _atmosphere: Node = null

# Multi-touch tracking (independent finger IDs for joystick vs camera look)
var _joy_touch_id: int = -1
var _joy_origin: Vector2 = Vector2.ZERO
var _joy_radius: float = 80.0
var _look_touch_id: int = -1

var _joy_base: Panel
var _joy_knob: Panel
var _fps_label: Label
var _compass_label: Label
var _poi_label: Label
var _interact_btn: Button
var _interact_prompt_panel: PanelContainer
var _interact_prompt_label: Label
var _toast_panel: PanelContainer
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
	cross.color = Color(1, 1, 1, 0.78)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.offset_left = -2.5
	cross.offset_top = -2.5
	cross.offset_right = 2.5
	cross.offset_bottom = 2.5
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)

	# Top-left FPS badge
	_fps_label = Label.new()
	_fps_label.position = Vector2(18, 14)
	_fps_label.text = "FPS: 60"
	_fps_label.add_theme_font_size_override("font_size", 18)
	_fps_label.add_theme_color_override("font_color", Color(0.88, 0.98, 0.88))
	_fps_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	_fps_label.add_theme_constant_override("shadow_offset_x", 1)
	_fps_label.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(_fps_label)

	# Top-center Compass + Nearest POI with dark translucent pill
	var compass_panel := _make_dark_pill(12, 6)
	compass_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	compass_panel.offset_left = -205
	compass_panel.offset_right = 205
	compass_panel.offset_top = 8
	compass_panel.offset_bottom = 68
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

	# Top-right Utility Bar with generous spacing (Book, Bag, Settings)
	var top_right := HBoxContainer.new()
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -362
	top_right.offset_right = -16
	top_right.offset_top = 12
	top_right.offset_bottom = 60
	top_right.add_theme_constant_override("separation", 12)
	root.add_child(top_right)

	top_right.add_child(_make_btn("📖 Kitap", Vector2(106, 46), func(): show_toast("3D Hayatta Kalma Kitabı Faz 3'te açılacak!"), Color(0.08, 0.13, 0.16, 0.72), 14))
	top_right.add_child(_make_btn("🎒 Çanta", Vector2(106, 46), func(): show_toast("3D Örtü Envanter & Üretim Faz 3'te açılacak!"), Color(0.08, 0.13, 0.16, 0.72), 14))
	top_right.add_child(_make_btn("⚙ Ayar", Vector2(106, 46), _toggle_settings, Color(0.10, 0.16, 0.19, 0.76), 14))

	# Center-bottom Interact Prompt inside dark translucent pill (readable over leaves/sky)
	_interact_prompt_panel = _make_dark_pill(14, 8)
	_interact_prompt_panel.set_anchors_preset(Control.PRESET_CENTER)
	_interact_prompt_panel.offset_left = -185
	_interact_prompt_panel.offset_right = 185
	_interact_prompt_panel.offset_top = 46
	_interact_prompt_panel.offset_bottom = 86
	_interact_prompt_panel.visible = false
	root.add_child(_interact_prompt_panel)

	_interact_prompt_label = Label.new()
	_interact_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_prompt_label.add_theme_font_size_override("font_size", 17)
	_interact_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.62))
	_interact_prompt_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	_interact_prompt_label.add_theme_constant_override("shadow_offset_x", 1)
	_interact_prompt_label.add_theme_constant_override("shadow_offset_y", 1)
	_interact_prompt_panel.add_child(_interact_prompt_label)

	# Toast Notification inside dark translucent pill
	_toast_panel = _make_dark_pill(12, 8)
	_toast_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast_panel.offset_left = -280
	_toast_panel.offset_right = 280
	_toast_panel.offset_top = -86
	_toast_panel.offset_bottom = -42
	_toast_panel.visible = false
	root.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 16)
	_toast_label.add_theme_color_override("font_color", Color(0.95, 0.98, 0.90))
	_toast_panel.add_child(_toast_label)

	# Bottom-Left Virtual Joystick
	_joy_base = Panel.new()
	_joy_base.size = Vector2(_joy_radius * 2.0, _joy_radius * 2.0)
	_joy_base.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_joy_base.offset_left = 46
	_joy_base.offset_top = -208
	_joy_base.offset_right = 46 + _joy_radius * 2.0
	_joy_base.offset_bottom = -208 + _joy_radius * 2.0
	_joy_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var base_style := StyleBoxFlat.new()
	base_style.bg_color = Color(0.06, 0.10, 0.12, 0.42)
	base_style.border_color = Color(0.82, 0.92, 0.86, 0.50)
	base_style.set_border_width_all(2)
	base_style.set_corner_radius_all(int(_joy_radius))
	_joy_base.add_theme_stylebox_override("panel", base_style)
	root.add_child(_joy_base)

	_joy_knob = Panel.new()
	_joy_knob.size = Vector2(60, 60)
	_joy_knob.position = Vector2(_joy_radius - 30, _joy_radius - 30)
	_joy_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var knob_style := StyleBoxFlat.new()
	knob_style.bg_color = Color(0.86, 0.94, 0.88, 0.72)
	knob_style.set_corner_radius_all(30)
	_joy_knob.add_theme_stylebox_override("panel", knob_style)
	_joy_base.add_child(_joy_knob)

	# Right-Middle Separate Flashlight Toggle (away from primary combat buttons)
	var flash_btn := _make_btn("🔦 Fener", Vector2(98, 50), func(): if _player: _player.toggle_flashlight(), Color(0.10, 0.16, 0.20, 0.70), 16)
	flash_btn.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	flash_btn.offset_left = -118
	flash_btn.offset_right = -20
	flash_btn.offset_top = -125
	flash_btn.offset_bottom = -75
	root.add_child(flash_btn)

	# Right-Center Contextual Interact Button (visible only when looking at target)
	_interact_btn = _make_btn("✋ Etkileş", Vector2(128, 54), func(): if _player: _player.trigger_interact(), Color(0.16, 0.50, 0.30, 0.88), 18)
	_interact_btn.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_interact_btn.offset_left = -168
	_interact_btn.offset_right = -40
	_interact_btn.offset_top = -22
	_interact_btn.offset_bottom = 32
	_interact_btn.visible = false
	root.add_child(_interact_btn)

	# Bottom-Right Ergonomic Thumb Arc (24px+ separation between buttons)
	var right_cluster := Control.new()
	right_cluster.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	right_cluster.offset_left = -268
	right_cluster.offset_top = -256
	right_cluster.offset_right = -22
	right_cluster.offset_bottom = -22
	right_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(right_cluster)

	# Primary large circular BALTA / SALDIRI button
	var swing_btn := _make_btn("🪓\nBALTA", Vector2(106, 106), func(): if _player: _player.trigger_attack(), Color(0.68, 0.22, 0.16, 0.80), 53, 17)
	swing_btn.position = Vector2(132, 122)
	right_cluster.add_child(swing_btn)

	# Upper-right circular Zıpla button (26px above BALTA)
	var jump_btn := _make_btn("⬆\nZıpla", Vector2(78, 78), func(): if _player: _player.trigger_jump(), Color(0.10, 0.16, 0.20, 0.72), 39, 14)
	jump_btn.position = Vector2(150, 18)
	right_cluster.add_child(jump_btn)

	# Lower-left circular Eğil button (28px left of BALTA)
	var crouch_btn := _make_btn("⬇\nEğil", Vector2(78, 78), func(): if _player: _player.toggle_crouch(), Color(0.10, 0.16, 0.20, 0.72), 39, 14)
	crouch_btn.position = Vector2(26, 146)
	right_cluster.add_child(crouch_btn)

	_build_settings_panel(root)


func _make_dark_pill(radius: int = 12, margin: int = 6) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.09, 0.74)
	sb.border_color = Color(0.75, 0.86, 0.80, 0.30)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	pc.add_theme_stylebox_override("panel", sb)
	return pc


func _make_btn(label: String, min_sz: Vector2, callback: Callable, bg: Color = Color(0.10, 0.15, 0.18, 0.68), corner_r: int = 14, font_sz: int = 15) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = min_sz
	btn.size = min_sz
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_sz)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.84, 0.92, 0.88, 0.52)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(corner_r)
	btn.add_theme_stylebox_override("normal", sb)
	var sb_p := sb.duplicate() as StyleBoxFlat
	sb_p.bg_color = bg.lightened(0.22)
	btn.add_theme_stylebox_override("pressed", sb_p)
	btn.pressed.connect(callback)
	return btn


func _build_settings_panel(parent: Control) -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.set_anchors_preset(Control.PRESET_CENTER)
	_settings_panel.offset_left = -260
	_settings_panel.offset_right = 260
	_settings_panel.offset_top = -220
	_settings_panel.offset_bottom = 220
	_settings_panel.visible = false

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.09, 0.11, 0.95)
	sb.border_color = Color(0.45, 0.65, 0.54, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(16)
	sb.set_content_margin_all(20)
	_settings_panel.add_theme_stylebox_override("panel", sb)
	parent.add_child(_settings_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_settings_panel.add_child(vbox)

	var title := Label.new()
	title.text = "Ayarlar & Atmosfer"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 21)
	vbox.add_child(title)

	# Quality buttons
	var q_row := HBoxContainer.new()
	q_row.alignment = BoxContainer.ALIGNMENT_CENTER
	q_row.add_theme_constant_override("separation", 12)
	vbox.add_child(q_row)
	q_row.add_child(_make_btn("Düşük", Vector2(120, 42), func(): _set_quality(GameConfig.GraphicsQuality.LOW)))
	q_row.add_child(_make_btn("Orta", Vector2(120, 42), func(): _set_quality(GameConfig.GraphicsQuality.MEDIUM)))
	q_row.add_child(_make_btn("Yüksek", Vector2(120, 42), func(): _set_quality(GameConfig.GraphicsQuality.HIGH)))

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

	# Atmosphere quick test row
	var atmo_row := HBoxContainer.new()
	atmo_row.alignment = BoxContainer.ALIGNMENT_CENTER
	atmo_row.add_theme_constant_override("separation", 12)
	vbox.add_child(atmo_row)
	atmo_row.add_child(_make_btn("Saat +6s", Vector2(138, 40), func():
		if _atmosphere and _atmosphere.has_method("advance_time_hours"):
			_atmosphere.advance_time_hours(6.0)
	))
	atmo_row.add_child(_make_btn("Hava Değiştir", Vector2(158, 40), func():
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

	# Bottom action row: Return to Main Menu + Close
	var foot_row := HBoxContainer.new()
	foot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	foot_row.add_theme_constant_override("separation", 16)
	vbox.add_child(foot_row)

	foot_row.add_child(_make_btn("Ana Menüye Dön", Vector2(175, 44), _return_to_main_menu, Color(0.52, 0.22, 0.18, 0.85)))
	foot_row.add_child(_make_btn("Devam Et", Vector2(145, 44), _toggle_settings, Color(0.20, 0.44, 0.30, 0.88)))


func _return_to_main_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _set_quality(q: int) -> void:
	GameConfig.set_graphics_quality(q)
	var names := ["Düşük", "Orta", "Yüksek"]
	show_toast("Grafik Kalitesi: " + names[q])


func _toggle_settings() -> void:
	_settings_panel.visible = not _settings_panel.visible


func _on_interact_target_changed(prompt_text: String) -> void:
	var has_target := prompt_text != ""
	_interact_prompt_panel.visible = has_target
	_interact_prompt_label.text = prompt_text
	_interact_btn.visible = has_target


func show_toast(msg: String) -> void:
	_toast_label.text = msg
	_toast_panel.visible = true
	_toast_timer = 3.2


func _input(event: InputEvent) -> void:
	if _settings_panel.visible:
		return

	var vp_w := get_viewport().get_visible_rect().size.x

	if event is InputEventScreenTouch:
		var ev := event as InputEventScreenTouch
		if ev.pressed:
			if ev.position.x < vp_w * 0.40 and _joy_touch_id == -1:
				_joy_touch_id = ev.index
				_joy_origin = _joy_base.global_position + Vector2(_joy_radius, _joy_radius)
				_update_joystick(ev.position)
			elif ev.position.x >= vp_w * 0.40 and _look_touch_id == -1:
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
	_joy_knob.position = Vector2(_joy_radius - 30.0, _joy_radius - 30.0) + diff
	var norm := diff / _joy_radius
	if _player:
		_player.move_input = norm
		_player.sprint_input = norm.length() > 0.82 and norm.y < -0.45


func _reset_joystick() -> void:
	_joy_knob.position = Vector2(_joy_radius - 30.0, _joy_radius - 30.0)
	if _player:
		_player.move_input = Vector2.ZERO
		_player.sprint_input = false


func _process(delta: float) -> void:
	if _fps_label.visible:
		_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_panel.visible = false

	if _player:
		var yaw_deg := fposmod(-rad_to_deg(_player.rotation.y), 360.0)
		var dirs := ["K", "KD", "D", "GD", "G", "GB", "B", "KB"]
		var dir_str: String = dirs[int(round(yaw_deg / 45.0)) % 8]
		_compass_label.text = "%s  (%03d°)" % [dir_str, int(yaw_deg)]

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
