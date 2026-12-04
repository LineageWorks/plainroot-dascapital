extends SubViewportContainer
## The scene displays facility and shipment IDs from the simulation snapshot.

signal facility_picked(id: int)

const TIMBER := preload("res://assets/timber_factory.glb")
const SITES := {
	1: Vector3(-13, 0, -10),
	2: Vector3(13, 0, -10),
	3: Vector3(-13, 0, 10),
	4: Vector3(13, 0, 10),
	5: Vector3(39, 0, 10),
	6: Vector3(39, 0, -10),
}
const MARKET := Vector3(-25, 0, 0)
const LAWN := Color(0.32, 0.39, 0.30)
const ASPHALT := Color(0.19, 0.23, 0.25)
const CONCRETE := Color(0.57, 0.56, 0.50)
const WALL := Color(0.74, 0.72, 0.63)
const ROOFS := {
	2: Color(0.21, 0.41, 0.40), 3: Color(0.23, 0.34, 0.51), 4: Color(0.60, 0.27, 0.18),
	5: Color(0.23, 0.34, 0.51), 6: Color(0.60, 0.27, 0.18),
}

var viewport: SubViewport
var stage: Node3D
var camera: Camera3D
var buildings: Dictionary = {}
var vacant_labels: Dictionary = {}
var markers: Dictionary = {}
var lamps: Dictionary = {}
var site_labels: Dictionary = {}
var route: Node3D
var vehicles: Dictionary = {}
var shipment_rows: Array = []
var point_pending := false
var world_point := Vector2.ZERO
var focused_shipment := 0
var path_material := StandardMaterial3D.new()
var landmark_material := StandardMaterial3D.new()


func _ready() -> void:
	stretch = true
	focus_mode = Control.FOCUS_NONE
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	stage = Node3D.new()
	viewport.add_child(stage)
	route = Node3D.new()
	stage.add_child(route)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.23, 0.30, 0.33)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.85, 0.89, 0.93)
	world.environment.ambient_light_energy = 0.60
	stage.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.3
	stage.add_child(sun)
	_build_sites()
	camera = Camera3D.new()
	stage.add_child(camera)
	camera.position = Vector3(51, 42, 58)
	camera.look_at(Vector3(13, 0, 0))
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.current = true
	resized.connect(_fit_camera)
	_fit_camera()


func _fit_camera() -> void:
	if camera != null:
		camera.size = maxf(57.0, 91.0 * size.y / maxf(size.x, 1.0))


func _build_sites() -> void:
	_box(stage, Vector3(13, -0.65, 0), Vector3(81, 1, 47), LAWN)
	_box(stage, Vector3(13, -0.12, 0), Vector3(80, 0.14, 4.2), ASPHALT)
	_box(stage, Vector3(49, -0.115, 0), Vector3(4.2, 0.14, 39), ASPHALT)
	for x in range(-24, 51, 4):
		_box(stage, Vector3(x, -0.041, 0), Vector3(1.4, 0.007, 0.12), Color(0.82, 0.80, 0.69))
	for id: int in SITES:
		_box(stage, SITES[id] + Vector3(0, -0.15, 0), Vector3(17.2, 0.20, 14.3), CONCRETE)
	for id in [5, 6]:
		var lot := Node3D.new()
		lot.position = SITES[id]
		stage.add_child(lot)
		vacant_labels[id] = _site_caption(lot, 1.0, tr("Expansion site"))
	for corner: Vector2 in [Vector2(-23, -17), Vector2(48, -20), Vector2(-24, 16), Vector2(49, 19)]:
		var tree := Node3D.new()
		tree.position = Vector3(corner.x, 0, corner.y)
		stage.add_child(tree)
		_box(tree, Vector3(0, 0.8, 0), Vector3(0.45, 1.6, 0.45), Color(0.36, 0.27, 0.19))
		var crown := MeshInstance3D.new()
		var foliage := SphereMesh.new()
		foliage.radius = 1.6
		foliage.height = 3.5
		foliage.radial_segments = 8
		foliage.rings = 4
		crown.mesh = foliage
		crown.material_override = _material(Color(0.29, 0.40, 0.23))
		crown.position.y = 2.8
		tree.add_child(crown)


func _site_caption(parent: Node3D, height: float, text: String) -> Label3D:
	var label := Label3D.new()
	label.position.y = height
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 24
	label.pixel_size = 0.050
	label.outline_size = 8
	label.text = text
	parent.add_child(label)
	return label


func _build_site(id: int, caption: String) -> void:
	var site := Node3D.new()
	site.position = SITES[id]
	stage.add_child(site)
	buildings[id] = site
	var marker := Node3D.new()
	site.add_child(marker)
	for side in [-1, 1]:
		var upright := _box(marker, Vector3(side * 8.6, 0.02, 0), Vector3(0.24, 0.05, 14.5), Color.WHITE)
		var edge := _box(marker, Vector3(0, 0.02, side * 7.2), Vector3(17.4, 0.05, 0.24), Color.WHITE)
		upright.material_override = landmark_material
		edge.material_override = landmark_material
	marker.hide()
	markers[id] = marker
	if id == 1:
		site.add_child(TIMBER.instantiate())
	else:
		_build_shell(site, id)
	var loading_light := _box(site, Vector3(6.45, 2.6, 5.05), Vector3(0.5, 0.32, 0.18), Color.WHITE)
	lamps[id] = loading_light
	site_labels[id] = _site_caption(site, 6.25, caption)
	var body := StaticBody3D.new()
	body.set_meta("facility", id)
	body.position.y = 2.35
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(14.5, 5.7, 10.5)
	body.add_child(shape)
	site.add_child(body)


func _build_shell(site: Node3D, id: int) -> void:
	_box(site, Vector3(0, 1.85, 0), Vector3(14, 3.7, 10), WALL)
	_box(site, Vector3(0, 3.8, 0), Vector3(14.6, 0.45, 10.6), ROOFS[id])
	if id in [4, 6]:
		_box(site, Vector3(0, 2.65, 5.65), Vector3(14.7, 0.3, 1.7), ROOFS[id])
		for index in [-1, 0, 1]:
			_box(site, Vector3(index * 3.7, 1.15, 5.03), Vector3(3.1, 1.8, 0.11), Color(0.22, 0.37, 0.40))
	else:
		_box(site, Vector3(-1.5, 4.2, 0), Vector3(8, 0.7, 2.3), ROOFS[id].lightened(0.13))
		_box(site, Vector3(3.1, 1.25, 5.04), Vector3(3.9, 2.45, 0.13), ASPHALT)
		for level in range(1, 6):
			_box(site, Vector3(3.1, level * 0.39, 5.12), Vector3(3.8, 0.035, 0.05), CONCRETE)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		point_pending = true
		world_point = event.position
		accept_event()


func _physics_process(_delta: float) -> void:
	if not point_pending:
		return
	point_pending = false
	var start := camera.project_ray_origin(world_point)
	var end := start + camera.project_ray_normal(world_point) * camera.far
	var hit := viewport.find_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(start, end))
	if not hit.is_empty():
		facility_picked.emit(hit.collider.get_meta("facility"))


func sync_facilities(captions: Dictionary) -> void:
	for id: int in buildings.keys():
		if not captions.has(id):
			stage.remove_child(buildings[id])
			buildings[id].queue_free()
			buildings.erase(id)
			markers.erase(id)
			lamps.erase(id)
			site_labels.erase(id)
	for id: int in captions:
		if not buildings.has(id):
			_build_site(id, captions[id])
	for id: int in vacant_labels:
		vacant_labels[id].visible = not captions.has(id)
	focus_shipment(0)


func show_facility(id: int, circuits: Array) -> void:
	for key: int in markers:
		markers[key].visible = key == id
		var active := false
		for facility in circuits:
			if facility.id == key:
				for module in facility.modules:
					active = active or module.batch_start >= 0
		lamps[key].material_override.albedo_color = Color(0.30, 0.68, 0.48) if active else WALL


func set_accent(accent: Color) -> void:
	landmark_material.albedo_color = accent
	path_material.albedo_color = accent
	path_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


func show_shipments(rows: Array) -> void:
	shipment_rows = rows
	var present := {}
	for row in rows:
		present[row.id] = true
		if not vehicles.has(row.id):
			var truck := Node3D.new()
			stage.add_child(truck)
			_box(truck, Vector3(0, 0.68, 0.12), Vector3(1.0, 0.65, 1.65), Color(0.88, 0.81, 0.66))
			var cabin := _box(truck, Vector3(0, 0.58, -0.95), Vector3(0.92, 0.74, 0.59), Color.WHITE)
			cabin.material_override = path_material
			_box(truck, Vector3(0, 0.28, -0.05), Vector3(1.1, 0.25, 2.3), ASPHALT)
			vehicles[row.id] = truck
	for id: int in vehicles.keys():
		if not present.has(id):
			vehicles[id].queue_free()
			vehicles.erase(id)


func focus_shipment(id: int) -> void:
	if id == focused_shipment:
		return
	focused_shipment = id
	for segment in route.get_children():
		route.remove_child(segment)
		segment.queue_free()
	for row in shipment_rows:
		if row.id != id:
			continue
		var path := _shipment_path(row)
		for index in range(3):
			var delta := (path[index + 1] - path[index]).abs()
			if delta.length() < 0.01:
				continue
			var line := _box(route, (path[index] + path[index + 1]) * 0.5,
				Vector3(maxf(delta.x, 0.22), 0.07, maxf(delta.z, 0.22)), Color.WHITE)
			line.material_override = path_material
		break


func _shipment_path(row: Dictionary) -> PackedVector3Array:
	var start: Vector3 = SITES.get(row.source, MARKET)
	var end: Vector3 = SITES.get(row.destination, MARKET)
	start.x += 5.2
	end.x += 5.2
	return PackedVector3Array([start, Vector3(start.x, 0, 0), Vector3(end.x, 0, 0), end])


func position_shipments(tick: float) -> void:
	for row in shipment_rows:
		var path := _shipment_path(row)
		var progress := clampf((tick - float(row.dispatch_tick)) /
			maxf(1.0, float(row.arrival_tick - row.dispatch_tick)), 0.0, 0.97)
		var lengths := [path[0].distance_to(path[1]), path[1].distance_to(path[2]), path[2].distance_to(path[3])]
		var remaining: float = progress * (lengths[0] + lengths[1] + lengths[2])
		var truck: Node3D = vehicles[row.id]
		for step in range(3):
			if lengths[step] <= 0.01:
				continue
			if remaining <= lengths[step]:
				truck.position = path[step].lerp(path[step + 1], remaining / lengths[step])
				truck.rotation.y = atan2(path[step].x - path[step + 1].x, path[step].z - path[step + 1].z)
				break
			remaining -= lengths[step]
		truck.scale = Vector3.ONE * (1.4 if row.id == focused_shipment else 1.0)


func _box(parent: Node3D, position: Vector3, dimensions: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	instance.mesh = mesh
	instance.material_override = _material(color)
	instance.position = position
	parent.add_child(instance)
	return instance


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material
