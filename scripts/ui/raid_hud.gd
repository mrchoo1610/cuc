class_name RaidHUD
extends CanvasLayer
## HUD tối giản cho Camp Raid: một bảng chữ (preset, seed, địch theo nhóm, cover/rooms, FPS, ms physics, phím).

signal plan_selected(plan_idx: int)

var _panel: PanelContainer
var _label: Label
var _plan_bar: HBoxContainer
var _plan_select: OptionButton
var _events: Label
var _event_lines: Array[String] = []
var _board: TacticalBoard = null


func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.offset_left = 12
	_panel.offset_top = 12
	add_child(_panel)
	var vbox := VBoxContainer.new()
	_panel.add_child(vbox)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	vbox.add_child(_label)

	_plan_bar = HBoxContainer.new()
	var plabel := Label.new()
	plabel.text = "Deploy Plan: "
	plabel.add_theme_font_size_override("font_size", 13)
	plabel.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	_plan_bar.add_child(plabel)
	_plan_select = OptionButton.new()
	_plan_select.focus_mode = Control.FOCUS_NONE
	_plan_select.add_item("Plan A (1-Gate)", 0)
	_plan_select.add_item("Plan B (2-Gate Pincer)", 1)
	_plan_select.item_selected.connect(func(idx: int) -> void: plan_selected.emit(idx))
	_plan_bar.add_child(_plan_select)
	vbox.add_child(_plan_bar)

	_events = Label.new()
	_events.anchor_left = 1.0
	_events.anchor_right = 1.0
	_events.offset_left = -380
	_events.offset_right = -12
	_events.offset_top = 12
	_events.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_events.add_theme_font_size_override("font_size", 13)
	_events.add_theme_color_override("font_color", Color(1.0, 0.9, 0.7))
	add_child(_events)

	_board = TacticalBoard.new()
	add_child(_board)


func set_info(text: String) -> void:
	if _label:
		_label.text = text


func set_plan_ui(plan_idx: int, locked: bool) -> void:
	if _plan_select:
		if _plan_select.selected != plan_idx:
			_plan_select.select(plan_idx)
		_plan_select.disabled = locked


func push_event(msg: String) -> void:
	_event_lines.append(msg)
	if _event_lines.size() > 8:
		_event_lines.pop_front()
	if _events:
		_events.text = "\n".join(_event_lines)


## Phase 8: feed the tactical board from the RaidManager (commander / fireteams / camp).
func set_board_source(mgr: Node) -> void:
	if _board:
		_board.set_source(mgr)


func cycle_board() -> void:
	if _board:
		_board.cycle()


func get_board() -> TacticalBoard:
	return _board
