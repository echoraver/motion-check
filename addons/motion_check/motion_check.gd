extends SceneTree
## Motion Check: plays a move (or a scripted button sequence) on a character in a real level, seen from a real
## camera, and writes ONE frame-strip image plus a short report of the glitches it measured.
##
##   godot --path . --fixed-fps 60 --resolution 1280x720 --script res://addons/motion_check/motion_check.gd -- \
##         config=res://path/to/move.cfg [any_setting=value ...]
##
## See README.md in this folder for the settings, the input script and what each flag means.

const Bones := preload("mc_bones.gd")
const Report := preload("mc_report.gd")
const ROLES := Bones.ROLES
const LINKS := [["hips", "chest"], ["chest", "head"], ["chest", "l_upperarm"], ["l_upperarm", "l_forearm"],
	["l_forearm", "l_hand"], ["chest", "r_upperarm"], ["r_upperarm", "r_forearm"], ["r_forearm", "r_hand"],
	["hips", "l_thigh"], ["l_thigh", "l_calf"], ["l_calf", "l_foot"], ["l_foot", "l_toe"],
	["hips", "r_thigh"], ["r_thigh", "r_calf"], ["r_calf", "r_foot"], ["r_foot", "r_toe"]]
## Limb segments that should keep their length (a change = a stretched retarget or IK pulling a bone).
const LIMBS := [["l_upperarm", "l_forearm"], ["l_forearm", "l_hand"], ["r_upperarm", "r_forearm"], ["r_forearm", "r_hand"],
	["l_thigh", "l_calf"], ["l_calf", "l_foot"], ["r_thigh", "r_calf"], ["r_calf", "r_foot"]]
## [upper, joint, lower] for the fold check.
const JOINTS := [["l_upperarm", "l_forearm", "l_hand"], ["r_upperarm", "r_forearm", "r_hand"],
	["l_thigh", "l_calf", "l_foot"], ["r_thigh", "r_calf", "r_foot"]]
const GRAPH_ROLES := {"hips": Color(0.85, 0.85, 0.85), "head": Color(1, 1, 1), "l_hand": Color(1, 0.45, 0.85),
	"r_hand": Color(1, 0.6, 0.2), "l_toe": Color(0.4, 1, 0.5), "r_toe": Color(0.3, 0.75, 1)}
## Smallest jump (metres of second difference in one frame at 60 fps) that can count as a pop, per body part.
const POP_FLOOR := {"hips": 0.02, "chest": 0.025, "head": 0.03, "l_upperarm": 0.025, "r_upperarm": 0.025,
	"l_thigh": 0.025, "r_thigh": 0.025, "l_forearm": 0.035, "r_forearm": 0.035, "l_calf": 0.035, "r_calf": 0.035}
const CLIP_ROLES := ["head", "l_forearm", "l_hand", "r_forearm", "r_hand", "l_calf", "r_calf"]
const GHOST_ROLES := ["head", "l_hand", "r_hand", "l_foot", "r_foot"]

var S := {
	"name": "check", "out": "user://motion_check", "level": "", "remove": [], "character": "",
	"pos": Vector3.ZERO, "yaw": 0.0, "input": "", "camera": "", "every": 3, "cols": 6, "tile_w": 420,
	"max_tiles": 36, "max_frames": 3600, "skeleton": "", "bones": "auto", "facing": "", "facing_axis": "-z",
	"label": "", "refs": "",
	"pop_ratio": 4.0, "slide_frames": 3, "plant_h": 0.05, "slide_min": 0.01, "grip_a": "l_hand", "grip_b": "r_hand",
	"grip_when": "", "grip_tol": 0.05, "yaw_step": 8.0, "yaw_max": 0.0, "clip_mask": 1,
	"ghost_fbx": "", "ghost_anim": "", "ghost_align": "", "ghost_clock": "t", "ghost_visible": "true",
	"ghost_bones": "auto", "ghost_tol": 0.12, "ghost_yaw_tol": 20.0, "ghost_mesh": true, "own_sticks": true,
	"bone_map": "", "ghost_bone_map": "",
	"trails": ["l_hand", "r_hand", "head", "l_toe", "r_toe"], "trail_len": 24, "onion": 2, "onion_step": 6,
	"graph": true, "html": true, "fail_on": {}, "expect": {}, "expect_broken": false,
	"on_floor": "", "float_h": 0.08, "float_frames": 4, "sink_h": 0.03,
	"stretch_tol": 0.04, "fold_min": 20.0, "knee_back": 0.02,
	"state": "", "state_lib": "",
	"compare": "", "mirror": false, "diff_tol": 0.08, "ghost_body": "auto",
	"hold": "", "hold_hand": "r_hand", "hold_when": "", "hold_skeleton": "", "grip": "", "touch": [], "finger_radius": 0.009,
	"touch_gap": 0.01, "touch_in": 0.006, "slip_tol": 0.01, "slip_deg": 4.0,
	"fp": false, "fp_when": "", "fp_near": 0.04, "fp_safe": 0.03, "fp_clip": ["l_hand", "r_hand", "l_forearm", "r_forearm"],
	"fp_keep": ["hold"], "only": [],
}
const Surface := preload("grip/mc_surface.gd")
const Grip := preload("grip/mc_grip_pose.gd")

var lvl: Node
var ch: Node3D
var skel: Skeleton3D
var bone_idx := {}           # role -> bone index on our skeleton
var own_pose := {}           # role -> world position, the final pose of the frame (after modifiers)
var cam: Camera3D
var cam_mode := ""
var orbit := []               # [yaw deg, pitch deg, dist, height]
var ghost: Node3D
var gap_player: AnimationPlayer
var gskel: Skeleton3D
var gbone_idx := {}
var ghost_was_vis := false
var own_lines: MeshInstance3D
var fx_lines: MeshInstance3D   # motion trails + onion skin (vertex colours)
var cmp_lines: MeshInstance3D  # run B (compare=), magenta
var hist := []                 # our last poses, newest last
var cmp := {}                  # frames since mark -> {role: local Vector3} of run B
var mark_xf := Transform3D()   # where he stood and faced at mark: local space for A/B and the saved track
var mark_set := false
var e_state: Expression
var e_state_lib: Expression
var e_floor: Expression
var state_names := {}          # Animation instance id -> name, found in the character's mixers / state_lib
var transitions := []
var verdict := [true, []]
var nopix := false             # --headless: no pictures, numbers and reports only (CI)
var ghost_body := []           # [MeshInstance3D, link] see-through limbs for a ghost file that has no mesh
var ghost_lines: MeshInstance3D
var hud: Label
var e_hold: Expression
var e_hold_when: Expression
var e_fp_when: Expression
var hold_bone := -1
var hskel: Skeleton3D          # the skeleton of the holding hand (first-person arms can be their own rig)
var e_hold_skel: Expression
var hold_chains := []          # finger chains (bone indices) of the holding hand
var hold_tips := {}            # tip bone index -> true for the fingers that must touch
var hold_surf = null           # mc_surface of the held object
var hold_obj: Node3D
var own_hold := {}             # the held object's frame data, read with the final pose
var e_label: Expression
var e_grip: Expression
var e_gclock: Expression
var e_gvis: Expression
var cmds := []                # [frame, cmd, args]
var ci := 0
var f := 0
var fps := 60.0
var mark_f := 0
var rec_from := -1
var rec_to := -1
var ending := false
var held := {}                # action -> true while the script holds it
var samples := []
var shots := {}               # frame -> Image (tile size)
var exclude: Array[RID] = []
var compose_wait := -1
var strip_vp: SubViewport
var flags := []
var marks := {}               # frame -> [{kind, role, value, text}] for the tiles: what was measured on that frame
var report_lines := []
## Problems that make the whole run untrustworthy, so it always fails (with or without rules): script errors while
## the run is going (a character script that doesn't compile still spawns, just without its code) and setting
## expressions that can't be read. Each entry is one line for the report.
var broken := []
var _log: ErrLog
var _exprs: Array[Expression] = []


## Catches script errors (parse, compile, runtime) from anywhere in the run.
class ErrLog extends Logger:
	var counts := {}
	var _m := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		var msg := rationale if rationale != "" else code
		if error_type != ERROR_TYPE_SCRIPT and not msg.contains("Failed to load script"):
			return
		var k := "%s (%s:%d %s)" % [msg, file.get_file(), line, function]
		_m.lock()
		if k in counts:
			counts[k] += 1
		elif counts.size() < 20:
			counts[k] = 1
		_m.unlock()

	## One line per different error, with how many times it happened.
	func lines() -> PackedStringArray:
		var out := PackedStringArray()
		for k in counts:
			out.append(k + ("" if counts[k] == 1 else " x%d" % counts[k]))
		return out

	func _log_message(_message: String, _error: bool) -> void:
		pass
var refs := []                # reference Images
var notes := ""


func _initialize() -> void:
	_log = ErrLog.new()
	OS.add_logger(_log)
	nopix = DisplayServer.get_name() == "headless"
	_load_settings()
	fps = float(Engine.physics_ticks_per_second)
	_build_scene()
	_load_input()
	_load_refs()
	RenderingServer.frame_pre_draw.connect(_pre_draw)
	RenderingServer.frame_post_draw.connect(_post_draw)
	print("MOTION_CHECK start ", S.name, " skeleton=", skel.name if skel else "none", " bones=", bone_idx.size(),
		"/", ROLES.size(), " ghost_bones=", gbone_idx.size())


# ---------------------------------------------------------------- settings

func _load_settings() -> void:
	var over := {}
	for a in OS.get_cmdline_user_args():
		var k := a.get_slice("=", 0)
		over[k] = a.substr(k.length() + 1)
	if over.has("config"):
		var cf := ConfigFile.new()
		if cf.load(over.config) != OK:
			push_error("motion_check: can't read " + over.config)
		for sec in cf.get_sections():
			for k in cf.get_section_keys(sec):
				S[k] = cf.get_value(sec, k)
	for k in over:
		if k == "config":
			continue
		var v = str_to_var(over[k])
		S[k] = over[k] if v == null else v


func _expr(src: String) -> Expression:
	if src == "":
		return null
	var e := Expression.new()
	if e.parse(src, PackedStringArray(["keys", "f", "t"])) != OK:
		push_error("motion_check: bad expression '%s': %s" % [src, e.get_error_text()])
		broken.append("Setting expression doesn't parse: %s (%s)" % [src, e.get_error_text()])
		return null
	e.set_meta(&"src", src)
	_exprs.append(e)
	return e


func _ev(e: Expression, fallback: Variant) -> Variant:
	if e == null:
		return fallback
	var v = e.execute([held, f - mark_f, (f - mark_f) / fps], ch, false)
	# Something made during the run (a held light, say) can't be read before it exists, so a failure only counts if the
	# expression never works all run, or stops working after it did.
	if e.has_execute_failed():
		if not e.has_meta(&"failed"):
			e.set_meta(&"failed", "first at f%d: %s (%s)" % [f, e.get_meta(&"src", "?"), e.get_error_text()])
			if e.has_meta(&"ok"):
				broken.append("Setting expression stopped working, " + str(e.get_meta(&"failed")))
		return fallback
	if not e.has_meta(&"ok"):
		e.set_meta(&"ok", true)
	return v


# ---------------------------------------------------------------- scene

func _build_scene() -> void:
	lvl = (load(S.level) as PackedScene).instantiate() if S.level != "" else Node3D.new()
	for n in S.remove:
		if lvl.has_node(n):
			lvl.get_node(n).free()
	root.add_child(lvl)
	ch = (load(S.character) as PackedScene).instantiate()
	ch.position = S.pos   # the level root sits at the origin; the tree isn't live yet, so no global_ here
	ch.rotation.y = deg_to_rad(float(S.yaw))
	lvl.add_child(ch)
	for co in ch.find_children("*", "CollisionObject3D", true, false):
		exclude.append((co as CollisionObject3D).get_rid())
	if ch is CollisionObject3D:
		exclude.append((ch as CollisionObject3D).get_rid())
	# our skeleton: the one named, else the one that matches the most body parts
	var best := -1
	var cands: Array = [ch.get_node(S.skeleton)] if S.skeleton != "" else ch.find_children("*", "Skeleton3D", true, false)
	for c in cands:
		var m := Bones.map(c as Skeleton3D, S.bones, S.bone_map, _overrides("bone_"))
		if m.size() > best:
			best = m.size(); skel = c; bone_idx = m
	# modifiers (IK, look-at, gadget arms) only show in the pose the skeleton hands to the skin: read it there
	skel.skeleton_updated.connect(func():
		own_pose = _world(skel, bone_idx)
		if hskel == null or hskel == skel:
			own_hold = _hold_read())
	e_hold = _expr(S.hold) if S.hold != "" else null
	e_hold_when = _expr(S.hold_when) if S.hold_when != "" else null
	e_hold_skel = _expr(S.hold_skeleton) if S.hold_skeleton != "" else null
	own_lines = _lines(Color(0.2, 0.9, 1.0))
	own_lines.visible = bool(S.own_sticks)
	e_label = _expr(S.label)
	e_grip = _expr(S.grip_when)
	e_fp_when = _expr(S.fp_when) if S.fp_when != "" else null
	e_gclock = _expr(S.ghost_clock)
	e_gvis = _expr(S.ghost_visible)
	if S.ghost_fbx != "":
		ghost = (load(S.ghost_fbx) as PackedScene).instantiate()
		lvl.add_child(ghost)
		var aps := ghost.find_children("*", "AnimationPlayer", true, false)
		gap_player = aps[0] if aps.size() > 0 else null
		if gap_player:
			var anim: String = S.ghost_anim
			if anim == "":
				for a in gap_player.get_animation_list():
					if a != "RESET":
						anim = a
						break
			gap_player.play(anim)
			gap_player.pause()
		gskel = ghost.find_children("*", "Skeleton3D", true, false)[0]
		gbone_idx = Bones.map(gskel, S.ghost_bones, S.ghost_bone_map, _overrides("ghost_bone_"))
		var gm := StandardMaterial3D.new()
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.albedo_color = Color(1, 0.85, 0.1, 0.18)
		gm.no_depth_test = true
		gm.cull_mode = BaseMaterial3D.CULL_DISABLED
		for mi in ghost.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_override = gm
			(mi as MeshInstance3D).visible = bool(S.ghost_mesh)
		ghost_lines = _lines(Color(1, 0.85, 0.1))
		var nm := ghost.find_children("*", "MeshInstance3D", true, false).size()
		if str(S.ghost_body) == "true" or (str(S.ghost_body) == "auto" and (nm == 0 or not bool(S.ghost_mesh))):
			for l in LINKS:   # animation-only files: build a see-through body from capsules along the bones
				var mi := MeshInstance3D.new()
				var cm := CapsuleMesh.new()
				cm.radius = 0.1 if l[0] in ["hips", "chest"] and l[1] in ["chest", "head"] else \
					(0.055 if l[1].ends_with("forearm") or l[1].ends_with("calf") else 0.045)
				cm.radial_segments = 12
				cm.rings = 2
				mi.mesh = cm
				mi.material_override = gm
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				lvl.add_child(mi)
				ghost_body.append([mi, l])
	fx_lines = _lines(Color.WHITE)
	(fx_lines.material_override as StandardMaterial3D).vertex_color_use_as_albedo = true
	(fx_lines.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	e_state = _expr(S.state)
	e_state_lib = _expr(S.state_lib)
	e_floor = _expr(S.on_floor)
	if S.compare != "":
		_load_compare()
	var cl := CanvasLayer.new()
	cl.layer = 128
	root.add_child(cl)
	hud = Label.new()
	hud.position = Vector2(root.size.x * 0.36, 12)   # top middle: games tend to keep their own debug text in the corners
	hud.add_theme_font_size_override("font_size", 34)
	hud.add_theme_constant_override("outline_size", 8)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	cl.add_child(hud)
	_setup_camera()


## role -> bone name from settings like bone_l_hand="hand_l" (prefix "bone_") or ghost_bone_l_hand.
func _overrides(prefix: String) -> Dictionary:
	var o := {}
	for r in ROLES:
		if S.has(prefix + r):
			o[r] = S[prefix + r]
	return o


func _lines(c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = ImmediateMesh.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.no_depth_test = true
	m.render_priority = 10
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lvl.add_child(mi)
	return mi


func _setup_camera() -> void:
	var spec: String = S.camera
	if spec.begins_with("orbit:") or spec.begins_with("top"):
		cam_mode = "orbit"
		var p := spec.get_slice(":", 1).split(",") if spec.contains(":") else PackedStringArray()
		orbit = [float(p[0]) if p.size() > 0 else 180.0, float(p[1]) if p.size() > 1 else 15.0,
			float(p[2]) if p.size() > 2 else 3.0, float(p[3]) if p.size() > 3 else 1.1]
		if spec.begins_with("top"):
			orbit = [0.0, 89.0, float(spec.get_slice(":", 1)) if spec.contains(":") else 4.5, 0.0]
		cam = Camera3D.new()
		cam.fov = 60
		lvl.add_child(cam)
	elif spec != "":
		cam_mode = "node"
		cam = ch.get_node(spec) as Camera3D


func _facing_yaw() -> float:
	var n: Node3D = ch.get_node(S.facing) if S.facing != "" else ch
	var b := n.global_basis
	var ax: String = S.facing_axis
	var v := b.z if ax.ends_with("z") else (b.x if ax.ends_with("x") else b.y)
	if ax.begins_with("-"):
		v = -v
	return rad_to_deg(atan2(v.x, v.z))


func _place_camera() -> void:
	if cam == null:
		return
	if cam_mode == "orbit":
		var y := deg_to_rad(_facing_yaw() + orbit[0])
		var pt := deg_to_rad(orbit[1])
		var tgt: Vector3 = ch.global_position + Vector3.UP * orbit[3]
		var off: Vector3 = Vector3(sin(y) * cos(pt), sin(pt), cos(y) * cos(pt)) * orbit[2]
		cam.look_at_from_position(tgt + off, tgt, Vector3.UP if orbit[1] < 85.0 else Vector3(sin(y), 0, cos(y)))
	if not cam.current:
		cam.current = true


# ---------------------------------------------------------------- input script

func _load_input() -> void:
	if S.input == "":
		return
	var txt := FileAccess.get_file_as_string(S.input)
	var last := 0
	for raw in txt.split("\n"):
		var line := raw.get_slice("#", 0).strip_edges()
		if line == "":
			continue
		var parts := line.split(" ", false)
		var fr := last + int(parts[0].substr(1)) if parts[0].begins_with("+") else int(parts[0])
		last = fr
		var cmd := parts[1]
		var args := parts.slice(2)
		match cmd:
			"tap":
				var d := int(args[1]) if args.size() > 1 else 6
				cmds.append([fr, "press", [args[0]]]); cmds.append([fr + d, "release", [args[0]]])
			"hold":
				cmds.append([fr, "press", [args[0]]]); cmds.append([fr + int(args[1]), "release", [args[0]]])
			"mash":   # mash <action> <count> <down frames> <up frames>
				var n := int(args[1]); var dn := int(args[2]); var up := int(args[3])
				for i in n:
					var s := fr + i * (dn + up)
					cmds.append([s, "press", [args[0]]]); cmds.append([s + dn, "release", [args[0]]])
			"eval":
				cmds.append([fr, "eval", [line.substr(line.find("eval") + 5)]])
			_:
				cmds.append([fr, cmd, args])
	cmds.sort_custom(func(a, b): return a[0] < b[0])


func _physics_process(_d: float) -> bool:
	f += 1
	while ci < cmds.size() and cmds[ci][0] <= f:
		_run(cmds[ci])
		ci += 1
	if f >= int(S.max_frames) and not ending:
		_finish()
	return false


func _run(c: Array) -> void:
	var a: Array = c[2]
	match c[1]:
		"press":
			Input.action_press(a[0]); held[a[0]] = true
		"release":
			Input.action_release(a[0]); held.erase(a[0])
		"eval":
			var e := _expr(a[0])
			if e:
				e.execute([held, f - mark_f, (f - mark_f) / fps], ch, true)
		"mark":
			mark_f = f
			_set_mark()
			if rec_from < 0:
				rec_from = f
		"record":
			rec_from = f
		"stop":
			rec_to = f
		"end":
			_finish()
		_:
			push_error("motion_check: unknown command " + str(c))


# ---------------------------------------------------------------- per frame

func _pre_draw() -> void:
	# A check run never holds the mouse: a game character that captures it would clip the real cursor (Windows' clip
	# is system-wide, even from a hidden window). Put back at the end of every frame, after anything that set it.
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if ending:
		return
	_place_camera()
	var gvis := false
	if ghost and gap_player:
		gvis = bool(_ev(e_gvis, false))
		if S.ghost_align != "":
			ghost.global_transform = (ch.get_node(S.ghost_align) as Node3D).global_transform
		if gvis:
			gap_player.seek(float(_ev(e_gclock, 0.0)), true)
			if S.ghost_align == "" and not ghost_was_vis:
				_anchor_ghost()
		ghost_was_vis = gvis
		ghost.visible = gvis
		ghost_lines.visible = gvis
		var gw := _world(gskel, gbone_idx) if gvis else {}
		if gvis:
			_draw_pose(ghost_lines, gw)
		for gb in ghost_body:
			var mi: MeshInstance3D = gb[0]
			var l: Array = gb[1]
			mi.visible = gvis and gw.has(l[0]) and gw.has(l[1])
			if mi.visible:
				var a: Vector3 = gw[l[0]]
				var b: Vector3 = gw[l[1]]
				var len := maxf(a.distance_to(b), 0.01)
				var cm := mi.mesh as CapsuleMesh
				cm.height = maxf(len + cm.radius, cm.radius * 2.0)
				var y := (b - a) / len
				var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
				mi.global_transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
	if not mark_set and own_pose.size() > 0:
		_set_mark()
	if own_lines.visible:
		_draw_pose(own_lines, own_pose)
	if own_pose.size() > 0:
		hist.append(own_pose.duplicate())
		var keep := maxi(int(S.trail_len), int(S.onion) * int(S.onion_step)) + 1
		if hist.size() > keep:
			hist.pop_front()
		_draw_fx()
	if cmp_lines:
		var w := _cmp_world(f - mark_f)
		cmp_lines.visible = w.size() > 0
		_draw_pose(cmp_lines, w)
	var keys := ""
	for k in held:
		keys += " [" + str(k).to_upper() + "]"
	var lab := str(_ev(e_label, "")) if e_label else ""
	var st := _state_name(_ev(e_state, null)) if e_state else ""
	if st != "":
		lab = st + ("   " + lab if lab != "" else "")
	if f % 10 == 0 and OS.get_cmdline_user_args().has("debug=1"):
		print("DBG f=", f, " ghost=", gvis, " clock=", _ev(e_gclock, "fail"), " label=", lab)
	hud.position.x = root.get_visible_rect().size.x * 0.36
	hud.text = "f %d   %+.2f s%s\n%s" % [f, (f - mark_f) / fps, keys, lab]
	if rec_from >= 0 and f >= rec_from and (rec_to < 0 or f <= rec_to):
		_sample(gvis)


## Local space of the run: where he stands at mark, +z = the way he faces. A/B and mirror compare in this space.
func _set_mark() -> void:
	mark_xf = Transform3D(Basis(Vector3.UP, deg_to_rad(_facing_yaw())), ch.global_position)
	mark_set = true


func _load_compare() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(S.compare))
	if not (d is Dictionary and d.has("track")):
		push_error("motion_check: compare file has no track: " + str(S.compare))
		return
	for row in d.track:
		var p := {}
		for r in row.p:
			var v: Array = row.p[r]
			var lv := Vector3(v[0], v[1], v[2])
			var rr: String = r
			if bool(S.mirror):   # left vs right: mirror across his own forward axis and swap sides
				lv.x = -lv.x
				rr = ("r_" + r.substr(2)) if r.begins_with("l_") else (("l_" + r.substr(2)) if r.begins_with("r_") else r)
			p[rr] = lv
		cmp[int(row.f)] = p
	cmp_lines = _lines(Color(1, 0.25, 1))


func _cmp_world(rel: int) -> Dictionary:
	var w := {}
	if cmp.has(rel):
		for r in cmp[rel]:
			w[r] = mark_xf * (cmp[rel][r] as Vector3)
	return w


## Name of what is playing: an Animation is looked up in the character's AnimationPlayers/Trees and in state_lib.
func _state_name(v: Variant) -> String:
	if v is Array:
		var parts := []
		for x in v:
			parts.append(_state_name(x))
		return " / ".join(parts)
	if v is Animation:
		var id := (v as Animation).get_instance_id()
		if not state_names.has(id):
			var libs := []
			var sl = _ev(e_state_lib, null) if e_state_lib else null
			if sl is AnimationLibrary:
				libs.append(sl)
			for mx in ch.find_children("*", "AnimationMixer", true, false):
				for ln in (mx as AnimationMixer).get_animation_library_list():
					libs.append((mx as AnimationMixer).get_animation_library(ln))
			var nm: String = (v as Animation).resource_name
			for lib in libs:
				for an in (lib as AnimationLibrary).get_animation_list():
					if (lib as AnimationLibrary).get_animation(an) == v:
						nm = an
			state_names[id] = nm if nm != "" else "clip#%d" % state_names.size()
		return state_names[id]
	return "" if v == null else str(v)


## Default ghost placement: when the clip starts, stand the pack figure on our hips (same spot on the floor, same
## hip-line heading); from there it plays the pack's own travel, so any drift between the two is the wiring's doing.
func _anchor_ghost() -> void:
	ghost.global_transform = Transform3D(Basis(), Vector3(0, skel.global_transform.origin.y, 0))
	var g := _world(gskel, gbone_idx)
	var o := own_pose if own_pose.size() > 0 else _world(skel, bone_idx)
	if not (g.has("hips") and o.has("hips")):
		return
	var dy := deg_to_rad(wrapf(_line_yaw(o, "l_thigh", "r_thigh") - _line_yaw(g, "l_thigh", "r_thigh"), -180.0, 180.0))
	if is_nan(dy):
		dy = 0.0
	var b := Basis(Vector3.UP, dy)
	var gh: Vector3 = b * g.hips
	ghost.global_transform = Transform3D(b, Vector3(o.hips.x - gh.x, skel.global_transform.origin.y, o.hips.z - gh.z))


## Trails: where hands, head and toes were over the last trail_len frames (fading). Onion: our pose onion_step,
## 2*onion_step... frames ago, dimmer each step back.
func _draw_fx() -> void:
	var im := fx_lines.mesh as ImmediateMesh
	im.clear_surfaces()
	var n := hist.size()
	if n < 2:
		return
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for r in S.trails:
		var col: Color = GRAPH_ROLES.get(r, Color(1, 1, 0.4))
		for i in range(maxi(1, n - int(S.trail_len)), n):
			if hist[i - 1].has(r) and hist[i].has(r):
				var a := 1.0 - float(n - 1 - i) / float(S.trail_len)
				im.surface_set_color(Color(col, 0.15 + 0.85 * a))
				im.surface_add_vertex(hist[i - 1][r])
				im.surface_set_color(Color(col, 0.15 + 0.85 * a))
				im.surface_add_vertex(hist[i][r])
	for k in range(1, int(S.onion) + 1):
		var i := n - 1 - k * int(S.onion_step)
		if i < 0:
			break
		var c := Color(0.2, 0.9, 1.0, 0.45 / k)
		for l in LINKS:
			if hist[i].has(l[0]) and hist[i].has(l[1]):
				im.surface_set_color(c)
				im.surface_add_vertex(hist[i][l[0]])
				im.surface_set_color(c)
				im.surface_add_vertex(hist[i][l[1]])
	im.surface_set_color(Color(0, 0, 0, 0))   # never an empty surface
	im.surface_add_vertex(Vector3.ZERO)
	im.surface_add_vertex(Vector3.ZERO)
	im.surface_end()


func _draw_sticks(mi: MeshInstance3D, sk: Skeleton3D, idx: Dictionary) -> void:
	_draw_pose(mi, _world(sk, idx))


func _draw_pose(mi: MeshInstance3D, p: Dictionary) -> void:
	var im := mi.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for l in LINKS:
		if p.has(l[0]) and p.has(l[1]):
			im.surface_add_vertex(p[l[0]])
			im.surface_add_vertex(p[l[1]])
	im.surface_end()


func _world(sk: Skeleton3D, idx: Dictionary) -> Dictionary:
	var d := {}
	for r in idx:
		d[r] = sk.global_transform * sk.get_bone_global_pose(idx[r]).origin
	return d


func _line_yaw(p: Dictionary, a: String, b: String) -> float:
	if not (p.has(a) and p.has(b)):
		return NAN
	var v: Vector3 = p[b] - p[a]
	return rad_to_deg(atan2(v.x, v.z))


func _sample(gvis: bool) -> void:
	var p := own_pose if own_pose.size() > 0 else _world(skel, bone_idx)
	var s := {"f": f, "t": (f - mark_f) / fps, "p": p, "yaw": _facing_yaw(), "keys": held.keys(),
		"grip": bool(_ev(e_grip, true)) if e_grip else false, "ground": {}, "clip": [],   # grip: only while grip_when says so
		"hip_yaw": _line_yaw(p, "l_thigh", "r_thigh"), "sh_yaw": _line_yaw(p, "l_upperarm", "r_upperarm")}
	var space := ch.get_world_3d().direct_space_state
	for r in ["l_toe", "r_toe"]:
		if p.has(r):
			var q := PhysicsRayQueryParameters3D.create(p[r] + Vector3.UP * 0.4, p[r] + Vector3.DOWN * 1.0)
			q.exclude = exclude
			var hit := space.intersect_ray(q)
			s.ground[r] = (hit.position as Vector3).y if hit else NAN
	var pq := PhysicsPointQueryParameters3D.new()
	pq.exclude = exclude
	pq.collision_mask = int(S.clip_mask)
	for r in CLIP_ROLES:
		if p.has(r):
			pq.position = p[r]
			if space.intersect_point(pq, 1).size() > 0:
				s.clip.append(r)
	var inv := mark_xf.affine_inverse()
	var lp := {}
	for r in p:
		lp[r] = inv * (p[r] as Vector3)
	s["lp"] = lp
	if not own_hold.is_empty() and (e_hold_when == null or bool(_ev(e_hold_when, true))):
		s["hold"] = own_hold
	if S.fp and cam and (e_fp_when == null or bool(_ev(e_fp_when, true))):
		s["fp"] = _fp_read(p)
	s["state"] = _state_name(_ev(e_state, null)) if e_state else ""
	s["floor"] = bool(_ev(e_floor, false)) if e_floor else (ch.is_on_floor() if ch is CharacterBody3D else true)
	if cmp_lines:
		var b := _cmp_world(f - mark_f)
		if b.size() > 0:
			s["b"] = b
	if gvis:
		var g := _world(gskel, gbone_idx)
		s["g"] = g
		s["g_hip_yaw"] = _line_yaw(g, "l_thigh", "r_thigh")
	samples.append(s)
	if (f - rec_from) % int(S.every) == 0:
		set_meta("shoot", f)


func _post_draw() -> void:
	if nopix or ending or not has_meta("shoot"):
		return
	var fr: int = get_meta("shoot")
	remove_meta("shoot")
	var img := root.get_texture().get_image()
	var tw := 640
	img.resize(tw, int(img.get_height() * tw / float(img.get_width())), Image.INTERPOLATE_BILINEAR)
	shots[fr] = img


# ---------------------------------------------------------------- analysis

func _finish() -> void:
	if ending:
		return
	ending = true
	for a in held.keys():
		Input.action_release(a)
	held.clear()
	_analyse()
	if nopix or samples.is_empty():
		compose_wait = 0
	else:
		_compose()


func _median(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var b := a.duplicate()
	b.sort()
	return b[b.size() / 2]


func _fmt(what: String, unit: String, v: float) -> String:
	return (what % absf(v)) + unit if what.contains("%") else what + unit


## hits: [sample index, value]. minor_below: values under this are drawn as minor (orange) on the tiles.
func _add_runs(kind: String, role: String, hits: Array, unit: String, what: String, min_len := 1, minor_below := 0.0) -> void:
	# hits: [sample index, value]; joins hits less than 3 frames apart into one flag, valued by its peak
	var run := []
	for h in hits + [[1 << 30, 0.0]]:
		if run.size() > 0 and h[0] - run[-1][0] > 2 and run.size() < min_len:
			run = []
		if run.size() > 0 and h[0] - run[-1][0] > 2:
			var peak = run[0]
			for x in run:
				if absf(x[1]) > absf(peak[1]):
					peak = x
			var s0: Dictionary = samples[run[0][0]]
			var sp: Dictionary = samples[peak[0]]
			flags.append({"kind": kind, "role": role, "f": sp.f, "f0": s0.f, "f1": samples[run[-1][0]].f,
				"t": sp.t, "value": peak[1], "minor": absf(peak[1]) < minor_below,
				"text": "%s %s %s" % [kind, role, _fmt(what, unit, peak[1])]})
			run = []
		if h[0] < samples.size():
			run.append(h)
			var fr: int = samples[h[0]].f
			if not marks.has(fr):
				marks[fr] = []
			marks[fr].append({"kind": kind, "role": role, "value": h[1], "minor": absf(h[1]) < minor_below,
				"text": "%s %s %s" % [kind, role, _fmt(what, unit, h[1])]})


func _analyse() -> void:
	var n := samples.size()
	if n < 3:
		return
	var tele := {}
	for i in range(1, n):
		var a: Dictionary = samples[i - 1].p
		var b: Dictionary = samples[i].p
		if a.has("hips") and b.has("hips") and a.hips.distance_to(b.hips) > 0.5:
			tele[i] = true; tele[i - 1] = true; tele[i + 1] = true
	# pops: a body part's change of speed in one frame far above what it does around that frame
	for r in bone_idx:
		var acc := []
		for i in n:
			if i == 0 or i == n - 1:
				acc.append(0.0)
			else:
				acc.append((samples[i + 1].p[r] - 2.0 * samples[i].p[r] + samples[i - 1].p[r]).length())
		var hits := []
		var floor_v: float = POP_FLOOR.get(r, 0.04)
		for i in range(1, n - 1):
			if tele.has(i):
				continue
			var med := _median(acc.slice(maxi(0, i - 8), mini(n, i + 9)))
			var lim := maxf(floor_v, float(S.pop_ratio) * maxf(med, 0.002))
			if acc[i] > lim:
				hits.append([i, acc[i] * 100.0])
		_add_runs("POP", r, hits, " cm", "%.1f", 1, floor_v * 200.0)
	# foot slide: a toe on the ground that moves sideways
	for r in ["l_toe", "r_toe"]:
		if not bone_idx.has(r):
			continue
		var hits := []
		var total := 0.0
		for i in range(1, n):
			var a: Dictionary = samples[i - 1]
			var b: Dictionary = samples[i]
			var ga: float = a.ground.get(r, NAN)
			var gb: float = b.ground.get(r, NAN)
			if is_nan(ga) or is_nan(gb) or tele.has(i):
				continue
			var pa: Vector3 = a.p[r]
			var pb: Vector3 = b.p[r]
			if pa.y - ga < float(S.plant_h) and pb.y - gb < float(S.plant_h) and absf(pb.y - pa.y) < 0.005:
				var h := Vector2(pb.x - pa.x, pb.z - pa.z).length()
				if h > float(S.slide_min):
					hits.append([i, h * 100.0]); total += h
		_add_runs("SLIDE", r, hits, " cm/frame", "%.1f", int(S.slide_frames), float(S.slide_min) * 300.0)
	# grip: the gap between the two hands while both should be on the item
	var gi := []
	var gaps := []
	for i in n:
		var s: Dictionary = samples[i]
		if s.grip and s.p.has(S.grip_a) and s.p.has(S.grip_b):
			gi.append(i); gaps.append((s.p[S.grip_a] as Vector3).distance_to(s.p[S.grip_b]))
	if gi.size() > 0:
		var med := _median(gaps)
		var hits := []
		for k in gi.size():
			if absf(gaps[k] - med) > float(S.grip_tol):
				hits.append([gi[k], (gaps[k] - med) * 100.0])
		_add_runs("GRIP", "hands", hits, " cm off the usual gap", "%.1f")
		report_lines.append("Hand gap while gripping: usual %.1f cm, range %.1f-%.1f cm over %d frames" % [med * 100,
			gaps.min() * 100, gaps.max() * 100, gaps.size()])
	# body yaw: spinning (big turn in one frame) and drifting from where he faced at the start
	var spins := []
	var drift := []
	var y0: float = samples[0].hip_yaw
	var maxd := 0.0
	for i in range(1, n):
		var dy := absf(wrapf(samples[i].hip_yaw - samples[i - 1].hip_yaw, -180.0, 180.0))
		if dy > float(S.yaw_step) and not tele.has(i):
			spins.append([i, dy])
		var d := wrapf(samples[i].hip_yaw - y0, -180.0, 180.0)
		maxd = maxf(maxd, absf(d))
		if float(S.yaw_max) > 0.0 and absf(d) > float(S.yaw_max):
			drift.append([i, d])
	_add_runs("SPIN", "body", spins, " deg in one frame", "%.0f")
	_add_runs("TURN", "body", drift, " deg from start", "%.0f")
	report_lines.append("Hips heading: turned at most %.0f deg from the first frame" % maxd)
	# clipping: a body part inside level collision
	for r in CLIP_ROLES:
		var hits := []
		for i in n:
			if r in samples[i].clip:
				hits.append([i, 1.0])
		_add_runs("CLIP", r, hits, "", "inside a wall")
	# ghost: our bones against the pack's own figure at the same clip time
	var gsum := {}
	for r in GHOST_ROLES:
		var hits := []
		var vals := []
		for i in n:
			var s: Dictionary = samples[i]
			if s.has("g") and s.g.has(r) and s.p.has(r):
				var d: float = (s.p[r] as Vector3).distance_to(s.g[r])
				vals.append(d)
				if d > float(S.ghost_tol):
					hits.append([i, d * 100.0])
		if vals.size() > 0:
			gsum[r] = vals
			_add_runs("GHOST", r, hits, " cm from the pack", "%.0f")
	var yhits := []
	for i in n:
		var s: Dictionary = samples[i]
		if s.has("g_hip_yaw") and not is_nan(s.g_hip_yaw) and not is_nan(s.hip_yaw):
			var d := wrapf(s.hip_yaw - s.g_hip_yaw, -180.0, 180.0)
			if absf(d) > float(S.ghost_yaw_tol):
				yhits.append([i, d])
	_add_runs("GHOST_YAW", "hips", yhits, " deg turned from the pack", "%.0f")
	if gsum.size() > 0:
		var parts := []
		for r in gsum:
			var v: Array = gsum[r]
			var sm := 0.0
			for x in v:
				sm += x
			parts.append("%s %.0f/%.0f" % [r, sm / v.size() * 100, v.max() * 100])
		report_lines.append("Gap to the pack figure, mean/max cm (%d frames): %s" % [gsum.values()[0].size(), ", ".join(parts)])
	_analyse_feet(tele)
	_analyse_joints(tele)
	_analyse_hold()
	if not (S.only as Array).is_empty():   # report only these kinds of flag
		flags = flags.filter(func(fl): return S.only.has(fl.kind))
		for fr in marks.keys():
			marks[fr] = marks[fr].filter(func(m): return S.only.has(m.kind))
			if marks[fr].is_empty():
				marks.erase(fr)
	_analyse_compare()
	_analyse_transitions(tele)
	flags.sort_custom(func(a, b): return _score(a) > _score(b))


## Floating: on the floor but both toes well above the ground. Sinking: a toe below the ground.
# ---------------------------------------------------------------- held object, fingers, first-person view

## Found on the first frame the held object exists (first-person arms and held items are often made at run time).
func _hold_setup() -> bool:
	var hs = _ev(e_hold_skel, null) if e_hold_skel else skel
	if not (hs is Skeleton3D):
		return false
	hskel = hs
	var hb: String = S.hold_hand
	hold_bone = bone_idx.get(hb, -1) if hskel == skel else -1
	if hold_bone < 0:
		hold_bone = hskel.find_bone(hb)
	if hold_bone < 0:
		push_error("motion_check: hold_hand not found: " + hb)
		e_hold = null
		return false
	hold_chains = Grip.finger_chains(hskel, hold_bone)
	var touch: Array = S.touch
	if touch.is_empty() and S.grip != "":
		touch = Array((load(S.grip) as Resource).get("touch_tips"))
	for c in hold_chains:
		if touch.is_empty() or touch.has(hskel.get_bone_name(c[-1])):
			hold_tips[c[-1]] = true
	if hskel != skel:   # read it when its own rig has finished posing
		hskel.skeleton_updated.connect(func(): own_hold = _hold_read())
	print("MOTION_CHECK hold hand=", hskel.get_bone_name(hold_bone), " fingers=", hold_chains.size(),
		" touching=", hold_tips.size(), " skeleton=", hskel.name)
	return true


## The held object relative to the hand, and how far each finger's last segment is from its surface.
func _hold_read() -> Dictionary:
	if e_hold == null:
		return {}
	var o = _ev(e_hold, null)
	if not (o is Node3D) or not (o as Node3D).is_inside_tree():
		return {}
	if hskel == null and not _hold_setup():
		return {}
	if o != hold_obj:
		hold_obj = o
		hold_surf = Surface.build(o)
	var hx := hskel.global_transform * hskel.get_bone_global_pose(hold_bone)
	var ox: Transform3D = (o as Node3D).global_transform
	var inv := ox.affine_inverse() * hskel.global_transform
	var gaps := {}
	for c in hold_chains:
		var seg := _finger_seg(c)
		var best := INF
		for k in 5:
			best = minf(best, hold_surf.distance(inv * seg[0].lerp(seg[1], k / 4.0)))
		gaps[c[-1]] = best - float(S.finger_radius)
	var pts := {}
	for c in hold_chains:
		pts[c[-1]] = hskel.global_transform * (_finger_seg(c)[1] as Vector3)
	return {"rel": hx.affine_inverse() * ox, "gaps": gaps, "obj": ox, "tips": pts}


func _finger_seg(chain: Array) -> Array:
	return load("res://addons/motion_check/grip/mc_curl.gd")._segment(hskel, chain, chain.size() - 1)


## First-person view: which parts come too close to the camera (clip through the near plane / the head) and which
## parts that should stay in view are off screen.
func _fp_read(p: Dictionary) -> Dictionary:
	var ci_ := cam.global_transform.affine_inverse()
	var proj := cam.get_camera_projection()
	var near := cam.near + float(S.fp_near)
	var pts := {}
	for r in S.fp_clip:
		if p.has(r):
			pts[r] = p[r]
	if own_hold.has("obj"):
		var ox: Transform3D = own_hold.obj
		pts["hold"] = ox.origin
		for t in own_hold.tips:
			pts[hskel.get_bone_name(t)] = own_hold.tips[t]
		if hold_surf and hold_surf.tris.size() > 0:   # the object's far corners
			var bb := AABB(hold_surf.tris[0], Vector3.ZERO)
			for v in hold_surf.tris:
				bb = bb.expand(v)
			for k in 8:
				pts["hold_corner%d" % k] = ox * bb.get_endpoint(k)
	var clip := []
	var off := []
	var safe := 1.0 - 2.0 * float(S.fp_safe)
	for n in pts:
		var c: Vector3 = ci_ * (pts[n] as Vector3)
		var depth := -c.z
		var v4: Vector4 = proj * Vector4(c.x, c.y, c.z, 1.0)
		var ndc := Vector2(v4.x, v4.y) / v4.w if absf(v4.w) > 1e-6 else Vector2(9, 9)
		if depth < near and ((depth > 0.0 and absf(ndc.x) < 1.1 and absf(ndc.y) < 1.1) or (depth <= 0.0 and Vector2(c.x, c.y).length() < 0.12)):
			clip.append([n, depth])
		var keep: bool = S.fp_keep.has(n) or (S.fp_keep.has("hold") and n == "hold")
		if keep and (depth <= 0.0 or absf(ndc.x) > safe or absf(ndc.y) > safe):
			off.append([n, minf(maxf(absf(ndc.x), absf(ndc.y)), 9.0) if depth > 0.0 else 9.0])
	return {"clip": clip, "off": off}


func _analyse_hold() -> void:
	var n := samples.size()
	var off := {}
	var inn := {}
	var slip := []
	var turn := []
	var ref = null
	var clip := {}
	var offs := {}
	for i in n:
		var s: Dictionary = samples[i]
		if s.has("hold"):
			var h: Dictionary = s.hold
			for t in h.gaps:
				if not hold_tips.has(t):
					continue
				var g: float = h.gaps[t]
				if g > float(S.touch_gap):
					if not off.has(t): off[t] = []
					off[t].append([i, g * 100.0])
				elif g < -float(S.touch_in):
					if not inn.has(t): inn[t] = []
					inn[t].append([i, -g * 100.0])
			var rel: Transform3D = h.rel
			if ref == null:
				ref = rel
			var dpos := (rel.origin - (ref as Transform3D).origin).length()
			var dang := rad_to_deg(rel.basis.orthonormalized().get_rotation_quaternion().angle_to(
				(ref as Transform3D).basis.orthonormalized().get_rotation_quaternion()))
			if dpos > float(S.slip_tol):
				slip.append([i, dpos * 100.0])
			if dang > float(S.slip_deg):
				turn.append([i, dang])
		else:
			ref = null
		if s.has("fp"):
			for c in s.fp.clip:
				if not clip.has(c[0]): clip[c[0]] = []
				clip[c[0]].append([i, c[1] * 100.0])
			for o in s.fp.off:
				if not offs.has(o[0]): offs[o[0]] = []
				offs[o[0]].append([i, o[1]])
	for t in off:
		_add_runs("FINGER_OFF", hskel.get_bone_name(t), off[t], " cm off the object", "%.1f", 2)
	for t in inn:
		_add_runs("FINGER_IN", hskel.get_bone_name(t), inn[t], " cm inside the object", "%.1f", 2)
	_add_runs("SLIP", "held object", slip, " cm in the hand", "moved %.1f", 2)
	_add_runs("SLIP", "held object", turn, " deg in the hand", "turned %.0f", 2)
	for k in clip:
		_add_runs("CAM_CLIP", k, clip[k], " cm from the camera", "%.0f")
	for k in offs:
		_add_runs("OFFSCREEN", k, offs[k], " (1 = screen edge)", "at %.2f", 2)


func _analyse_feet(tele: Dictionary) -> void:
	var n := samples.size()
	var fl := []
	var sk := {"l_toe": [], "r_toe": []}
	for i in n:
		var s: Dictionary = samples[i]
		var c := []
		for r in ["l_toe", "r_toe"]:
			var g: float = s.ground.get(r, NAN)
			if s.p.has(r) and not is_nan(g):
				var h: float = (s.p[r] as Vector3).y - g
				c.append(h)
				if h < -float(S.sink_h) and not tele.has(i):
					sk[r].append([i, -h * 100.0])
		if s.floor and c.size() == 2 and c.min() > float(S.float_h) and not tele.has(i):
			fl.append([i, c.min() * 100.0])
	_add_runs("FLOAT", "feet", fl, " cm above the floor", "%.0f", int(S.float_frames))
	for r in sk:
		_add_runs("SINK", r, sk[r], " cm into the floor", "%.0f", 2)


## Stretch: a limb bone longer/shorter than usual. Fold: elbow/knee closed under fold_min. Knee back: the knee
## bends the wrong way (behind the hip-ankle line, against where the foot points).
func _analyse_joints(tele: Dictionary) -> void:
	var n := samples.size()
	for seg in LIMBS:
		if not (bone_idx.has(seg[0]) and bone_idx.has(seg[1])):
			continue
		var lens := []
		for i in n:
			lens.append((samples[i].p[seg[0]] as Vector3).distance_to(samples[i].p[seg[1]]))
		var med := _median(lens)
		var hits := []
		for i in n:
			var d: float = (lens[i] - med) / maxf(med, 0.001)
			if absf(d) > float(S.stretch_tol) and not tele.has(i):
				hits.append([i, d * 100.0])
		_add_runs("STRETCH", seg[0] + ">" + seg[1].get_slice("_", 1), hits, "% length", "%.0f", 2)
	for j in JOINTS:
		if not (bone_idx.has(j[0]) and bone_idx.has(j[1]) and bone_idx.has(j[2])):
			continue
		var hits := []
		var back := []
		for i in n:
			var p: Dictionary = samples[i].p
			var a: Vector3 = p[j[0]] - p[j[1]]
			var b: Vector3 = p[j[2]] - p[j[1]]
			var ang := rad_to_deg(a.angle_to(b))
			if ang < float(S.fold_min):
				hits.append([i, ang])
			if j[1].ends_with("calf"):
				var side: String = j[1].left(2)
				if p.has(side + "toe") and p.has(side + "foot"):
					var fwd: Vector3 = p[side + "toe"] - p[side + "foot"]
					fwd.y = 0
					var hip: Vector3 = p[j[0]]
					var ank: Vector3 = p[j[2]]
					var axis := (ank - hip).normalized()
					var off: Vector3 = (p[j[1]] - hip) - axis * (p[j[1]] - hip).dot(axis)
					var d := off.dot(fwd.normalized()) if fwd.length() > 0.01 else 0.0
					if d < -float(S.knee_back):
						back.append([i, -d * 100.0])
		_add_runs("FOLD", j[1], hits, " deg", "closed to %.0f", 2)
		_add_runs("KNEE_BACK", j[1], back, " cm the wrong way", "%.0f", 2)


## A/B: our run against run B (compare=), frame by frame from mark, in his own space. With mirror=true, B is the
## other side's run mirrored, so this is the left vs right check.
func _analyse_compare() -> void:
	if cmp.is_empty():
		return
	var sum := {}
	for r in GHOST_ROLES + ["hips"]:
		var hits := []
		var vals := []
		for i in samples.size():
			var s: Dictionary = samples[i]
			if s.has("b") and s.b.has(r) and s.p.has(r):
				var d: float = (s.p[r] as Vector3).distance_to(s.b[r])
				vals.append(d)
				if d > float(S.diff_tol):
					hits.append([i, d * 100.0])
		if vals.size() > 0:
			sum[r] = vals
		_add_runs("DIFF", r, hits, " cm from run B", "%.0f", 2)
	var parts := []
	for r in sum:
		var v: Array = sum[r]
		var t := 0.0
		for x in v:
			t += x
		parts.append("%s %.0f/%.0f" % [r, t / v.size() * 100, v.max() * 100])
	report_lines.append("%s vs %s, mean/max cm: %s" % ["Mirrored" if bool(S.mirror) else "Run B", str(S.compare).get_base_dir().get_file(),
		", ".join(parts)])


## Transitions: every change of `state`, with the biggest one-frame jump of any part just around it.
func _analyse_transitions(tele: Dictionary) -> void:
	var n := samples.size()
	for i in range(1, n):
		var a: String = samples[i - 1].state
		var b: String = samples[i].state
		if a == b:
			continue
		var best := 0.0
		var role := ""
		for k in range(maxi(1, i - 2), mini(n - 1, i + 5)):
			if tele.has(k):
				continue
			for r in samples[k].p:
				if not (samples[k - 1].p.has(r) and samples[k + 1].p.has(r)):
					continue
				var acc: float = (samples[k + 1].p[r] - 2.0 * samples[k].p[r] + samples[k - 1].p[r]).length()
				var rel := acc / float(POP_FLOOR.get(r, 0.04))
				if rel > best:
					best = rel
					role = r
		var jump := best * float(POP_FLOOR.get(role, 0.04)) * 100.0
		transitions.append({"f": samples[i].f, "t": samples[i].t, "from": a, "to": b, "jump": jump, "role": role,
			"bad": best > 2.0})
	if transitions.size() > 0:
		var bad := transitions.filter(func(t): return t.bad).size()
		report_lines.append("Transitions: %d, %d with a jump over twice the pop floor" % [transitions.size(), bad])


func _score(fl: Dictionary) -> float:
	var w := {"POP": 1.0, "SLIDE": 2.0, "GRIP": 1.0, "SPIN": 0.5, "TURN": 0.2, "CLIP": 8.0, "GHOST": 0.5, "GHOST_YAW": 0.3,
		"FLOAT": 1.0, "SINK": 1.5, "STRETCH": 0.5, "FOLD": 0.3, "KNEE_BACK": 3.0, "DIFF": 0.5}
	return absf(fl.value) * float(w.get(fl.kind, 1.0))


# ---------------------------------------------------------------- strip + report

func _load_refs() -> void:
	if S.refs == "":
		return
	var dir := DirAccess.open(S.refs)
	if dir == null:
		return
	for fn in dir.get_files():
		var ext := fn.get_extension().to_lower()
		if ext in ["png", "jpg", "jpeg", "webp"] and refs.size() < 4:
			var img := Image.load_from_file(ProjectSettings.globalize_path(S.refs.path_join(fn)))
			if img:
				refs.append(img)
	var np: String = S.refs.path_join("notes.md")
	if FileAccess.file_exists(np):
		notes = FileAccess.get_file_as_string(np).strip_edges()


func _compose() -> void:
	var frames := shots.keys()
	frames.sort()
	var step := maxi(1, ceili(frames.size() / float(S.max_tiles)))
	var pick := []
	for i in range(0, frames.size(), step):
		pick.append(frames[i])
	var cols := mini(int(S.cols), maxi(1, pick.size()))
	var tw := int(S.tile_w)
	var th := int(tw * 9.0 / 16.0)
	if pick.size() > 0:
		th = int(tw * shots[pick[0]].get_height() / float(shots[pick[0]].get_width()))
	var head := 96
	var ref_h := th if refs.size() > 0 else 0
	var rows := ceili(pick.size() / float(cols))
	var pad := 6
	var W := cols * (tw + pad) + pad
	var actions := []
	for sm in samples:
		for k in sm.keys:
			if not k in actions:
				actions.append(k)
	var graph_h := (190 + 18 * actions.size() + 30) if bool(S.graph) and samples.size() > 2 else 0
	var H := head + (ref_h + pad if ref_h > 0 else 0) + rows * (th + pad) + pad + graph_h + 34
	strip_vp = SubViewport.new()
	strip_vp.size = Vector2i(W, H)
	strip_vp.disable_3d = true
	strip_vp.transparent_bg = false
	strip_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(strip_vp)
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.09, 0.1)
	bg.size = Vector2(W, H)
	strip_vp.add_child(bg)
	var counts := {}
	for fl in flags:
		counts[fl.kind] = int(counts.get(fl.kind, 0)) + 1
	var ctext := []
	for k in counts:
		ctext.append("%s %d" % [k, counts[k]])
	_text(strip_vp, Vector2(pad, 6), "%s   frames %d-%d   %s" % [S.name, samples[0].f if samples.size() else 0,
		samples[-1].f if samples.size() else 0, "no flags" if ctext.is_empty() else "flags: " + ", ".join(ctext)], 26,
		Color.WHITE if ctext.is_empty() else Color(1, 0.55, 0.5))
	var sub := "cyan = our skeleton (faint = earlier frames), coloured lines = trails" + \
		("   yellow = pack figure at the same clip time" if ghost else "") + ("   magenta = run B" if cmp_lines else "") + \
		"   red frame = something measured wrong there, orange = minor (see report)"
	if notes != "":
		sub += "\nnotes: " + notes.get_slice("\n", 0).left(160)
	_text(strip_vp, Vector2(pad, 40), sub, 17, Color(0.8, 0.8, 0.8))
	var y := head
	if ref_h > 0:
		var x := pad
		for img in refs:
			var r: Image = img.duplicate()
			var w := int(r.get_width() * ref_h / float(r.get_height()))
			r.resize(w, ref_h, Image.INTERPOLATE_BILINEAR)
			_tex(strip_vp, Vector2(x, y), r, Vector2(w, ref_h))
			_text(strip_vp, Vector2(x + 6, y + 4), "REFERENCE", 18, Color(0.6, 1, 0.6))
			x += w + pad
		y += ref_h + pad
	for k in pick.size():
		var fr: int = pick[k]
		var x := pad + (k % cols) * (tw + pad)
		var ty := y + (k / cols) * (th + pad)
		# what was measured on the frames this tile stands for: the worst value of each kind+part
		var half := maxi(1, (step * int(S.every)) / 2)
		var best := {}
		for g in range(fr - half, fr + half + 1):
			for m in marks.get(g, []):
				var key: String = m.kind + m.role
				if not best.has(key) or _score(m) > _score(best[key]):
					best[key] = m
		var mine := best.values()
		mine.sort_custom(func(a, b): return _score(a) > _score(b))
		if mine.size() > 0:
			var major := mine.filter(func(m): return not m.minor).size() > 0
			var border := ColorRect.new()
			border.color = Color(0.95, 0.15, 0.15) if major else Color(0.95, 0.6, 0.1)
			border.position = Vector2(x - 4, ty - 4)
			border.size = Vector2(tw + 8, th + 8)
			strip_vp.add_child(border)
		_tex(strip_vp, Vector2(x, ty), shots[fr], Vector2(tw, th))
		if mine.size() > 0:
			var lines := []
			for fl in mine.slice(0, 3):
				lines.append(fl.text + ("  (minor)" if fl.minor else ""))
			var box := ColorRect.new()
			box.color = Color(0, 0, 0, 0.7)
			box.position = Vector2(x, ty + th - 22 * lines.size() - 6)
			box.size = Vector2(tw, 22 * lines.size() + 6)
			strip_vp.add_child(box)
			_text(strip_vp, box.position + Vector2(6, 2), "\n".join(lines), 16, Color(1, 0.6, 0.55))
	if graph_h > 0:
		_graph(Rect2(pad, y + rows * (th + pad) + 8, W - 2 * pad, 190), actions)
	_text(strip_vp, Vector2(pad, H - 30), "Motion Check  |  every %d frames  |  %s" % [int(S.every) * step,
		Time.get_datetime_string_from_system(false, true)], 16, Color(0.6, 0.6, 0.6))
	compose_wait = 3


## Speed of hips, head, hands and toes (cm per frame) across the run, red lines at flagged frames, and a bar per
## input action showing when it was held (button mash patterns line up with what the body did).
func _graph(r: Rect2, actions: Array) -> void:
	var n := samples.size()
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.13, 0.15)
	bg.position = r.position
	bg.size = r.size + Vector2(0, 18 * actions.size() + 26)
	strip_vp.add_child(bg)
	var sx := func(i: int) -> float: return r.position.x + 70 + (r.size.x - 80) * i / float(maxi(1, n - 1))
	var speeds := {}
	var top := 1.0
	for role in GRAPH_ROLES:
		if not bone_idx.has(role):
			continue
		var v := [0.0]
		for i in range(1, n):
			v.append((samples[i].p[role] as Vector3).distance_to(samples[i - 1].p[role]) * 100.0)
		speeds[role] = v
		var srt := v.duplicate()
		srt.sort()
		top = maxf(top, srt[int(srt.size() * 0.98)] * 1.15)
	for fl in flags:
		if fl.minor:
			continue
		for i in n:
			if samples[i].f == fl.f:
				var ln := Line2D.new()
				ln.width = 1.5
				ln.default_color = Color(1, 0.2, 0.2, 0.5)
				ln.points = PackedVector2Array([Vector2(sx.call(i), r.position.y + 4), Vector2(sx.call(i), r.end.y - 4)])
				strip_vp.add_child(ln)
				break
	var lx := r.position.x + 74
	for role in speeds:
		var ln := Line2D.new()
		ln.width = 2.0
		ln.default_color = GRAPH_ROLES[role]
		var pts := PackedVector2Array()
		for i in n:
			pts.append(Vector2(sx.call(i), r.end.y - 6 - (r.size.y - 30) * minf(speeds[role][i] / top, 1.0)))
		ln.points = pts
		strip_vp.add_child(ln)
		_text(strip_vp, Vector2(lx, r.position.y + 2), role, 15, GRAPH_ROLES[role])
		lx += 80
	_text(strip_vp, Vector2(r.position.x + 4, r.position.y + 2), "speed", 15, Color(0.7, 0.7, 0.7))
	_text(strip_vp, Vector2(r.position.x + 4, r.position.y + 22), "%.0f cm/f" % top, 13, Color(0.6, 0.6, 0.6))
	for k in 9:
		var i := int((n - 1) * k / 8.0)
		_text(strip_vp, Vector2(sx.call(i) - 14, r.end.y + 2), "f%d" % samples[i].f, 12, Color(0.55, 0.55, 0.55))
	var ky := r.end.y + 22
	var cols := [Color(0.4, 0.8, 1), Color(1, 0.7, 0.3), Color(0.6, 1, 0.5), Color(1, 0.5, 0.8)]
	for a in actions.size():
		_text(strip_vp, Vector2(r.position.x + 4, ky - 2), str(actions[a]), 13, cols[a % 4])
		var i0 := -1
		for i in n + 1:
			var on: bool = i < n and actions[a] in samples[i].keys
			if on and i0 < 0:
				i0 = i
			elif not on and i0 >= 0:
				var bar := ColorRect.new()
				bar.color = cols[a % 4]
				bar.position = Vector2(sx.call(i0), ky)
				bar.size = Vector2(maxf(2.0, sx.call(i - 1) - sx.call(i0)), 12)
				strip_vp.add_child(bar)
				i0 = -1
		ky += 18


func _text(parent: Node, at: Vector2, s: String, size: int, col: Color) -> void:
	var l := Label.new()
	l.text = s
	l.position = at
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	parent.add_child(l)


func _tex(parent: Node, at: Vector2, img: Image, sz: Vector2) -> void:
	var t := TextureRect.new()
	t.texture = ImageTexture.create_from_image(img)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.position = at
	t.size = sz
	parent.add_child(t)


func _process(_d: float) -> bool:
	if nopix and not ending:
		_pre_draw()   # headless never draws, so frame_pre_draw never fires: sample here (one frame behind, same for all)
	if compose_wait < 0:
		return false
	compose_wait -= 1
	if compose_wait > 0:
		return false
	var out: String = S.out.path_join(S.name)
	DirAccess.make_dir_recursive_absolute(out)
	var strip := out.path_join("strip.png")
	if strip_vp:
		strip_vp.get_texture().get_image().save_png(strip)
	if flags.size() > 0 and shots.size() > 0:
		var worst: Dictionary = flags[0]
		var best_f := -1
		for fr in shots:
			if best_f < 0 or absi(fr - worst.f) < absi(best_f - worst.f):
				best_f = fr
		if best_f >= 0:
			shots[best_f].save_png(out.path_join("worst.png"))
	verdict = Report.judge(flags, S.fail_on, S.expect)
	for e in _exprs:
		if e.has_meta(&"failed") and not e.has_meta(&"ok"):
			broken.append("Setting expression never worked, " + str(e.get_meta(&"failed")))
	for m in _log.lines():
		broken.append("SCRIPT ERROR: " + m)
	if bool(S.expect_broken):   # self-test: the run is meant to be caught as broken
		verdict = [not broken.is_empty(), [] if not broken.is_empty() else ["expected a broken run, found nothing wrong"]]
		print("MOTION_CHECK broken lines: ", broken)
	elif not broken.is_empty():   # the run itself can't be trusted: fail whatever the rules say
		verdict = [false, ["broken run: " + "; ".join(broken)] + Array(verdict[1])]
		report_lines.push_front("BROKEN RUN, results can't be trusted:\n  " + "\n  ".join(broken))
	_write_report(out, strip)
	if bool(S.html):
		var rp := []
		for i in refs.size():
			(refs[i] as Image).save_png(out.path_join("ref_%d.png" % i))
			rp.append("ref_%d.png" % i)
		var st := ""
		for k in S:
			st += "%s = %s\n" % [k, var_to_str(S[k])]
		Report.html(out, {"name": S.name, "passed": verdict[0], "why": verdict[1], "has_rules": not (S.fail_on.is_empty() and S.expect.is_empty() and broken.is_empty()),
			"what": "%d frames from f%d, camera %s, ghost %s" % [samples.size(), samples[0].f if samples.size() else 0,
				S.camera, S.ghost_fbx.get_file() if S.ghost_fbx != "" else "none"],
			"notes": notes, "refs": rp, "summary": report_lines, "transitions": transitions, "flags": flags, "settings": st})
	if not (S.fail_on.is_empty() and S.expect.is_empty()) or not broken.is_empty() or bool(S.expect_broken):
		print("MOTION_CHECK ", "PASS" if verdict[0] else "FAIL " + ", ".join(verdict[1]))
	quit(0 if verdict[0] else 1)
	return true


func _write_report(out: String, strip: String) -> void:
	var L := []
	L.append("Motion check: %s" % S.name)
	L.append("Frames %d-%d (%d), camera %s, ghost %s" % [samples[0].f if samples.size() else 0,
		samples[-1].f if samples.size() else 0, samples.size(), S.camera if S.camera != "" else "level default",
		S.ghost_fbx.get_file() if S.ghost_fbx != "" else "none"])
	if notes != "":
		L.append("Notes for this move:\n  " + notes.replace("\n", "\n  "))
	var counts := {}
	for fl in flags:
		counts[fl.kind] = int(counts.get(fl.kind, 0)) + 1
	L.append("Flags: " + (str(counts) if counts.size() else "none"))
	for s in report_lines:
		L.append(s)
	if not (S.fail_on.is_empty() and S.expect.is_empty()):
		L.append("Rules: " + ("PASS" if verdict[0] else "FAIL: " + ", ".join(verdict[1])))
	if transitions.size() > 0:
		L.append("Transitions (frame, from -> to, biggest jump):")
		for t in transitions:
			L.append("  f %d (%+.2f s)  %s -> %s  %.1f cm %s%s" % [t.f, t.t, t.from, t.to, t.jump, t.role, "  << BAD" if t.bad else ""])
	L.append("Worst first:")
	for fl in flags.slice(0, 20):
		var span: String = "" if fl.f0 == fl.f1 else " (frames %d-%d)" % [fl.f0, fl.f1]
		L.append("  f %d (%+.2f s)%s  %s" % [fl.f, fl.t, span, fl.text])
	if strip_vp:
		L.append("Strip: " + ProjectSettings.globalize_path(strip))
	var txt := "\n".join(L)
	var fa := FileAccess.open(out.path_join("report.txt"), FileAccess.WRITE)
	fa.store_string(txt + "\n")
	fa.close()
	var js := FileAccess.open(out.path_join("report.json"), FileAccess.WRITE)
	var track := []
	for sm in samples:
		var pp := {}
		for r in sm.lp:
			var v: Vector3 = sm.lp[r]
			pp[r] = [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]
		track.append({"f": sm.f - mark_f, "state": sm.state, "p": pp})
	js.store_string(JSON.stringify({"name": S.name, "frames": samples.size(), "counts": counts, "passed": verdict[0],
		"fail_reasons": verdict[1], "flags": flags, "transitions": transitions, "summary": report_lines,
		"track": track}, " "))
	js.close()
	print(txt)
	print("MOTION_CHECK done ", ProjectSettings.globalize_path(out))
