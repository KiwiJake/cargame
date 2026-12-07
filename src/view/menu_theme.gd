extends RefCounted
## The look of the pause and options menu: a dark panel with a yellow edge (the car's colour),
## rounded buttons, tabs with a yellow underline, yellow sliders. Everything is drawn from code,
## so there are no picture files to go missing.

const GOLD := Color(0.96, 0.78, 0.16)
const PANEL := Color(0.055, 0.06, 0.075, 0.97)
const CARD := Color(0.105, 0.115, 0.14)
const CARD_HOVER := Color(0.16, 0.17, 0.2)
const TEXT := Color(0.91, 0.93, 0.96)
const DIM := Color(0.62, 0.66, 0.72)
const DISABLED := Color(0.42, 0.45, 0.5)


static func box(colour: Color, radius := 10, border := Color(0, 0, 0, 0), border_width := 0,
		pad := Vector2(14, 8)) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.set_corner_radius_all(radius)
	style.border_color = border
	style.set_border_width_all(border_width)
	style.content_margin_left = pad.x
	style.content_margin_right = pad.x
	style.content_margin_top = pad.y
	style.content_margin_bottom = pad.y
	return style


static func make() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 17

	theme.set_color("font_color", "Label", TEXT)
	theme.set_constant("separation", "VBoxContainer", 8)
	theme.set_constant("separation", "HBoxContainer", 10)
	theme.set_stylebox("panel", "PanelContainer", box(PANEL, 20, GOLD, 2, Vector2(22, 18)))

	for kind in ["Button", "CheckButton"]:
		theme.set_color("font_color", kind, TEXT)
		theme.set_color("font_hover_color", kind, Color.WHITE)
		theme.set_color("font_pressed_color", kind, GOLD)
		theme.set_color("font_focus_color", kind, TEXT)
		theme.set_color("font_disabled_color", kind, DISABLED)
	theme.set_stylebox("normal", "Button", box(CARD, 10, Color(0.2, 0.21, 0.25), 1))
	theme.set_stylebox("hover", "Button", box(CARD_HOVER, 10, GOLD, 1))
	theme.set_stylebox("pressed", "Button", box(Color(0.22, 0.19, 0.08), 10, GOLD, 2))
	theme.set_stylebox("disabled", "Button", box(Color(0.075, 0.08, 0.095), 10, Color(0.14, 0.15, 0.17), 1))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_constant("h_separation", "Button", 8)

	for state in ["normal", "focus", "read_only"]:
		var field := box(Color(0.04, 0.045, 0.06), 8, Color(0.2, 0.21, 0.25) if state != "focus" else GOLD, 1)
		theme.set_stylebox(state, "LineEdit", field)
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", DISABLED)
	theme.set_color("caret_color", "LineEdit", GOLD)

	# Sliders: a thin track that fills with yellow, and a round yellow handle.
	theme.set_stylebox("slider", "HSlider", box(Color(0.16, 0.17, 0.2), 4, Color(0, 0, 0, 0), 0, Vector2(0, 3)))
	theme.set_stylebox("grabber_area", "HSlider", box(GOLD.darkened(0.15), 4, Color(0, 0, 0, 0), 0, Vector2(0, 3)))
	theme.set_stylebox("grabber_area_highlight", "HSlider", box(GOLD, 4, Color(0, 0, 0, 0), 0, Vector2(0, 3)))
	var handle := _round_icon(24, GOLD)
	theme.set_icon("grabber", "HSlider", handle)
	theme.set_icon("grabber_highlight", "HSlider", _round_icon(24, Color.WHITE))
	theme.set_icon("grabber_disabled", "HSlider", _round_icon(24, DISABLED))

	# Tabs.
	theme.set_stylebox("panel", "TabContainer", box(Color(0.0, 0.0, 0.0, 0.0), 0, Color(0, 0, 0, 0), 0, Vector2(0, 14)))
	var selected := box(Color(0.0, 0.0, 0.0, 0.0), 0, Color(0, 0, 0, 0), 0, Vector2(18, 8))
	selected.border_color = GOLD
	selected.border_width_bottom = 3
	theme.set_stylebox("tab_selected", "TabContainer", selected)
	theme.set_stylebox("tab_unselected", "TabContainer", box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, Vector2(18, 8)))
	theme.set_stylebox("tab_hovered", "TabContainer", box(Color(1, 1, 1, 0.05), 6, Color(0, 0, 0, 0), 0, Vector2(18, 8)))
	theme.set_stylebox("tab_focus", "TabContainer", StyleBoxEmpty.new())
	theme.set_color("font_selected_color", "TabContainer", GOLD)
	theme.set_color("font_unselected_color", "TabContainer", DIM)
	theme.set_color("font_hovered_color", "TabContainer", Color.WHITE)
	theme.set_font_size("font_size", "TabContainer", 19)

	var line := StyleBoxLine.new()
	line.color = Color(0.2, 0.21, 0.25)
	line.thickness = 1
	theme.set_stylebox("separator", "HSeparator", line)
	theme.set_constant("separation", "HSeparator", 12)

	theme.set_stylebox("scroll", "VScrollBar", box(Color(0.0, 0.0, 0.0, 0.25), 6, Color(0, 0, 0, 0), 0, Vector2.ZERO))
	theme.set_stylebox("grabber", "VScrollBar", box(Color(0.35, 0.37, 0.43), 6, Color(0, 0, 0, 0), 0, Vector2.ZERO))
	theme.set_stylebox("grabber_highlight", "VScrollBar", box(GOLD.darkened(0.2), 6, Color(0, 0, 0, 0), 0, Vector2.ZERO))
	theme.set_stylebox("grabber_pressed", "VScrollBar", box(GOLD, 6, Color(0, 0, 0, 0), 0, Vector2.ZERO))
	return theme


static func _round_icon(size: int, colour: Color) -> ImageTexture:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var middle := Vector2(size, size) * 0.5 - Vector2(0.5, 0.5)
	for x in size:
		for y in size:
			var distance := Vector2(x, y).distance_to(middle)
			var alpha := clampf(float(size) * 0.5 - 1.0 - distance, 0.0, 1.0)
			image.set_pixel(x, y, Color(colour.r, colour.g, colour.b, alpha))
	return ImageTexture.create_from_image(image)
