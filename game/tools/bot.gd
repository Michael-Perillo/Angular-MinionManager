class_name Bot
extends RefCounted
## Plays whole runs without a screen. Four levels of care:
##   random  - commits at random, buys at random
##   simple  - commits the best epic it can see, buys at random
##   frugal  - commits like the planner but never buys anything
##   planner - tries every commit and compares purchases by simulating them

const SAMPLES := 6

var level: String
var _rng := RandomNumberGenerator.new()
## Per quarter reached: {"passed", "score", "target"}
var quarters: Array[Dictionary] = []
var quarter_total := 0


static func play(p_level: String, seed_text: String) -> Bot:
	var bot := Bot.new()
	bot.level = p_level
	bot._rng.seed = hash(seed_text + p_level)
	bot._run(seed_text)
	return bot


var run: RunState


func _run(seed_text: String) -> void:
	run = RunState.new(seed_text)
	run.record_events = false
	var pick := _rng.randi_range(0, 2)
	run.apply({"do": "hire", "offer": pick})
	if level in ["planner", "frugal"]:
		_arrange()
	while run.phase == RunState.Phase.PLAN or run.phase == RunState.Phase.SHOP:
		if run.phase == RunState.Phase.PLAN:
			_plan()
		else:
			_shop()
			run.apply({"do": "leave_shop"})


func _plan() -> void:
	var quarter := run.quarter
	var goal := run.target()
	if level != "random":
		_maybe_descope()
	var cards := _best_commit(run.hand) if level != "random" else _random_commit()
	var error := run.apply({"do": "start", "cards": cards.map(func(c: Card) -> int: return c.id)})
	assert(error == "", error)
	if run.phase != RunState.Phase.PLAN:
		quarters.append({"quarter": quarter, "passed": run.phase != RunState.Phase.LOST,
			"score": run.villainy, "target": goal})


func _random_commit() -> Array[Card]:
	var cards := run.hand.duplicate()
	RunState._shuffle(cards, _rng)
	return cards.slice(0, Content.COMMIT_MAX)


func _best_commit(hand: Array[Card]) -> Array[Card]:
	var best: Array[Card] = []
	var best_score := -1.0
	# Players can't see the order of the backlog, so the bot plans with a reshuffled one.
	var guess := run.draw_pile.duplicate()
	RunState._shuffle(guess, _rng)
	for cards in _commits(hand):
		var score := 0.0
		if level in ["planner", "frugal"]:
			var setup := run.sprint_setup(cards)
			setup.draw_pile = guess
			var r := SprintSim.run(setup)
			score = r.score + 20.0 * r.money
		else:
			for c in cards:
				score += c.output()
			score *= Epics.leverage(cards)
		if score > best_score:
			best_score = score
			best = cards
	return best


## Every set of up to five, smallest ticket first.
func _commits(hand: Array[Card]) -> Array[Array]:
	var sorted := hand.duplicate()
	sorted.sort_custom(func(a: Card, b: Card) -> bool: return a.size < b.size)
	var want := mini(Content.COMMIT_MAX, sorted.size())
	var out: Array[Array] = []
	for mask in 1 << sorted.size():
		var cards: Array[Card] = []
		for i in sorted.size():
			if mask & (1 << i):
				cards.append(sorted[i])
		if cards.size() == want:
			out.append(cards)
	return out


## Swaps leftovers when nothing in hand makes a decent epic.
func _maybe_descope() -> void:
	while run.descopes_left > 0 and run.draw_pile.size() >= 5:
		var best := _best_commit(run.hand)
		if Epics.leverage(best) >= 3:
			return
		var spare := run.hand.filter(func(c: Card) -> bool: return not c in best)
		var by_dept := {}
		for c in run.hand:
			by_dept[c.dept] = by_dept.get(c.dept, 0) + 1
		var top: String = by_dept.keys()[0]
		for d: String in by_dept:
			if by_dept[d] > by_dept[top]:
				top = d
		spare = run.hand.filter(func(c: Card) -> bool: return c.dept != top).slice(0, 5)
		run.apply({"do": "descope", "cards": spare.map(func(c: Card) -> int: return c.id)})


# --- Buying and arranging ---

func _shop() -> void:
	if level == "frugal":
		return
	if level != "planner":
		var order := range(run.offers.size())
		RunState._shuffle(order, _rng)
		for i: int in order:
			run.apply({"do": "buy", "offer": i})
		_random_arrange()
		return
	while true:
		var now := _strength(run)
		var best := -1
		var best_gain := 0.03 * now
		for i in run.offers.size():
			var trial := _copy()
			if trial.apply({"do": "buy", "offer": i}) != "":
				continue
			var gain := (_arrange_on(trial) - now) / sqrt(float(run.offers[i].price))
			if gain > best_gain:
				best_gain = gain
				best = i
		if best < 0:
			break
		run.apply({"do": "buy", "offer": best})
		_arrange()


func _copy() -> RunState:
	var twin := RunState.from_log(run.to_log())
	twin.record_events = false
	return twin


## Average score of a few fixed hands with the present staff and rules.
func _strength(who: RunState) -> float:
	var total := 0.0
	for i in SAMPLES:
		var rng := RandomNumberGenerator.new()
		rng.seed = i + 1
		var pile := who.backlog.duplicate()
		RunState._shuffle(pile, rng)
		var hand: Array[Card] = pile.slice(0, 8)
		pile = pile.slice(8)
		# A sensible commit without the full search: most common department first, small first.
		var by_dept := {}
		for c in hand:
			by_dept[c.dept] = by_dept.get(c.dept, 0) + 1
		hand.sort_custom(func(a: Card, b: Card) -> bool:
			return by_dept[a.dept] > by_dept[b.dept] if by_dept[a.dept] != by_dept[b.dept] else a.id < b.id)
		var cards: Array[Card] = hand.slice(0, 5)
		cards.sort_custom(func(a: Card, b: Card) -> bool: return a.size < b.size)
		var setup := who.sprint_setup(cards)
		setup.draw_pile = pile
		setup.reviewer = who.reviewer if who.quarter == 2 else ""
		var r := SprintSim.run(setup)
		total += r.score + 20.0 * r.money
	return total / SAMPLES


func _arrange() -> void:
	_arrange_on(run)


## Tries moving each minion to each desk and each part into each slot, keeping what helps.
func _arrange_on(who: RunState) -> float:
	var best := _strength(who)
	for m in who.all_minions():
		for col in who.seats.size():
			for i in who.seats[col].size():
				var seats := who.seats.duplicate(true)
				var bench := who.bench.duplicate()
				var logged := who.actions.size()
				if who.apply({"do": "seat", "minion": m.id, "col": col, "seat": i}) != "":
					continue
				var s := _strength(who)
				if s > best:
					best = s
				else:
					who.seats = seats
					who.bench = bench
					who.actions.resize(logged)
	for slot in who.rules.size():
		var whens := [""] + who.parts.filter(func(p: String) -> bool: return Content.PARTS[p].kind == "when")
		var ifs := [""] + who.parts.filter(func(p: String) -> bool: return Content.PARTS[p].kind == "if")
		var thens := [""] + who.parts.filter(func(p: String) -> bool: return Content.PARTS[p].kind == "then")
		for w: String in whens:
			for c: String in ifs:
				for t: String in thens:
					var rules := who.rules.duplicate(true)
					var logged := who.actions.size()
					who.apply({"do": "rule", "slot": slot, "kind": "when", "id": w})
					who.apply({"do": "rule", "slot": slot, "kind": "if", "id": c})
					who.apply({"do": "rule", "slot": slot, "kind": "then", "id": t})
					var s := _strength(who)
					if s > best:
						best = s
					else:
						who.rules = rules
						who.actions.resize(logged)
	return best


func _random_arrange() -> void:
	for m in run.all_minions():
		var col := _rng.randi_range(0, run.seats.size() - 1)
		run.apply({"do": "seat", "minion": m.id, "col": col,
			"seat": _rng.randi_range(0, run.seats[col].size() - 1)})
	for p in run.parts:
		run.apply({"do": "rule", "slot": _rng.randi_range(0, run.rules.size() - 1),
			"kind": Content.PARTS[p].kind, "id": p})
