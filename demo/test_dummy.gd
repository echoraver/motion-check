extends CharacterBody3D
## Test dummy player: walks while "walk" is held, raises its arms while "aim" is held.
## smooth_aim = true: letting go halfway reverses the raise from right there (the right way).
## smooth_aim = false: it snaps to the other clip at once (the bug the tests must catch).
## speed_scale < 1 moves the body slower than the stride, so the feet slide (another planted bug).

const Rig := preload("res://demo/dummy_rig.gd")
const Light := preload("res://demo/flashlight.gd")
const GripHand := preload("res://addons/motion_check/grip/mc_grip_hand.gd")

var smooth_aim := true
var bad_pose := false      # raise the arms to the sides (aim_in_wrong) instead of forward
var speed_scale := 1.0
var rig: Node3D
var anim: AnimationPlayer
var _aiming := false
var light: Node3D            # the held flashlight, after hold()
var _lag := false
var head_cam: Camera3D       # first-person camera on the head (Rig/Skeleton/HeadCam/Camera3D)


func _init() -> void:
	rig = Rig.new()
	rig.name = "Rig"
	add_child(rig)
	anim = rig.anim
	var cs := CollisionShape3D.new()
	cs.shape = CapsuleShape3D.new()
	(cs.shape as CapsuleShape3D).radius = 0.3
	(cs.shape as CapsuleShape3D).height = 1.8
	cs.position.y = 0.9
	add_child(cs)
	var hc := BoneAttachment3D.new()
	hc.name = "HeadCam"
	hc.bone_name = "Head"
	rig.skel.add_child(hc)
	head_cam = Camera3D.new()
	head_cam.name = "Camera3D"
	head_cam.fov = 75
	head_cam.near = 0.05
	head_cam.position = Vector3(0, 0.08, -0.1)
	hc.add_child(head_cam)
	for a in ["walk", "aim"]:   # standalone use (the repo's project.godot has them too)
		if not InputMap.has_action(a):
			InputMap.add_action(a)


func _ready() -> void:
	anim.play("idle")


func play_clip(n: String) -> void:
	anim.play(n)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	var walking := Input.is_action_pressed("walk")
	var v := -global_basis.z * Rig.WALK_SPEED * speed_scale if walking else Vector3.ZERO
	velocity.x = v.x
	velocity.z = v.z
	move_and_slide()
	var aim := Input.is_action_pressed("aim")
	var sfx := "_wrong" if bad_pose else ""
	var raise := "aim_in" + sfx
	if aim and not _aiming:
		_aiming = true
		if smooth_aim and anim.current_animation == "aim_out" + sfx:
			var p := anim.current_animation_position / anim.current_animation_length
			anim.play(raise, 0.12)   # same pose, so the short blend only softens the change of direction
			anim.seek((1.0 - p) * anim.current_animation_length, true)   # reverse from where it is
		else:
			anim.play(raise, 0.15 if smooth_aim else 0.0)
	elif not aim and _aiming:
		_aiming = false
		if smooth_aim and anim.current_animation == raise:
			var p := anim.current_animation_position / anim.current_animation_length
			anim.play("aim_out" + sfx, 0.12)
			anim.seek((1.0 - p) * anim.current_animation_length, true)
		else:
			anim.play("aim_out" + sfx, 0.15 if smooth_aim else 0.0)
	elif aim and anim.current_animation == "":
		anim.play("aim_hold" + sfx)
	elif not aim and not _aiming and anim.current_animation == "" :
		anim.play("walk" if walking else "idle")
	elif not _aiming and walking and anim.current_animation == "idle":
		anim.play("walk", 0.2)
	elif not walking and anim.current_animation == "walk":
		anim.play("idle", 0.2)


## Hold the test flashlight in the right hand with the saved grip (demo/grips/flashlight.tres).
## bug = "off": the light sits 3 cm off the palm (fingers float). bug = "lag": the light trails the hand (slips).
func hold(bug := "") -> void:
	var grip = load("res://demo/grips/flashlight.tres").duplicate()
	if bug == "off":
		grip.object_offset = grip.object_offset.translated_local(Vector3(-0.03, 0, 0))
	light = Light.new()
	light.name = "Light"
	light.top_level = true
	add_child(light)
	var gh := GripHand.new()
	gh.name = "Grip"
	gh.grip = grip
	gh.object = gh.get_path_to(light) if gh.is_inside_tree() else NodePath("../../../Light")
	gh.move_object = bug != "lag"
	rig.skel.add_child(gh)
	gh.object = gh.get_path_to(light)
	_lag = bug == "lag"


## Move the first-person camera forward (and down) from the eyes, to plant a camera-clipping bug.
func cam_forward(z: float, down := 0.0) -> void:
	head_cam.position = Vector3(0, 0.08 - down, -z)


func _process(_d: float) -> void:
	if _lag and light:   # the bug: the light eases after the hand instead of being held
		var grip: Resource = (rig.skel.get_node("Grip") as Node).get("grip")
		var tgt: Transform3D = grip.object_global(rig.skel)
		light.global_transform = light.global_transform.interpolate_with(tgt, 0.2)
