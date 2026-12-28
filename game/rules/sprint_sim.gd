class_name SprintSim
extends RefCounted
## Runs one sprint. Knows nothing about screens, and has no randomness of its own.
##
## Each hour, every desk picks up the next ticket in its column's queue, then works.
## Work is counted in quarter-points so half and double speeds stay whole numbers.

const POINT := 4
const OUT_OF_BOARD := -1
const SHIPPING := 99


class Setup:
	var cards: Array[Card] = []
	## Top of the backlog is the end of the array.
	var draw_pile: Array[Card] = []
	## One array of Minion-or-null per column.
	var seats: Array[Array] = [[null], [null], [null]]
	## Complete rules only: {"when", "if" ("" means always), "then"}.
	var rules: Array[Dictionary] = []
	var reviewer := ""
	var record := true


class Ticket:
	var id: int
	var title: String
	var dept: String
	var size: int
	var out: int
	var lev: int
	## Backlog card this came from; null for clones and split pieces.
	var card: Card
	## Column whose queue it is in, or SHIPPING, or OUT_OF_BOARD.
	var place := OUT_OF_BOARD
	## Set by an Overachiever: every later column works on it at double speed.
	var rushed := false
	## Set by a Corner Cutter: every later column takes one hour.
	var corners_cut := false
	var has_shipped := false
	## Each step that built the score, for "why is this number so big".
	var steps: Array[String] = []


class Desk:
	var col: int
	var index: int
	var minion: Minion
	var type: String
	var speed: int
	## Speed on the ticket in hand.
	var pace: int
	var growth := 0
	var handled := 0
	var ticket: Ticket
	var left := 0


var _setup: Setup
var _result := SprintResult.new()
var _desks: Array[Array] = []
var _queues: Array[Array] = []
var _shipping: Array[Ticket] = []
var _hour := 0
var _next_id := 0
var _epic_leverage := 1
var _fires: Array[int] = []
var _paid := {}
var _dept_shipped := {}
## Research cards that already had their growth this sprint.
var _studied := {}


static func hours_for(reviewer: String) -> int:
	return Content.CHEN_HOURS if reviewer == "chen" else Content.HOURS


static func run(setup: Setup) -> SprintResult:
	return SprintSim.new()._run(setup)


## What each seat actually does once Yes-Men have looked to their left.
static func resolve_types(seats: Array[Array]) -> Array[Array]:
	var types: Array[Array] = []
	for col in seats.size():
		var row: Array[String] = []
		for m: Minion in seats[col]:
			var type := m.type if m else ""
			if type == "yes_man":
				type = ""
				if col > 0:
					for left: String in types[col - 1]:
						if left != "":
							type = left
							break
			row.append(type)
		types.append(row)
	return types


## Quarter-points of work per hour for each seat.
static func resolve_speeds(types: Array[Array]) -> Array[Array]:
	var speeds: Array[Array] = []
	for col in types.size():
		var boost := 1
		for other in [col - 1, col + 1]:
			if other >= 0 and other < types.size() and "motivator" in types[other]:
				boost *= 2
		var row: Array[int] = []
		for type: String in types[col]:
			var speed := POINT * boost
			if type == "overachiever":
				speed *= 2
			elif type == "intern":
				@warning_ignore("integer_division")
				speed = speed / 2
			row.append(speed)
		speeds.append(row)
	return speeds


func _run(setup: Setup) -> SprintResult:
	_setup = setup
	_result.epic = Epics.best(setup.cards)
	_epic_leverage = Content.EPICS[_result.epic].leverage
	for i in setup.rules.size():
		_fires.append(0)
	_make_desks()

	for card in setup.cards:
		_enqueue(_from_card(card), 0)
	if not _queues[0].is_empty():
		_fire("start", _queues[0][0])

	var hours := hours_for(setup.reviewer)
	while _hour < hours:
		_hour += 1
		_fires.fill(0)
		_pick_up_work()
		for col in _desks.size():
			for desk: Desk in _desks[col]:
				if desk.ticket:
					desk.left -= desk.pace
					if desk.left <= 0:
						_finish(desk)
		if _count_on_board() == 0:
			break

	_result.stuck = _count_on_board()
	_charge_unshipped_mayhem()
	_event("end", {"score": _result.score})
	return _result


func _charge_unshipped_mayhem() -> void:
	var left: Array[Ticket] = []
	for col in _desks.size():
		for desk: Desk in _desks[col]:
			if desk.ticket:
				left.append(desk.ticket)
		left.append_array(_queues[col])
	for t in left:
		if t.dept == "mayhem" and t.card and not t.has_shipped:
			var cost := mini(t.out, _result.score)
			_result.score -= cost
			_result.penalty += cost
			_event("penalty", {"id": t.id, "cost": cost, "total": _result.score})


func _make_desks() -> void:
	var types := resolve_types(_setup.seats)
	var speeds := resolve_speeds(types)
	for col in _setup.seats.size():
		var row: Array[Desk] = []
		for i in _setup.seats[col].size():
			var desk := Desk.new()
			desk.col = col
			desk.index = i
			desk.minion = _setup.seats[col][i]
			desk.type = types[col][i]
			desk.speed = speeds[col][i]
			if desk.minion:
				desk.growth = desk.minion.growth
				desk.handled = desk.minion.handled
			row.append(desk)
		_desks.append(row)
		_queues.append([] as Array[Ticket])


func _pick_up_work() -> void:
	for col in _desks.size():
		for desk: Desk in _desks[col]:
			if desk.ticket or _queues[col].is_empty():
				continue
			var t: Ticket = _queues[col].pop_front()
			desk.ticket = t
			t.place = OUT_OF_BOARD
			desk.left = t.size * POINT
			desk.pace = desk.speed * 2 if t.rushed else desk.speed
			if t.corners_cut or (desk.type == "corner_cutter" and t.size <= 3):
				desk.left = desk.pace
			@warning_ignore("integer_division")
			var hours := (desk.left + desk.pace - 1) / desk.pace
			_event("take", {"id": t.id, "col": col, "seat": desk.index, "hours": hours})


func _finish(desk: Desk) -> void:
	var t := desk.ticket
	desk.ticket = null
	if _minion_works(desk, t):
		if desk.col + 1 < _desks.size():
			_enqueue(t, desk.col + 1)
		else:
			t.place = SHIPPING
			_shipping.append(t)
		t = _fire("finishes", t)
		while not _shipping.is_empty():
			var out: Ticket = _shipping.pop_front()
			var after := _ship(out)
			if out == t:
				t = after
	if _queues[desk.col].is_empty():
		_fire("idle", t)


## Applies the minion's effect. Returns false if the ticket was destroyed.
func _minion_works(desk: Desk, t: Ticket) -> bool:
	var who: String = desk.minion.info().name if desk.minion else ""
	match desk.type:
		"intern":
			desk.growth += Content.INTERN_GROWTH
			_change(t, desk.growth, 0, who)
			_save_minion(desk)
		"vault_cracker":
			if t.dept == "heists":
				_change(t, t.out, 0, who + " x2")
		"demolitions":
			if t.dept == "mayhem":
				desk.handled += 1
				_save_minion(desk)
				if desk.handled % Content.DEMOLITION_EVERY == 0:
					_result.destroyed += 1
					_event("destroy", {"id": t.id, "by": who})
					return false
				_change(t, 0, 2, who)
		"scientist":
			if t.dept == "research":
				_change(t, Content.SCIENTIST_GROWTH, 0, who)
				if t.card:
					_result.card_bonus[t.card.id] = \
						_result.card_bonus.get(t.card.id, 0) + Content.SCIENTIST_GROWTH
		"con_artist":
			if t.dept == "schemes":
				_pull(who)
		"overachiever":
			t.rushed = true
		"corner_cutter":
			t.corners_cut = t.corners_cut or t.size <= 3
		"closer":
			if desk.col == _desks.size() - 1:
				_change(t, 0, 2, who)
		"bagman":
			if t.dept == "heists":
				_pay("minion%d" % desk.minion.id, who)
		"visionary":
			if t.size >= 5:
				_change(t, 0, 2, who)
	return true


func _save_minion(desk: Desk) -> void:
	_result.minion_state[desk.minion.id] = {"growth": desk.growth, "handled": desk.handled}


## Returns the ticket later rules should look at.
func _ship(t: Ticket) -> Ticket:
	t.place = OUT_OF_BOARD
	var score := t.out * t.lev
	var n: int = _dept_shipped.get(t.dept, 0) + 1
	_dept_shipped[t.dept] = n
	var rejected := _setup.reviewer == "thornton" and n > Content.THORNTON_LIMIT
	if rejected:
		score = 0
	_result.score += score
	_result.shipped += 1
	t.has_shipped = true
	_event("ship", {"id": t.id, "title": t.title, "dept": t.dept, "size": t.size,
		"out": t.out, "lev": t.lev, "score": score, "total": _result.score,
		"rejected": rejected, "steps": t.steps.duplicate() if _setup.record else []})
	if t.dept == "heists" and n == 1:
		_result.money += Content.HEIST_PAY
		_event("pay", {"total": _result.money})
	elif t.dept == "schemes":
		_result.schemes_shipped += 1
	elif t.dept == "research" and t.card and not _studied.has(t.card.id):
		_studied[t.card.id] = true
		_result.card_bonus[t.card.id] = \
			_result.card_bonus.get(t.card.id, 0) + Content.RESEARCH_GROWTH
	return _fire("ships", t)


func _fire(when: String, t: Ticket) -> Ticket:
	for i in _setup.rules.size():
		var rule := _setup.rules[i]
		if rule["when"] != when or _fires[i] >= Content.RULE_FIRES_PER_HOUR:
			continue
		if not _matches(rule["if"], t):
			continue
		var done := false
		match rule["then"]:
			"pull":
				done = _pull("Rule %d" % (i + 1), i)
			"reopen":
				done = _reopen(t, i)
			"split":
				var piece := _split(t, i)
				if piece:
					done = true
					t = piece
			"clone":
				done = _clone(t, i)
			"pay":
				done = _pay("rule%d" % i, "Rule %d" % (i + 1), i)
		if done:
			_fires[i] += 1
			_result.rule_fires += 1
	return t


func _matches(cond: String, t: Ticket) -> bool:
	match cond:
		"is_mayhem":
			return t.dept == "mayhem"
		"is_big":
			return t.size >= 5
		"is_hot":
			return t.lev >= 5
	return true


# --- Things that happen to tickets ---

func _pull(by: String, rule := -1) -> bool:
	var left := _setup.draw_pile.size() - _result.pulled
	if left <= 0 or _board_full():
		return false
	_event("rule", {"rule": rule, "by": by, "what": "pull"})
	_result.pulled += 1
	_enqueue(_from_card(_setup.draw_pile[left - 1]), 0)
	return true


func _reopen(t: Ticket, rule: int) -> bool:
	if _is_blown_up_or_held(t) or (t.place == OUT_OF_BOARD and _board_full()):
		return false
	_event("rule", {"rule": rule, "what": "reopen", "id": t.id})
	_lift(t)
	_change(t, 0, 1, "Reopened")
	_enqueue(t, 0)
	return true


func _split(t: Ticket, rule: int) -> Ticket:
	if not Content.SPLITS.has(t.size) or _is_blown_up_or_held(t) or _board_full():
		return null
	_event("rule", {"rule": rule, "what": "split", "id": t.id})
	var place := t.place if t.place != OUT_OF_BOARD else 0
	var at := _lift(t)
	_event("gone", {"id": t.id})
	var first: Ticket = null
	var out_left := t.out
	var sizes: Array = Content.SPLITS[t.size]
	for i in 2:
		var piece := _copy(t)
		piece.size = sizes[i]
		@warning_ignore("integer_division")
		piece.out = out_left if i == 1 else t.out * piece.size / t.size
		out_left -= piece.out
		_note(piece, "Split from a %d" % t.size)
		if place == SHIPPING:
			piece.place = SHIPPING
			_shipping.insert(at + i, piece)
			_spawned(piece, _desks.size() - 1)
		else:
			_enqueue(piece, place, at + i if at >= 0 else -1)
		if i == 0:
			first = piece
	# The original must never be acted on again.
	t.size = 0
	return first


func _clone(t: Ticket, rule: int) -> bool:
	if _is_blown_up_or_held(t) or _board_full():
		return false
	_event("rule", {"rule": rule, "what": "clone", "id": t.id})
	var copy := _copy(t)
	_note(copy, "Cloned")
	var place := t.place
	if place == OUT_OF_BOARD or place == SHIPPING:
		_enqueue(copy, 0)
	else:
		_enqueue(copy, place, _queues[place].find(t) + 1)
	return true


func _pay(source: String, by: String, rule := -1) -> bool:
	var paid: int = _paid.get(source, 0)
	if paid >= Content.MONEY_CAP_PER_SPRINT:
		return false
	_paid[source] = paid + 1
	_result.money += 1
	_event("rule", {"rule": rule, "by": by, "what": "pay"})
	_event("pay", {"total": _result.money})
	return true


## A ticket already picked up by a desk, destroyed or split can't be moved by a rule.
func _is_blown_up_or_held(t: Ticket) -> bool:
	if t.size == 0:
		return true
	for row in _desks:
		for desk: Desk in row:
			if desk.ticket == t:
				return true
	return false


## Takes a ticket out of wherever it is waiting and returns its old index.
func _lift(t: Ticket) -> int:
	var at := -1
	if t.place == SHIPPING:
		at = _shipping.find(t)
		_shipping.remove_at(at)
	elif t.place != OUT_OF_BOARD:
		at = _queues[t.place].find(t)
		_queues[t.place].remove_at(at)
	t.place = OUT_OF_BOARD
	return at


func _enqueue(t: Ticket, col: int, at := -1) -> void:
	var is_new := t.id < 0
	t.place = col
	if at < 0:
		at = _queues[col].size()
	_queues[col].insert(at, t)
	if is_new:
		_spawned(t, col, at)
	else:
		_event("move", {"id": t.id, "col": col, "at": at})


func _spawned(t: Ticket, col: int, at := 0) -> void:
	t.id = _next_id
	_next_id += 1
	_event("spawn", {"id": t.id, "col": col, "at": at, "title": t.title, "dept": t.dept,
		"size": t.size, "out": t.out, "lev": t.lev})


func _from_card(card: Card) -> Ticket:
	var t := Ticket.new()
	t.id = -1
	t.card = card
	t.title = card.title
	t.dept = card.dept
	t.size = card.size
	t.out = card.output()
	t.lev = _epic_leverage + (Content.MAYHEM_LEVERAGE if card.dept == "mayhem" else 0)
	_note(t, Content.EPICS[_result.epic].name)
	return t


func _copy(from: Ticket) -> Ticket:
	var t := Ticket.new()
	t.id = -1
	t.title = from.title
	t.dept = from.dept
	t.size = from.size
	t.out = from.out
	t.lev = from.lev
	t.rushed = from.rushed
	t.corners_cut = from.corners_cut
	if _setup.record:
		t.steps = from.steps.duplicate()
	return t


func _change(t: Ticket, add_out: int, add_lev: int, by: String) -> void:
	t.out += add_out
	t.lev += add_lev
	_note(t, by)
	_event("change", {"id": t.id, "out": t.out, "lev": t.lev, "by": by})


func _note(t: Ticket, by: String) -> void:
	if _setup.record:
		t.steps.append("%s: %d x %d" % [by, t.out, t.lev])


func _event(type: String, data: Dictionary) -> void:
	if not _setup.record:
		return
	data["type"] = type
	data["hour"] = _hour
	_result.events.append(data)


func _count_on_board() -> int:
	var n := _shipping.size()
	for col in _queues.size():
		n += _queues[col].size()
		for desk: Desk in _desks[col]:
			if desk.ticket:
				n += 1
	return n


func _board_full() -> bool:
	return _count_on_board() >= Content.BOARD_LIMIT
