extends Node3D
## Live 3D atmospheric Main Menu with slowly orbiting camera over the smoking airplane wreck,
## game title, Singleplayer / LAN Co-op / Saves / Settings / Exit actions.

@onready var orbit_cam: Camera3D = $MenuCamera

var _orbit_angle: float = 0.55
var _settings_panel: PanelContainer
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_timer: float = 0.0
var _sens_lbl: Label


func _ready() -> void:
	_build_menu_ui()


func _process(delta: float) -> void:
	# Slow atmospheric camera orbit around the smoking airplane crash site
	_orbit_angle += delta * 0.11
	var radius := 23.0
	var cx := cos(_orbit_angle) * radius
	var cz := sin(_orbit_angle) * radius
	var ground_y := TerrainHeight.get_height(cx, cz)
	orbit_cam.global_position = Vector3(cx, maxf(ground_y + 5.8, 9.2), cz)
	orbit_cam.look_at(Vector3(0.0, TerrainHeight.get_height(0.0, 0.0) + 1.8, -1.5), Vector3.UP)

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_panel.visible = false


func _build_menu_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)

	# Left dark glass panel
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_left = 36
	panel.offset_top = 34
	panel.offset_right = 416
	panel.offset_bottom = -34
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.07, 0.09, 0.80)
	sb.border_color = Color(0.45, 0.65, 0.54, 0.50)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(26)
	panel.add_theme_stylebox_override("panel", sb)
	root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "FOREST SURVIVAL"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(0.95, 0.96, 0.92))
	title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	title.add_theme_constant_override("shadow_offset_y", 3)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "3D Co-op Zombi Hayatta Kalma  •  v0.1.5"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", Color(0.70, 0.86, 0.76))
	vbox.add_child(sub)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 12)
	vbox.add_child(spacer)

	vbox.add_child(_make_menu_btn("▶  Tek Kişilik Oyna", _start_singleplayer, Color(0.18, 0.48, 0.30, 0.92)))
	vbox.add_child(_make_menu_btn("📡  Çok Oyunculu (LAN Co-op)", func(): _show_toast("LAN Co-op (Host-as-Server & Oda Keşfi) Faz 2'de aktif olacak!")))
	vbox.add_child(_make_menu_btn("💾  Kayıtlı Oyunlar", func(): _show_toast("Senkronize kayıt slotları Faz 4'te aktif olacak!")))
	vbox.add_child(_make_menu_btn("⚙  Ayarlar", _toggle_settings))
	vbox.add_child(_make_menu_btn("✕  Çıkış", func(): get_tree().quit(), Color(0.45, 0.16, 0.14, 0.82)))

	# Toast pill at bottom-center
	_toast_panel = PanelContainer.new()
	_toast_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast_panel.offset_left = -280
	_toast_panel.offset_right = 280
	_toast_panel.offset_top = -76
	_toast_panel.offset_bottom = -32
	_toast_panel.visible = false
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.05, 0.08, 0.10, 0.88)
	tsb.border_color = Color(0.75, 0.88, 0.78, 0.45)
	tsb.set_border_width_all(1)
	tsb.set_corner_radius_all(12)
	tsb.set_content_margin_all(8)
	_toast_panel.add_theme_stylebox_override("panel", tsb)
	root.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 16)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.70))
	_toast_panel.add_child(_toast_label)

	_build_settings_modal(root)


func _make_menu_btn(text: String, cb: Callable, bg: Color = Color(0.11, 0.17, 0.21, 0.85)) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(300, 52)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 18)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.80, 0.90, 0.84, 0.45)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	btn.add_theme_stylebox_override("normal", sb)
	var sbp := sb.duplicate() as StyleBoxFlat
	sbp.bg_color = bg.lightened(0.18)
	btn.add_theme_stylebox_override("pressed", sbp)
	btn.pressed.connect(cb)
	return btn


func _build_settings_modal(parent: Control) -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.set_anchors_preset(Control.PRESET_CENTER)
	_settings_panel.offset_left = -240
	_settings_panel.offset_right = 240
	_settings_panel.offset_top = -175
	_settings_panel.offset_bottom = 175
	_settings_panel.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.09, 0.11, 0.96)
	sb.border_color = Color(0.45, 0.65, 0.54, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(16)
	sb.set_content_margin_all(20)
	_settings_panel.add_theme_stylebox_override("panel", sb)
	parent.add_child(_settings_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	_settings_panel.add_child(vbox)

	var title := Label.new()
	title.text = "Grafik ve Kontrol Ayarları"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	vbox.add_child(title)

	var q_row := HBoxContainer.new()
	q_row.alignment = BoxContainer.ALIGNMENT_CENTER
	q_row.add_theme_constant_override("separation", 10)
	vbox.add_child(q_row)
	for pair in [["Düşük", 0], ["Orta", 1], ["Yüksek", 2]]:
		var b := _make_menu_btn(pair[0], func():
			GameConfig.set_graphics_quality(pair[1])
			_show_toast("Grafik Kalitesi: " + pair[0])
		)
		b.custom_minimum_size = Vector2(120, 42)
		q_row.add_child(b)

	var fps_chk := CheckButton.new()
	fps_chk.text = "FPS Göstergesini Göster"
	fps_chk.button_pressed = GameConfig.show_fps
	fps_chk.toggled.connect(func(v: bool): GameConfig.set_show_fps(v))
	vbox.add_child(fps_chk)

	var s_row := HBoxContainer.new()
	vbox.add_child(s_row)
	var sl := Label.new()
	sl.text = "Bakış Hassasiyeti: "
	s_row.add_child(sl)
	_sens_lbl = Label.new()
	_sens_lbl.text = "%.1f" % (GameConfig.look_sensitivity * 1000.0)
	s_row.add_child(_sens_lbl)

	var slider := HSlider.new()
	slider.min_value = 1.5
	slider.max_value = 9.0
	slider.step = 0.2
	slider.value = GameConfig.look_sensitivity * 1000.0
	slider.value_changed.connect(func(v: float):
		GameConfig.set_look_sensitivity(v / 1000.0)
		_sens_lbl.text = "%.1f" % v
	)
	vbox.add_child(slider)

	var close_b := _make_menu_btn("Kapat", _toggle_settings, Color(0.20, 0.44, 0.30, 0.88))
	close_b.custom_minimum_size = Vector2(160, 44)
	close_b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(close_b)


func _start_singleplayer() -> void:
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _toggle_settings() -> void:
	_settings_panel.visible = not _settings_panel.visible


func _show_toast(msg: String) -> void:
	_toast_label.text = msg
	_toast_panel.visible = true
	_toast_timer = 3.2
