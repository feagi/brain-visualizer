extends RefCounted
class_name AreaFilter
## Which areas the explorer lists, besides by name.

const MappingLines = preload("res://addons/UI_BrainMonitor/UI_BrainMonitor_MappingCurveRenderer.gd")

enum SHOW { ALL, FIRING, INHIBITED, NO_INPUT, NO_OUTPUT, LEARNING }

const NAMES: Array[String] = ["All", "Firing", "Inhibited", "No Input", "No Output", "Learning"]
const TOOLTIPS: Array[String] = [
	"Everything",
	"Areas that fired in the last 2 seconds",
	"Silent areas that a firing area inhibits",
	"Areas that no other area connects to",
	"Areas that connect to no other area",
	"Areas with a plastic connection coming in",
]
const SAMPLE_SEC: float = 0.25
const HOLD_MSEC: int = 2000 ## An area counts as firing this long after its last burst, so that rows do not blink

var _firing_until: Dictionary = {} # area -> msec
var _listed: int = 0


## Notes what fires. A burst is over after some 30 ms, so this looks every frame while a list needs it.
func watch(show: int) -> void:
	var store := UI_BrainMonitor_FiringField.get_store() if show in [SHOW.FIRING, SHOW.INHIBITED] else null
	if store == null:
		return
	var until := Time.get_ticks_msec() + HOLD_MSEC
	var areas := FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas
	for id: StringName in areas:
		if store.firing_now(id) > 0:
			_firing_until[areas[id]] = until


## Sums up what [method watch] saw. True when the list of [param show] may have changed.
func sample(show: int) -> bool:
	if show != SHOW.FIRING and show != SHOW.INHIBITED:
		_firing_until.clear()
		return false
	var firing: Array = []
	for area: AbstractCorticalArea in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
		if fires(area):
			firing.append(area.get_instance_id())
	var before := _listed
	_listed = hash(firing)
	return _listed != before


func fires(area: AbstractCorticalArea) -> bool:
	return _firing_until.get(area, 0) > Time.get_ticks_msec()


func passes(area: AbstractCorticalArea, show: int) -> bool:
	var kind := area.cortical_type
	var kinds := AbstractCorticalArea.CORTICAL_AREA_TYPE
	match show:
		SHOW.FIRING:
			return fires(area)
		SHOW.INHIBITED:
			return not fires(area) and area.afferent_mappings.keys().any(func(source: AbstractCorticalArea) -> bool:
				return fires(source) and area.afferent_mappings[source].is_any_PSP_multiplier_negative())
		SHOW.NO_INPUT: # inputs are fed by the robot, core areas by FEAGI
			return not kind in [kinds.IPU, kinds.CORE, kinds.MODULATOR] and area.afferent_mappings.is_empty()
		SHOW.NO_OUTPUT:
			return not kind in [kinds.OPU, kinds.CORE, kinds.MODULATOR] and area.efferent_mappings.is_empty()
		SHOW.LEARNING:
			return (area.afferent_mappings.values() + area.recursive_mappings.values()).any(MappingLines.is_set_plastic)
	return true
