extends RefCounted
## Size used when Circuit Builder places a box.
## A GraphNode often reports 0x0 until Godot has laid it out. Placing with that size
## stacks every new item on one point. The authored cortical box is CBNodeCorticalArea.tscn
## offset_right / offset_bottom.

const UNMEASURED := Vector2(250, 78)


## Reported control size, then its minimum, then [constant UNMEASURED].
static func measure(reported: Vector2, minimum: Vector2) -> Vector2:
	var size := reported
	if size.x < 1.0:
		size.x = minimum.x
	if size.y < 1.0:
		size.y = minimum.y
	if size.x < 1.0:
		size.x = UNMEASURED.x
	if size.y < 1.0:
		size.y = UNMEASURED.y
	return size
