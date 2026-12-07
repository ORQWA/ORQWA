class_name RenderingMethod
extends RefCounted
## Which of Godot's rendering methods ORQWA runs on (R332, ADR 0048): Mobile on integrated
## GPUs on Windows and Linux, where Forward+ spends much of the frame on passes that show
## nothing there (an Intel UHD 620 drew the graphics benchmark 1.4 to 1.9 times faster on
## Mobile), Forward+ elsewhere. The engine fixes the method as it starts, so another method
## means starting ORQWA again with `--rendering-method`.

const FORWARD_PLUS: String = "forward_plus"
const MOBILE: String = "mobile"
## What a started copy was started for, in its environment: a method the engine would not
## take never starts ORQWA over and over.
const STARTED_FOR: String = "ORQWA_RENDERING_METHOD"
## Systems whose rendering method is the project's own business: Android and iOS run Mobile
## already, the web the compatibility renderer, and none of them starts a process.
const FIXED_SYSTEMS: Array[String] = ["Android", "iOS", "Web"]


## The method the rider's choice asks for (`auto`, `forward_plus` or `mobile`) on a GPU of
## this kind and this system. Auto is Mobile on phones and tablets and on integrated GPUs on
## Windows and Linux; Apple's GPUs are integrated too, but not what Mobile is for.
static func wanted(option: String, adapter: RenderingDevice.DeviceType, system: String) -> String:
	if option == MOBILE or option == FORWARD_PLUS:
		return option
	if system in ["Android", "iOS"]:
		return MOBILE
	var integrated: bool = adapter == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU
	return MOBILE if integrated and system in ["Windows", "Linux"] else FORWARD_PLUS


## Starts ORQWA again on the method `option` asks for when it is not the one running, and
## returns the started copy's process id: the caller hides itself and waits for it, so a
## launcher or a measuring script sees one ORQWA from start to end. 0, nothing started: when
## the methods agree, in the editor, under a headless display, on systems whose method is
## fixed, when the engine runs the compatibility renderer, and when this copy was started for
## that method already (the engine would not take it).
static func relaunch_if_needed(option: String) -> int:
	if OS.has_feature("editor") or DisplayServer.get_name() == "headless":
		return 0
	var system: String = OS.get_name()
	if system in FIXED_SYSTEMS:
		return 0
	var current: String = RenderingServer.get_current_rendering_method()
	if current not in [FORWARD_PLUS, MOBILE]:
		return 0
	var method: String = wanted(option, RenderingServer.get_video_adapter_type(), system)
	if method == current or OS.get_environment(STARTED_FOR) == method:
		return 0
	OS.set_environment(STARTED_FOR, method)
	var pid: int = OS.create_process(OS.get_executable_path(), arguments_for(method))
	if pid <= 0:
		push_warning("ORQWA could not start again on the %s rendering method" % method)
		return 0
	print("ORQWA starts again on the %s rendering method" % method)
	return pid


## This copy's command line with `--rendering-method <method>` in place of any it carried,
## and the rider's own arguments after `--` as they were.
static func arguments_for(method: String) -> PackedStringArray:
	var arguments: PackedStringArray = PackedStringArray()
	var skip: bool = false
	for argument: String in OS.get_cmdline_args():
		if skip:
			skip = false
		elif argument == "--rendering-method":
			skip = true
		elif not argument.begins_with("--rendering-method="):
			arguments.append(argument)
	arguments.append("--rendering-method")
	arguments.append(method)
	var user: PackedStringArray = OS.get_cmdline_user_args()
	if not user.is_empty():
		arguments.append("--")
		arguments.append_array(user)
	return arguments
