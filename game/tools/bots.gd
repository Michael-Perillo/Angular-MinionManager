extends SceneTree
## godot --headless --path game --script res://tools/bots.gd -- [level] [runs] [first seed]
## Prints how often each kind of player gets through each quarter.


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var levels: Array = [args[0]] if args.size() > 0 else ["random", "simple", "frugal", "planner"]
	var runs := int(args[1]) if args.size() > 1 else 40
	var first := int(args[2]) if args.size() > 2 else 0
	for level: String in levels:
		_report(level, runs, first)
	quit()


func _report(level: String, runs: int, first: int) -> void:
	var started := Time.get_ticks_msec()
	var by_quarter: Array = [[], [], [], []]
	var won := {"chen": [0, 0], "thornton": [0, 0]}
	var staff := {}
	for i in runs:
		var bot := Bot.play(level, "bot%d" % (first + i))
		var did_win := bot.run.phase == RunState.Phase.WON
		for q in bot.quarters:
			by_quarter[q.quarter].append(q)
			if q.quarter == 3:
				won[bot.run.reviewer][1] += 1
				won[bot.run.reviewer][0] += int(q.passed)
		for m in bot.run.all_minions():
			var tally: Array = staff.get_or_add(m.type, [0, 0])
			tally[1] += 1
			tally[0] += int(did_win)
	print("\n== %s, %d runs, %.0fs" % [level, runs, (Time.get_ticks_msec() - started) / 1000.0])
	for q in 4:
		var list: Array = by_quarter[q]
		if list.is_empty():
			continue
		var scores: Array = list.map(func(r: Dictionary) -> int: return r.score)
		scores.sort()
		var passed := list.filter(func(r: Dictionary) -> bool: return r.passed).size()
		@warning_ignore("integer_division")
		print("Q%d  target %5d  reached %3d  passed %3d%%  median score %6d  best %7d" % [q + 1,
			Content.TARGETS[q], list.size(), 100 * passed / list.size(),
			scores[scores.size() / 2], scores[-1]])
	print("review wins: ", won)
	print("staff [wins, runs]: ", staff)
