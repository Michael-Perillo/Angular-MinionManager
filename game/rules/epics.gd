class_name Epics
## Finds the pattern in a set of committed tickets.


static func best(cards: Array[Card]) -> String:
	var by_dept := {}
	var by_size := {}
	for c in cards:
		by_dept[c.dept] = by_dept.get(c.dept, 0) + 1
		by_size[c.size] = by_size.get(c.size, 0) + 1
	var top_dept := 0
	for n: int in by_dept.values():
		top_dept = maxi(top_dept, n)
	var top_size := 0
	for n: int in by_size.values():
		top_size = maxi(top_size, n)

	if top_dept >= 5:
		return "full"
	if _longest_run(by_size) >= 4:
		return "roadmap"
	if top_size >= 3:
		return "copypaste"
	if top_dept >= 3:
		return "workstream"
	if by_dept.size() == 4:
		return "cross"
	return "busywork"


static func leverage(cards: Array[Card]) -> int:
	return Content.EPICS[best(cards)].leverage


static func _longest_run(by_size: Dictionary) -> int:
	var longest := 0
	var current := 0
	for size in Content.SIZES:
		current = current + 1 if by_size.has(size) else 0
		longest = maxi(longest, current)
	return longest
