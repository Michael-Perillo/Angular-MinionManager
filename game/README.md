# Schemes as a Service: greybox

A plain-box prototype of Year 1, built to answer one question: is planning a sprint and
watching it run fun? The design lives in the
[design document](https://claude.ai/artifact/4kFanHXEkWLG2LnhaoPEU3).
The Angular game in the rest of this repository is separate and untouched.

Needs [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) (standard
version, not .NET). Open `project.godot` and press F5, or from the repository root:

```bash
godot --headless --path game --import                                # once after cloning
godot --headless --path game --script res://tests/run_tests.gd       # rules, under 5 seconds
godot --headless --path game --fixed-fps 60 --script res://tests/ui_smoke.gd   # plays through the real screens
godot --headless --path game --script res://tools/bots.gd -- planner 20        # pass rates
godot --headless --path game --export-release Web                    # to game/build/web; needs export templates
python3 game/tools/package_page.py                                   # same build, packaged for claude.ai
```

| Folder | What it holds |
| --- | --- |
| `rules/` | The whole game without a screen. `content.gd` has every number and word. |
| `ui/` | Screens. They send actions to `RunState.apply()` and play back events. |
| `tests/` | Rule tests, plus a check that every minion, rule part and reviewer changes a sprint. |
| `tools/` | Bots and the page packager. |

A run is a seed and a list of actions. **Copy run log** on the last screen gives you both, and
`RunState.from_log()` rebuilds that run exactly.

## Bot pass rates

Share of runs that reach each quarter and then clear it, with the targets in `content.gd`:

| Bot | Runs | Q1 | Q2 | Q3 | Review |
| --- | --- | --- | --- | --- | --- |
| `random` commits and buys at random | 300 | 93% | 53% | 17% | 0% of 26 |
| `simple` picks the best epic, buys at random | 300 | 100% | 90% | 40% | 16% |
| `frugal` simulates every commit, never buys | 40 | 100% | 100% | 30% | 1 of 12 |
| `planner` simulates every commit and purchase | 60 | 100% | 98% | 100% | 81% |

`planner` beat Chen in 26 of 31 reviews and Thornton in 22 of 28. It checks every possible
commit, so expect people to land well below it.
