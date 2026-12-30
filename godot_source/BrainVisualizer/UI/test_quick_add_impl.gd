extends RefCounted
## Quick add refuses only what passes a neuron capacity that FEAGI knows.

var _failures: int = 0


## Stands where BV.NOTIF looks, and keeps what it is told.
class Notes extends NotificationSystem:
	var told: Array = []
	func _ready() -> void:
		pass
	func add_notification(message: StringName, notification_type: NotificationSystemNotification.NOTIFICATION_TYPE = NotificationSystemNotification.NOTIFICATION_TYPE.INFO):
		told.append([String(message), notification_type])


func run() -> int:
	var screen := Node.new()
	screen.name = "BrainVisualizer"
	var parent: Node = screen
	for node_name: String in ["UIManager", "MessageLayer"]:
		var node := Node.new()
		node.name = node_name
		parent.add_child(node)
		parent = node
	var notes := Notes.new()
	notes.name = "NotificationSystem"
	parent.add_child(notes)
	(Engine.get_main_loop() as SceneTree).root.add_child(screen)
	var previous_cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var cache := FEAGILocalCache.new()
	FeagiCore.feagi_local_cache = cache
	cache.neuron_count_current = 3

	_expect(notes, 0, 1, true, "an unknown capacity (0) refuses nothing")
	_expect(notes, -1, 1, true, "nor does one that has not arrived yet (-1)")
	_expect(notes, 10, 7, true, "a capacity can be filled exactly")
	_expect(notes, 10, 8, false, "one neuron over a capacity is refused")

	FeagiCore.feagi_local_cache = previous_cache
	screen.free()
	return _failures


func _expect(notes: Notes, capacity: int, added: int, allowed: bool, what: String) -> void:
	FeagiCore.feagi_local_cache.neuron_count_max = capacity
	notes.told.clear()
	var said: Array = [] if allowed else [["FEAGI has no room for that many neurons.", NotificationSystemNotification.NOTIFICATION_TYPE.ERROR]]
	var ok: bool = QuickAdd._has_room(added) == allowed and notes.told == said
	print("ok " if ok else "FAIL ", what)
	if not ok:
		_failures += 1
