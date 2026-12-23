extends SceneTree
## Runs every config in res://demo/tests with Motion Check, numbers only (no window, no GPU), and checks each one
## passes its rules: clean moves must flag nothing, and every planted glitch must be caught.
##   godot --headless --path . --script res://demo/run_tests.gd
## Exit code = number of failed tests.


func _initialize() -> void:
	var dir := "res://demo/tests"
	var fails := 0
	var names := []
	for fn in DirAccess.get_files_at(dir):
		if fn.ends_with(".cfg"):
			names.append(fn)
	names.sort()
	for fn in names:
		var out := []
		var code := OS.execute(OS.get_executable_path(), PackedStringArray(["--headless", "--path",
			ProjectSettings.globalize_path("res://"), "--fixed-fps", "60", "--script",
			"res://addons/motion_check/motion_check.gd", "--", "config=" + dir.path_join(fn)]), out, true)
		var verdict := "?"
		for line in "\n".join(out).split("\n"):
			if line.begins_with("MOTION_CHECK PASS") or line.begins_with("MOTION_CHECK FAIL"):
				verdict = line.substr(13)
		print("%-28s %s" % [fn.get_basename(), verdict if code == 0 else "FAILED (exit %d) %s" % [code, verdict]])
		if code != 0:
			fails += 1
	print("%d of %d tests passed" % [names.size() - fails, names.size()])
	quit(fails)
