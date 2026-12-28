extends Control
## Screens and input. All rules live in RunState; this only sends it actions and
## redraws. Every redraw rebuilds the screen from scratch, which is plenty fast here.

const SAVE_PATH := "user://run.json"
const LANDSCAPE := Vector2i(1280, 720)
const PORTRAIT := Vector2i(420, 747)

var run: RunState
var portrait := false

## Card ids in commit order.
var _picked: Array[int] = []
var _minion := -1
var _speed := 1.0
var _message := ""
var _playing := false
## Numbers from before the sprint, shown while it plays.
var _before := {}
var _last_cards: Array[Card] = []

var _screen: Control
var _modal: Control
var _board: BoardView
var _score_label: Label
var _score_bar: ProgressBar
var _hour_label: Label
var _rule_rows: Array[Control] = []
var _primary := Callable()
## For playtests: how many runs were started since the page opened, and time spent.
var _runs_started := 0
var _opened_at := 0


func _ready() -> void:
	RenderingServer.set_default_clear_color(Kit.PAPER)
	_opened_at = Time.get_ticks_msec()
	get_window().size_changed.connect(_on_resize)
	_on_resize()
	_show_title()


func _on_resize() -> void:
	var window := get_window()
	var tall := window.size.y > window.size.x
	window.content_scale_size = PORTRAIT if tall else LANDSCAPE
	if tall == portrait:
		return
	portrait = tall
	if _playing:
		_board.skip()
	elif run:
		_refresh()
	else:
		_show_title()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_SPACE or key.keycode == KEY_ENTER:
		if _primary.is_valid():
			_primary.call()
	elif run and run.phase == RunState.Phase.PLAN and not _playing and _modal == null:
		var i := key.keycode - KEY_1
		if i >= 0 and i < run.hand.size():
			_toggle(run.hand[i].id)


# --- Sending actions ---

func _do(action: Dictionary) -> bool:
	_message = run.apply(action)
	if _message == "":
		_save()
	return _message == ""


func _do_and_refresh(action: Dictionary) -> void:
	_do(action)
	_refresh()


func _save() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(run.to_log())


func _load_saved() -> RunState:
	if not FileAccess.file_exists(SAVE_PATH):
		return null
	return RunState.from_log(FileAccess.get_file_as_string(SAVE_PATH))


func _new_run(seed_text := "") -> void:
	seed_text = seed_text.strip_edges().to_upper()
	run = RunState.new(seed_text if seed_text != "" else RunState.random_seed())
	_runs_started += 1
	_picked.clear()
	_minion = -1
	_message = ""
	_save()
	_refresh()


# --- Building screens ---

func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_modal = null
	_board = null
	_primary = Callable()
	_rule_rows.clear()


func _new_screen() -> VBoxContainer:
	_clear()
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8 if portrait else 12)
	add_child(margin)
	_screen = margin
	var body := Kit.column(8)
	margin.add_child(body)
	return body


## A panel in the middle of the screen that scrolls if it has to.
func _open_modal(width := 560) -> VBoxContainer:
	_close_modal()
	_modal = Control.new()
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(margin)
	var panel := Kit.panel(Kit.PANEL, Kit.INK, 16)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	margin.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var room := get_viewport_rect().size - Vector2(52, 52)
	scroll.custom_minimum_size.x = minf(width, room.x)
	panel.add_child(scroll)
	var body := Kit.column(8)
	scroll.add_child(body)
	body.resized.connect(func() -> void:
		scroll.custom_minimum_size.y = minf(body.size.y, room.y))
	add_child(_modal)
	return body


func _close_modal() -> void:
	if _modal:
		remove_child(_modal)
		_modal.queue_free()
		_modal = null


func _refresh() -> void:
	match run.phase:
		RunState.Phase.HIRE:
			_show_hire()
		RunState.Phase.SHOP:
			_show_shop()
		RunState.Phase.WON, RunState.Phase.LOST:
			_show_end()
		_:
			_show_plan()


# --- Title and first hire ---

func _show_title() -> void:
	var body := _new_screen()
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	var panel := Kit.panel(Kit.PANEL, Kit.LINE, 24)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.custom_minimum_size.x = minf(620, get_viewport_rect().size.x - 20)
	body.add_child(panel)
	var col := Kit.column(12)
	panel.add_child(col)
	col.add_child(Kit.label("Schemes as a Service", 26 if portrait else 32))
	col.add_child(Kit.label("Greybox prototype, Year 1. Plain boxes on purpose.", 15, Kit.FAINT, true))
	for line: String in [
		"Commit up to five tickets. Matching departments or sizes give every ticket more Leverage.",
		"Press Start Sprint. The board runs 40 hours by itself, and a ticket scores Output × Leverage when it ships.",
		"Hit the quarter's target within three sprints. Miss one and you are let go.",
	]:
		col.add_child(Kit.label(line, 16, Kit.INK, true))
	var saved := _load_saved()
	if saved and saved.phase != RunState.Phase.WON and saved.phase != RunState.Phase.LOST:
		col.add_child(Kit.button("Continue: Quarter %d, seed %s" % [saved.quarter + 1, saved.seed_text],
			func() -> void:
				run = saved
				_runs_started += 1
				_refresh(), true))
	var seed_box := LineEdit.new()
	seed_box.placeholder_text = "Seed (optional)"
	seed_box.max_length = 12
	seed_box.custom_minimum_size = Vector2(150, 44)
	for state: String in ["normal", "focus"]:
		seed_box.add_theme_stylebox_override(state, Kit.box(Color.WHITE, Kit.LINE if state == "normal" else Kit.ACCENT))
	seed_box.add_theme_color_override("font_color", Kit.INK)
	seed_box.add_theme_color_override("font_placeholder_color", Kit.FAINT)
	seed_box.add_theme_color_override("caret_color", Kit.INK)
	var line := Kit.row()
	var start := Kit.button("New run", func() -> void: _new_run(seed_box.text), saved == null)
	start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(start)
	line.add_child(seed_box)
	col.add_child(line)


func _show_hire() -> void:
	var body := _new_screen()
	_add_top_bar(body)
	body.add_child(Kit.label("Henchman Resources: pick your first hire", 22, Kit.INK, true))
	body.add_child(Kit.label("Agency temps cover every other desk. They work, but they add nothing.", 15, Kit.FAINT, true))
	var list: BoxContainer = Kit.column() if portrait else Kit.row(12)
	body.add_child(list)
	for i in run.hire_offers.size():
		var info: Dictionary = Content.MINIONS[run.hire_offers[i]]
		list.add_child(_offer_box(info.name, info.text, "Hire", _do_and_refresh.bind({"do": "hire", "offer": i})))


func _offer_box(title: String, text: String, action: String, on_press: Callable, enabled := true) -> Control:
	var panel := Kit.panel()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var line: BoxContainer = Kit.row(10) if portrait else Kit.column()
	panel.add_child(line)
	var words := Kit.column(2)
	words.size_flags_vertical = Control.SIZE_EXPAND_FILL
	words.add_child(Kit.label(title, 17, Kit.INK, true))
	words.add_child(Kit.label(text, 14, Kit.FAINT, true))
	if not portrait:
		words.custom_minimum_size.y = 96
	line.add_child(words)
	var b := Kit.button(action, on_press, enabled)
	b.disabled = not enabled
	b.custom_minimum_size.x = 76
	line.add_child(b)
	return panel


# --- Planning and running a sprint ---

func _add_top_bar(body: Control) -> void:
	var b := _before
	if not _playing:
		b = {"villainy": run.villainy, "budget": run.budget, "sprints": run.sprints_left}
	var bar := Kit.panel(Kit.PANEL, Kit.LINE, 8)
	body.add_child(bar)
	var lines: BoxContainer = Kit.column(4) if portrait else Kit.row(18)
	bar.add_child(lines)
	var left := Kit.row(14)
	left.add_child(Kit.label("Quarter %d of 4" % (run.quarter + 1), 17))
	var sprint_number: int = Content.SPRINTS_PER_QUARTER - b.sprints + 1
	left.add_child(Kit.label("Sprint %d of 3" % clampi(sprint_number, 1, 3), 15, Kit.FAINT))
	left.add_child(Kit.label("$%d" % b.budget, 17, Kit.GOOD))
	lines.add_child(left)
	var goal := Kit.row(8)
	goal.size_flags_stretch_ratio = 1.5
	_score_label = Kit.label("", 17)
	_score_bar = ProgressBar.new()
	_score_bar.show_percentage = false
	_score_bar.max_value = run.target()
	_score_bar.custom_minimum_size = Vector2(80, 14)
	_score_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_score_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_score_bar.add_theme_stylebox_override("background", Kit.box(Kit.PAPER, Kit.LINE, 1, 0))
	_score_bar.add_theme_stylebox_override("fill", Kit.box(Kit.ACCENT, Kit.ACCENT, 1, 0))
	goal.add_child(_score_label)
	goal.add_child(_score_bar)
	lines.add_child(goal)
	_set_score(b.villainy)
	var who: Dictionary = Content.REVIEWERS[run.reviewer]
	var now := run.active_reviewer() != ""
	var note := "%s, %s: %s" % ["Review" if now else "Q4 review", who.short, who.text]
	var review := Kit.label(note, 14, Kit.BAD if now else Kit.FAINT, true)
	review.size_flags_stretch_ratio = 1.5
	lines.add_child(review)


func _set_score(villainy: int) -> void:
	_score_label.text = "Villainy %s / %s" % [Kit.number(villainy), Kit.number(run.target())]
	_score_bar.value = villainy


func _picked_cards() -> Array[Card]:
	var cards: Array[Card] = []
	for id in _picked:
		for c in run.hand:
			if c.id == id:
				cards.append(c)
	return cards


func _show_plan() -> void:
	var body := _new_screen()
	_add_top_bar(body)
	var middle: Control
	if portrait:
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(scroll)
		middle = Kit.column(8)
		scroll.add_child(middle)
	else:
		middle = Kit.row(12)
		middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(middle)
	_add_board(middle)
	var side := Kit.column(8)
	if not portrait:
		side.size_flags_horizontal = Control.SIZE_FILL
		side.custom_minimum_size.x = 350
	middle.add_child(side)
	_add_staff_panel(side)
	_add_rules_panel(side)

	if _playing:
		_add_playback_controls(body)
	else:
		_add_hand(body)
		_primary = _start_sprint


func _add_board(parent: Control) -> void:
	_board = BoardView.new()
	_board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not portrait:
		_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board.setup(run.seats, portrait)
	parent.add_child(_board)
	_board.desk_pressed.connect(_on_desk)
	_board.ticket_pressed.connect(func(i: int) -> void:
		if not _playing and i < _picked.size():
			_toggle(_picked[i]))
	if not _playing:
		var cards := _picked_cards()
		_board.show_plan(cards, Epics.leverage(cards) if not cards.is_empty() else 1)
		_board.highlight(_minion)


func _add_hand(body: Control) -> void:
	var cards := _picked_cards()
	var line: BoxContainer = Kit.column(4) if portrait else Kit.row(10)
	var epic_text := "Tap tickets to commit them. Tap order is queue order."
	if not cards.is_empty():
		var epic: Dictionary = Content.EPICS[Epics.best(cards)]
		epic_text = "%s: ×%d Leverage  (%s)" % [epic.name, epic.leverage, epic.text.to_lower()]
	var shown := _message if _message != "" else epic_text
	line.add_child(Kit.label(shown, 16, Kit.BAD if _message != "" else Kit.INK, true))
	var buttons := Kit.row()
	if not portrait:
		buttons.size_flags_horizontal = Control.SIZE_SHRINK_END
	line.add_child(buttons)
	buttons.add_child(Kit.button("Guide", _show_guide))
	var sort := Kit.button("Small first", _sort_picked)
	sort.disabled = cards.size() < 2
	buttons.add_child(sort)
	var swap := Kit.button("Descope (%d)" % run.descopes_left, _descope)
	swap.disabled = cards.is_empty() or run.descopes_left == 0
	buttons.add_child(swap)
	var go := Kit.button("Start Sprint" if not portrait else "Start", _start_sprint, true)
	go.disabled = cards.is_empty()
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.custom_minimum_size.x = 80 if portrait else 150
	buttons.add_child(go)

	var tray: Container = Kit.row()
	if portrait:
		var scroll := ScrollContainer.new()
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size.y = 134
		scroll.add_child(tray)
		body.add_child(scroll)
		body.add_child(line)
		scroll.set_deferred("scroll_horizontal", _hand_scroll)
		scroll.get_h_scroll_bar().value_changed.connect(func(v: float) -> void: _hand_scroll = int(v))
	else:
		body.add_child(line)
		body.add_child(tray)
	for c in run.hand:
		var box := TicketBox.make("card", {"title": c.title, "dept": c.dept, "size": c.size,
			"out": c.output(), "lev": 0})
		box.order = _picked.find(c.id) + 1
		if not portrait:
			box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.pressed.connect(_toggle.bind(c.id))
		tray.add_child(box)


var _hand_scroll := 0


func _toggle(id: int) -> void:
	_message = ""
	if id in _picked:
		_picked.erase(id)
	elif _picked.size() < Content.COMMIT_MAX:
		_picked.append(id)
	else:
		_message = "A sprint holds five tickets. Tap one to take it out."
	_refresh()


func _sort_picked() -> void:
	var cards := _picked_cards()
	cards.sort_custom(func(a: Card, b: Card) -> bool: return a.size < b.size)
	_picked.assign(cards.map(func(c: Card) -> int: return c.id))
	_refresh()


func _descope() -> void:
	if _do({"do": "descope", "cards": _picked.duplicate()}):
		_picked.clear()
	_refresh()


func _start_sprint() -> void:
	_before = {"villainy": run.villainy, "budget": run.budget, "sprints": run.sprints_left}
	_minion = -1
	if not _do({"do": "start", "cards": _picked.duplicate()}):
		_refresh()
		return
	_picked.clear()
	_playing = true
	_show_plan()
	_board.speed = _speed
	_board.rule_fired.connect(_flash_rule)
	_board.shipped.connect(func(total: int) -> void: _set_score(_before.villainy + total))
	_board.hour_changed.connect(func(hour: int) -> void:
		_hour_label.text = "Hour %d of %d" % [hour, SprintSim.hours_for(run.active_reviewer())])
	_board.finished.connect(_on_sprint_finished)
	_primary = _board.skip
	_board.play(run.last_sprint.events)


func _add_playback_controls(body: Control) -> void:
	var line := Kit.row(8)
	line.custom_minimum_size.y = 60
	_hour_label = Kit.label("Hour 0", 20)
	_hour_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_hour_label)
	for s: float in [1.0, 2.0, 4.0]:
		line.add_child(Kit.button("%d×" % int(s), func() -> void:
			_speed = s
			_board.speed = s
			_mark_speed(line), s == _speed))
	line.add_child(Kit.button("Skip", func() -> void: _board.skip()))
	body.add_child(line)


func _mark_speed(line: Control) -> void:
	for b in line.get_children():
		if b is Button and b.text.ends_with("×"):
			var on: bool = b.text == "%d×" % int(_speed)
			Kit.paint(b, Kit.ACCENT if on else Kit.PANEL, Color.WHITE if on else Kit.INK)


func _on_sprint_finished() -> void:
	_show_report()


func _show_report() -> void:
	var r := run.last_sprint
	var body := _open_modal()
	body.add_child(Kit.label("Sprint report", 22))
	var line := "%s Villainy from %d shipped. Epic: %s." % [Kit.number(r.score), r.shipped, Content.EPICS[r.epic].name]
	if r.stuck > 0:
		line += " %d still on the board at End of Days, so worth nothing." % r.stuck
	if r.destroyed > 0:
		line += " %d blown up." % r.destroyed
	if r.penalty > 0:
		line += " Unshipped Mayhem cost you %s." % Kit.number(r.penalty)
	if r.money > 0:
		line += " Earned $%d." % r.money
	body.add_child(Kit.label(line, 16, Kit.INK, true))
	var next := Kit.button(_next_step_text(), _after_report, true)
	body.add_child(next)
	_primary = _after_report
	var ships := r.events.filter(func(e: Dictionary) -> bool: return e.type == "ship")
	if not ships.is_empty():
		body.add_child(Kit.label("Tap a ticket to see how it got its score.", 14, Kit.FAINT, true))
	for e: Dictionary in ships:
		var text := "Hour %d  %s %d   %d × %d = %s" % [e.hour, Content.DEPT_NAMES[e.dept], e.size,
			e.out, e.lev, Kit.number(e.score) if not e.rejected else "rejected"]
		var steps := Kit.label("%s\n%s" % [e.title, "\n".join(e.steps)], 14, Kit.FAINT, true)
		steps.hide()
		var b := Kit.button(text, func() -> void: steps.visible = not steps.visible, false, 14)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		body.add_child(b)
		body.add_child(steps)


func _next_step_text() -> String:
	match run.phase:
		RunState.Phase.SHOP:
			return "Target met. Go to Procurement"
		RunState.Phase.WON:
			return "You survived the review"
		RunState.Phase.LOST:
			return "Target missed"
	return "Plan the next sprint"


func _after_report() -> void:
	_playing = false
	_refresh()


# --- Staff and rules ---

func _add_staff_panel(parent: Control) -> void:
	var panel := Kit.panel()
	parent.add_child(panel)
	var col := Kit.column(4)
	panel.add_child(col)
	var chosen: Minion = null
	for m in run.all_minions():
		if m.id == _minion:
			chosen = m
	if chosen:
		col.add_child(Kit.label("%s: tap a desk to move them." % chosen.info().name, 15, Kit.ACCENT, true))
		col.add_child(Kit.label(BoardView.minion_text(chosen), 14, Kit.FAINT, true))
		var line := Kit.row()
		if not chosen in run.bench:
			line.add_child(Kit.button("To bench", func() -> void:
				var id := _minion
				_minion = -1
				_do_and_refresh({"do": "bench", "minion": id}), false, 14))
		line.add_child(Kit.button("Permanent Time Off (+$%d)" % run.sell_price(chosen), func() -> void:
			var id := _minion
			_minion = -1
			_do_and_refresh({"do": "fire", "minion": id}), false, 14))
		col.add_child(line)
	else:
		col.add_child(Kit.label("Bench (%d of %d)" % [run.bench.size(), Content.BENCH_SIZE], 15))
		if run.bench.is_empty():
			col.add_child(Kit.label("Tap a minion on the board to move them.", 14, Kit.FAINT, true))
	for m in run.bench:
		if m.id != _minion:
			var b := Kit.button(m.info().name, _pick_minion.bind(m.id), false, 14)
			b.disabled = _playing
			col.add_child(b)


func _pick_minion(id: int) -> void:
	_minion = id
	_refresh()


func _on_desk(col: int, seat: int) -> void:
	if _playing:
		return
	var there: Minion = run.seats[col][seat]
	if _minion < 0:
		if there:
			_pick_minion(there.id)
		return
	var id := _minion
	_minion = -1
	if there and there.id == id:
		_refresh()
		return
	_do_and_refresh({"do": "seat", "minion": id, "col": col, "seat": seat})


func _add_rules_panel(parent: Control) -> void:
	_rule_rows.clear()
	for slot in run.rules.size():
		var rule := run.rules[slot]
		var works: bool = rule["when"] != "" and rule["then"] != ""
		var panel := Kit.panel(Kit.PANEL, Kit.LINE, 6)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		parent.add_child(panel)
		_rule_rows.append(panel)
		var col := Kit.column(3)
		panel.add_child(col)
		col.add_child(Kit.label("Rule %d%s" % [slot + 1, "" if works else ": needs a When and a Then"], 14,
			Kit.INK if works else Kit.FAINT))
		for kind: String in ["when", "if", "then"]:
			var id: String = rule[kind]
			var text := "always" if kind == "if" else "tap to choose"
			if id != "":
				text = Content.PARTS[id].name
			var b := Kit.button("%s%s %s" % [kind.capitalize(), "" if works or id != "" else ":", text], _choose_part.bind(slot, kind), false, 14)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.custom_minimum_size.y = 40 if portrait else 34
			b.clip_text = true
			b.disabled = _playing
			if _playing:
				b.add_theme_color_override("font_disabled_color", Kit.INK)
			col.add_child(b)


func _flash_rule(index: int) -> void:
	# The board numbers only the complete rules.
	var seen := -1
	for slot in run.rules.size():
		if run.rules[slot]["when"] != "" and run.rules[slot]["then"] != "":
			seen += 1
		if seen == index:
			var row := _rule_rows[slot]
			row.modulate = Color(0.55, 0.8, 1.3)
			create_tween().tween_property(row, "modulate", Color.WHITE, 0.4)
			return


func _choose_part(slot: int, kind: String) -> void:
	var body := _open_modal(440)
	body.add_child(Kit.label("Rule %d: %s…" % [slot + 1, kind.capitalize()], 20))
	var none := "always" if kind == "if" else "nothing"
	var choices: Array[String] = [""]
	for p in run.parts:
		if Content.PARTS[p].kind == kind:
			choices.append(p)
	for id in choices:
		var text: String = none if id == "" else Content.PARTS[id].name
		for other in run.rules.size():
			if id != "" and other != slot and run.rules[other][kind] == id:
				text += "  (moves it from Rule %d)" % (other + 1)
		body.add_child(Kit.button(text, func() -> void:
			_do_and_refresh({"do": "rule", "slot": slot, "kind": kind, "id": id}),
			run.rules[slot][kind] == id))
	body.add_child(Kit.label("Buy more parts in Procurement, between quarters.", 14, Kit.FAINT, true))
	body.add_child(Kit.button("Cancel", _close_modal))


func _show_guide() -> void:
	var body := _open_modal(560)
	body.add_child(Kit.label("Epics", 20))
	body.add_child(Kit.label("The pattern in your sprint sets every ticket's starting Leverage. Only the best one counts.", 15, Kit.FAINT, true))
	for id: String in Content.EPICS:
		var e: Dictionary = Content.EPICS[id]
		body.add_child(Kit.label("×%d  %s: %s" % [e.leverage, e.name, e.text], 15, Kit.INK, true))
	body.add_child(Kit.label("Departments", 20))
	for dept in Content.DEPTS:
		body.add_child(Kit.label("%s: %s" % [Content.DEPT_NAMES[dept], Content.DEPT_TRAITS[dept]], 15, Kit.DEPT[dept], true))
	body.add_child(Kit.button("Close", _close_modal, true))


# --- Procurement ---

func _show_shop() -> void:
	var body := _new_screen()
	_add_top_bar(body)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	var all := Kit.column(8)
	scroll.add_child(all)
	var pay := run.last_payout
	all.add_child(Kit.label("Procurement", 22))
	var next_target: int = run.target_for(run.quarter + 1)
	all.add_child(Kit.label("Paid $%d for the quarter, $%d for unused sprints, $%d interest. Next target: %s Villainy." % [
		pay.quarter, pay.sprints, pay.interest, Kit.number(next_target)], 15, Kit.FAINT, true))
	if _message != "":
		all.add_child(Kit.label(_message, 16, Kit.BAD, true))
	var grid := GridContainer.new()
	grid.columns = 1 if portrait else 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	all.add_child(grid)
	for i in run.offers.size():
		grid.add_child(_shop_box(i))
	var reroll := Kit.button("New offers ($%d)" % run.reroll_price(), _do_and_refresh.bind({"do": "reroll"}))
	reroll.disabled = run.budget < run.reroll_price()
	reroll.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid.add_child(reroll)
	var lower: BoxContainer = Kit.column(8) if portrait else Kit.row(10)
	all.add_child(lower)
	var staff := Kit.column(8)
	lower.add_child(staff)
	staff.add_child(Kit.label("Your staff", 17))
	if _minion < 0:
		for m in run.all_minions():
			if not m in run.bench:
				staff.add_child(Kit.button("%s, at a desk" % m.info().name, _pick_minion.bind(m.id), false, 14))
	_add_staff_panel(staff)
	_add_rules_panel(lower)
	var leave := func() -> void: _do_and_refresh({"do": "leave_shop"})
	body.add_child(Kit.button("Start Quarter %d" % (run.quarter + 2), leave, true))


func _shop_box(i: int) -> Control:
	var offer := run.offers[i]
	var title := ""
	var text := ""
	match offer.kind:
		"minion":
			title = Content.MINIONS[offer.id].name
			text = Content.MINIONS[offer.id].text
		"part":
			var part: Dictionary = Content.PARTS[offer.id]
			title = "Rule part: %s" % part.kind.capitalize()
			text = "%s %s" % [part.kind.capitalize(), part.name]
		"desk":
			title = "Second desk: %s" % Content.COLUMNS[offer.col]
			text = "Two tickets at once in this column. A temp covers it until you seat someone."
	var ok: bool = not offer.sold and run.budget >= offer.price
	return _offer_box(title, text, "Bought" if offer.sold else "$%d" % offer.price,
		_do_and_refresh.bind({"do": "buy", "offer": i}), ok)


# --- The end ---

func _show_end() -> void:
	var body := _new_screen()
	_add_top_bar(body)
	var won := run.phase == RunState.Phase.WON
	body.add_child(Kit.label("Year 1 closed. The board is impressed." if won
		else "You have been let go. Security will see you to the trapdoor.", 24, Kit.INK, true))
	var line := "Quarter %d: %s of %s Villainy. Seed %s." % [run.quarter + 1,
		Kit.number(run.villainy), Kit.number(run.target()), run.seed_text]
	body.add_child(Kit.label(line, 17, Kit.FAINT, true))
	_primary = _new_run
	body.add_child(Kit.button("New run", _new_run, true))
	body.add_child(Kit.button("Same seed again", func() -> void: _new_run(run.seed_text)))
	var text := playtest_log()
	var box := TextEdit.new()
	box.text = text
	box.editable = false
	box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.custom_minimum_size.y = 110
	box.add_theme_stylebox_override("read_only", Kit.box(Color.WHITE))
	box.add_theme_color_override("font_readonly_color", Kit.FAINT)
	body.add_child(Kit.button("Copy run log", func() -> void: DisplayServer.clipboard_set(text)))
	body.add_child(Kit.label("Paste the log with any feedback. It replays this exact run.", 14, Kit.FAINT, true))
	body.add_child(box)


## The run log plus two playtest numbers. RunState ignores the extra keys.
func playtest_log() -> String:
	var data := {"version": RunState.LOG_VERSION, "seed": run.seed_text, "actions": run.actions,
		"runs_this_session": _runs_started}
	@warning_ignore("integer_division")
	data["minutes_open"] = (Time.get_ticks_msec() - _opened_at) / 60000
	return JSON.stringify(data)
