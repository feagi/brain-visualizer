extends Node
class_name DeviceMessages
## Says when a robot, camera or other device connects or is gone, and when one of them changed the burst rate.

const PATIENCE_SECONDS: float = 6.0 ## Many devices connect again by themselves
const JUST_OPENED_MSEC: int = 20000
const SETTLE_SECONDS: float = 4.0 ## An answer that was on its way can still hold the rate from before a change made here
const LOADING_MSEC: int = 10000 ## A brain brings its own burst rate

var opened_at: int = -JUST_OPENED_MSEC ## When a brain was opened. FEAGI drops all devices then
var _known: Array = [] ## Names that the user knows to be connected
var _present: Array = []
var _any_read: bool = false
var _rate_before: float = 0.0 ## The delay between bursts before others changed it, 0 when nobody did


func on_devices_read(names: Array) -> void:
	_present = names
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
	BV.NOTIF.add_notification("Burst rate went from %s to %s Hz. A robot or another program set it." % [
		_hz(before), _hz(now)], NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)


static func _hz(delay: float) -> String:
	return String.num(snappedf(1.0 / delay, 0.01), 2).trim_suffix(".0")
