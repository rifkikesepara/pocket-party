class_name PartyGameScreen
extends MiniGameBase

signal leave_lobby_requested

const INK: Color = Color("#171866")
const BLUE: Color = Color("#0b1995")
const DARK: Color = Color("#14155f")
const CREAM: Color = Color("#fff5df")
const PEACH: Color = Color("#ffad87")
const MINT: Color = Color("#a1eecb")
const GOLD: Color = Color("#ffdb79")
const BOLD: Font = preload("res://assets/fonts/BarlowCondensed-ExtraBold.ttf")
const DISPLAY: Font = preload("res://assets/fonts/BarlowCondensed-BlackItalic.ttf")

var lobby_tag: int = 0
var lobby_local_name: String = ""
var lobby_peer_name: String = ""
var prefer_reduced_motion: bool = false

var body: VBoxContainer
var score_row: HBoxContainer
var stage: PanelContainer
var stage_content: VBoxContainer
var headline: Label
var detail: Label
var actions: VBoxContainer
var timer_bar: ProgressBar
var _margin: MarginContainer
var _reveal: Tween
var _last_keyboard: int = 0

func _make_screen(title: String, accent: Color) -> void:
	var background: ColorRect = ColorRect.new()
	background.color = BLUE
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_margin = MarginContainer.new()
	add_child(_margin)
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_viewport().size_changed.connect(_safe_area)
	_safe_area()

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_margin.add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)

	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	body.add_child(header)
	var back: Button = _button("‹", CREAM, 29)
	back.accessibility_name = "Lobiden ayrıl"
	PartyBackButton.style(back)
	back.pressed.connect(func() -> void: leave_lobby_requested.emit())
	header.add_child(back)
	var title_label: Label = _label(title, 45, CREAM, true)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.add_theme_font_size_override("font_size", 40 if title.length() > 10 else 45)
	header.add_child(title_label)

	score_row = HBoxContainer.new()
	score_row.add_theme_constant_override("separation", 6)
	body.add_child(score_row)

	stage = PanelContainer.new()
	stage.add_theme_stylebox_override("panel", _box(accent, 22, 16))
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(stage)

	stage_content = VBoxContainer.new()
	stage_content.alignment = BoxContainer.ALIGNMENT_CENTER
	stage_content.add_theme_constant_override("separation", 8)
	stage.add_child(stage_content)
	headline = _label("", 32, INK, true)
	headline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stage_content.add_child(headline)
	detail = _label("", 19, INK)
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stage_content.add_child(detail)

	timer_bar = ProgressBar.new()
	timer_bar.custom_minimum_size.y = 8
	timer_bar.max_value = 1.0
	timer_bar.show_percentage = false
	timer_bar.add_theme_stylebox_override("background", _box(DARK, 4, 0))
	timer_bar.add_theme_stylebox_override("fill", _box(accent, 4, 0))
	body.add_child(timer_bar)

	actions = VBoxContainer.new()
	actions.add_theme_constant_override("separation", 7)
	body.add_child(actions)

func _set_stage(title: String, note: String, accent: Color) -> void:
	var changed: bool = headline.text != title
	headline.text = title
	detail.text = note
	detail.visible = not note.is_empty()
	stage.add_theme_stylebox_override("panel", _box(accent, 22, 16))
	timer_bar.add_theme_stylebox_override("fill", _box(accent, 4, 0))
	if changed and not prefer_reduced_motion:
		if _reveal != null and _reveal.is_valid():
			_reveal.kill()
		stage.modulate.a = 0.67
		_reveal = create_tween()
		_reveal.tween_property(stage, "modulate:a", 1.0, 0.19).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _box(color: Color, radius: int, spacing: int) -> StyleBoxFlat:
	var result: StyleBoxFlat = StyleBoxFlat.new()
	result.bg_color = color
	result.set_corner_radius_all(radius)
	for edge: int in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		result.set_content_margin(edge, spacing)
	return result

func _button(title: String, color: Color = CREAM, font_size: int = 24) -> Button:
	var button: Button = Button.new()
	button.text = title
	button.custom_minimum_size.y = 46
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", BOLD)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", INK)
	button.add_theme_color_override("font_pressed_color", INK)
	button.add_theme_color_override("font_focus_color", INK)
	button.add_theme_color_override("font_disabled_color", Color("#49497e"))
	button.add_theme_stylebox_override("normal", _box(color, 15, 8))
	button.add_theme_stylebox_override("hover", _box(color.lightened(0.08), 15, 8))
	button.add_theme_stylebox_override("pressed", _box(color.darkened(0.08), 15, 8))
	button.add_theme_stylebox_override("disabled", _box(color.darkened(0.27), 15, 8))
	var focus: StyleBoxFlat = _box(Color.TRANSPARENT, 15, 8)
	focus.border_color = PEACH
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
	return button

func _label(title: String, font_size: int, color: Color, italic: bool = false) -> Label:
	var label: Label = Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_override("font", DISPLAY if italic else BOLD)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label

func _show_scores(scores: Array[int]) -> void:
	var ids: Array[int] = roster.keys()
	ids.sort()
	if score_row.get_child_count() == 0:
		for id: int in ids:
			var card: VBoxContainer = VBoxContainer.new()
			card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			card.add_theme_constant_override("separation", 1)
			var name_label: Label = _label(roster[id], 17, CREAM)
			name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
			name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			var points: Label = _label("0", 30, MINT if id == PartyNetworkBridge.local_player_id else PEACH, true)
			points.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			card.add_child(name_label)
			card.add_child(points)
			score_row.add_child(card)
	for index: int in range(ids.size()):
		(score_row.get_child(index).get_child(1) as Label).text = str(scores[ids[index]])

func _safe_area() -> void:
	var insets: Vector4 = Vector4.ZERO
	if OS.has_feature("mobile"):
		var safe: Rect2i = DisplayServer.get_display_safe_area()
		var window: Vector2i = DisplayServer.window_get_size()
		if safe.has_area() and window.x > 0 and window.y > 0:
			var factor: Vector2 = get_viewport_rect().size / Vector2(window)
			var end: Vector2 = Vector2(window - safe.end) * factor
			insets = Vector4(safe.position.x * factor.x, safe.position.y * factor.y, end.x, end.y)
			insets.w = maxf(insets.w, DisplayServer.virtual_keyboard_get_height() * factor.y)
	var edges: Array[String] = ["left", "top", "right", "bottom"]
	for index: int in range(4):
		_margin.add_theme_constant_override("margin_" + edges[index], 18 + roundi(insets[index]))

func _sync_keyboard_inset() -> void:
	if OS.has_feature("mobile"):
		var height: int = DisplayServer.virtual_keyboard_get_height()
		if height != _last_keyboard:
			_last_keyboard = height
			_safe_area()

