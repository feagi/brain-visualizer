extends Node
class_name DeviceMessages
## Says when a robot, camera or other device connects or is gone, and when one of them changed the burst rate.

const PATIENCE_SECONDS: float = 6.0 ## Many devices connect again by themselves
const AREAS_SECONDS: float = 15.0 ## Until FEAGI has made the areas of a new robot
const JUST_OPENED_MSEC: int = 20000
const SETTLE_SECONDS: float = 4.0 ## An answer that was on its way can still hold the rate from before a change made here
const LOADING_MSEC: int = 10000 ## A brain brings its own burst rate

var opened_at: int = -JUST_OPENED_MSEC ## When a brain was opened. FEAGI drops all devices then
var _known: Array = [] ## Names that the user knows to be connected
var _present: Array = []
var _misfits_told: Array = []
var _any_read: bool = false
var _rate_before: float = 0.0 ## The delay between bursts before others changed it, 0 when nobody did


func on_devices_read(names: Array) -> void:
	var came: Array = names.filter(func(called: String) -> bool: return called not in _present) if _any_read else []
	_present = names
	came.map(_say_if_without_areas)
	_say_what_does_not_fit()
	if not _any_read: # they were there before this window
		_any_read = true
		_known = names.duplicate()
		return
	for called in names:
		if called not in _known:
			_known.append(called)
			BV.NOTIF.add_notification("%s connected." % called)
	for called in _known:
		if called not in names:
			_say_if_gone(called)


## A camera that sends another picture size than its area has: FEAGI drops the pictures and still calls it connected.
func _say_what_does_not_fit() -> void:
	if not FeagiCore.feagi_local_cache.cameras_that_do_not_fit().is_empty():
		await get_tree().create_timer(SETTLE_SECONDS).timeout # its area may still be on its way
	var misfits: Array = FeagiCore.feagi_local_cache.cameras_that_do_not_fit()
	for misfit: Array in misfits:
		if str(misfit) in _misfits_told:
			continue
		var area: AbstractCorticalArea = misfit[1]
		var pixels: Vector2i = misfit[2]
		BV.NOTIF.add_notification("%s sends %d x %d pictures, but %s is %d x %d, so nothing arrives. Set W and H of %s to %d and %d, then start %s again." % [
			misfit[0], pixels.x, pixels.y, area.friendly_name, area.dimensions_3D.x, area.dimensions_3D.y, area.friendly_name, pixels.x, pixels.y, misfit[0]],
			NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
	_misfits_told = misfits.map(func(misfit: Array) -> String: return str(misfit))


## FEAGI makes the areas of a robot by itself, but none of them when one that was added by hand is in the way.
func _say_if_without_areas(called: String) -> void:
	await get_tree().create_timer(AREAS_SECONDS).timeout
	if called not in _present:
		return
	var missing := FeagiCore.feagi_local_cache.areas_missing_for(called)
	if missing.x > 0:
		BV.NOTIF.add_notification("%s misses %d of its %d areas. Stop it, delete the input or output area you added by hand, and start it again." % [
			called, missing.x, missing.y], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)


func _say_if_gone(called: String) -> void:
	var just_opened := Time.get_ticks_msec() - opened_at < JUST_OPENED_MSEC
	await get_tree().create_timer(PATIENCE_SECONDS * (2.0 if just_opened else 1.0)).timeout
	if called in _present or called not in _known:
		return
	_known.erase(called)
	var why: String = " Start it again to use it with this brain." if just_opened else ""
	BV.NOTIF.add_notification("%s disconnected.%s" % [called, why], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)


## FEAGI has another burst rate than the one set here. Many robots set their own when they connect.
func on_rate_changed_elsewhere(before: float, now: float) -> void:
	if before <= 0.0 or Time.get_ticks_msec() - opened_at < LOADING_MSEC or _rate_before > 0.0:
		return
	_rate_before = before
	await get_tree().create_timer(SETTLE_SECONDS).timeout
	_rate_before = 0.0
	if not is_equal_approx(FeagiCore.delay_between_bursts, now) or Time.get_ticks_msec() - opened_at < LOADING_MSEC:
		return
	BV.UI.genome_saver.unsaved = true
	BV.NOTIF.add_notification("Neural step rate went from %s to %s Hz. A robot or another program set it." % [
		_hz(before), _hz(now)], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)


static func _hz(delay: float) -> String:
	return String.num(snappedf(1.0 / delay, 0.01), 2).trim_suffix(".0")
