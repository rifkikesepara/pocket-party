class_name PartyBackButton
extends RefCounted

static func style(button: Button) -> void:
	button.text = ""
	button.custom_minimum_size = Vector2(48, 48)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color("#fff5df")
	pill.set_corner_radius_all(24)
	pill.shadow_color = Color("#121969")
	pill.shadow_size = 1
	pill.shadow_offset = Vector2(0, 3)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, pill)
	button.draw.connect(func() -> void:
		var center := button.size * 0.5
		var ink := Color("#10196b")
		button.draw_line(center + Vector2(-8, 0), center + Vector2(8, 0), ink, 2.4, true)
		button.draw_polyline(PackedVector2Array([center + Vector2(-2, -6), center + Vector2(-8, 0), center + Vector2(-2, 6)]), ink, 2.4, true)
	)
