extends Node3D
## F1 GP v1.0 — Godot 4.3. Mobil F1 detail, suara mesin sintetis ikut RPM,
## sirkuit lengkap. Semua dibangun dari kode (tanpa aset eksternal/logo merek).

const RED := Color(0.85, 0.02, 0.16)
const BLACK := Color(0.07, 0.08, 0.09)
const WHITE := Color(0.96, 0.96, 0.96)
const YEL := Color(1.0, 0.82, 0.12)
const HALF_W := 8.0
const N := 900

var samples: Array[Vector3] = []
var tangents: Array[Vector3] = []
var car: Node3D
var wheels: Array = []  # {pivot, spin, front}
var camera: Camera3D
var pos := Vector3.ZERO
var heading := 0.0
var speed := 0.0
var steer_vis := 0.0
var near_idx := 6
var last_idx := 6
var lap := 1
var lap_time := 0.0
var best_time := -1.0
var started := false
var cam_pos := Vector3(0, 6, -14)
var touch := {"gas": false, "brk": false, "l": false, "r": false}
var engine_player: AudioStreamPlayer
var hud_speed: Label
var hud_gear: Label
var hud_lap: Label
var hud_msg: Label
var rpm_bar: ColorRect
var shot_frames := 0

func mat(c: Color, rough := 0.55, metal := 0.1) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m

func box(parent: Node3D, size: Vector3, p: Vector3, c: Color, rough := 0.5, metal := 0.15) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat(c, rough, metal)
	mi.mesh = bm
	mi.position = p
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

func cyl(parent: Node3D, r: float, h: float, p: Vector3, c: Color, seg := 20) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = seg
	cm.material = mat(c, 0.6, 0.1)
	mi.mesh = cm
	mi.position = p
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

func sphere(parent: Node3D, r: float, p: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 24
	sm.rings = 16
	sm.material = mat(c, 0.25, 0.2)
	mi.mesh = sm
	mi.position = p
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

func torus(parent: Node3D, inner: float, outer: float, p: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	tm.rings = 32
	tm.ring_segments = 12
	tm.material = mat(c, 0.35, 0.4)
	mi.mesh = tm
	mi.position = p
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

func _ready() -> void:
	# environment + sun
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.53, 0.75, 0.91)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.85, 1.0)
	env.ambient_light_energy = 0.7
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.80, 0.91)
	env.fog_density = 0.0016
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -35, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.25
	add_child(sun)
	camera = Camera3D.new()
	camera.fov = 62
	add_child(camera)
	build_track()
	car = build_car()
	add_child(car)
	build_hud()
	build_audio()
	reset_car()

# ---------------- TRACK ----------------
func build_track() -> void:
	var raw := [[0,-150],[70,-145],[120,-110],[135,-55],[105,-15],[125,35],[95,85],[45,105],[10,75],[-25,95],[-70,120],[-120,95],[-140,40],[-110,-5],[-135,-60],[-95,-115],[-45,-135]]
	var curve := Curve3D.new()
	for p in raw:
		curve.add_point(Vector3(p[0], 0, p[1]))
	curve.add_point(Vector3(raw[0][0], 0, raw[0][1]))
	var length := curve.get_baked_length()
	for i in N:
		var u := float(i) / N
		var p := curve.sample_baked(u * length)
		var p2 := curve.sample_baked(fmod(u * length + 2.0, length))
		samples.append(p)
		var t := (p2 - p)
		t.y = 0
		tangents.append(t.normalized())
	ribbon(-HALF_W, HALF_W, 0.02, func(i): return Color(0.20, 0.22, 0.24) if i % 2 else Color(0.21, 0.23, 0.26))
	ribbon(-HALF_W - 1.4, -HALF_W, 0.035, func(i): return Color(0.85, 0.02, 0.16) if int(i / 7) % 2 else WHITE)
	ribbon(HALF_W, HALF_W + 1.4, 0.035, func(i): return WHITE if int(i / 7) % 2 else Color(0.85, 0.02, 0.16))
	ribbon(-0.18, 0.18, 0.04, func(i): return WHITE if int(i / 14) % 2 else Color(0.20, 0.22, 0.24))
	# grass
	var grass := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 430
	gm.bottom_radius = 430
	gm.height = 0.1
	gm.radial_segments = 48
	gm.material = mat(Color(0.25, 0.62, 0.23), 1.0, 0.0)
	grass.mesh = gm
	grass.position.y = -0.08
	add_child(grass)
	build_start()
	build_pit()
	grandstand(150, 1)
	grandstand(300, -1)
	grandstand(560, 1)
	grandstand(760, -1)
	# barriers
	for i in range(0, N, 18):
		var p := samples[i]
		var t := tangents[i]
		var n := Vector3(-t.z, 0, t.x)
		for s in [-1.0, 1.0]:
			var b := box(self, Vector3(4.6, 0.85, 0.5), p + n * (HALF_W + 3.0) * s + Vector3(0, 0.43, 0),
				RED if int(i / 18) % 2 else WHITE)
			b.rotation.y = atan2(t.x, t.z) + PI / 2
	# trees
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in 90:
		var a := rng.randf() * TAU
		var r := 195.0 + rng.randf() * 190.0
		var x := cos(a) * r
		var z := sin(a) * r
		cyl(self, 0.4, 3.0, Vector3(x, 1.5, z), Color(0.42, 0.27, 0.14), 8)
		sphere(self, 2.6 + rng.randf() * 1.8, Vector3(x, 5.4, z), Color(0.17, 0.48, 0.18))

func ribbon(off0: float, off1: float, y: float, color_fn: Callable) -> void:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var norms := PackedVector3Array()
	for i in N:
		var j := (i + 1) % N
		for pair in [[i, off0], [i, off1], [j, off0], [i, off1], [j, off1], [j, off0]]:
			var idx: int = pair[0]
			var off: float = pair[1]
			var p := samples[idx]
			var t := tangents[idx]
			var n := Vector3(-t.z, 0, t.x)
			verts.append(Vector3(p.x + n.x * off, y, p.z + n.z * off))
			cols.append(color_fn.call(idx))
			norms.append(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	add_child(mi)

func build_start() -> void:
	var p := samples[0]
	var t := tangents[0]
	var n := Vector3(-t.z, 0, t.x)
	for r in 2:
		for c in 16:
			var off := -HALF_W + c * (2.0 * HALF_W / 16.0) + HALF_W / 16.0
			var s := box(self, Vector3(2.0 * HALF_W / 16.0, 0.06, 1.1),
				p + n * off + t * (r - 0.5) * 1.1 + Vector3(0, 0.06, 0),
				BLACK if (r + c) % 2 else WHITE)
			s.rotation.y = atan2(t.x, t.z)
	for s in [-1.0, 1.0]:
		box(self, Vector3(0.7, 9, 0.7), p + n * (HALF_W + 2.0) * s + Vector3(0, 4.5, 0), Color(0.13, 0.16, 0.19))
	var beam := box(self, Vector3(2.0 * (HALF_W + 2.0), 1.6, 0.8), p + Vector3(0, 9, 0), BLACK)
	beam.rotation.y = atan2(t.x, t.z) + PI / 2
	var banner := box(self, Vector3(2.0 * (HALF_W + 2.0) - 1.0, 1.2, 0.15), p - t * 0.5 + Vector3(0, 9, 0), RED)
	banner.rotation.y = beam.rotation.y
	for i in 5:
		var l := sphere(self, 0.32, p + n * (i - 2) * 1.6 - t * 0.7 + Vector3(0, 7.6, 0), Color(1, 0.12, 0.12))
		l.material_override = mat(Color(1, 0.12, 0.12), 0.3, 0)

func build_pit() -> void:
	var p := samples[8]
	var t := tangents[8]
	var n := Vector3(-t.z, 0, t.x)
	var ry := atan2(t.x, t.z) - PI / 2
	var pit := box(self, Vector3(90, 0.08, 7), p + n * (HALF_W + 7.0) + Vector3(0, 0.04, 0), Color(0.17, 0.18, 0.21))
	pit.rotation.y = ry
	var wall := box(self, Vector3(90, 1, 0.4), p + n * (HALF_W + 3.4) + Vector3(0, 0.5, 0), WHITE)
	wall.rotation.y = ry
	var bld := box(self, Vector3(80, 9, 12), p + n * (HALF_W + 17.0) + Vector3(0, 4.5, 0), Color(0.91, 0.93, 0.95))
	bld.rotation.y = ry
	var roof := box(self, Vector3(84, 0.6, 14), p + n * (HALF_W + 17.0) + Vector3(0, 9.3, 0), RED)
	roof.rotation.y = ry
	for i in 10:
		var door := box(self, Vector3(5, 4.5, 0.3),
			p + n * (HALF_W + 10.8) + t * (i - 4.5) * 8.0 + Vector3(0, 2.25, 0), Color(0.10, 0.15, 0.20))
		door.rotation.y = ry

func grandstand(idx: int, side: float) -> void:
	var p := samples[idx]
	var t := tangents[idx]
	var n := Vector3(-t.z, 0, t.x)
	var g := Node3D.new()
	g.position = p + n * (HALF_W + 16.0) * side
	g.rotation.y = atan2(t.x, t.z) + (PI if side > 0 else 0.0)
	add_child(g)
	var row_cols := [Color(0.14, 0.34, 0.65), RED, WHITE]
	var fan_cols := [YEL, WHITE, BLACK, Color(1, 0.48, 0), Color(0.18, 0.9, 0.42)]
	for r in 6:
		box(g, Vector3(46, 1.1, 2.2), Vector3(0, 1 + r * 1.15, -r * 2.1), row_cols[r % 3])
		for c in 40:
			box(g, Vector3(0.55, 0.8, 0.4), Vector3(-22 + c * 1.12, 2 + r * 1.15, -r * 2.1), fan_cols[(c + r) % 5])
	var roof := box(g, Vector3(50, 0.5, 17), Vector3(0, 10.5, -5), Color(0.13, 0.16, 0.19))
	roof.rotation.x = 0.16
	for sx in [-23.0, 23.0]:
		box(g, Vector3(0.6, 10.5, 0.6), Vector3(sx, 5.25, 1), Color(0.53, 0.53, 0.53))

# ---------------- F1 CAR ----------------
func build_car() -> Node3D:
	var c := Node3D.new()
	# floor + diffuser
	box(c, Vector3(1.95, 0.07, 5.4), Vector3(0, 0.09, -0.1), BLACK, 0.3, 0.3)
	for i in 5:
		var f := box(c, Vector3(0.05, 0.34, 0.7), Vector3(-0.6 + i * 0.3, 0.26, -2.95), BLACK)
		f.rotation.x = -0.35
	# nose
	var nose := box(c, Vector3(0.34, 0.30, 1.9), Vector3(0, 0.52, 1.95), RED, 0.28, 0.35)
	nose.rotation.x = 0.10
	box(c, Vector3(0.44, 0.36, 1.1), Vector3(0, 0.66, 1.05), RED, 0.28, 0.35)
	var stripe := box(c, Vector3(0.30, 0.10, 0.9), Vector3(0, 0.80, 1.45), WHITE, 0.28, 0.35)
	stripe.rotation.x = 0.10
	# front wing
	box(c, Vector3(2.05, 0.05, 0.62), Vector3(0, 0.10, 2.95), BLACK)
	var fw1 := box(c, Vector3(2.0, 0.04, 0.42), Vector3(0, 0.20, 2.82), RED)
	fw1.rotation.x = -0.28
	var fw2 := box(c, Vector3(1.9, 0.04, 0.34), Vector3(0, 0.30, 2.72), BLACK)
	fw2.rotation.x = -0.42
	var fw3 := box(c, Vector3(1.7, 0.035, 0.26), Vector3(0, 0.39, 2.64), RED)
	fw3.rotation.x = -0.55
	for s in [-1.0, 1.0]:
		box(c, Vector3(0.05, 0.42, 0.85), Vector3(s * 1.0, 0.28, 2.85), BLACK)
		var casc := box(c, Vector3(0.34, 0.04, 0.3), Vector3(s * 0.82, 0.48, 2.7), RED)
		casc.rotation.z = s * 0.25
		box(c, Vector3(0.06, 0.22, 0.5), Vector3(s * 0.55, 0.34, 2.78), WHITE)
	# monocoque + cockpit + driver
	box(c, Vector3(0.78, 0.55, 2.2), Vector3(0, 0.62, 0.1), RED, 0.28, 0.35)
	box(c, Vector3(0.62, 0.30, 1.15), Vector3(0, 0.94, -0.15), BLACK)
	box(c, Vector3(0.70, 0.16, 0.5), Vector3(0, 0.92, 0.62), WHITE)
	box(c, Vector3(0.46, 0.42, 0.5), Vector3(0, 1.02, -0.28), Color(0.10, 0.23, 0.56))
	sphere(c, 0.27, Vector3(0, 1.34, -0.32), YEL)
	var visor := box(c, Vector3(0.40, 0.13, 0.10), Vector3(0, 1.38, -0.08), Color(0.04, 0.08, 0.13))
	visor.rotation.x = 0.15
	box(c, Vector3(0.10, 0.30, 0.34), Vector3(0, 1.60, -0.34), RED)
	var sw := torus(c, 0.175, 0.245, Vector3(0, 1.08, 0.28), BLACK)
	sw.rotation.x = 1.15
	for s in [-1.0, 1.0]:
		box(c, Vector3(0.13, 0.13, 0.13), Vector3(s * 0.21, 1.10, 0.26), Color(0.10, 0.23, 0.56))
	# halo
	var halo := torus(c, 0.465, 0.575, Vector3(0, 1.28, -0.18), BLACK)
	halo.rotation_degrees = Vector3(90, 0, 0)
	var pillar := box(c, Vector3(0.09, 0.55, 0.09), Vector3(0, 1.08, 0.42), BLACK)
	pillar.rotation.x = 0.35
	for s in [-1.0, 1.0]:
		var leg := box(c, Vector3(0.08, 0.5, 0.08), Vector3(s * 0.46, 1.05, -0.62), BLACK)
		leg.rotation.x = -0.3
	# airbox + shark fin + T-cam
	box(c, Vector3(0.42, 0.52, 0.85), Vector3(0, 1.38, -0.95), RED, 0.28, 0.35)
	box(c, Vector3(0.34, 0.30, 0.12), Vector3(0, 1.46, -0.55), BLACK)
	var fin := box(c, Vector3(0.05, 0.62, 1.9), Vector3(0, 1.28, -1.95), RED, 0.28, 0.35)
	fin.rotation.x = 0.06
	box(c, Vector3(0.30, 0.09, 0.16), Vector3(0, 1.70, -0.95), YEL)
	# sidepods, inlets, louvers, bargeboards, mirrors, suspension
	for s in [-1.0, 1.0]:
		box(c, Vector3(0.55, 0.52, 2.1), Vector3(s * 0.62, 0.52, -0.75), RED, 0.28, 0.35)
		box(c, Vector3(0.46, 0.34, 0.14), Vector3(s * 0.62, 0.60, 0.33), BLACK)
		box(c, Vector3(0.58, 0.10, 1.5), Vector3(s * 0.62, 0.82, -0.85), WHITE)
		for i in 4:
			box(c, Vector3(0.03, 0.05, 0.7), Vector3(s * 0.92, 0.66 - i * 0.11, -0.55), BLACK)
		var bb := box(c, Vector3(0.04, 0.55, 0.9), Vector3(s * 0.78, 0.38, 0.75), BLACK)
		bb.rotation.y = s * 0.35
		var defl := box(c, Vector3(0.30, 0.06, 0.7), Vector3(s * 0.72, 0.68, 0.55), BLACK)
		defl.rotation.z = s * -0.2
		box(c, Vector3(0.22, 0.05, 0.05), Vector3(s * 0.55, 1.12, 0.30), BLACK)
		box(c, Vector3(0.20, 0.13, 0.06), Vector3(s * 0.70, 1.16, 0.30), RED)
		for zz in [1.55, -1.85]:
			for dy in [0.28, -0.05]:
				var arm := box(c, Vector3(0.85, 0.05, 0.05),
					Vector3(s * 0.55, 0.52 + dy, zz + (0.16 if dy > 0 else -0.16)), BLACK)
				arm.rotation.y = s * (0.22 if dy > 0 else -0.22)
		var push := box(c, Vector3(0.05, 0.05, 0.9), Vector3(s * 0.62, 0.78, 1.55), BLACK)
		push.rotation.x = 0.5
	# engine cover + exhaust
	box(c, Vector3(0.55, 0.55, 1.7), Vector3(0, 0.82, -1.85), RED, 0.28, 0.35)
	box(c, Vector3(0.40, 0.42, 0.9), Vector3(0, 0.78, -2.75), BLACK)
	var exh := cyl(c, 0.09, 0.3, Vector3(0, 0.92, -3.15), Color(0.47, 0.47, 0.47), 14)
	exh.rotation.x = PI / 2
	# rear wing
	for s in [-1.0, 1.0]:
		box(c, Vector3(0.07, 0.75, 0.3), Vector3(s * 0.16, 1.05, -2.95), BLACK)
	var rw1 := box(c, Vector3(1.05, 0.06, 0.55), Vector3(0, 1.42, -3.05), BLACK)
	rw1.rotation.x = -0.30
	var rw2 := box(c, Vector3(1.05, 0.05, 0.42), Vector3(0, 1.62, -3.18), RED)
	rw2.rotation.x = -0.55
	for s in [-1.0, 1.0]:
		box(c, Vector3(0.05, 0.78, 0.95), Vector3(s * 0.54, 1.42, -3.08), RED)
		box(c, Vector3(0.06, 0.16, 0.8), Vector3(s * 0.54, 1.72, -3.08), WHITE)
	var beam := box(c, Vector3(0.95, 0.05, 0.34), Vector3(0, 0.78, -3.12), BLACK)
	beam.rotation.x = -0.35
	box(c, Vector3(0.16, 0.10, 0.06), Vector3(0, 0.62, -3.28), Color(1, 0.12, 0.12))
	# wheels: wide slicks + yellow ring + rim spokes
	for spec in [[-0.98, 1.55, false], [0.98, 1.55, false], [-0.98, -1.85, true], [0.98, -1.85, true]]:
		var x: float = spec[0]
		var z: float = spec[1]
		var rear: bool = spec[2]
		var pivot := Node3D.new()
		pivot.position = Vector3(x, 0.40 if rear else 0.37, z)
		c.add_child(pivot)
		var spin := Node3D.new()
		pivot.add_child(spin)
		var r := 0.40 if rear else 0.37
		var wd := 0.46 if rear else 0.40
		var tire := cyl(spin, r, wd, Vector3.ZERO, Color(0.08, 0.08, 0.08), 36)
		tire.rotation.z = PI / 2
		for s in [-1.0, 1.0]:
			var ring := torus(spin, r * 0.78 - 0.035, r * 0.78 + 0.035, Vector3(s * (wd / 2 + 0.005), 0, 0), YEL)
			ring.rotation.y = PI / 2
			var rim := cyl(spin, r * 0.52, 0.04, Vector3(s * (wd / 2 - 0.01), 0, 0), Color(0.16, 0.18, 0.21), 24)
			rim.rotation.z = PI / 2
			for i in 5:
				var sp := box(spin, Vector3(0.03, r * 0.85, 0.09), Vector3(s * (wd / 2 + 0.01), 0, 0), Color(0.60, 0.64, 0.68))
				sp.rotation.x = i * TAU / 5.0
			var nut := cyl(spin, 0.06, 0.08, Vector3(s * (wd / 2 + 0.02), 0, 0), RED, 10)
			nut.rotation.z = PI / 2
		wheels.append({"pivot": pivot, "spin": spin, "front": not rear})
		box(c, Vector3(0.16, 0.34, 0.5), Vector3(x * 0.82, 0.42, z + 0.1), BLACK)
	return c

# ---------------- AUDIO ----------------
func build_audio() -> void:
	# Procedural engine loop: saw + harmonics, pitch_scale follows RPM.
	var rate := 22050
	var frames := rate / 2
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in frames:
		var ph := float(i) / frames * TAU * 55.0  # 55 cycles in loop = seamless
		var v := 0.55 * (2.0 * fposmod(ph / TAU, 1.0) - 1.0)
		v += 0.30 * sin(ph * 1.5)
		v += 0.20 * sin(ph * 2.02)
		v = tanh(v * 1.6) * 0.7
		var s := int(clampf(v, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, s)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = frames
	engine_player = AudioStreamPlayer.new()
	engine_player.stream = stream
	engine_player.volume_db = -60
	add_child(engine_player)

# ---------------- HUD ----------------
func build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud_lap = Label.new()
	hud_lap.position = Vector2(14, 10)
	hud_lap.add_theme_font_size_override("font_size", 24)
	hud_lap.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	layer.add_child(hud_lap)
	hud_speed = Label.new()
	hud_speed.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	hud_speed.position = Vector2(-260, -170)
	hud_speed.add_theme_font_size_override("font_size", 58)
	hud_speed.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	layer.add_child(hud_speed)
	hud_gear = Label.new()
	hud_gear.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	hud_gear.position = Vector2(-260, -62)
	hud_gear.add_theme_font_size_override("font_size", 24)
	layer.add_child(hud_gear)
	var bar_bg := ColorRect.new()
	bar_bg.color = Color(0, 0, 0, 0.5)
	bar_bg.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	bar_bg.position = Vector2(-260, -92)
	bar_bg.size = Vector2(200, 10)
	layer.add_child(bar_bg)
	rpm_bar = ColorRect.new()
	rpm_bar.color = Color(0.18, 0.9, 0.42)
	rpm_bar.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	rpm_bar.position = Vector2(-260, -92)
	rpm_bar.size = Vector2(20, 10)
	layer.add_child(rpm_bar)
	var ver := Label.new()
	ver.text = "F1 GP v1.0 · Godot"
	ver.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	ver.position = Vector2(12, -34)
	ver.add_theme_font_size_override("font_size", 14)
	layer.add_child(ver)
	hud_msg = Label.new()
	hud_msg.text = "Tap GAS untuk start\nKeyboard: ↑ gas · ↓ rem · ←→ belok · R reset"
	hud_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_msg.set_anchors_preset(Control.PRESET_CENTER)
	hud_msg.position = Vector2(-320, -60)
	hud_msg.size = Vector2(640, 120)
	hud_msg.add_theme_font_size_override("font_size", 28)
	hud_msg.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	layer.add_child(hud_msg)
	# touch buttons
	make_btn(layer, "◀", Vector2(16, -170), "l")
	make_btn(layer, "▶", Vector2(116, -170), "r")
	var btn_brk := make_btn(layer, "REM", Vector2(-230, -250), "brk")
	btn_brk.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	var btn_gas := make_btn(layer, "GAS", Vector2(-120, -250), "gas")
	btn_gas.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)

func make_btn(layer: CanvasLayer, text: String, p: Vector2, key: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(84, 84)
	b.size = Vector2(84, 84)
	b.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	b.position = p
	b.modulate = Color(1, 1, 1, 0.75)
	b.add_theme_font_size_override("font_size", 22)
	b.button_down.connect(func(): touch[key] = true)
	b.button_up.connect(func(): touch[key] = false)
	layer.add_child(b)
	return b

func reset_car() -> void:
	var p := samples[6]
	var t := tangents[6]
	pos = Vector3(p.x, 0, p.z)
	heading = atan2(t.x, t.z)
	speed = 0
	near_idx = 6
	last_idx = 6
	lap_time = 0

func fmt(t: float) -> String:
	var m := int(t) / 60
	var s := t - m * 60
	return "%d:%04.1f" % [m, s]

func _process(dt: float) -> void:
	if "--shot" in OS.get_cmdline_user_args():
		shot_frames += 1
		if shot_frames == 5:
			started = true
			hud_msg.visible = false
			speed = 55.0
		if shot_frames == 16:
			var img := get_viewport().get_texture().get_image()
			img.save_png(OS.get_user_data_dir() + "/f1-shot.png")
			get_tree().quit()
	dt = minf(dt, 0.05)
	var gas: bool = Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W) or touch["gas"]
	var brk: bool = Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S) or touch["brk"]
	var steer := 0.0
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A) or touch["l"]:
		steer += 1.0
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D) or touch["r"]:
		steer -= 1.0
	if Input.is_key_pressed(KEY_R):
		reset_car()
	if gas and not started:
		started = true
		hud_msg.visible = false
		if not engine_player.playing:
			engine_player.play()
	# nearest sample
	var best_d := 1e18
	for k in range(-40, 61):
		var j := (near_idx + k + N) % N
		var d := samples[j].distance_squared_to(pos)
		if d < best_d:
			best_d = d
			near_idx = j
	var off_track := sqrt(best_d) > HALF_W + 0.6
	var max_sp := 26.0 if off_track else 92.0
	if gas:
		speed += 30.0 * (1.0 - speed / 105.0) * dt * (0.45 if off_track else 1.0)
	if brk:
		speed -= 42.0 * dt
	speed -= speed * 0.32 * dt * (2.4 if off_track else 1.0)
	if not gas and not brk:
		speed -= signf(speed) * minf(absf(speed), 4.0 * dt)
	speed = clampf(speed, -9.0, max_sp)
	var steer_max := 0.52 / (1.0 + absf(speed) * 0.028)
	heading += steer * steer_max * minf(1.0, absf(speed) / 7.0) * signf(speed if speed != 0 else 1.0) * dt * 2.1
	steer_vis = lerpf(steer_vis, steer * 0.42, minf(1.0, dt * 10.0))
	pos.x += sin(heading) * speed * dt
	pos.z += cos(heading) * speed * dt
	if started:
		lap_time += dt
		if last_idx > N - 120 and near_idx < 120 and lap_time > 20.0:
			if best_time < 0 or lap_time < best_time:
				best_time = lap_time
			lap += 1
			lap_time = 0
	last_idx = near_idx
	car.position = pos + Vector3(0, 0.02, 0)
	car.rotation.y = heading
	car.rotation.z = -steer_vis * minf(1.0, absf(speed) / 40.0) * 0.10
	for w in wheels:
		w["spin"].rotation.x += speed * dt / 0.38
		if w["front"]:
			w["pivot"].rotation.y = steer_vis
	# gears + rpm + sound
	var kmh := absf(speed) * 3.6
	var gear_top := [0.0, 95, 135, 175, 215, 255, 290, 320, 345]
	var gear := 1
	while gear < 8 and kmh > gear_top[gear]:
		gear += 1
	var lo: float = gear_top[gear - 1]
	var hi: float = gear_top[gear]
	var rpm := 4200.0 if (speed < 0.5 and not gas) else 6500.0 + (kmh - lo) / maxf(1.0, hi - lo) * 8300.0
	rpm = minf(rpm, 15000.0)
	if engine_player.playing:
		engine_player.pitch_scale = 0.55 + rpm / 15000.0 * 2.6
		engine_player.volume_db = -16.0 + (6.0 if gas else 0.0)
	hud_speed.text = "%d km/h" % int(round(kmh))
	hud_gear.text = "R" if speed < -0.5 else ("N" if kmh < 2 and not gas else "GEAR %d" % gear)
	rpm_bar.size.x = 200.0 * rpm / 15000.0
	rpm_bar.color = Color(1, 0.16, 0.16) if rpm > 13500 else (Color(1, 0.82, 0.12) if rpm > 10500 else Color(0.18, 0.9, 0.42))
	hud_lap.text = "🏁 LAP %d   %s   BEST %s" % [lap, fmt(lap_time), fmt(best_time) if best_time > 0 else "--"]
	# chase camera
	var back := Vector3(pos.x - sin(heading) * 9.5, 3.7, pos.z - cos(heading) * 9.5)
	cam_pos = cam_pos.lerp(back, minf(1.0, dt * 4.2))
	camera.position = cam_pos
	camera.look_at(Vector3(pos.x + sin(heading) * 9.0, 1.1, pos.z + cos(heading) * 9.0), Vector3.UP)
