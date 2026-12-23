@tool
class_name MCGripHand
extends SkeletonModifier3D
## Puts a saved grip (MCGripPose) on the hand every frame, over whatever clip is playing, and keeps the held object in
## the palm. Add it as a child of the Skeleton3D, after the AnimationPlayer/Tree. Only the finger bones change.
## Cheap: a handful of rotations a frame, no physics. Looks only: nothing here needs to go over the network.

@export var grip: Resource   ## an MCGripPose (.tres); typed loosely so it works before the editor has registered the class
@export var object: NodePath          ## the held object; left empty, only the fingers are posed
@export var move_object := true       ## place the object in the hand each frame (off if something else parents it)
@export_range(0.0, 1.0) var weight := 1.0


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or grip == null:
		return
	grip.apply(sk, weight * influence)
	if move_object and not object.is_empty():
		var o := get_node_or_null(object) as Node3D
		if o:
			o.global_transform = grip.object_global(sk)
