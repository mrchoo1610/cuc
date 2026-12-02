class_name RaidHUD
extends CanvasLayer
## HUD tối giản cho Camp Raid: một bảng chữ (preset, seed, địch theo nhóm, cover/rooms, FPS, ms physics, phím).

var _panel: PanelContainer
var _label: Label
var _events: Label
var _event_lines: Array[String] = []
var _board: TacticalBoard = null


func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.offset_left = 12
	_panel.offset_top = 12
	add_child(_panel)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	_panel.add_child(_label)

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
