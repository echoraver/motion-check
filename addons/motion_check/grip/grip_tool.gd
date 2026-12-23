extends SceneTree
## Saves a grip (MCGripPose .tres) from a scene where a hand holds an object: pose the fingers by hand in the editor,
## or let auto-curl close them onto the object, or both (pose roughly, then curl=true to settle every finger on the
## surface). Runs hidden, no window:
##
##   godot --headless --path . --script res://addons/motion_check/grip/grip_tool.gd -- \
##         scene=res://hands/flashlight_pose.tscn hand=hand_r object=Flashlight out=res://grips/flashlight.tres [curl=true]
##
## scene     a scene with the posed character and the object placed in its hand (bone poses saved in the scene count)
## hand      the hand bone's name
## object    path (from the scene root) to the held object; its meshes are the surface fingers close onto
## skeleton  path to the Skeleton3D (default: the first one found)
## curl      true = close every finger until it touches; open = open them flat first, then close (ignores the pose)
## fingers   comma list of finger bones to store (default: every bone under the hand)
## finger_radius / gap   finger thickness and the gap left to the surface (metres; default 0.009 / 0.002)

const Curl := preload("mc_curl.gd")
const GripPose := preload("mc_grip_pose.gd")

var args := {"scene": "", "hand": "", "object": "", "skeleton": "", "out": "", "curl": "false", "fingers": "",
	"finger_radius": "0.009", "gap": "0.002"}
var scn: Node
var frames := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.contains("="):
			args[a.get_slice("=", 0)] = a.substr(a.find("=") + 1)
	if args.scene == "" or args.hand == "" or args.object == "" or args.out == "":
		push_error("grip_tool: needs scene=, hand=, object= and out=")
		quit(2)
		return
	scn = (load(args.scene) as PackedScene).instantiate()
	root.add_child(scn)


func _process(_d: float) -> bool:
	frames += 1
	if frames < 3 or scn == null:
		return scn == null
	var sk: Skeleton3D = scn.get_node(args.skeleton) if args.skeleton != "" else \
		scn.find_children("*", "Skeleton3D", true, false)[0]
	var obj := scn.get_node(args.object) as Node3D
	var h := sk.find_bone(args.hand)
	if h < 0 or obj == null:
		push_error("grip_tool: hand bone or object not found")
		quit(2)
		return true
	for ap in scn.find_children("*", "AnimationMixer", true, false):   # the pose in the scene, not a clip
		(ap as AnimationMixer).active = false
	var touching := PackedStringArray()
	if args.curl == "open":
		for chain in GripPose.finger_chains(sk, h):
			for b in chain:
				sk.set_bone_pose_rotation(b, sk.get_bone_rest(b).basis.get_rotation_quaternion())
	if args.curl != "false":
		var r := Curl.curl(sk, args.hand, obj, float(args.finger_radius), float(args.gap))
		touching = r.touching
		print("grip_tool: curled ", r.angles)
		if r.untouched.size() > 0:
			print("grip_tool: these fingers closed all the way without touching: ", r.untouched)
	var fingers := PackedStringArray()
	if args.fingers != "":
		fingers = PackedStringArray(args.fingers.split(","))
	var g = GripPose.capture(sk, args.hand, obj, fingers)
	g.touch_tips = touching
	g.notes = "Saved by grip_tool from %s (curl=%s)." % [args.scene, args.curl]
	var err := ResourceSaver.save(g, args.out)
	print("grip_tool: saved ", args.out, " (", g.bones.size(), " finger bones)" if err == OK else " FAILED")
	quit(0 if err == OK else 1)
	return true
