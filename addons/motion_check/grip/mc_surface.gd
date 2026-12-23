extends RefCounted
## Signed distance from a point to the meshes under a node (positive = outside, negative = inside), in that node's own
## space. Built once per object; a small grid keeps each query to the triangles near the point. Used by the finger
## contact check and by auto-curl.

var tris := PackedVector3Array()   # 3 corners per triangle
var norms := PackedVector3Array()  # outward face normal per triangle
var grid := {}                     # Vector3i cell -> PackedInt32Array of triangle numbers
var cell := 0.02
var reach := 2                     # cells searched around a point; further than this counts as "far"


## root: the held object. Every MeshInstance3D under it (and itself) counts, placed relative to root.
static func build(root: Node3D, cell_size := 0.02):
	var s = load("res://addons/motion_check/grip/mc_surface.gd").new()
	s.cell = cell_size
	var stack: Array[Node] = [root]
	while stack.size() > 0:
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			s._add_mesh((n as MeshInstance3D).mesh, _relative(root, n as Node3D))
	s._index()
	return s


static func _relative(root: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D()
	var x: Node = n
	while x and x != root:
		if x is Node3D:
			xf = (x as Node3D).transform * xf
		x = x.get_parent()
	return xf


func _add_mesh(m: Mesh, xf: Transform3D) -> void:
	for si in m.get_surface_count():
		var arr := m.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nv = arr[Mesh.ARRAY_NORMAL]
		var idx = arr[Mesh.ARRAY_INDEX]
		var count: int = idx.size() if idx != null and idx.size() > 0 else v.size()
		for t in range(0, count - 2, 3):
			var i0: int = idx[t] if idx != null and idx.size() > 0 else t
			var i1: int = idx[t + 1] if idx != null and idx.size() > 0 else t + 1
			var i2: int = idx[t + 2] if idx != null and idx.size() > 0 else t + 2
			var a := xf * v[i0]
			var b := xf * v[i1]
			var c := xf * v[i2]
			var n := (b - a).cross(c - a)
			if n.length_squared() < 1e-14:
				continue
			n = n.normalized()
			if nv != null and (nv as PackedVector3Array).size() > i0:   # agree with the mesh's own normals
				var vn: Vector3 = xf.basis * (nv[i0] + nv[i1] + nv[i2])
				if vn.dot(n) < 0.0:
					n = -n
			tris.append_array([a, b, c])
			norms.append(n)


func _index() -> void:
	for t in norms.size():
		var a := tris[t * 3]
		var bb := AABB(a, Vector3.ZERO).expand(tris[t * 3 + 1]).expand(tris[t * 3 + 2])
		var lo := _cell(bb.position)
		var hi := _cell(bb.end)
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for z in range(lo.z, hi.z + 1):
					var k := Vector3i(x, y, z)
					if not grid.has(k):
						grid[k] = PackedInt32Array()
					grid[k].append(t)


func _cell(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / cell), floori(p.y / cell), floori(p.z / cell))


## [signed distance, closest point]. Far points give [far_distance(), point itself].
func query(p: Vector3) -> Array:
	var c := _cell(p)
	var best := INF
	var best_p := p
	var best_t := -1
	var seen := {}
	for x in range(c.x - reach, c.x + reach + 1):
		for y in range(c.y - reach, c.y + reach + 1):
			for z in range(c.z - reach, c.z + reach + 1):
				var list = grid.get(Vector3i(x, y, z))
				if list == null:
					continue
				for t in list:
					if seen.has(t):
						continue
					seen[t] = true
					var q := _closest(p, tris[t * 3], tris[t * 3 + 1], tris[t * 3 + 2])
					var d := p.distance_squared_to(q)
					if d < best:
						best = d
						best_p = q
						best_t = t
	if best_t < 0:
		return [far_distance(), p]
	var dist := sqrt(best)
	return [dist if (p - best_p).dot(norms[best_t]) >= 0.0 else -dist, best_p]


## The middle of the object's surface (average of its corners), in its own space.
func centre() -> Vector3:
	var c := Vector3.ZERO
	for v in tris:
		c += v
	return c / maxf(1.0, float(tris.size()))


func distance(p: Vector3) -> float:
	return query(p)[0]


func far_distance() -> float:
	return cell * float(reach)


## Closest point on triangle abc to p (Ericson, Real-Time Collision Detection 5.1.5).
static func _closest(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var ab := b - a
	var ac := c - a
	var ap := p - a
	var d1 := ab.dot(ap)
	var d2 := ac.dot(ap)
	if d1 <= 0.0 and d2 <= 0.0:
		return a
	var bp := p - b
	var d3 := ab.dot(bp)
	var d4 := ac.dot(bp)
	if d3 >= 0.0 and d4 <= d3:
		return b
	var vc := d1 * d4 - d3 * d2
	if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
		return a + ab * (d1 / (d1 - d3))
	var cp := p - c
	var d5 := ab.dot(cp)
	var d6 := ac.dot(cp)
	if d6 >= 0.0 and d5 <= d6:
		return c
	var vb := d5 * d2 - d1 * d6
	if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
		return a + ac * (d2 / (d2 - d6))
	var va := d3 * d6 - d5 * d4
	if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
		return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))
	var denom := 1.0 / (va + vb + vc)
	return a + ab * (vb * denom) + ac * (vc * denom)
