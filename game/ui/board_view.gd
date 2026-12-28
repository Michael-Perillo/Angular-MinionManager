class_name BoardView
extends Control
## The three columns. Shows the plan while the clock is stopped, then plays back
## the event list from a finished sprint. It never decides anything itself.

signal desk_pressed(col: int, seat: int)
signal ticket_pressed(index: int)
signal rule_fired(index: int)
signal shipped(total: int)
signal hour_changed(hour: int)
signal finished

const HOUR_SECONDS := 0.36
const TICKET_H := 34.0

var portrait := false
var speed := 1.0

var _seats: Array[Array] = []
var _panels: Array[Panel] = []
var _heads: Array[Label] = []
var _desks: Array[Array] = []
var _queues: Array[Array] = [[], [], []]
## seat contents: {"box", "from", "hours"} or {}
var _working: Array[Array] = []
var _boxes := {}
var _events: Array[Dictionary] = []
var _next := 0
var _clock := 0.0
var _playing := false
var _last_hour := 0


func setup(seats: Array[Array], p_portrait: bool) -> void:
	portrait = p_portrait
	_seats = seats.duplicate(true)
	for col in 3:
		var panel := Panel.new()
		panel.add_theme_stylebox_override("panel", Kit.box(Kit.PAPER.darkened(0.04)))
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)
		_panels.append(panel)
		var head := Kit.label("%d. %s" % [col + 1, Content.COLUMNS[col]], 16)
		add_child(head)
		_heads.append(head)
		var row := []
		var work := []
		for i in _seats[col].size():
			var desk := _make_desk(_seats[col][i])
			desk.pressed.connect(desk_pressed.emit.bind(col, i))
			add_child(desk)
			row.append(desk)
			work.append({})
		_desks.append(row)
		_working.append(work)
	var two_desks := _seats.any(func(r: Array) -> bool: return r.size() > 1)
	if portrait:
		custom_minimum_size.y = 3 * _row_height()
	elif two_desks:
		custom_minimum_size.y = 400
	resized.connect(_layout.bind(false))


func highlight(minion_id: int) -> void:
	for col in 3:
		for i in _desks[col].size():
			var m: Minion = _seats[col][i]
			var picked := m != null and m.id == minion_id
			var target := minion_id >= 0
			var fill := Color("dbe6f0") if picked else Kit.PANEL
			Kit.paint(_desks[col][i], fill, Kit.INK, Kit.ACCENT if target else Kit.LINE, 2 if target else 1)


## The committed tickets, waiting in the first column.
func show_plan(cards: Array[Card], leverage: int) -> void:
	_clear_tickets()
	for i in cards.size():
		var c := cards[i]
		var box := _add_box({"title": c.title, "dept": c.dept, "size": c.size,
			"out": c.output(), "lev": leverage + (Content.MAYHEM_LEVERAGE if c.dept == "mayhem" else 0)})
		box.pressed.connect(ticket_pressed.emit.bind(i))
		_queues[0].append(box)
	_layout(false)


func play(events: Array[Dictionary]) -> void:
	_clear_tickets()
	_events = events
	_next = 0
	_clock = -0.4
	_last_hour = 0
	_playing = true
	while _next < _events.size() and _events[_next].hour == 0 and _events[_next].type == "spawn":
		_show(_events[_next])
		_next += 1
	_layout(false)


func skip() -> void:
	if _playing:
		_clock = 10000.0


func _process(delta: float) -> void:
	if not _playing:
		return
	_clock += delta * speed
	var moved := false
	while _next < _events.size() and _time_of(_events[_next]) <= _clock:
		_show(_events[_next])
		_next += 1
		moved = true
	if moved:
		_layout(_clock < 9000.0)
	var hour := clampi(ceili(_clock / HOUR_SECONDS), 0, int(_events[-1].hour))
	if hour != _last_hour:
		_last_hour = hour
		hour_changed.emit(hour)
	for col in 3:
		for work: Dictionary in _working[col]:
			if not work.is_empty():
				var done: float = (_clock / HOUR_SECONDS - work.from) / work.hours
				work.box.progress = clampf(done, 0.02, 1.0)
				work.box.queue_redraw()
	if _next >= _events.size() and _clock > _time_of(_events[-1]) + 0.5:
		_playing = false
		finished.emit()


## Desks pick up work at the start of an hour; everything else lands at its end.
func _time_of(e: Dictionary) -> float:
	return (e.hour - (0.95 if e.type == "take" else 0.0)) * HOUR_SECONDS


func _show(e: Dictionary) -> void:
	match e.type:
		"spawn":
			var box := _add_box(e)
			_boxes[e.id] = box
			_queues[e.col].insert(mini(e.at, _queues[e.col].size()), box)
			box.position = _slot(e.col, _queues[e.col].find(box)).position
		"take":
			var box := _pull_out(e.id)
			_working[e.col][e.seat] = {"box": box, "from": e.hour - 1, "hours": e.hours}
		"move":
			var box := _pull_out(e.id)
			box.progress = 0.0
			_queues[e.col].insert(mini(e.at, _queues[e.col].size()), box)
		"change":
			var box: TicketBox = _boxes[e.id]
			box.update_worth(e.out, e.lev)
			_pop(box)
		"rule":
			if e.rule >= 0:
				rule_fired.emit(e.rule)
		"pay":
			_float_text("+$1", Vector2(size.x / 2, 20), Kit.GOOD)
		"ship":
			var box := _pull_out(e.id)
			var text := "Rejected" if e.rejected else "+" + Kit.number(e.score)
			_float_text(text, box.position + Vector2(20, 0), Kit.BAD if e.rejected else Kit.GOOD)
			_leave(box, false)
			shipped.emit(e.total)
			# A reopened ticket comes straight back, so keep a fresh box ready for it.
			_boxes[e.id] = _add_box({"title": e.title, "dept": e.dept, "size": e.size,
				"out": e.out, "lev": e.lev})
			_boxes[e.id].position = box.position
			_boxes[e.id].hide()
		"destroy":
			var box := _pull_out(e.id)
			_float_text("Boom", box.position + Vector2(20, 0), Kit.BAD)
			_leave(box, true)
		"penalty":
			_float_text("-" + Kit.number(e.cost), _boxes[e.id].position + Vector2(20, 0), Kit.BAD)
			shipped.emit(e.total)
		"gone":
			_leave(_pull_out(e.id), true)


func _pull_out(id: int) -> TicketBox:
	var box: TicketBox = _boxes[id]
	for q in _queues:
		q.erase(box)
	for row in _working:
		for i in row.size():
			if not row[i].is_empty() and row[i].box == box:
				row[i] = {}
	box.show()
	return box


func _add_box(info: Dictionary) -> TicketBox:
	var box := TicketBox.make("chip" if portrait else "bar", info)
	add_child(box)
	box.size = _slot(0, 0).size
	return box


func _leave(box: TicketBox, broken: bool) -> void:
	box.z_index = 5
	var t := create_tween().set_parallel()
	t.tween_property(box, "modulate:a", 0.0, 0.35)
	if not broken:
		t.tween_property(box, "position", box.position + (Vector2(0, 40) if portrait else Vector2(120, 0)), 0.35)
	t.chain().tween_callback(box.queue_free)


func _pop(box: TicketBox) -> void:
	box.pivot_offset = box.size / 2
	box.scale = Vector2(1.08, 1.08)
	create_tween().tween_property(box, "scale", Vector2.ONE, 0.2)


func _float_text(text: String, at: Vector2, color: Color) -> void:
	if _clock > 9000.0:
		return
	var l := Kit.label(text, 22, color)
	l.add_theme_color_override("font_outline_color", Kit.PANEL)
	l.add_theme_constant_override("outline_size", 6)
	l.position = at
	l.z_index = 10
	add_child(l)
	var t := create_tween()
	t.tween_property(l, "position:y", at.y - 34, 0.8)
	t.parallel().tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.3)
	t.tween_callback(l.queue_free)


func _clear_tickets() -> void:
	for child in get_children():
		if child is TicketBox:
			remove_child(child)
			child.queue_free()
	_boxes.clear()
	_queues = [[], [], []]
	for row in _working:
		row.fill({})


# --- Where things go ---

func _row_height() -> float:
	return _desk_height() + 74


## Two desks side by side leave narrow boxes, so their text needs another line.
func _desk_height() -> float:
	return 98.0 if _seats.any(func(r: Array) -> bool: return r.size() > 1) else 78.0


func _col_rect(col: int) -> Rect2:
	if portrait:
		return Rect2(0, col * _row_height(), size.x, _row_height() - 6)
	var w := (size.x - 16) / 3
	return Rect2(col * (w + 8), 0, w, size.y)


func _desk_rect(col: int, i: int) -> Rect2:
	var c := _col_rect(col)
	var n: int = _seats[col].size()
	if portrait:
		var w := (c.size.x - 6 * (n + 1)) / n
		return Rect2(c.position + Vector2(6 + i * (w + 6), 26), Vector2(w, _desk_height()))
	return Rect2(c.position + Vector2(6, 30 + i * 122), Vector2(c.size.x - 12, 116))


func _slot(col: int, index: int) -> Rect2:
	var c := _col_rect(col)
	var n := maxi(_queues[col].size(), 1)
	if portrait:
		var w := 96.0
		var step := minf(w + 4, (c.size.x - 12 - w) / maxf(n - 1, 1))
		return Rect2(c.position + Vector2(6 + index * step, _desk_height() + 30), Vector2(w, TICKET_H))
	var top: float = 30 + _seats[col].size() * 122 + 4
	var room := c.size.y - top - 6 - TICKET_H
	var gap := minf(TICKET_H + 4, room / maxf(n - 1, 1))
	return Rect2(c.position + Vector2(6, top + index * gap), Vector2(c.size.x - 12, TICKET_H))


func _layout(animate: bool) -> void:
	for col in 3:
		var c := _col_rect(col)
		_panels[col].position = c.position
		_panels[col].size = c.size
		_heads[col].position = c.position + Vector2(8, 3)
		for i in _desks[col].size():
			var d := _desk_rect(col, i)
			_desks[col][i].position = d.position
			_desks[col][i].size = d.size
			if not _working[col][i].is_empty():
				_place(_working[col][i].box, Rect2(d.position + Vector2(5, d.size.y - TICKET_H - 4),
					Vector2(d.size.x - 10, TICKET_H)), animate)
		for i in _queues[col].size():
			_place(_queues[col][i], _slot(col, i), animate)
			_queues[col][i].z_index = 0


func _place(box: TicketBox, to: Rect2, animate: bool) -> void:
	box.size = to.size
	if box.position.is_equal_approx(to.position):
		return
	if box.has_meta("tween") and box.get_meta("tween").is_valid():
		box.get_meta("tween").kill()
	if animate:
		var t := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.tween_property(box, "position", to.position, 0.22 / speed)
		box.set_meta("tween", t)
	else:
		box.position = to.position


func _make_desk(m: Minion) -> Button:
	var desk := Kit.button("", func() -> void: pass)
	desk.clip_contents = true
	var text := Kit.column(0)
	text.set_anchors_preset(Control.PRESET_FULL_RECT)
	text.offset_left = 8
	text.offset_right = -8
	text.offset_top = 3
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_child(Kit.label(minion_name(m), 15, Kit.INK if m else Kit.FAINT))
	var what := Kit.label(minion_text(m), 13, Kit.FAINT, true)
	what.add_theme_constant_override("line_spacing", -2)
	text.add_child(what)
	desk.add_child(text)
	return desk


static func minion_name(m: Minion) -> String:
	return m.info().name if m else "Agency temp"


static func minion_text(m: Minion) -> String:
	if m == null:
		return "Normal speed, no effect."
	if m.type == "intern":
		return "Half speed. Next ticket gets +%d Output." % (m.growth + Content.INTERN_GROWTH)
	if m.type == "demolitions":
		var left := Content.DEMOLITION_EVERY - m.handled % Content.DEMOLITION_EVERY
		return "+2 Leverage on Mayhem. Blows up Mayhem in %d." % left
	return m.info().text
