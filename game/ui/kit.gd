class_name Kit
## Shared colours and small builders for the plain-box interface.

const PAPER := Color("e8e2d5")
const PANEL := Color("f6f2e9")
const LINE := Color("b9b09d")
const INK := Color("2e2a24")
const FAINT := Color("6b6456")
const ACCENT := Color("2f5d8a")
const GOOD := Color("3b7a57")
const BAD := Color("a83a32")
const DEPT := {
	"schemes": Color("6f5fa3"), "heists": Color("a67c1e"),
	"research": Color("2f8279"), "mayhem": Color("b0492f"),
}


static func box(fill: Color, border := LINE, width := 1, margin := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(4)
	s.set_content_margin_all(margin)
	return s


static func label(text: String, size := 15, color := INK, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func button(text: String, on_press: Callable, primary := false, size := 15) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 44
	b.add_theme_font_size_override("font_size", size)
	paint(b, ACCENT if primary else PANEL, Color.WHITE if primary else INK)
	b.pressed.connect(on_press)
	return b


static func paint(b: Button, fill: Color, ink: Color, border := LINE, width := 1) -> void:
	b.add_theme_stylebox_override("normal", box(fill, border, width))
	b.add_theme_stylebox_override("hover", box(fill.lightened(0.08), INK, width))
	b.add_theme_stylebox_override("pressed", box(fill.darkened(0.08), INK, width))
	b.add_theme_stylebox_override("disabled", box(PAPER, LINE, 1))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(state, ink)
	b.add_theme_color_override("font_disabled_color", Color(FAINT, 0.7))


static func panel(fill := PANEL, border := LINE, margin := 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(fill, border, 1, margin))
	return p


static func column(gap := 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return v


static func row(gap := 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return h


static func number(n: int) -> String:
	var digits := str(absi(n))
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += ","
		out += digits[i]
	return ("-" if n < 0 else "") + out
