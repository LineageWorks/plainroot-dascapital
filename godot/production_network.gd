extends PanelContainer

signal facility_selected(id: int)
signal shipment_selected(id: int)

const SHIPMENT_LIMIT := 96
const SLOTS := {
	0: Vector2(0, 0.5), 1: Vector2(1, 0), 2: Vector2(1, 1),
	3: Vector2(2, 0), 4: Vector2(3, 0), 5: Vector2(2, 1), 6: Vector2(3, 1),
}

var graph: Control
var facility_buttons: Dictionary = {}
var facilities: Dictionary = {}
var captions: Dictionary = {}
var routes: Array = []
var shipments: Dictionary = {}
var shipment_picker: OptionButton
var details: Label
var adjacency: Label
var summary: Label
var selected_facility := 1
var selected_shipment := 0
var has_more := false
var primary: Color
var outline: Color


func _ready() -> void:
	accessibility_name = tr("Production network")
	var content := VBoxContainer.new()
	add_child(content)
	var legend := Label.new()
	legend.text = tr("Dashed routes are configured. Solid routes have shipments in transit.")
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(legend)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	content.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(body)
	graph = Control.new()
	graph.clip_contents = true
	graph.resized.connect(_arrange)
	graph.draw.connect(_draw_routes)
	body.add_child(graph)
	shipment_picker = OptionButton.new()
	shipment_picker.fit_to_longest_item = false
	shipment_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	shipment_picker.accessibility_name = tr("Shipments in transit")
	shipment_picker.item_selected.connect(func(index: int) -> void:
		shipment_selected.emit(int(shipment_picker.get_item_metadata(index))))
	body.add_child(shipment_picker)
	for target in [&"summary", &"details", &"adjacency"]:
		var label := Label.new()
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		set(target, label)
		body.add_child(label)


func set_colors(tokens: Dictionary) -> void:
	primary = tokens.primary
	outline = tokens.outline
	graph.queue_redraw()


func update_network(frame: Dictionary, configured: Dictionary, name_for: Callable) -> void:
	facilities.clear()
	captions = {0: name_for.call(0)}
	for facility: Dictionary in frame.factories:
		if SLOTS.has(facility.id):
			facilities[facility.id] = facility
			captions[facility.id] = name_for.call(facility.id)
	for id: int in facility_buttons.keys():
		if not captions.has(id):
			var button: Button = facility_buttons[id]
			graph.remove_child(button)
			button.queue_free()
			facility_buttons.erase(id)
	for id: int in captions:
		if facility_buttons.has(id):
			continue
		var button := Button.new()
		button.text = captions[id]
		button.accessibility_name = captions[id]
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.toggle_mode = true
		button.pressed.connect(_choose_facility.bind(id))
		graph.add_child(button)
		facility_buttons[id] = button
	routes = configured.items
	var visible_shipments := {}
	for row: Dictionary in frame.shipments:
		if visible_shipments.size() >= SHIPMENT_LIMIT:
			break
		if captions.has(row.source) and captions.has(row.destination):
			visible_shipments[row.id] = row
	if shipments.keys() != visible_shipments.keys():
		shipment_picker.clear()
		shipment_picker.add_item(tr("All shipments"))
		shipment_picker.set_item_metadata(0, 0)
		for row: Dictionary in visible_shipments.values():
			shipment_picker.add_item(tr("%s → %s · %s · #%s") % [captions[row.source],
				captions[row.destination], tr(row.product), str(row.id)])
			shipment_picker.set_item_metadata(shipment_picker.item_count - 1, row.id)
	# The first snapshot can have no shipments, before the picker has any items.
	if shipment_picker.item_count == 0:
		shipment_picker.add_item(tr("All shipments"))
		shipment_picker.set_item_metadata(0, 0)
	shipments = visible_shipments
	has_more = configured.truncated or frame.shipments.size() > shipments.size()
	_arrange()
	set_facility(selected_facility if captions.has(selected_facility) else 1)
	set_shipment(selected_shipment)


func _choose_facility(id: int) -> void:
	set_facility(id)
	if id != 0:
		facility_selected.emit(id)


func set_facility(id: int) -> void:
	if not captions.has(id):
		return
	selected_facility = id
	for button_id: int in facility_buttons:
		facility_buttons[button_id].set_pressed_no_signal(button_id == id)
	var used := 0
	var capacity := 0
	var reserved := 0
	var active := 0
	if facilities.has(id):
		for module: Dictionary in facilities[id].modules:
			if module.has("inventory"):
				used += int(module.inventory.used)
				capacity += int(module.inventory.capacity)
				reserved += int(module.inventory.reserved)
			active += int(module.batch_start >= 0)
		details.text = tr("%s · Stock space %s/%s · Reserved %s · Active batches %s") % [
			captions[id], str(used), str(capacity), str(reserved), str(active)]
	else:
		details.text = captions[id]
	var lines := PackedStringArray()
	for row: Dictionary in routes:
		if (row.source != id and row.destination != id) or not captions.has(row.source) or not captions.has(row.destination):
			continue
		var label := tr("%s → %s · %s") % [captions[row.source], captions[row.destination], tr(row.product)]
		lines.append(label if row.enabled else tr("%s (disabled)") % label)
	adjacency.text = tr("No configured routes for this location.") if lines.is_empty() else "\n".join(lines)
	graph.queue_redraw()


func set_shipment(id: int) -> void:
	selected_shipment = id if shipments.has(id) else 0
	var selected_index := 0
	for index in range(1, shipment_picker.item_count):
		if shipment_picker.get_item_metadata(index) == selected_shipment:
			selected_index = index
			break
	if shipment_picker.item_count > 0:
		shipment_picker.select(selected_index)
	summary.text = tr("Some routes or shipments are outside this view.") if has_more else ""
	if selected_shipment != 0:
		var row: Dictionary = shipments[selected_shipment]
		summary.text = tr("%s × %s · arrives at tick %s") % [str(row.quantity), tr(row.product), str(row.arrival_tick)]
	summary.visible = not summary.text.is_empty()
	graph.queue_redraw()


func _arrange() -> void:
	var wide := graph.size.x >= 610.0
	graph.custom_minimum_size.y = 172.0 if wide else 344.0
	var stride := graph.size.x / (4.0 if wide else 2.0)
	for id: int in facility_buttons:
		var slot: Vector2 = SLOTS[id]
		var column := slot.x if wide else slot.y
		var row := slot.y if wide else slot.x
		if is_layout_rtl():
			column = (3.0 if wide else 1.0) - column
		var button: Button = facility_buttons[id]
		button.size = Vector2(maxf(stride - 26.0, 1.0), 60.0)
		button.position = Vector2(column * stride + 13.0, 8.0 + row * (96.0 if wide else 84.0))
	graph.queue_redraw()


func _draw_routes() -> void:
	var pairs := {}
	for row: Dictionary in routes:
		pairs[Vector2i(row.source, row.destination)] = 0
	for row: Dictionary in shipments.values():
		var pair := Vector2i(row.source, row.destination)
		pairs[pair] = maxi(pairs.get(pair, 0), 2 if row.id == selected_shipment else 1)
	for pair: Vector2i in pairs:
		if pair.x == pair.y or not (facility_buttons.has(pair.x) and facility_buttons.has(pair.y)):
			continue
		var from: Rect2 = facility_buttons[pair.x].get_rect()
		var to: Rect2 = facility_buttons[pair.y].get_rect()
		var delta := to.get_center() - from.get_center()
		var gap := delta.abs() - (from.size + to.size) / 2.0
		var axis := Vector2(signf(delta.x), 0) if gap.x >= gap.y else Vector2(0, signf(delta.y))
		var start := from.get_center() + axis * from.size / 2.0
		var end := to.get_center() - axis * to.size / 2.0
		var state: int = pairs[pair]
		var ink := primary if state != 0 else outline
		if state == 0:
			graph.draw_dashed_line(start, end, ink, 2, 5, true, true)
		else:
			graph.draw_line(start, end, ink, 5 if state == 2 else 3, true)
		var heading := (end - start).normalized()
		for side in [-1.0, 1.0]:
			graph.draw_line(end, end - heading * 8 + heading.orthogonal() * side * 4, ink, 2, true)
