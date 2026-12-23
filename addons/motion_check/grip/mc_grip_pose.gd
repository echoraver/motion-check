@tool
class_name MCGripPose
extends Resource
## One hand's grip on one kind of object (flashlight, pistol, can, door handle): the finger bones' rotations and where
## the object sits in the hand. Pose it once (by hand in the editor, or with auto-curl), save it, and reuse it under any
## clip with MCGripHand. Only finger bones are stored, so the arm and wrist still come from the clip.

@export var hand_bone := ""
@export var bones := PackedStringArray()          # finger bones, in order
@export var rotations: Array[Quaternion] = []     # each bone's local pose rotation
@export var object_offset := Transform3D()        # the held object in the hand bone's space
@export var touch_tips := PackedStringArray()     # last bone of each finger that should touch the object
@export_multiline var notes := ""


## Read the grip off a posed skeleton: the hand's finger bones (all bones under the hand when bones is empty) and the
## object's place relative to the hand.
static func capture(skel: Skeleton3D, hand: String, object: Node3D, finger_bones := PackedStringArray()) -> Resource:
	var g = load("res://addons/motion_check/grip/mc_grip_pose.gd").new()
	g.hand_bone = hand
	var h := skel.find_bone(hand)
	assert(h >= 0, "hand bone not found: " + hand)
	if finger_bones.is_empty():
		for chain in finger_chains(skel, h, true):
			for b in chain:
				finger_bones.append(skel.get_bone_name(b))
	for n in finger_bones:
		g.bones.append(n)
		g.rotations.append(skel.get_bone_pose_rotation(skel.find_bone(n)))
	if object:
		g.object_offset = (skel.global_transform * skel.get_bone_global_pose(h)).affine_inverse() * object.global_transform
	return g


## Finger chains under a hand bone, each [proximal, ..., distal] bone indices. Only bones named like fingers count
## (thumb, index, middle, ring, pinky/little), so weapon or IK bones parented to the hand are left alone. Metacarpals
## (other than the thumb's) are left out unless with_metacarpals: they barely bend in a real hand.
static func finger_chains(skel: Skeleton3D, hand: int, with_metacarpals := false) -> Array:
	var out := []
	for c in skel.get_bone_children(hand):
		if not _is_finger(skel.get_bone_name(c)):
			continue
		var chain := []
		var b := c
		while b >= 0:
			var nm := skel.get_bone_name(b).to_lower()
			if with_metacarpals or not nm.contains("metacarpal") or nm.contains("thumb"):
				chain.append(b)
			var kids := skel.get_bone_children(b)
			b = kids[0] if kids.size() == 1 else -1
		if chain.size() > 0:
			out.append(chain)
	return out


static func _is_finger(n: String) -> bool:
	n = n.to_lower()
	for w in ["thumb", "index", "middle", "ring", "pinky", "little"]:
		if n.contains(w):
			return true
	return false


## Pose the fingers (weight 1 = the grip exactly, less blends from whatever the clip has).
func apply(skel: Skeleton3D, weight := 1.0) -> void:
	for i in bones.size():
		var b := skel.find_bone(bones[i])
		if b < 0:
			continue
		var q: Quaternion = rotations[i]
		if weight < 1.0:
			q = skel.get_bone_pose_rotation(b).slerp(q, weight)
		skel.set_bone_pose_rotation(b, q)


## Where the held object goes, in world space, for the hand's current pose.
func object_global(skel: Skeleton3D) -> Transform3D:
	var h := skel.find_bone(hand_bone)
	return skel.global_transform * skel.get_bone_global_pose(h) * object_offset
