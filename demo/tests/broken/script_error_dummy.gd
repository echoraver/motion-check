extends "res://demo/test_dummy.gd"
## Planted bug for the broken_script test: a script error every physics frame (like a character script that
## half-works). Motion Check must fail the run, not print PASS with no flags.

func _physics_process(delta: float) -> void:
	super(delta)
	var n: Node = null
	n.get_name()
