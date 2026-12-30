extends Node
class_name UI_BrainMonitor_QuickConnectGuide
## What a 3D scene knows about the connection being made: which area it starts from, and which area it ends on.
## [QuickConnectLine] draws it, over all views at once.

## True in the scene the line starts in.
var active: bool = false
## False once the areas are chosen: then only the lines to those are left.
var follows_pointer: bool = true
## The areas chosen so far. Each keeps its line.
var held: Array[AbstractCorticalArea] = []
## The area under the pointer in this scene. Null beside all areas.
var pointed_at: UI_BrainMonitor_CorticalArea = null

var _source: UI_BrainMonitor_CorticalArea = null
var _scene: UI_BrainMonitor_3DScene = null


func _init(scene: UI_BrainMonitor_3DScene) -> void:
	name = "QuickConnectGuide"
	_scene = scene


## The line starts at [param source_area] and follows the pointer.
func start_quick_connect_guide(source_area: AbstractCorticalArea) -> void:
	stop_quick_connect_guide()
	_source = _drawn(source_area)
	active = _source != null
	follows_pointer = true
	if active:
		BV.UI.connect_line.follow(_scene)


## A line stays on each of [param areas]. With [param and_follow] there is one more, to the pointer.
func hold(areas: Array[AbstractCorticalArea], and_follow: bool) -> void:
	held = areas.duplicate()
	follows_pointer = and_follow or held.is_empty()


## The line stays on [param area] instead of following the pointer. False when this scene does not show it.
func stick_quick_connect_end_to_area(area: AbstractCorticalArea) -> bool:
	if not active or _drawn(area) == null:
		return false
	hold([area] as Array[AbstractCorticalArea], false)
	return true


func release_quick_connect_end_stick() -> void:
	held.clear()
	follows_pointer = true


func stop_quick_connect_guide() -> void:
	active = false
	_source = null
	held.clear()


func source() -> UI_BrainMonitor_CorticalArea:
	return _source if is_instance_valid(_source) else null


func _drawn(area: AbstractCorticalArea) -> UI_BrainMonitor_CorticalArea:
	return _scene.get_cortical_area_visualization(area.cortical_ID) if area != null else null
