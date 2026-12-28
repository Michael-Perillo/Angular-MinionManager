class_name Card
extends RefCounted
## A ticket in the backlog. It lasts the whole run.

var id: int
var dept: String
var size: int
var title: String
## Output gained permanently, on top of 10 per point.
var bonus := 0


func _init(p_id: int, p_dept: String, p_size: int, p_title: String) -> void:
	id = p_id
	dept = p_dept
	size = p_size
	title = p_title


func output() -> int:
	return size * Content.OUTPUT_PER_POINT + bonus


static func starting_backlog() -> Array[Card]:
	var cards: Array[Card] = []
	for dept in Content.DEPTS:
		for i in Content.SIZES.size() * 2:
			@warning_ignore("integer_division")
			var size := Content.SIZES[i / 2]
			cards.append(Card.new(cards.size(), dept, size, Content.TICKET_NAMES[dept][i]))
	return cards
