extends Node3D
## Demo level, made in code: a floor, a wall to take cover at, a sun and a sky. Everything here is the repo's own (MIT).


func _init() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(40, 1, 40), Color(0.55, 0.57, 0.6))
	_box(Vector3(0, 1.1, -6), Vector3(4, 2.2, 0.4), Color(0.75, 0.75, 0.78))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	env.environment.sky.sky_material = ProceduralSkyMaterial.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	add_child(env)


func _box(at: Vector3, size: Vector3, col: Color) -> void:
	var body := StaticBody3D.new()
	body.position = at
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	(cs.shape as BoxShape3D).size = size
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	(mi.mesh as BoxMesh).size = size
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	mi.material_override = m
	body.add_child(mi)
	add_child(body)
