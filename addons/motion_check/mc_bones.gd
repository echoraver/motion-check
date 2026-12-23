extends RefCounted
## Motion Check: finds the 17 body parts it measures on any skeleton.
## Order of trust: a per-part name from the config (bone_l_hand="hand_l"), a Godot BoneMap (.tres, humanoid profile),
## the rig presets below, then a guess from the bone names (side + part words).

const ROLES := ["hips", "chest", "head", "l_upperarm", "l_forearm", "l_hand", "r_upperarm", "r_forearm", "r_hand",
	"l_thigh", "l_calf", "l_foot", "l_toe", "r_thigh", "r_calf", "r_foot", "r_toe"]
## Bone names per rig family, in ROLES order. Matched exactly first, then by name ending ("mixamorig_Hips").
const PRESETS := {
	"godot_humanoid": ["Hips", "Chest", "Head", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm",
		"RightLowerArm", "RightHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes", "RightUpperLeg",
		"RightLowerLeg", "RightFoot", "RightToes"],
	"ue_mannequin": ["pelvis", "spine_03", "head", "upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r",
		"hand_r", "thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r"],
	"mixamo": ["Hips", "Spine2", "Head", "LeftArm", "LeftForeArm", "LeftHand", "RightArm", "RightForeArm",
		"RightHand", "LeftUpLeg", "LeftLeg", "LeftFoot", "LeftToeBase", "RightUpLeg", "RightLeg", "RightFoot",
		"RightToeBase"],
	"rigify": ["DEF-spine", "DEF-spine.003", "DEF-spine.006", "DEF-upper_arm.L", "DEF-forearm.L", "DEF-hand.L",
		"DEF-upper_arm.R", "DEF-forearm.R", "DEF-hand.R", "DEF-thigh.L", "DEF-shin.L", "DEF-foot.L", "DEF-toe.L",
		"DEF-thigh.R", "DEF-shin.R", "DEF-foot.R", "DEF-toe.R"],
}
## Name guess: words for each part (first match wins, in this order), tried with the side words.
const GUESS := {
	"hips": ["pelvis", "hips", "hip", "root_pelvis"], "chest": ["upperchest", "chest", "spine_03", "spine2", "spine"],
	"head": ["head"], "upperarm": ["upperarm", "upper_arm", "arm_upper", "uparm", "shoulder_arm", "arm"],
	"forearm": ["forearm", "lowerarm", "lower_arm", "elbow"], "hand": ["hand", "wrist"],
	"thigh": ["thigh", "upperleg", "upper_leg", "upleg"], "calf": ["calf", "shin", "lowerleg", "lower_leg", "knee", "leg"],
	"foot": ["foot", "ankle"], "toe": ["toes", "toe", "ball"],
}
const SKIP := ["ik_", "twist", "roll", "_end", "target", "pole", "ctrl", "mch-", "org-", "finger", "thumb", "index",
	"middle", "ring", "pinky"]


## Returns role -> bone index. preset: "auto" or a PRESETS key; bone_map: path to a BoneMap .tres or "";
## overrides: role -> bone name.
static func map(sk: Skeleton3D, preset: String, bone_map: String, overrides: Dictionary) -> Dictionary:
	var best := {}
	for pname in PRESETS:
		if preset != "auto" and preset != pname:
			continue
		var m := {}
		for i in ROLES.size():
			var b := _find(sk, PRESETS[pname][i])
			if b >= 0:
				m[ROLES[i]] = b
		if m.size() > best.size():
			best = m
	if bone_map != "" and ResourceLoader.exists(bone_map):
		var bm := load(bone_map) as BoneMap
		for i in ROLES.size():
			var b := sk.find_bone(bm.get_skeleton_bone_name(PRESETS.godot_humanoid[i])) if bm else -1
			if b >= 0:
				best[ROLES[i]] = b
	for r in ROLES:
		if not best.has(r):
			var g := _guess(sk, r)
			if g >= 0:
				best[r] = g
	for r in overrides:
		var b := sk.find_bone(overrides[r])
		if b >= 0:
			best[r] = b
		else:
			push_warning("motion_check: no bone '%s' for %s" % [overrides[r], r])
	return best


static func _find(sk: Skeleton3D, want: String) -> int:
	var b := sk.find_bone(want)
	if b >= 0:
		return b
	var w := want.to_lower()
	for j in sk.get_bone_count():
		var bn := sk.get_bone_name(j).to_lower()
		if (bn.ends_with(":" + w) or bn.ends_with("_" + w)) and not bn.begins_with("ik_"):
			return j
	return -1


static func _side(bn: String) -> String:
	var n := bn.to_lower()
	if n.contains("left"):
		return "l"
	if n.contains("right"):
		return "r"
	for t in n.replace(".", "_").replace(":", "_").replace("-", "_").replace(" ", "_").split("_", false):
		if t == "l" or t == "r":
			return t
	return ""


static func _guess(sk: Skeleton3D, role: String) -> int:
	var side := role.left(2) if role.begins_with("l_") or role.begins_with("r_") else ""
	var part := role.substr(2) if side != "" else role
	for word in GUESS.get(part, []):
		for j in sk.get_bone_count():
			var bn := sk.get_bone_name(j).to_lower()
			var bad := false
			for s in SKIP:
				if bn.contains(s):
					bad = true
					break
			if bad or not bn.contains(word):
				continue
			if side != "" and _side(bn) != side.left(1):
				continue
			if side == "" and _side(bn) != "":
				continue
			return j
	return -1
