extends Node3D
## Test flashlight, made in code: a 20 cm body along -Z (lens forward) and a wider head. Everything here is the repo's
## own (MIT).


func _init() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.12, 0.14)
	mat.metallic = 0.6
	mat.roughness = 0.4
	_part(0.018, 0.2, 0.0, mat)
	_part(0.024, 0.04, -0.115, mat)


func _part(radius: float, length: float, z: float, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 24
	mi.mesh = cm
	mi.material_override = mat
	mi.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(0, 0, z))
	add_child(mi)
