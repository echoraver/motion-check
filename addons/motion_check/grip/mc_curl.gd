extends RefCounted
## Auto-curl: closes each finger onto an object until it touches the surface. Every joint of a finger turns about the
## same hinge (worked out once, from the finger's base towards the object), so fingers bend in one plane and never
## twist. Joints close together; when one segment touches, it and the joints before it stop and the rest keep closing,
## like a real grasp. Fingers that start inside the object are opened first. Run it once to make a grip (MCGripPose),
## not every frame.

const Surface := preload("mc_surface.gd")

## Per finger joint, how much it closes relative to the first one (proximal, middle, distal).
const RATIOS := [1.0, 1.15, 0.8, 0.7]
## The most a joint opens (bends back) to get out of the object. A real finger barely bends backwards.
const MAX_OPEN := 40.0


## skel and object must be in the scene tree. Returns {bone name: closed degrees} and the tips that touched.
static func curl(skel: Skeleton3D, hand: String, object: Node3D, finger_radius := 0.009, gap := 0.002,
		max_deg := 100.0, chains := []) -> Dictionary:
	var surf = Surface.build(object)
	var h := skel.find_bone(hand)
	if chains.is_empty():
		chains = load("res://addons/motion_check/grip/mc_grip_pose.gd").finger_chains(skel, h)
	var inv := object.global_transform.affine_inverse() * skel.global_transform   # skeleton space -> object space
	var out := {"angles": {}, "touching": PackedStringArray(), "untouched": PackedStringArray()}
	for chain in chains:
		var r := _curl_chain(skel, chain, surf, inv, finger_radius + gap, max_deg)
		for b in r.angles:
			out.angles[skel.get_bone_name(b)] = r.angles[b]
		(out.touching if r.touched else out.untouched).append(skel.get_bone_name(chain[-1]))
	return out


static func _curl_chain(skel: Skeleton3D, chain: Array, surf, inv: Transform3D, clear: float, max_deg: float) -> Dictionary:
	var base := {}
	for b in chain:
		base[b] = skel.get_bone_pose_rotation(b)
	# the hinge: from the finger's base segment towards the object, the same for every joint of the finger
	var seg0 := _segment(skel, chain, 0)
	var dir: Vector3 = (seg0[1] - seg0[0]).normalized()
	var mid: Vector3 = (seg0[0] + seg0[1]) * 0.5
	var q: Array = surf.query(inv * mid)
	var near: Vector3 = inv.affine_inverse() * (q[1] as Vector3)
	if q[0] >= surf.far_distance():   # nothing close yet: bend towards the middle of the object
		near = inv.affine_inverse() * surf.centre()
	var to := near - mid
	to -= dir * to.dot(dir)
	if to.length() < 1e-5:
		return {"angles": {}, "touched": false}
	var axis := dir.cross(to.normalized()).normalized()
	var local := {}
	for b in chain:
		local[b] = (skel.get_bone_global_pose(b).basis.orthonormalized().inverse() * axis).normalized()
	var ang := {}
	for b in chain:
		ang[b] = 0.0
	var start := 0
	var touched := false
	while start < chain.size():
		var free := chain.slice(start)
		var t_max := max_deg / RATIOS[0]
		var f0 := _clearance(skel, chain, start, surf, inv, clear)
		if f0[0] <= 0.0:   # already in the object: open this joint a little (never far back), then move on
			var b0: int = chain[start]
			var t_open := 0.0
			while t_open > -MAX_OPEN and _clearance(skel, chain, start, surf, inv, clear)[0] <= 0.0:
				t_open -= 2.0
				_turn(skel, [b0], base, local, ang, t_open)
			if _clearance(skel, chain, start, surf, inv, clear)[0] > 0.0:
				ang[b0] += t_open
			else:
				_turn(skel, [b0], base, local, ang, 0.0)   # opening doesn't free it: leave it, say so
			touched = true
			start += 1
			continue
		# step closed until something touches, then halve the step back and forth to the contact
		var lo := 0.0
		var hi := -1.0
		var t := 0.0
		while t < t_max:
			t = minf(t + 5.0, t_max)
			_turn(skel, free, base, local, ang, t)
			if _clearance(skel, chain, start, surf, inv, clear)[0] <= 0.0:
				hi = t
				break
			lo = t
		if hi < 0.0:   # closed all the way without touching
			_lock(ang, free, start, t_max)
			_turn(skel, free, base, local, ang, 0.0)
			break
		for _i in 10:
			var m := (lo + hi) * 0.5
			_turn(skel, free, base, local, ang, m)
			if _clearance(skel, chain, start, surf, inv, clear)[0] <= 0.0:
				hi = m
			else:
				lo = m
		_turn(skel, free, base, local, ang, hi)
		var which: int = _clearance(skel, chain, start, surf, inv, clear)[1]
		_lock(ang, free, start, lo)
		_turn(skel, free, base, local, ang, 0.0)
		touched = true
		start += which + 1
	for b in chain:
		skel.set_bone_pose_rotation(b, base[b] * Quaternion(local[b], deg_to_rad(ang[b])))
	return {"angles": ang, "touched": touched}


## Turn the free joints by t (scaled per joint) on top of the angles already locked.
static func _turn(skel: Skeleton3D, free: Array, base: Dictionary, local: Dictionary, ang: Dictionary, t: float) -> void:
	for i in free.size():
		var b: int = free[i]
		var a: float = ang[b] + t * RATIOS[mini(i, RATIOS.size() - 1)]
		skel.set_bone_pose_rotation(b, base[b] * Quaternion(local[b], deg_to_rad(a)))


static func _lock(ang: Dictionary, free: Array, _start: int, t: float) -> void:
	for i in free.size():
		ang[free[i]] += t * RATIOS[mini(i, RATIOS.size() - 1)]


## [smallest distance minus the clearance over the segments from start on, which of those segments it is]
static func _clearance(skel: Skeleton3D, chain: Array, start: int, surf, inv: Transform3D, clear: float) -> Array:
	var best := INF
	var which := 0
	for i in range(start, chain.size()):
		var s := _segment(skel, chain, i)
		for k in 5:
			var p: Vector3 = s[0].lerp(s[1], k / 4.0)
			var d: float = surf.distance(inv * p) - clear
			if d < best:
				best = d
				which = i - start
	return [best, which]


## A finger segment in skeleton space: this joint to the next, or for the last bone, out along its own direction by
## three quarters of the previous segment's length.
static func _segment(skel: Skeleton3D, chain: Array, i: int) -> Array:
	var b: int = chain[i]
	var a := skel.get_bone_global_pose(b).origin
	if i + 1 < chain.size():
		return [a, skel.get_bone_global_pose(chain[i + 1]).origin]
	var kids := skel.get_bone_children(b)
	if kids.size() == 1:   # a tip/end bone below the last joint
		return [a, skel.get_bone_global_pose(kids[0]).origin]
	var rest := skel.get_bone_rest(b)
	var d_local := (rest.basis.inverse() * rest.origin).normalized()
	var length := 0.02
	if i > 0:
		length = a.distance_to(skel.get_bone_global_pose(chain[i - 1]).origin) * 0.75
	return [a, a + skel.get_bone_global_pose(b).basis * (d_local * length)]
