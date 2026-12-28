class_name Minion
extends RefCounted
## A hired minion. A null seat is covered by an agency temp: normal speed, no effect.

var id: int
var type: String
## Intern only: Output it currently adds.
var growth := 0
## Demolitions Expert only: Mayhem tickets handled so far.
var handled := 0


func _init(p_id: int, p_type: String) -> void:
	id = p_id
	type = p_type


func info() -> Dictionary:
	return Content.MINIONS[type]
