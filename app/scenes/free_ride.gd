class_name FreeRide
extends RefCounted
## A free ride's handlebar (R308): A/D or the plain arrows change lane, Shift + arrows still
## look round, and the camera must not take the arrows that steer.

## Whether the ride on screen is a free ride, as the core reports it.
var active: bool = false


## Reads whether this ride is free.
func follow(state: Dictionary) -> void:
	active = state.get("free", false)


## Whether `key` steers this ride rather than the camera.
func steers(key: InputEventKey) -> bool:
	return active and key.keycode in [KEY_LEFT, KEY_RIGHT] and not key.shift_pressed


## Turns the handlebar, if the ride is free and on screen: A/D or the plain arrows, and Shift +
## arrows still look round.
func steer(orqwa: OrqwaApp, enabled: bool) -> void:
	if not active or not enabled or orqwa == null:
		return
	var shift: bool = Input.is_key_pressed(KEY_SHIFT)
	var left: bool = Input.is_key_pressed(KEY_A) or (not shift and Input.is_key_pressed(KEY_LEFT))
	var right: bool = Input.is_key_pressed(KEY_D) or (not shift and Input.is_key_pressed(KEY_RIGHT))
	orqwa.steer((1.0 if right else 0.0) - (1.0 if left else 0.0))
