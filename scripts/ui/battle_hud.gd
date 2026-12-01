class_name BattleHUD
extends CanvasLayer

var _manager: Node = null
var _event_lines: Array[String] = []

var _alpha_bar: ProgressBar
var _bravo_bar: ProgressBar
var _alpha_lbl: Label
var _bravo_lbl: Label
var _round_lbl: Label
var _stats_lbl: Label
var _events_lbl: Label
var _victory_panel: PanelContainer
var _victory_title: Label
var _victory_sub: Label
var _btn_pause: Button
var _btn_overlay: Button
var _btn_mode: Button
var _ready_panel: PanelContainer
var _roster_lbl: RichTextLabel


func _ready() -> void:
	_build_ui()


func bind_manager(mgr: Node) -> void:
	_manager = mgr
	_manager.stats_updated.connect(_on_stats_updated)
	_manager.event_logged.connect(_on_event_logged)
	_manager.round_ended.connect(_on_round_ended)


func _on_stats_updated(s: Dictionary) -> void:
	var mode := String(s.get("mode", "urban"))
	var ready_wait := bool(s.get("ready_waiting", false))
	var max_u := maxi(1, int(s.get("max_per_squad", 5)))
	var a_alive := int(s.get("alpha_alive", 0))
	var b_alive := int(s.get("bravo_alive", 0))

	_alpha_bar.max_value = max_u
	_alpha_bar.value = a_alive
	_bravo_bar.max_value = max_u
	_bravo_bar.value = b_alive
	if mode == "demo":
		_alpha_bar.visible = false
		_bravo_bar.visible = false
		if _roster_lbl:
			_roster_lbl.visible = false
		var a_state := "KIA" if a_alive == 0 else ("READY" if ready_wait else "ALIVE")
		var b_state := "KIA" if b_alive == 0 else ("READY" if ready_wait else "ALIVE")
		_alpha_lbl.text = "SWAT (AR-1): %s" % a_state
		_bravo_lbl.text = "%s :SOLDIER (SMG-1)" % b_state
		_round_lbl.text = "1-LIFE RANGE #%d" % int(s.get("round", 1))
		_btn_mode.text = "5v5 Urban City [Tab]"
	else:
		_alpha_bar.visible = true
		_bravo_bar.visible = true
		if _roster_lbl:
			_roster_lbl.visible = true
			var a_tags := _format_roster(s.get("alpha_roster", []), "#5ab4ff")
			var b_tags := _format_roster(s.get("bravo_roster", []), "#ff7864")
			_roster_lbl.text = "[center]%s   |   %s[/center]" % [a_tags, b_tags]
		_alpha_lbl.text = "ALPHA  %d/%d ALIVE" % [a_alive, max_u]
		_bravo_lbl.text = "%d/%d ALIVE  BRAVO" % [b_alive, max_u]
		_round_lbl.text = "SKIRMISH #%d" % int(s.get("round", 1))
		_btn_mode.text = "1v1 Range Demo [Tab]"

	_stats_lbl.text = "Shots: %d  |  Hits: %d (%.1f%%)  |  Ricochets: %d  |  Pinned: %d" % [
		int(s.get("shots", 0)),
		int(s.get("hits", 0)),
		float(s.get("accuracy", 0.0)),
		int(s.get("ricochets", 0)),
		int(s.get("suppressions", 0)),
	]

	var paused := bool(s.get("paused", false))
	var spd := float(s.get("speed", 1.0))
	if ready_wait:
		_btn_pause.text = "Start [Space]"
	else:
		_btn_pause.text = "Resume [Space]" if paused else "Pause [Space] (%.1fx)" % spd
	_btn_overlay.text = "Overlay: ON [T]" if bool(s.get("overlay", false)) else "Overlay: OFF [T]"
	if _ready_panel:
		_ready_panel.visible = ready_wait

	if not bool(s.get("round_over", false)):
		_victory_panel.visible = false


func _on_event_logged(msg: String) -> void:
	_event_lines.append(msg)
	if _event_lines.size() > 8:
		_event_lines.pop_front()
	_events_lbl.text = "\n".join(_event_lines)


func _on_round_ended(winner_team: int, s: Dictionary) -> void:
	_victory_panel.visible = true
	if winner_team == -1:
		_victory_title.text = "DRAW - MUTUAL ELIMINATION"
		_victory_title.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
	elif winner_team == 0:
		_victory_title.text = "ALPHA SQUAD VICTORY"
		_victory_title.add_theme_color_override("font_color", Color(0.35, 0.72, 1.0))
	else:
		_victory_title.text = "BRAVO SQUAD VICTORY"
		_victory_title.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))
	_victory_sub.text = "Accuracy: %.1f%% (%d/%d)   |   Ricochets: %d   |   Suppressions: %d" % [
		float(s.get("accuracy", 0.0)),
		int(s.get("hits", 0)),
		int(s.get("shots", 0)),
		int(s.get("ricochets", 0)),
		int(s.get("suppressions", 0)),
	]


func _build_ui() -> void:
	# Top-Left Game Title Badge
	var title_panel := PanelContainer.new()
	title_panel.offset_left = 14
	title_panel.offset_top = 14
	title_panel.offset_right = 230
	title_panel.offset_bottom = 52
	add_child(title_panel)

	var game_title := Label.new()
	game_title.text = "  COMBAT URBAN CITY  "
	game_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	game_title.add_theme_font_size_override("font_size", 15)
	game_title.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	title_panel.add_child(game_title)

	# Top Scoreboard Bar
	var top_panel := PanelContainer.new()
	top_panel.anchor_left = 0.5
	top_panel.anchor_right = 0.5
	top_panel.offset_left = -380
	top_panel.offset_right = 380
	top_panel.offset_top = 14
	top_panel.offset_bottom = 114
	add_child(top_panel)

	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 6)
	top_panel.add_child(top_vbox)

	var score_row := HBoxContainer.new()
	score_row.add_theme_constant_override("separation", 12)
	top_vbox.add_child(score_row)

	_alpha_lbl = Label.new()
	_alpha_lbl.text = "ALPHA  5/5"
	_alpha_lbl.add_theme_color_override("font_color", Color(0.4, 0.75, 1.0))
	score_row.add_child(_alpha_lbl)

	_alpha_bar = ProgressBar.new()
	_alpha_bar.custom_minimum_size = Vector2(180, 18)
	_alpha_bar.show_percentage = false
	_alpha_bar.modulate = Color(0.25, 0.62, 1.0)
	score_row.add_child(_alpha_bar)

	_round_lbl = Label.new()
	_round_lbl.text = "SKIRMISH #1"
	_round_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_row.add_child(_round_lbl)

	_bravo_bar = ProgressBar.new()
	_bravo_bar.custom_minimum_size = Vector2(180, 18)
	_bravo_bar.show_percentage = false
	_bravo_bar.modulate = Color(1.0, 0.36, 0.28)
	score_row.add_child(_bravo_bar)

	_bravo_lbl = Label.new()
	_bravo_lbl.text = "5/5  BRAVO"
	_bravo_lbl.add_theme_color_override("font_color", Color(1.0, 0.45, 0.36))
	score_row.add_child(_bravo_lbl)

	_stats_lbl = Label.new()
	_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats_lbl.add_theme_font_size_override("font_size", 13)
	_stats_lbl.add_theme_color_override("font_color", Color(0.82, 0.85, 0.90))
	top_vbox.add_child(_stats_lbl)

	_roster_lbl = RichTextLabel.new()
	_roster_lbl.bbcode_enabled = true
	_roster_lbl.fit_content = true
	_roster_lbl.scroll_active = false
	_roster_lbl.custom_minimum_size = Vector2(0, 20)
	_roster_lbl.add_theme_font_size_override("normal_font_size", 12)
	top_vbox.add_child(_roster_lbl)

	# Combat Event Log (Top-Right)
	var log_panel := PanelContainer.new()
	log_panel.anchor_left = 1.0
	log_panel.anchor_right = 1.0
	log_panel.offset_left = -330
	log_panel.offset_right = -14
	log_panel.offset_top = 14
	log_panel.offset_bottom = 165
	add_child(log_panel)

	_events_lbl = Label.new()
	_events_lbl.add_theme_font_size_override("font_size", 12)
	_events_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_panel.add_child(_events_lbl)

	# Bottom Control Bar
	var bot_panel := PanelContainer.new()
	bot_panel.anchor_left = 0.5
	bot_panel.anchor_right = 0.5
	bot_panel.anchor_top = 1.0
	bot_panel.anchor_bottom = 1.0
	bot_panel.offset_left = -500
	bot_panel.offset_right = 500
	bot_panel.offset_top = -56
	bot_panel.offset_bottom = -12
	add_child(bot_panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	bot_panel.add_child(hbox)

	var btn_new := Button.new()
	btn_new.text = "Reset [R]"
	btn_new.pressed.connect(func(): if _manager: _manager.start_new_battle())
	hbox.add_child(btn_new)

	_btn_pause = Button.new()
	_btn_pause.text = "Pause [Space]"
	_btn_pause.pressed.connect(func(): if _manager: _manager.toggle_pause())
	hbox.add_child(_btn_pause)

	for spd_pair in [[0.5, "0.5x [1]"], [1.0, "1x [2]"], [2.0, "2x [3]"]]:
		var btn_spd := Button.new()
		btn_spd.text = spd_pair[1]
		var target_spd: float = spd_pair[0]
		btn_spd.pressed.connect(func(): if _manager: _manager.set_speed(target_spd))
		hbox.add_child(btn_spd)

	_btn_overlay = Button.new()
	_btn_overlay.text = "Overlay: OFF [T]"
	_btn_overlay.pressed.connect(func(): if _manager: _manager.toggle_overlay())
	hbox.add_child(_btn_overlay)

	_btn_mode = Button.new()
	_btn_mode.text = "5v5 Urban City [Tab]"
	_btn_mode.pressed.connect(func():
		if _manager:
			if _manager.has_method("switch_to_urban_5v5"):
				_manager.switch_to_urban_5v5()
			elif _manager.has_method("switch_to_demo_range"):
				_manager.switch_to_demo_range()
	)
	hbox.add_child(_btn_mode)

	var hint := Label.new()
	hint.text = " WASD/QE/Scroll"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.78, 0.84))
	hbox.add_child(hint)

	# Ready-to-Combat Banner (Demo Range Mode)
	_ready_panel = PanelContainer.new()
	_ready_panel.anchor_left = 0.5
	_ready_panel.anchor_right = 0.5
	_ready_panel.anchor_top = 1.0
	_ready_panel.anchor_bottom = 1.0
	_ready_panel.offset_left = -190
	_ready_panel.offset_right = 190
	_ready_panel.offset_top = -124
	_ready_panel.offset_bottom = -68
	_ready_panel.visible = false
	add_child(_ready_panel)

	var btn_start_combat := Button.new()
	btn_start_combat.text = "START COMBAT [Space]"
	btn_start_combat.add_theme_font_size_override("font_size", 18)
	btn_start_combat.pressed.connect(func():
		if _manager and _manager.has_method("begin_combat"):
			_manager.begin_combat()
	)
	_ready_panel.add_child(btn_start_combat)

	# Victory Center Modal
	_victory_panel = PanelContainer.new()
	_victory_panel.anchor_left = 0.5
	_victory_panel.anchor_right = 0.5
	_victory_panel.anchor_top = 0.5
	_victory_panel.anchor_bottom = 0.5
	_victory_panel.offset_left = -240
	_victory_panel.offset_right = 240
	_victory_panel.offset_top = -85
	_victory_panel.offset_bottom = 85
	_victory_panel.visible = false
	add_child(_victory_panel)

	var v_box := VBoxContainer.new()
	v_box.alignment = BoxContainer.ALIGNMENT_CENTER
	v_box.add_theme_constant_override("separation", 10)
	_victory_panel.add_child(v_box)

	_victory_title = Label.new()
	_victory_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_victory_title.add_theme_font_size_override("font_size", 24)
	v_box.add_child(_victory_title)

	_victory_sub = Label.new()
	_victory_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_victory_sub.add_theme_font_size_override("font_size", 14)
	v_box.add_child(_victory_sub)

	var btn_again := Button.new()
	btn_again.text = "Next Randomized Skirmish [R]"
	btn_again.pressed.connect(func(): if _manager: _manager.start_new_battle())
	v_box.add_child(btn_again)


func _format_roster(roster: Array, team_hex: String) -> String:
	var parts: Array[String] = []
	for item in roster:
		if not (item is Dictionary):
			continue
		var tag := String(item.get("tag", "?"))
		var alive := bool(item.get("alive", false))
		var injured := bool(item.get("injured", false))
		if not alive:
			parts.append("[color=#666b75][s]%s[/s][/color]" % tag)
		elif injured:
			parts.append("[color=#ffb347][%s][/color]" % tag)
		else:
			parts.append("[color=%s][%s][/color]" % [team_hex, tag])
	return " ".join(parts)
