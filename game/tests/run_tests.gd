extends SceneTree
## godot --headless --path game --script res://tests/run_tests.gd
## Runs every test_* method below and exits with the number of failures.

var _failed := 0
var _checks := 0
var _current := ""


func _init() -> void:
	var count := 0
	for method in get_method_list():
		if method.name.begins_with("test_"):
			_current = method.name
			count += 1
			var before := _checks
			call(method.name)
			if _checks == before:
				_check(false, "made no checks (it probably crashed)")
	print("%d tests, %d checks, %d failed" % [count, _checks, _failed])
	quit(mini(_failed, 100))


func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failed += 1
		printerr("FAIL %s: %s" % [_current, message])


func _equal(got: Variant, want: Variant, message := "") -> void:
	_check(got == want, "%s got %s, want %s" % [message, got, want])


# --- Building blocks ---

func _cards(spec: Array) -> Array[Card]:
	var cards: Array[Card] = []
	for s: Array in spec:
		cards.append(Card.new(cards.size() + 100, s[0], s[1], "Test"))
	return cards


func _setup(spec: Array, staff := ["", "", ""], rules: Array[Dictionary] = []) -> SprintSim.Setup:
	var setup := SprintSim.Setup.new()
	setup.cards = _cards(spec)
	for col in 3:
		setup.seats[col] = [Minion.new(col + 1, staff[col]) if staff[col] != "" else null]
	setup.rules = rules
	return setup


func _rule(when: String, cond: String, then: String) -> Dictionary:
	return {"when": when, "if": cond, "then": then}


func _ships(result: SprintResult) -> Array:
	return result.events.filter(func(e: Dictionary) -> bool: return e.type == "ship")


# --- Epics ---

func test_epics() -> void:
	var cases := {
		"busywork": [["heists", 1], ["mayhem", 8]],
		"cross": [["heists", 1], ["mayhem", 1], ["research", 5], ["schemes", 8]],
		"workstream": [["heists", 1], ["heists", 2], ["heists", 8]],
		"copypaste": [["heists", 3], ["mayhem", 3], ["research", 3]],
		"roadmap": [["heists", 2], ["heists", 3], ["heists", 5], ["mayhem", 8]],
		"full": [["heists", 1], ["heists", 2], ["heists", 3], ["heists", 5], ["heists", 8]],
	}
	for want: String in cases:
		_equal(Epics.best(_cards(cases[want])), want)


# --- The clock and the line ---

func test_one_ticket_takes_its_size_in_every_column() -> void:
	var r := SprintSim.run(_setup([["heists", 5]]))
	_equal(_ships(r)[0].hour, 15, "hour shipped")
	_equal(r.score, 50, "score")


func test_big_tickets_can_miss_the_deadline() -> void:
	var r := SprintSim.run(_setup([["heists", 8], ["heists", 8], ["heists", 8], ["heists", 8]]))
	_equal(r.shipped, 3, "shipped")
	_equal(r.stuck, 1, "stuck")
	_equal(r.score, 3 * 80 * 3, "score at copy-paste leverage")


func test_queue_order_changes_the_result() -> void:
	var small_first := SprintSim.run(_setup([["heists", 1], ["mayhem", 8], ["heists", 8], ["mayhem", 8], ["heists", 8]]))
	var big_first := SprintSim.run(_setup([["mayhem", 8], ["heists", 8], ["mayhem", 8], ["heists", 8], ["heists", 1]]))
	_check(small_first.score != big_first.score, "same score either way")


func test_extra_desk_ships_more() -> void:
	var one := _setup([["heists", 8], ["heists", 8], ["heists", 8], ["heists", 8]])
	var two := _setup([["heists", 8], ["heists", 8], ["heists", 8], ["heists", 8]])
	for col in 3:
		two.seats[col] = [null, null]
	_check(SprintSim.run(two).shipped > SprintSim.run(one).shipped, "no more tickets shipped")


# --- Department traits ---

func test_first_heist_pays() -> void:
	_equal(SprintSim.run(_setup([["heists", 1], ["heists", 1]])).money, Content.HEIST_PAY)


func test_a_shipped_scheme_draws_a_ninth_card() -> void:
	var tested := 0
	for i in 20:
		var run := RunState.new("scheme%d" % i)
		run.apply({"do": "hire", "offer": 0})
		var card := run.hand[0]
		run.apply({"do": "start", "cards": [card.id]})
		# The starting rule pulls more tickets, so look at what really shipped.
		_equal(run.hand.size(), 9 if run.last_sprint.schemes_shipped > 0 else 8)
		tested += int(run.last_sprint.schemes_shipped > 0)
		var before := run.hand.size()
		run.apply({"do": "descope", "cards": [run.hand[0].id]})
		_equal(run.hand.size(), before, "after a descope")
	_check(tested > 0 and tested < 20, "only one case came up")


func test_research_grows_once_a_sprint_and_only_the_card() -> void:
	var r := SprintSim.run(_setup([["research", 1]], ["", "", ""],
		[_rule("ships", "", "reopen"), _rule("start", "", "clone")]))
	_check(r.shipped > 3, "loop didn't run")
	_equal(r.card_bonus, {100: Content.RESEARCH_GROWTH})


func test_unshipped_mayhem_costs_its_output() -> void:
	var spec := [["heists", 8], ["heists", 8], ["schemes", 8], ["mayhem", 8]]
	var r := SprintSim.run(_setup(spec))
	_equal(r.stuck, 1, "stuck")
	_equal(r.score, 3 * 80 * 3 - 80, "score")


func test_shipped_mayhem_is_safe_when_reopened() -> void:
	var r := SprintSim.run(_setup([["mayhem", 8]], ["", "", ""], [_rule("ships", "", "reopen")]))
	_equal([r.shipped, r.stuck, r.penalty], [1, 1, 0])


func test_restocking_gets_dearer() -> void:
	var run := RunState.new("RESTOCK")
	run.phase = RunState.Phase.SHOP
	run.budget = 10
	run.apply({"do": "reroll"})
	run.apply({"do": "reroll"})
	_equal(run.budget, 5)


# --- Minions ---

func test_intern_grows() -> void:
	var r := SprintSim.run(_setup([["heists", 1], ["schemes", 1]], ["intern", "", ""]))
	var g := Content.INTERN_GROWTH
	_equal(r.score, 20 + g + 2 * g, "score")
	_equal(r.minion_state[1].growth, 2 * g, "growth")


func test_corner_cutter_takes_an_hour() -> void:
	var r := SprintSim.run(_setup([["heists", 3]], ["corner_cutter", "", ""]))
	_equal(_ships(r)[0].hour, 3)


func test_vault_cracker_doubles_only_heists() -> void:
	_equal(SprintSim.run(_setup([["heists", 2]], ["", "vault_cracker", ""])).score, 40)
	_equal(SprintSim.run(_setup([["mayhem", 2]], ["", "vault_cracker", ""])).score, 40)


func test_demolitions_blows_up_the_fifth() -> void:
	var spec := []
	for i in 5:
		spec.append(["mayhem", 1])
	var r := SprintSim.run(_setup(spec, ["demolitions", "", ""]))
	_equal(r.destroyed, 1, "destroyed")
	_equal(r.shipped, 4, "shipped")
	_equal(r.score, 4 * 10 * (5 + 1 + 2), "score")


func test_scientist_growth_is_permanent() -> void:
	var r := SprintSim.run(_setup([["research", 2]], ["scientist", "", ""]))
	_equal(r.card_bonus, {100: Content.SCIENTIST_GROWTH + Content.RESEARCH_GROWTH})
	_equal(r.score, 20 + Content.SCIENTIST_GROWTH)


func test_closer_needs_the_last_column() -> void:
	_equal(SprintSim.run(_setup([["heists", 1]], ["closer", "", ""])).score, 10)
	_equal(SprintSim.run(_setup([["heists", 1]], ["", "", "closer"])).score, 30)


func test_motivator_doubles_neighbours_only() -> void:
	var seats: Array[Array] = [[Minion.new(1, "motivator")], [null], [null]]
	var speeds := SprintSim.resolve_speeds(SprintSim.resolve_types(seats))
	_equal(speeds, [[4], [8], [4]])


func test_yes_man_copies_left() -> void:
	_equal(SprintSim.run(_setup([["heists", 1]], ["vault_cracker", "yes_man", "yes_man"])).score, 80)
	_equal(SprintSim.run(_setup([["heists", 1]], ["yes_man", "", ""])).score, 10)


func test_bagman_pay_is_capped() -> void:
	var spec := []
	for i in 5:
		spec.append(["heists", 1])
	_equal(SprintSim.run(_setup(spec, ["bagman", "", ""])).money, Content.MONEY_CAP_PER_SPRINT + 1)


# --- Rules ---

func test_reopen_loop_gains_leverage() -> void:
	var r := SprintSim.run(_setup([["mayhem", 1]], ["", "", ""], [_rule("ships", "is_mayhem", "reopen")]))
	var levs := _ships(r).map(func(e: Dictionary) -> int: return e.lev)
	_equal(levs.slice(0, 4), [2, 3, 4, 5])
	_equal(r.shipped, 13, "one lap every three hours")


func test_if_blocks_the_rule() -> void:
	var r := SprintSim.run(_setup([["heists", 1]], ["", "", ""], [_rule("ships", "is_mayhem", "reopen")]))
	_equal(r.shipped, 1)


func test_pull_takes_from_the_top() -> void:
	var setup := _setup([["heists", 1]], ["", "", ""], [_rule("idle", "", "pull")])
	setup.draw_pile = _cards([["mayhem", 8], ["research", 2]])
	var r := SprintSim.run(setup)
	_equal(r.pulled, 2)
	_equal(_ships(r)[1].dept, "research")


func test_split_keeps_the_total_output() -> void:
	var r := SprintSim.run(_setup([["heists", 8]], ["", "", ""], [_rule("start", "is_big", "split")]))
	_equal(r.shipped, 2)
	_equal(r.score, 80)


func test_split_while_leaving_the_last_column_ships_both_halves() -> void:
	var r := SprintSim.run(_setup([["heists", 5]], ["", "", ""], [_rule("finishes", "is_big", "split")]))
	_equal(r.shipped, 2)
	_equal(r.score, 50)


func test_clone_doubles_a_ticket() -> void:
	_equal(SprintSim.run(_setup([["heists", 5]], ["", "", ""], [_rule("start", "", "clone")])).score, 100)


func test_pay_is_capped() -> void:
	var r := SprintSim.run(_setup([["schemes", 1], ["schemes", 1]], ["", "", ""], [_rule("finishes", "", "pay")]))
	_equal(r.money, Content.MONEY_CAP_PER_SPRINT)


## Any pair of rules, on any staff, must finish within the limits and add up.
func test_every_rule_pair_stays_within_limits() -> void:
	var all: Array[Dictionary] = []
	var kinds := {"when": [], "if": [""], "then": []}
	for id: String in Content.PARTS:
		kinds[Content.PARTS[id].kind].append(id)
	for w: String in kinds["when"]:
		for c: String in kinds["if"]:
			for t: String in kinds["then"]:
				all.append(_rule(w, c, t))
	var types := Content.MINIONS.keys()
	var bad := 0
	var n := 0
	for a in all.size():
		for b in all.size():
			if (a * 7 + b) % 5 != 0:
				continue
			n += 1
			var setup := _setup([["mayhem", 1], ["mayhem", 5], ["heists", 2], ["schemes", 3], ["mayhem", 8]],
				[types[n % 12], types[(n / 12) % 12], types[(n / 5) % 12]], [all[a], all[b]])
			setup.draw_pile = _cards([["mayhem", 8], ["heists", 1], ["research", 2], ["schemes", 1]])
			var r := SprintSim.run(setup)
			var total := 0
			var spawned := 0
			var gone := 0
			for e in r.events:
				if e.type == "ship":
					total += e.score
				elif e.type == "penalty":
					total -= e.cost
				elif e.type == "spawn":
					spawned += 1
				elif e.type == "gone":
					gone += 1
			if total != r.score or r.stuck > Content.BOARD_LIMIT or r.rule_fires > 41 * 10 \
					or r.pulled > 4 or spawned - gone < 5 or r.score < 0:
				bad += 1
				printerr(all[a], all[b], r.score)
	_equal(bad, 0, "bad pairs of %d" % n)


# --- Reviewers ---

func test_chen_shortens_the_week() -> void:
	var setup := _setup([["heists", 8], ["heists", 8], ["heists", 8]])
	var normal := SprintSim.run(setup)
	setup.reviewer = "chen"
	_check(SprintSim.run(setup).score < normal.score, "no effect")


func test_thornton_rejects_the_third() -> void:
	var setup := _setup([["heists", 1], ["heists", 1], ["heists", 1], ["heists", 1], ["mayhem", 1]])
	setup.reviewer = "thornton"
	_equal(SprintSim.run(setup).score, 2 * 10 * 3 + 10 * 4)


# --- Content must do something ---

## Best placement of the piece, over many sprints, compared with not having it.
## Runs with the starting rule: speed is meant to do little until something feeds the line.
func test_every_minion_changes_a_sprint() -> void:
	var starter: Array[Dictionary] = [_rule("ships", "", "pull")]
	for type: String in Content.MINIONS:
		var changed := 0
		for i in 60:
			var staff := ["", "", ""]
			var base := ["", "", ""]
			# Yes-Man needs somebody to copy.
			if type == "yes_man":
				staff[0] = "vault_cracker"
				base[0] = "vault_cracker"
				staff[1] = type
			else:
				var best := {"closer": 2, "overachiever": 0, "corner_cutter": 0, "motivator": 1}
				staff[best.get(type, i % 3)] = type
			# The Con Artist feeds the line itself, so the starting rule would hide it.
			var rules := starter.duplicate()
			if type == "con_artist":
				rules.clear()
			var a := _sample_sprint(i, staff, rules)
			var b := _sample_sprint(i, base, rules)
			if a.score != b.score or a.money != b.money:
				changed += 1
		_check(changed >= 15, "%s changed only %d of 60 sprints" % [type, changed])


func test_every_part_changes_a_sprint() -> void:
	for id: String in Content.PARTS:
		var changed := 0
		var kind: String = Content.PARTS[id].kind
		for i in 60:
			var rule := _rule("ships", "", "reopen")
			var without: Array[Dictionary] = []
			if kind == "if":
				without = [rule.duplicate()]
			rule[kind] = id
			var a := _sample_sprint(i, ["overachiever", "", ""], [rule])
			var b := _sample_sprint(i, ["overachiever", "", ""], without)
			if a.score != b.score or a.money != b.money:
				changed += 1
		_check(changed >= 15, "%s changed only %d of 60 sprints" % [id, changed])


func test_every_reviewer_changes_a_sprint() -> void:
	for who: String in Content.REVIEWERS:
		var changed := 0
		for i in 60:
			if _sample_sprint(i, ["", "", ""], [], who).score != _sample_sprint(i, ["", "", ""], []).score:
				changed += 1
		_check(changed >= 15, "%s changed only %d of 60 sprints" % [who, changed])


func _sample_sprint(i: int, staff: Array, rules: Array[Dictionary], who := "") -> SprintResult:
	var run := RunState.new("sample%d" % i)
	var setup := _setup([], staff, rules)
	setup.cards = run.hand.slice(0, 5)
	setup.draw_pile = run.draw_pile
	setup.reviewer = who
	return SprintSim.run(setup)


# --- A whole run ---

func _play(seed_text: String) -> RunState:
	var run := RunState.new(seed_text)
	run.apply({"do": "hire", "offer": 0})
	for step in 60:
		match run.phase:
			RunState.Phase.PLAN:
				var ids := run.hand.slice(0, 5).map(func(c: Card) -> int: return c.id)
				if step % 3 == 0:
					run.apply({"do": "descope", "cards": ids.slice(0, 2)})
					ids = run.hand.slice(0, 5).map(func(c: Card) -> int: return c.id)
				run.apply({"do": "start", "cards": ids})
			RunState.Phase.SHOP:
				for i in run.offers.size():
					run.apply({"do": "buy", "offer": i})
				run.apply({"do": "leave_shop"})
	return run


func test_log_replays_to_the_same_run() -> void:
	for i in 30:
		var run := _play("replay%d" % i)
		var again := RunState.from_log(run.to_log())
		_check(again != null, "log refused")
		if again:
			_equal([again.phase, again.quarter, again.villainy, again.budget],
				[run.phase, run.quarter, run.villainy, run.budget])


func test_bad_logs_are_refused() -> void:
	_check(RunState.from_log("nonsense") == null, "nonsense accepted")
	_check(RunState.from_log('{"version":1,"seed":"A","actions":[{"do":"buy","offer":0}]}') == null,
		"illegal action accepted")


func test_seeds_differ() -> void:
	var a := RunState.new("AAAAAA").hand.map(func(c: Card) -> int: return c.id)
	_equal(RunState.new("AAAAAA").hand.map(func(c: Card) -> int: return c.id), a)
	_check(RunState.new("AAAAAB").hand.map(func(c: Card) -> int: return c.id) != a, "same hand")


func test_refused_actions_change_nothing() -> void:
	var run := RunState.new("REFUSE")
	_check(run.apply({"do": "start", "cards": [run.hand[0].id]}) != "", "started before hiring")
	run.apply({"do": "hire", "offer": 0})
	var id := run.hand[0].id
	_check(run.apply({"do": "start", "cards": []}) != "", "empty sprint")
	_check(run.apply({"do": "start", "cards": [id, id]}) != "", "same ticket twice")
	_check(run.apply({"do": "rule", "slot": 0, "kind": "then", "id": "clone"}) != "", "unowned part")
	_equal(run.actions.size(), 1, "logged actions")


func test_moving_minions() -> void:
	var run := RunState.new("MOVING")
	run.apply({"do": "hire", "offer": 0})
	run.apply({"do": "seat", "minion": 1, "col": 2, "seat": 0})
	_check(run.seats[0][0] == null and run.seats[2][0].id == 1, "not moved")
	run.apply({"do": "bench", "minion": 1})
	_check(run.seats[2][0] == null and run.bench.size() == 1, "not benched")
	run.apply({"do": "fire", "minion": 1})
	_equal(run.all_minions().size(), 0)


func test_a_part_is_only_in_one_rule() -> void:
	var run := RunState.new("PARTS")
	run.apply({"do": "hire", "offer": 0})
	run.apply({"do": "rule", "slot": 1, "kind": "then", "id": "pull"})
	_equal(run.rules[0]["then"], "")
	_equal(run.complete_rules().size(), 0)
