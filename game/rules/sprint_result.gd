class_name SprintResult
extends RefCounted
## What one sprint did. The simulation changes nothing else; RunState applies this.

var score := 0
var money := 0
var shipped := 0
var stuck := 0
## Taken off the score for Mayhem that never shipped.
var penalty := 0
var schemes_shipped := 0
var destroyed := 0
var rule_fires := 0
var epic := ""
## How many cards were taken off the top of the draw pile.
var pulled := 0
## card id -> Output to add for the rest of the run.
var card_bonus := {}
## minion id -> {"growth": int, "handled": int}
var minion_state := {}
## In order; the interface plays these back. Empty unless recording was asked for.
var events: Array[Dictionary] = []
