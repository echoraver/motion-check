extends SceneTree
## Makes demo/grips/flashlight.tres: puts the test flashlight in the dummy's open right hand, closes the fingers onto it
## with auto-curl, and saves the grip. The same steps work on any rig: see addons/motion_check/README.md, Grips.
##   godot --headless --path . --script res://demo/make_grip.gd

const Curl := preload("res://addons/motion_check/grip/mc_curl.gd")
const GripPose := preload("res://addons/motion_check/grip/mc_grip_pose.gd")

## Where the flashlight sits in the open hand, in the hand bone's space: across the palm, 2 mm off it.
const IN_HAND := Transform3D(Basis(), Vector3(-0.05, -0.075, 0.0))

var d: Node3D
var light: Node3D
var frames := 0


func _initialize() -> void:
	d = load("res://demo/dummy_rig.gd").new()
	root.add_child(d)
	light = load("res://demo/flashlight.gd").new()
	root.add_child(light)


func _process(_dt: float) -> bool:
	frames += 1
	if frames < 2:
		return false
	var sk: Skeleton3D = d.skel
	var h := sk.find_bone("RightHand")
	light.global_transform = sk.global_transform * sk.get_bone_global_pose(h) * IN_HAND
	var r := Curl.curl(sk, "RightHand", light)
	var g = GripPose.capture(sk, "RightHand", light)
	g.touch_tips = r.touching
	g.notes = "Test flashlight in the dummy's right hand, made by demo/make_grip.gd with auto-curl."
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://demo/grips"))
	print("curled: ", r.angles)
	print("touching: ", r.touching, "  not touching: ", r.untouched)
	print("saved: ", ResourceSaver.save(g, "res://demo/grips/flashlight.tres") == OK)
	return true
