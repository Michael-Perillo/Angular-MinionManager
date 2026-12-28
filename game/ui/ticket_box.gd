class_name TicketBox
extends Button
## A ticket. "card" is the big version in the hand, "bar" sits on the board,
## "chip" is the narrow bar used in the portrait layout.

var look := "bar"
var title := ""
var dept := "schemes"
var points := 1
var out := 10
var lev := 0
## Position in the sprint queue, 0 if not committed.
var order := 0
## 0 to 1, drawn along the bottom while a desk works on it.
var progress := 0.0


static func make(p_look: String, info: Dictionary) -> TicketBox:
	var t := TicketBox.new()
	t.look = p_look
	t.title = info.title
	t.dept = info.dept
	t.points = info.size
	t.out = info.out
	t.lev = info.lev
	t.focus_mode = Control.FOCUS_NONE
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		t.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	if p_look == "card":
		t.custom_minimum_size = Vector2(112, 124)
	return t


func _draw() -> void:
	var font := get_theme_default_font()
	var tint: Color = Kit.DEPT[dept]
	var edge := Kit.INK if order > 0 or is_hovered() else tint
	draw_style_box(Kit.box(Kit.PANEL, edge, 3 if order > 0 else 1), Rect2(Vector2.ZERO, size))
	if look == "card":
		draw_rect(Rect2(3, 3, size.x - 6, 24), tint)
		draw_string(font, Vector2(9, 20), Content.DEPT_NAMES[dept], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
		draw_string(font, Vector2(9, 60), str(points), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Kit.INK)
		draw_string(font, Vector2(34, 58), "pts", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Kit.FAINT)
		draw_string(font, Vector2(0, 58), str(out), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 9, 16, Kit.INK)
		draw_multiline_string(font, Vector2(9, 82), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16, 14, 2, Kit.FAINT)
		if order > 0:
			draw_circle(Vector2(size.x - 15, 15), 11, Kit.INK)
			draw_string(font, Vector2(size.x - 26, 20), str(order), HORIZONTAL_ALIGNMENT_CENTER, 22, 14, Color.WHITE)
		return
	draw_rect(Rect2(1, 1, 30, size.y - 2), tint)
	draw_string(font, Vector2(1, size.y / 2 + 6), str(points), HORIZONTAL_ALIGNMENT_CENTER, 30, 17, Color.WHITE)
	var worth := "%d×%d" % [out, lev]
	var worth_width := font.get_string_size(worth, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	draw_string(font, Vector2(0, size.y / 2 + 5), worth, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 6, 15, Kit.INK)
	if look == "bar" or size.x > 160:
		draw_string(font, Vector2(38, size.y / 2 + 5), title, HORIZONTAL_ALIGNMENT_LEFT,
			size.x - 50 - worth_width, 14, Kit.FAINT)
	if progress > 0.0:
		draw_rect(Rect2(1, size.y - 5, (size.x - 2) * minf(progress, 1.0), 4), Kit.INK)


func update_worth(p_out: int, p_lev: int) -> void:
	out = p_out
	lev = p_lev
	queue_redraw()
