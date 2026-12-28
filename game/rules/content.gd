class_name Content
## Every number and word a designer would want to change lives here.

const DEPTS: Array[String] = ["schemes", "heists", "research", "mayhem"]
const DEPT_NAMES := {
	"schemes": "Schemes", "heists": "Heists", "research": "Research", "mayhem": "Mayhem",
}
const DEPT_TRAITS := {
	"schemes": "If any Scheme ships, you draw up to 9 next sprint instead of 8.",
	"heists": "The first Heist shipped each sprint pays $1.",
	"research": "Gains +5 Output for the run the first time it ships each sprint.",
	"mayhem": "Starts with +1 Leverage. If it never ships, its Output is taken off the sprint.",
}
const SCHEME_HAND_SIZE := 9
const HEIST_PAY := 1
const RESEARCH_GROWTH := 5
const MAYHEM_LEVERAGE := 1
const SIZES: Array[int] = [1, 2, 3, 5, 8]
const COLUMNS: Array[String] = ["Plotting", "Execution", "Cover-up"]

const HOURS := 40
const HAND_SIZE := 8
const COMMIT_MAX := 5
const SPRINTS_PER_QUARTER := 3
const DESCOPES_PER_QUARTER := 3
const OUTPUT_PER_POINT := 10
const BOARD_LIMIT := 30
const RULE_FIRES_PER_HOUR := 5
const RULE_SLOTS := 2
const BENCH_SIZE := 3
const DESKS_PER_COLUMN_MAX := 2

const TARGETS: Array[int] = [1000, 1800, 3300, 4800]

const START_BUDGET := 4
const QUARTER_PAY: Array[int] = [4, 5, 6, 0]
const INTEREST_STEP := 5
const INTEREST_MAX := 5
const DESK_PRICE := 6
## Each restock in the same visit costs $1 more than the last.
const REROLL_PRICE := 2
const MONEY_CAP_PER_SPRINT := 3
const STAFF_OFFERS := 3
const PART_OFFERS := 3

## Epics, weakest first. A later match with higher Leverage wins.
const EPICS := {
	"busywork": {"name": "Busywork", "leverage": 1, "text": "No pattern"},
	"cross": {"name": "Cross-functional", "leverage": 2, "text": "All four departments"},
	"workstream": {"name": "Workstream", "leverage": 2, "text": "3+ from one department"},
	"copypaste": {"name": "Copy-paste", "leverage": 3, "text": "3+ of one size"},
	"roadmap": {"name": "Roadmap", "leverage": 3, "text": "4 sizes in a row, such as 1-2-3-5"},
	"full": {"name": "Full workstream", "leverage": 5, "text": "5 from one department"},
}

const INTERN_GROWTH := 2
const SCIENTIST_GROWTH := 10
const DEMOLITION_EVERY := 5

const MINIONS := {
	"intern": {"name": "Intern", "price": 3,
		"text": "Works at half speed. Adds +2 Output to the first ticket it finishes, +4 to the second, and so on for the whole run."},
	"corner_cutter": {"name": "Corner Cutter", "price": 4,
		"text": "Tickets of 3 points or less take one hour here and in every later column."},
	"vault_cracker": {"name": "Vault Cracker", "price": 5,
		"text": "Doubles the Output of Heists."},
	"demolitions": {"name": "Demolitions Expert", "price": 5,
		"text": "+2 Leverage on Mayhem. Blows up every fifth Mayhem ticket it handles."},
	"scientist": {"name": "Mad Scientist", "price": 4,
		"text": "Research it finishes gains +10 Output for the rest of the run."},
	"con_artist": {"name": "Con Artist", "price": 4,
		"text": "Finishing a Scheme pulls the top ticket of the backlog into Plotting."},
	"overachiever": {"name": "Overachiever", "price": 5,
		"text": "Works at double speed, and every later column hurries its tickets along at double speed too."},
	"closer": {"name": "Closer", "price": 6,
		"text": "+2 Leverage on every ticket, but only in the last column."},
	"motivator": {"name": "Motivational Speaker", "price": 5,
		"text": "Doubles the speed of the columns beside it."},
	"bagman": {"name": "Bagman", "price": 3,
		"text": "Each Heist it finishes pays $1, up to $3 a sprint."},
	"visionary": {"name": "Visionary", "price": 5,
		"text": "+2 Leverage on tickets of 5 points or more."},
	"yes_man": {"name": "Yes-Man", "price": 5,
		"text": "Does whatever the minion in the column to the left does."},
}

## Pointless alone, so never offered as the first hire.
const NEVER_FIRST: Array[String] = ["yes_man"]

const PARTS := {
	"ships": {"kind": "when", "price": 3, "name": "a ticket ships"},
	"idle": {"kind": "when", "price": 4, "name": "a column runs out of work"},
	"finishes": {"kind": "when", "price": 4, "name": "a ticket finishes any column"},
	"start": {"kind": "when", "price": 3, "name": "the sprint starts"},
	"is_mayhem": {"kind": "if", "price": 3, "name": "it is Mayhem"},
	"is_big": {"kind": "if", "price": 3, "name": "it is 5 points or more"},
	"is_hot": {"kind": "if", "price": 3, "name": "its Leverage is 5 or more"},
	"pull": {"kind": "then", "price": 4, "name": "pull the top backlog ticket"},
	"reopen": {"kind": "then", "price": 5, "name": "reopen it in Plotting, +1 Leverage"},
	"split": {"kind": "then", "price": 3, "name": "split it into two smaller tickets"},
	"clone": {"kind": "then", "price": 5, "name": "clone it"},
	"pay": {"kind": "then", "price": 3, "name": "pay $1 (at most $3 a sprint)"},
}
const START_PARTS: Array[String] = ["ships", "pull"]

## How each size splits. Size 1 can't.
const SPLITS := {8: [5, 3], 5: [3, 2], 3: [2, 1], 2: [1, 1]}

## target_percent evens the reviewers out: careful bots should win about as often against each.
const REVIEWERS := {
	"chen": {"name": "Director Chen, CFO", "short": "Chen", "text": "The work week is 30 hours.",
		"target_percent": 170},
	"thornton": {"name": "Margaret Thornton, Compliance", "short": "Thornton",
		"text": "Only the first two tickets shipped from each department score.",
		"target_percent": 75},
}
const CHEN_HOURS := 30
const THORNTON_LIMIT := 2

## Two names per size (1, 2, 3, 5, 8), carried over from the Angular build.
const TICKET_NAMES := {
	"schemes": ["Forge Hall Passes", "Rig the Lottery", "Spread Rumors", "Tamper with Signs", "Steal Lunch Money", "Blackmail the Mayor", "Infiltrate the Council", "Frame a Rival", "Overthrow the Guild", "Master Plan Alpha"],
	"heists": ["Pilfer the Tip Jar", "Snatch a Purse", "Rob a Lemonade Stand", "Pocket the Silverware", "Swipe Library Books", "Museum Night Raid", "Jewel Store Heist", "Vault Cracking", "The Crown Jewels Job", "Fort Knox Breach"],
	"research": ["Mix Stink Bombs", "Invent Itching Powder", "Study Lock Picking", "Brew Sleeping Potion", "Decode Secret Messages", "Build a Shrink Ray", "Develop Mind Control Serum", "Craft Smoke Grenades", "Build a Doomsday Device", "Create Clone Army"],
	"mayhem": ["TP the Hero's House", "Release the Pigeons", "Glitter Bomb Delivery", "Rearrange Street Signs", "Clog the Fountains", "Unleash Robot Swarm", "Sabotage the Power Grid", "Flood the Subway", "Volcano Activation", "Summon a Meteor"],
}
