extends SceneTree
## godot --headless --path game --script res://tests/ui_smoke.gd
## Plays whole runs through the real screens, in both layouts, and checks that what
## the board plays back ends on the score the rules gave. Any script error fails it.

const MAIN := preload("res://ui/main.tscn")
const RUNS := 6

var _failed := 0
var _seen := {}


class ErrorCatcher:
	extends Logger
	var errors: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor: bool, _type: int, _traces: Array[ScriptBacktrace]) -> void:
		errors.append("%s:%d %s %s %s" % [file, line, function, code, rationale])


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var catcher := ErrorCatcher.new()
	OS.add_logger(catcher)
	for i in RUNS:
		await _play(i, i % 2 == 1)
	for want: String in ["hire", "plan", "shop", "end", "guide"]:
		_check(_seen.has(want), "never reached the %s screen" % want)
	for e in catcher.errors:
		_check(false, e)
	print("%d UI runs, %d failed checks" % [RUNS, _failed])
	quit(mini(_failed, 100))


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL ", message)


func _play(i: int, tall: bool) -> void:
	root.size = Vector2i(420, 800) if tall else Vector2i(1280, 720)
	var main: Control = MAIN.instantiate()
	root.add_child(main)
	await process_frame
	main._new_run("UI%d" % i)
	var rng := RandomNumberGenerator.new()
	rng.seed = i
	for step in 80:
		await process_frame
		var run: RunState = main.run
		match run.phase:
			RunState.Phase.HIRE:
				_seen["hire"] = true
				main._do_and_refresh({"do": "hire", "offer": i % 3})
			RunState.Phase.PLAN:
				_seen["plan"] = true
				main._show_guide()
				_seen["guide"] = true
				main._close_modal()
				main._choose_part(1, "then")
				main._close_modal()
				main._on_desk(0, 0)
				main._on_desk(rng.randi_range(0, 2), 0)
				# Real players descope and commit sensibly; the bot's choice stands in for that.
				var bot := Bot.new()
				bot.level = "simple"
				bot.run = run
				for card in bot._best_commit(run.hand):
					main._toggle(card.id)
				main._sort_picked()
				var before := run.villainy
				var goal := before
				main._start_sprint()
				main._board.speed = 40.0
				if step % 2 == 0:
					main._board.skip()
				goal += run.last_sprint.score
				while main._modal == null:
					await process_frame
				_check(int(main._score_label.text.split(" ")[1].replace(",", "")) == goal,
					"board ended on '%s', rules say %d" % [main._score_label.text, goal])
				main._after_report()
			RunState.Phase.SHOP:
				_seen["shop"] = true
				for o in run.offers.size():
					main._do_and_refresh({"do": "buy", "offer": o})
				for part in run.parts:
					main._do_and_refresh({"do": "rule", "slot": rng.randi_range(0, 1),
						"kind": Content.PARTS[part].kind, "id": part})
				main._do_and_refresh({"do": "leave_shop"})
			_:
				_seen["end"] = true
				var again := RunState.from_log(main.playtest_log())
				_check(again != null and again.villainy == run.villainy, "playtest log doesn't replay")
				break
	main.queue_free()
	await process_frame
