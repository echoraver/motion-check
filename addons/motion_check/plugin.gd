@tool
extends EditorPlugin
## Motion Check dock: lists the configs in a folder, runs one in its own Godot process and shows the strip + report.

const RUNNER_KEY := "motion_check/runner"   # editor setting: a command to put in front of Godot (e.g. a hidden-window wrapper)
const DIR_KEY := "motion_check/config_folder"

var dock: VBoxContainer
var folder: LineEdit
var runner: LineEdit
var list: ItemList
var status: Label
var pic: TextureRect
var text: TextEdit
var pid := -1
var running_cfg := ""
var timer: Timer


func _enter_tree() -> void:
	var es := EditorInterface.get_editor_settings()
	if not es.has_setting(RUNNER_KEY):
		es.set_setting(RUNNER_KEY, "")
	if not es.has_setting(DIR_KEY):
		es.set_setting(DIR_KEY, "res://")
	dock = VBoxContainer.new()
	dock.name = "Motion Check"
	var row := HBoxContainer.new()
	folder = LineEdit.new()
	folder.text = es.get_setting(DIR_KEY)
	folder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	folder.tooltip_text = "Folder with motion check .cfg files (searched with its subfolders)"
	row.add_child(folder)
	var scan := Button.new()
	scan.text = "Find"
	scan.pressed.connect(_scan)
	row.add_child(scan)
	dock.add_child(row)
	runner = LineEdit.new()
	runner.placeholder_text = "Optional wrapper, e.g. xvfb-run {godot}  ({godot} = this Godot; res:// paths work)"
	runner.text = es.get_setting(RUNNER_KEY)
	runner.text_changed.connect(func(t): es.set_setting(RUNNER_KEY, t))
	dock.add_child(runner)
	list = ItemList.new()
	list.custom_minimum_size = Vector2(0, 120)
	list.item_activated.connect(func(_i): _run())
	list.item_selected.connect(func(i): _show(list.get_item_metadata(i)))
	dock.add_child(list)
	var row2 := HBoxContainer.new()
	var run := Button.new()
	run.text = "Run"
	run.pressed.connect(_run)
	row2.add_child(run)
	var html := Button.new()
	html.text = "Open report"
	html.pressed.connect(_open_html)
	row2.add_child(html)
	status = Label.new()
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(status)
	dock.add_child(row2)
	pic = TextureRect.new()
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.custom_minimum_size = Vector2(0, 260)
	pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dock.add_child(pic)
	text = TextEdit.new()
	text.editable = false
	text.custom_minimum_size = Vector2(0, 160)
	dock.add_child(text)
	timer = Timer.new()
	timer.wait_time = 1.0
	timer.timeout.connect(_poll)
	dock.add_child(timer)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock)
	_scan()


func _exit_tree() -> void:
	remove_control_from_docks(dock)
	dock.queue_free()


func _scan() -> void:
	EditorInterface.get_editor_settings().set_setting(DIR_KEY, folder.text)
	list.clear()
	var found := []
	_walk(folder.text, found, 0)
	for p in found:
		list.add_item(p.get_file().get_basename())
		list.set_item_metadata(list.item_count - 1, p)
		list.set_item_tooltip(list.item_count - 1, p)
	status.text = "%d configs" % found.size()


func _walk(dir: String, out: Array, depth: int) -> void:
	var d := DirAccess.open(dir)
	if d == null or depth > 8:
		return
	for fn in d.get_files():
		if fn.ends_with(".cfg"):
			var t := FileAccess.get_file_as_string(dir.path_join(fn))
			if t.contains("character=") and t.contains("input="):
				out.append(dir.path_join(fn))
	for sub in d.get_directories():
		if not sub.begins_with(".") and not sub.begins_with("_") and sub != "addons":
			_walk(dir.path_join(sub), out, depth + 1)


func _out_dir(cfg: String) -> String:
	var cf := ConfigFile.new()
	cf.load(cfg)
	var out := "user://motion_check"
	var name := "check"
	for sec in cf.get_sections():
		out = cf.get_value(sec, "out", out)
		name = cf.get_value(sec, "name", name)
	return out.path_join(name)


func _show(cfg: String) -> void:
	var od := _out_dir(cfg)
	var sp := ProjectSettings.globalize_path(od.path_join("strip.png"))
	pic.texture = ImageTexture.create_from_image(Image.load_from_file(sp)) if FileAccess.file_exists(sp) else null
	var rp := od.path_join("report.txt")
	text.text = FileAccess.get_file_as_string(rp) if FileAccess.file_exists(rp) else "(not run yet)"


func _run() -> void:
	var sel := list.get_selected_items()
	if sel.is_empty() or pid > 0:
		return
	running_cfg = list.get_item_metadata(sel[0])
	var args := PackedStringArray(["--path", ProjectSettings.globalize_path("res://"), "--audio-driver", "Dummy",
		"--resolution", "1280x720", "--fixed-fps", "60", "--script", "res://addons/motion_check/motion_check.gd", "--",
		"config=" + running_cfg])
	var exe := OS.get_executable_path()
	var pre := runner.text.strip_edges()
	if pre != "":   # {godot} = this Godot; res:// paths become real paths
		var parts := PackedStringArray()
		for w in pre.split(" ", false):
			parts.append(exe if w == "{godot}" else (ProjectSettings.globalize_path(w) if w.begins_with("res://") else w))
		args = parts.slice(1) + args
		exe = parts[0]
	pid = OS.create_process(exe, args)
	status.text = "running %s..." % running_cfg.get_file() if pid > 0 else "could not start"
	if pid > 0:
		timer.start()


func _poll() -> void:
	if pid > 0 and OS.is_process_running(pid):
		return
	timer.stop()
	pid = -1
	status.text = "done: " + running_cfg.get_file()
	_show(running_cfg)


func _open_html() -> void:
	var sel := list.get_selected_items()
	if sel.size() > 0:
		OS.shell_open(ProjectSettings.globalize_path(_out_dir(list.get_item_metadata(sel[0])).path_join("report.html")))
