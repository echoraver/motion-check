extends CharacterBody3D
## Test dummy player: walks while "walk" is held, raises its arms while "aim" is held.
## smooth_aim = true: letting go halfway reverses the raise from right there (the right way).
## smooth_aim = false: it snaps to the other clip at once (the bug the tests must catch).
## speed_scale < 1 moves the body slower than the stride, so the feet slide (another planted bug).

const Rig := preload("res://demo/dummy_rig.gd")

var smooth_aim := true
var bad_pose := false      # raise the arms to the sides (aim_in_wrong) instead of forward
var speed_scale := 1.0
var rig: Node3D
var anim: AnimationPlayer
var _aiming := false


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
