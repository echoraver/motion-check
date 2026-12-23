extends Node3D
## Test dummy body, made in code: a Godot-humanoid-named skeleton, capsule limbs and a few clips, some of them broken
## on purpose so the tests can prove Motion Check catches them. Faces -Z. Everything here is the repo's own (MIT).
##   walk        clean walk; the body must move at WALK_SPEED for the feet to stay planted
##   idle        breathing
##   aim_in / aim_hold / aim_out   both arms raise forward to a two-hand hold and back
##   aim_in_wrong / aim_hold_wrong / aim_out_wrong   the same, but out to the sides (for the ghost test)
##   wave_pop    a wave with ONE bad frame: the forearm jumps 70 degrees and back
## The right hand has fingers (Godot humanoid names) for the grip tests.

const WALK_SPEED := 1.0    # metres per second that matches the walk's stride
const LEG := 0.84          # hip to ankle
const FPS := 30.0

## name, parent, offset from the parent (metres)
const BONES := [
	["Hips", "", Vector3(0, 0.95, 0)], ["Spine", "Hips", Vector3(0, 0.12, 0)], ["Chest", "Spine", Vector3(0, 0.15, 0)],
	["Neck", "Chest", Vector3(0, 0.2, 0)], ["Head", "Neck", Vector3(0, 0.1, 0)],
	["LeftUpperArm", "Chest", Vector3(-0.19, 0.14, 0)], ["LeftLowerArm", "LeftUpperArm", Vector3(0, -0.28, 0)],
	["LeftHand", "LeftLowerArm", Vector3(0, -0.26, 0)],
	["RightUpperArm", "Chest", Vector3(0.19, 0.14, 0)], ["RightLowerArm", "RightUpperArm", Vector3(0, -0.28, 0)],
	["RightHand", "RightLowerArm", Vector3(0, -0.26, 0)],
	["LeftUpperLeg", "Hips", Vector3(-0.1, -0.05, 0)], ["LeftLowerLeg", "LeftUpperLeg", Vector3(0, -0.42, 0)],
	["LeftFoot", "LeftLowerLeg", Vector3(0, -0.42, 0)], ["LeftToes", "LeftFoot", Vector3(0, -0.06, -0.12)],
	["RightUpperLeg", "Hips", Vector3(0.1, -0.05, 0)], ["RightLowerLeg", "RightUpperLeg", Vector3(0, -0.42, 0)],
	["RightFoot", "RightLowerLeg", Vector3(0, -0.42, 0)], ["RightToes", "RightFoot", Vector3(0, -0.06, -0.12)],
	# right hand fingers (the hand that holds things in the grip tests); the palm faces -X, the thumb is in front (-Z)
	["RightThumbMetacarpal", "RightHand", Vector3(-0.015, -0.02, -0.03)],
	["RightThumbProximal", "RightThumbMetacarpal", Vector3(-0.012, -0.035, -0.012)],
	["RightThumbDistal", "RightThumbProximal", Vector3(-0.006, -0.03, -0.004)],
	["RightIndexProximal", "RightHand", Vector3(0, -0.09, -0.027)],
	["RightIndexIntermediate", "RightIndexProximal", Vector3(0, -0.042, 0)],
	["RightIndexDistal", "RightIndexIntermediate", Vector3(0, -0.026, 0)],
	["RightMiddleProximal", "RightHand", Vector3(0, -0.095, -0.009)],
	["RightMiddleIntermediate", "RightMiddleProximal", Vector3(0, -0.046, 0)],
	["RightMiddleDistal", "RightMiddleIntermediate", Vector3(0, -0.028, 0)],
	["RightRingProximal", "RightHand", Vector3(0, -0.09, 0.009)],
	["RightRingIntermediate", "RightRingProximal", Vector3(0, -0.042, 0)],
	["RightRingDistal", "RightRingIntermediate", Vector3(0, -0.026, 0)],
	["RightLittleProximal", "RightHand", Vector3(0, -0.082, 0.026)],
	["RightLittleIntermediate", "RightLittleProximal", Vector3(0, -0.033, 0)],
	["RightLittleDistal", "RightLittleIntermediate", Vector3(0, -0.022, 0)],
]

var skel: Skeleton3D
var anim: AnimationPlayer


func _init() -> void:
	skel = Skeleton3D.new()
	skel.name = "Skeleton"
	add_child(skel)
	for b in BONES:
		skel.add_bone(b[0])
		var i := skel.find_bone(b[0])
		if b[1] != "":
			skel.set_bone_parent(i, skel.find_bone(b[1]))
		skel.set_bone_rest(i, Transform3D(Basis(), b[2]))
	skel.reset_bone_poses()
	_body()
	anim = AnimationPlayer.new()
	anim.name = "AnimationPlayer"
	add_child(anim)
	var lib := AnimationLibrary.new()
	lib.add_animation("idle", _idle())
	lib.add_animation("walk", _walk())
	lib.add_animation("aim_in", _aim(0.0, 1.0, 0.4, false))
	lib.add_animation("aim_hold", _aim(1.0, 1.0, 1.0, false))
	lib.add_animation("aim_out", _aim(1.0, 0.0, 0.4, false))
	lib.add_animation("aim_in_wrong", _aim(0.0, 1.0, 0.4, true))
	lib.add_animation("aim_hold_wrong", _aim(1.0, 1.0, 1.0, true))
	lib.add_animation("aim_out_wrong", _aim(1.0, 0.0, 0.4, true))
	lib.add_animation("wave_pop", _wave())
	for an in lib.get_animation_list():   # every clip keys every bone, so cross-fades blend instead of snapping
		_fill(lib.get_animation(an))
	anim.add_animation_library("", lib)


func _body() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.55, 0.25)
	for b in BONES:
		var kids := BONES.filter(func(c): return c[1] == b[0])
		var ba := BoneAttachment3D.new()
		ba.bone_name = b[0]
		skel.add_child(ba)
		var to: Vector3 = kids[0][2] if kids.size() == 1 else Vector3(0, 0.1, 0)
		if b[0] == "Chest":
			to = Vector3(0, 0.2, 0)
		if b[0] == "Hips":
			to = Vector3(0, 0.12, 0)
		var finger: bool = b[1].contains("Thumb") or b[1].contains("Index") or b[1].contains("Middle") \
			or b[1].contains("Ring") or b[1].contains("Little") or (b[1] == "RightHand")
		if b[0] == "RightHand":
			to = Vector3(0, -0.085, 0)
		elif finger and kids.is_empty():
			to = b[2] * 0.75
		var r := 0.13 if b[0] in ["Hips", "Spine", "Chest"] else (0.1 if b[0] == "Head" else 0.045)
		if finger:
			r = 0.009
		elif b[0] == "RightHand":
			r = 0.028
		var mi := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = r
		cm.height = maxf(to.length() + r * 2.0, r * 2.0)
		mi.mesh = cm
		mi.material_override = mat
		var y := to.normalized() if to.length() > 0.001 else Vector3.UP
		var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
		mi.transform = Transform3D(Basis(x, y, x.cross(y)), to * 0.5)
		ba.add_child(mi)


# ---------------------------------------------------------------- clips

func _new(len: float, loop: bool) -> Animation:
	var a := Animation.new()
	a.length = len
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	return a


func _rot_track(a: Animation, bone: String) -> int:
	var t := a.add_track(Animation.TYPE_ROTATION_3D)
	a.track_set_path(t, "Skeleton:" + bone)
	return t


func _key(a: Animation, t: int, time: float, rx: float, rz := 0.0, ry := 0.0) -> void:
	a.rotation_track_insert_key(t, time, Quaternion.from_euler(Vector3(deg_to_rad(rx), deg_to_rad(ry), deg_to_rad(rz))))


## Godot only blends a track between two clips if both have it: add the missing bones at their rest pose.
func _fill(a: Animation) -> void:
	for b in BONES:
		if a.find_track(NodePath("Skeleton:" + b[0]), Animation.TYPE_ROTATION_3D) < 0:
			a.rotation_track_insert_key(_rot_track(a, b[0]), 0.0, Quaternion.IDENTITY)
	if a.find_track(NodePath("Skeleton:Hips"), Animation.TYPE_POSITION_3D) < 0:
		var t := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(t, "Skeleton:Hips")
		a.position_track_insert_key(t, 0.0, BONES[0][2])


func _idle() -> Animation:
	var a := _new(2.0, true)
	var t := _rot_track(a, "Chest")
	for i in 61:
		_key(a, t, i / FPS, 2.0 * sin(TAU * i / 60.0))
	return a


## Walk made with two-bone IK so it is physically clean: each ankle stays put on the ground for 60% of the cycle while
## the body moves at WALK_SPEED, then lifts straight up first and swings forward on an eased path. The hips sit a little
## low so the legs always reach. Feet stay flat.
func _walk() -> Animation:
	var a := _new(1.0, true)
	var tr := {}
	for b in ["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
			"LeftUpperArm", "RightUpperArm"]:
		tr[b] = _rot_track(a, b)
	var half := WALK_SPEED * 0.6 * 0.5            # ankle travel either side of the hip during stance
	var ankle_y := 0.06                           # ankle height when the foot is flat on the floor
	var hip_y := ankle_y + sqrt(LEG * LEG - half * half) - 0.01
	var hp := a.add_track(Animation.TYPE_POSITION_3D)
	a.track_set_path(hp, "Skeleton:Hips")
	a.position_track_insert_key(hp, 0.0, Vector3(0, hip_y + 0.05, 0))
	for i in 31:
		var t := i / FPS
		for side in ["Left", "Right"]:
			var ph := fposmod(t + (0.0 if side == "Left" else 0.5), 1.0)
			var df: float
			var dy := ankle_y - hip_y
			if ph < 0.6:
				df = half - WALK_SPEED * ph
			else:
				var u := (ph - 0.6) / 0.4
				var ss := u * u * u * (u * (u * 6.0 - 15.0) + 10.0)   # smootherstep: no sideways speed at lift-off/landing
				df = -half + WALK_SPEED * ss - WALK_SPEED * (ph - 0.6)
				dy += 0.12 * sin(PI * u)
			var d := minf(sqrt(df * df + dy * dy), LEG - 0.0001)
			var beta := rad_to_deg(atan2(df, -dy))
			var phi := rad_to_deg(acos(d / LEG))
			var thigh := beta + phi
			var knee := -2.0 * phi
			_key(a, tr[side + "UpperLeg"], t, thigh)
			_key(a, tr[side + "LowerLeg"], t, knee)
			_key(a, tr[side + "Foot"], t, -(thigh + knee))
			_key(a, tr[side + "UpperArm"], t, -0.6 * beta)
	return a


## Arms from down (0) to a forward two-hand hold (1). wrong = out to the sides instead (for the ghost test).
func _aim(from: float, to: float, len: float, wrong: bool) -> Animation:
	var a := _new(len, from == to)
	var lu := _rot_track(a, "LeftUpperArm")
	var ru := _rot_track(a, "RightUpperArm")
	var ll := _rot_track(a, "LeftLowerArm")
	var rl := _rot_track(a, "RightLowerArm")
	var n := int(len * FPS)
	for i in n + 1:
		var k := lerpf(from, to, smoothstep(0.0, 1.0, i / float(n))) if from != to else 1.0 + 0.0
		var sway := 1.5 * sin(TAU * i / float(n)) if from == to else 0.0
		if wrong:
			_key(a, lu, i / FPS, 0.0, -85.0 * k)
			_key(a, ru, i / FPS, 0.0, 85.0 * k)
		else:
			_key(a, lu, i / FPS, 88.0 * k + sway, 0.0, -16.0 * k)
			_key(a, ru, i / FPS, 88.0 * k + sway, 0.0, 16.0 * k)
		_key(a, ll, i / FPS, 0.0, 0.0, 0.0)
		_key(a, rl, i / FPS, 0.0, 0.0, 0.0)
	return a


func _wave() -> Animation:
	var a := _new(1.0, false)
	var ru := _rot_track(a, "RightUpperArm")
	var rl := _rot_track(a, "RightLowerArm")
	for i in 31:
		var t := i / FPS
		_key(a, ru, t, 0.0, 150.0 * smoothstep(0.0, 0.3, t))
		var w := 25.0 * sin(TAU * 2.0 * t)
		if i == 18:
			w += 70.0   # the planted glitch: one frame
		a.track_set_interpolation_type(rl, Animation.INTERPOLATION_LINEAR)
		_key(a, rl, t, 0.0, w)
	return a
