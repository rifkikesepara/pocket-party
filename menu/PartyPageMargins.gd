class_name PartyPageMargins
extends RefCounted

static func apply(panel: MarginContainer, max_width: float = 640, keyboard: int = 0) -> void:
	var view := panel.get_viewport_rect().size
	var left := 0.0
	var right := 0.0
	var top := 0.0
	var bottom := 0.0
	if OS.has_feature("mobile"):
		var safe := DisplayServer.get_display_safe_area()
		var window := DisplayServer.window_get_size()
		if safe.has_area() and window.x > 0 and window.y > 0:
			var factor := view / Vector2(window)
			left = maxf(0,safe.position.x * factor.x)
			right = maxf(0,(window.x-safe.end.x)*factor.x)
			top = maxf(0,safe.position.y*factor.y)
			bottom = maxf(keyboard,window.y-safe.end.y)*factor.y
	var side := maxf(20,(view.x-left-right-max_width)*0.5)
	panel.add_theme_constant_override("margin_left",roundi(left+side))
	panel.add_theme_constant_override("margin_right",roundi(right+side))
	panel.add_theme_constant_override("margin_top",roundi(top+16))
	panel.add_theme_constant_override("margin_bottom",roundi(bottom+18))
