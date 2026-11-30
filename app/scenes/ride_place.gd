class_name RidePlace
extends RefCounted
## Where the ride is shown beside the world (R311): the profile's height and gradient, the
## minimap's rider, and the rider, climb and ghost on the profile. A free ride is off the
## course's line, so its profile has no rider to mark, nor a climb or a ghost.

const METERS_PER_FOOT: float = 0.3048

var _minimap: Minimap
var _profile: ElevationProfile
var _info: Label
var _free_info: Label


func _init(minimap: Minimap, profile: ElevationProfile, info: Label, free_info: Label) -> void:
	_minimap = minimap
	_profile = profile
	_info = info
	_free_info = free_info


## Shows `state`'s place; `show_climb` and `show_ghost` show or hide a course's climb and
## ghost. Returns false when the state has no place yet.
func show(state: Dictionary, imperial: bool, show_climb: Callable, show_ghost: Callable) -> bool:
	if not state.has("x"):
		return false
	var free: bool = state.get("free", false)
	var grade: float = state["grade"]
	var elevation: float = state["elevation_m"]
	# A free ride is off the course's line, so it has no presented route distance.
	var distance_m: float = 0.0 if free else state["position_m"]
	var x_m: float = state["x"]
	var y_m: float = state["y"]
	var heading: float = state["heading"]
	if imperial:
		_info.text = "%d ft  ·  %+.1f %%" % [roundi(elevation / METERS_PER_FOOT), grade]
	else:
		_info.text = "%d m  ·  %+.1f %%" % [roundi(elevation), grade]
	_minimap.set_rider(Vector2(x_m, y_m), heading)
	_profile.set_rider_visible(not free)
	_profile.set_rider_distance(distance_m)
	_free_info.visible = free
	if free:
		_show_free(state)
	show_climb.call(null if free else state.get("climb"))
	show_ghost.call(null if free else state.get("ghost"))
	return true


## Names the steering mode and the surface under the wheels of a free ride.
func _show_free(state: Dictionary) -> void:
	var steering: String = tr("Auto-follow") if state.get("auto", true) else tr("Manual")
	var surface: String = state.get("surface", "asphalt")
	_free_info.text = "%s  ·  %s" % [steering, tr(surface.capitalize())]
