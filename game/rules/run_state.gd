class_name RunState
extends RefCounted
## One run of Year 1. A seed plus the list of actions rebuilds it exactly,
## which is how saves, bug reports and bots all work.
##
## Every player choice goes through apply(). It returns "" or the reason it was refused.

enum Phase { HIRE, PLAN, SHOP, WON, LOST }

const LOG_VERSION := 1

var seed_text: String
var actions: Array[Dictionary] = []

var phase := Phase.HIRE
var quarter := 0
var budget := Content.START_BUDGET
var villainy := 0
var sprints_left := Content.SPRINTS_PER_QUARTER
var descopes_left := Content.DESCOPES_PER_QUARTER
## Who runs the Quarter 4 review. Known from the first day.
var reviewer: String

var backlog: Array[Card] = []
## Top of the pile is the end of the array.
var draw_pile: Array[Card] = []
var hand: Array[Card] = []

var seats: Array[Array] = [[null], [null], [null]]
var bench: Array[Minion] = []
var parts: Array[String] = []
## {"when", "if", "then"}; "" is an empty slot, except that an empty "if" means always.
var rules: Array[Dictionary] = []

var hire_offers: Array[String] = []
## {"kind": "minion"|"part"|"desk", "id" or "col", "price", "sold"}
var offers: Array[Dictionary] = []

## Times the shop was restocked this visit.
var restocks := 0

var last_sprint: SprintResult
## What the last cleared quarter paid: {"quarter", "sprints", "interest"}
var last_payout := {}
## Bots switch this off; it only affects last_sprint.events.
var record_events := true

var _next_minion := 1
var _deck_rng := RandomNumberGenerator.new()
var _shop_rng := RandomNumberGenerator.new()


func _init(p_seed: String) -> void:
	seed_text = p_seed
	_deck_rng.seed = hash(p_seed + "/deck")
	_shop_rng.seed = hash(p_seed + "/shop")
	reviewer = _sample(Content.REVIEWERS.keys(), 1, _shop_rng)[0]
	var candidates := Content.MINIONS.keys().filter(
		func(t: String) -> bool: return not t in Content.NEVER_FIRST)
	hire_offers.assign(_sample(candidates, 3, _shop_rng))
	backlog = Card.starting_backlog()
	parts = Content.START_PARTS.duplicate()
	for i in Content.RULE_SLOTS:
		rules.append({"when": "", "if": "", "then": ""})
	rules[0] = {"when": "ships", "if": "", "then": "pull"}
	_start_quarter()
	phase = Phase.HIRE


static func random_seed() -> String:
	const LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	var text := ""
	for i in 6:
		text += LETTERS[randi() % LETTERS.length()]
	return text


func apply(action: Dictionary) -> String:
	var error := _apply(action)
	if error == "":
		actions.append(action.duplicate(true))
	return error


func to_log() -> String:
	return JSON.stringify({"version": LOG_VERSION, "seed": seed_text, "actions": actions})


## Returns null if the text isn't a run log this version can replay.
static func from_log(text: String) -> RunState:
	var parser := JSON.new()
	if parser.parse(text) != OK or not parser.data is Dictionary:
		return null
	var data: Dictionary = parser.data
	if int(data.get("version", 0)) != LOG_VERSION or not data.get("actions") is Array:
		return null
	var run := RunState.new(str(data.get("seed", "")))
	for action: Variant in data["actions"]:
		if not action is Dictionary or run.apply(_whole_numbers(action)) != "":
			return null
	return run


func target() -> int:
	return target_for(quarter)


func target_for(q: int) -> int:
	if q == Content.TARGETS.size() - 1:
		@warning_ignore("integer_division")
		return Content.TARGETS[q] * int(Content.REVIEWERS[reviewer].target_percent) / 100
	return Content.TARGETS[q]


## The reviewer whose rule applies right now, or "".
func active_reviewer() -> String:
	return reviewer if quarter == Content.TARGETS.size() - 1 else ""


func complete_rules() -> Array[Dictionary]:
	var done: Array[Dictionary] = []
	for rule in rules:
		if rule["when"] != "" and rule["then"] != "":
			done.append(rule)
	return done


func sprint_setup(cards: Array[Card]) -> SprintSim.Setup:
	var setup := SprintSim.Setup.new()
	setup.cards = cards
	setup.draw_pile = draw_pile
	setup.seats = seats
	setup.rules = complete_rules()
	setup.reviewer = active_reviewer()
	setup.record = record_events
	return setup


func all_minions() -> Array[Minion]:
	var list: Array[Minion] = []
	for row in seats:
		for m: Minion in row:
			if m:
				list.append(m)
	list.append_array(bench)
	return list


func reroll_price() -> int:
	return Content.REROLL_PRICE + restocks


func can_hire() -> bool:
	return bench.size() < Content.BENCH_SIZE or not _free_seat().is_empty()


func sell_price(m: Minion) -> int:
	@warning_ignore("integer_division")
	return maxi(1, int(m.info().price) / 2)


func _apply(action: Dictionary) -> String:
	var deciding := phase == Phase.PLAN or phase == Phase.SHOP
	match action.get("do", ""):
		"hire":
			if phase != Phase.HIRE:
				return "Not hiring now"
			var i: int = action["offer"]
			if i < 0 or i >= hire_offers.size():
				return "No such candidate"
			_add_minion(hire_offers[i])
			phase = Phase.PLAN
			return ""
		"start":
			return _start_sprint(action) if phase == Phase.PLAN else "Not planning now"
		"descope":
			return _descope(action) if phase == Phase.PLAN else "Not planning now"
		"seat":
			return _seat(action) if deciding else "Not now"
		"bench":
			return _bench(action) if deciding else "Not now"
		"rule":
			return _set_rule(action) if deciding else "Not now"
		"fire":
			return _fire(action) if deciding else "Not now"
		"buy":
			return _buy(action) if phase == Phase.SHOP else "Procurement is closed"
		"reroll":
			if phase != Phase.SHOP:
				return "Procurement is closed"
			if budget < reroll_price():
				return "Not enough budget"
			budget -= reroll_price()
			restocks += 1
			_stock_shop()
			return ""
		"leave_shop":
			if phase != Phase.SHOP:
				return "Procurement is closed"
			quarter += 1
			_start_quarter()
			return ""
	return "Unknown action"


# --- Sprints and quarters ---

func _start_quarter() -> void:
	phase = Phase.PLAN
	villainy = 0
	sprints_left = Content.SPRINTS_PER_QUARTER
	descopes_left = Content.DESCOPES_PER_QUARTER
	draw_pile = backlog.duplicate()
	_shuffle(draw_pile, _deck_rng)
	hand.clear()
	_fill_hand()


func _fill_hand(up_to := Content.HAND_SIZE) -> void:
	while hand.size() < up_to and not draw_pile.is_empty():
		hand.append(draw_pile.pop_back())


func _start_sprint(action: Dictionary) -> String:
	var cards := _cards_from_hand(action["cards"])
	if cards.is_empty():
		return "Commit one to %d tickets" % Content.COMMIT_MAX
	last_sprint = SprintSim.run(sprint_setup(cards))

	villainy += last_sprint.score
	budget += last_sprint.money
	sprints_left -= 1
	draw_pile.resize(draw_pile.size() - last_sprint.pulled)
	for card in backlog:
		card.bonus += last_sprint.card_bonus.get(card.id, 0)
	for m in all_minions():
		if last_sprint.minion_state.has(m.id):
			m.growth = last_sprint.minion_state[m.id].growth
			m.handled = last_sprint.minion_state[m.id].handled
	for card in cards:
		hand.erase(card)
	_fill_hand(Content.SCHEME_HAND_SIZE if last_sprint.schemes_shipped > 0 else Content.HAND_SIZE)

	if villainy >= target():
		_clear_quarter()
	elif sprints_left == 0 or hand.is_empty():
		phase = Phase.LOST
	return ""


func _clear_quarter() -> void:
	if quarter == Content.TARGETS.size() - 1:
		phase = Phase.WON
		return
	@warning_ignore("integer_division")
	var interest := mini(budget / Content.INTEREST_STEP, Content.INTEREST_MAX)
	last_payout = {"quarter": Content.QUARTER_PAY[quarter], "sprints": sprints_left,
		"interest": interest}
	budget += Content.QUARTER_PAY[quarter] + sprints_left + interest
	phase = Phase.SHOP
	restocks = 0
	_stock_shop()


func _descope(action: Dictionary) -> String:
	if descopes_left == 0:
		return "No descopes left"
	var cards := _cards_from_hand(action["cards"])
	if cards.is_empty():
		return "Pick one to %d tickets to swap" % Content.COMMIT_MAX
	if draw_pile.is_empty():
		return "The backlog is empty"
	descopes_left -= 1
	var size := hand.size()
	for card in cards:
		hand.erase(card)
	_fill_hand(size)
	return ""


## Empty if any id is missing, repeated, or there are too many.
func _cards_from_hand(ids: Array) -> Array[Card]:
	var cards: Array[Card] = []
	if ids.size() > Content.COMMIT_MAX:
		return cards
	for id: int in ids:
		var found: Card = null
		for card in hand:
			if card.id == id:
				found = card
		if found == null or found in cards:
			return [] as Array[Card]
		cards.append(found)
	return cards


# --- Staff ---

func _add_minion(type: String) -> void:
	var m := Minion.new(_next_minion, type)
	_next_minion += 1
	var free := _free_seat()
	if free.is_empty():
		bench.append(m)
	else:
		seats[free[0]][free[1]] = m


## [column, seat] of the first empty desk, or [].
func _free_seat() -> Array:
	for col in seats.size():
		for i in seats[col].size():
			if seats[col][i] == null:
				return [col, i]
	return []


func _seat(action: Dictionary) -> String:
	var m := _find_minion(action["minion"])
	var col: int = action["col"]
	var i: int = action["seat"]
	if m == null or col < 0 or col >= seats.size() or i < 0 or i >= seats[col].size():
		return "No such desk"
	var other: Minion = seats[col][i]
	if other == m:
		return ""
	var from := _seat_of(m)
	if from.is_empty():
		bench.erase(m)
		if other:
			bench.append(other)
	else:
		seats[from[0]][from[1]] = other
	seats[col][i] = m
	return ""


func _bench(action: Dictionary) -> String:
	var m := _find_minion(action["minion"])
	var from := _seat_of(m) if m else []
	if from.is_empty():
		return "Already on the bench"
	if bench.size() >= Content.BENCH_SIZE:
		return "The bench is full"
	seats[from[0]][from[1]] = null
	bench.append(m)
	return ""


func _fire(action: Dictionary) -> String:
	var m := _find_minion(action["minion"])
	if m == null:
		return "No such minion"
	budget += sell_price(m)
	var from := _seat_of(m)
	if from.is_empty():
		bench.erase(m)
	else:
		seats[from[0]][from[1]] = null
	return ""


func _find_minion(id: int) -> Minion:
	for m in all_minions():
		if m.id == id:
			return m
	return null


func _seat_of(m: Minion) -> Array:
	for col in seats.size():
		var i := seats[col].find(m)
		if i >= 0:
			return [col, i]
	return []


# --- Rules ---

func _set_rule(action: Dictionary) -> String:
	var slot: int = action["slot"]
	var kind: String = action["kind"]
	var id: String = action["id"]
	if slot < 0 or slot >= rules.size() or not rules[slot].has(kind):
		return "No such rule"
	if id != "":
		if not id in parts or Content.PARTS[id].kind != kind:
			return "You don't own that part"
		# You own one of each part, so using it here takes it from the other rule.
		for rule in rules:
			if rule[kind] == id:
				rule[kind] = ""
	rules[slot][kind] = id
	return ""


# --- Procurement ---

func _stock_shop() -> void:
	offers.clear()
	var owned: Array[String] = []
	for m in all_minions():
		owned.append(m.type)
	var staff := Content.MINIONS.keys().filter(func(t: String) -> bool: return not t in owned)
	for type: String in _sample(staff, Content.STAFF_OFFERS, _shop_rng):
		offers.append({"kind": "minion", "id": type, "price": Content.MINIONS[type].price,
			"sold": false})
	var missing := Content.PARTS.keys().filter(func(p: String) -> bool: return not p in parts)
	for id: String in _sample(missing, Content.PART_OFFERS, _shop_rng):
		offers.append({"kind": "part", "id": id, "price": Content.PARTS[id].price, "sold": false})
	var columns: Array = []
	for col in seats.size():
		if seats[col].size() < Content.DESKS_PER_COLUMN_MAX:
			columns.append(col)
	for col: int in _sample(columns, 1, _shop_rng):
		offers.append({"kind": "desk", "col": col, "price": Content.DESK_PRICE, "sold": false})


func _buy(action: Dictionary) -> String:
	var i: int = action["offer"]
	if i < 0 or i >= offers.size() or offers[i].sold:
		return "Not for sale"
	var offer := offers[i]
	if budget < offer.price:
		return "Not enough budget"
	match offer.kind:
		"minion":
			if not can_hire():
				return "No free desk or bench space"
			_add_minion(offer.id)
		"part":
			parts.append(offer.id)
		"desk":
			seats[offer.col].append(null)
	budget -= offer.price
	offer.sold = true
	return ""


# --- Helpers ---

static func _shuffle(list: Array, rng: RandomNumberGenerator) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Variant = list[i]
		list[i] = list[j]
		list[j] = swap


static func _sample(from: Array, count: int, rng: RandomNumberGenerator) -> Array:
	var list := from.duplicate()
	_shuffle(list, rng)
	return list.slice(0, count)


## JSON turns every number into a float; actions only ever hold whole numbers.
static func _whole_numbers(value: Variant) -> Variant:
	if value is float:
		return int(value)
	if value is Array:
		return (value as Array).map(_whole_numbers)
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			out[key] = _whole_numbers(value[key])
		return out
	return value
