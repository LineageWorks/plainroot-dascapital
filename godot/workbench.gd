extends Control

const Region = preload("res://region.gd")
const DARK_EMBLEM := preload("res://assets/identity/emblem_dark.svg")
const LIGHT_EMBLEM := preload("res://assets/identity/emblem_light.svg")
const SAVE_PATH := "user://furniture.save"
const SAVE_LIMIT := 8 * 1024 * 1024
const TICK_SECONDS := 0.48
const WIDE_WIDTH := 820.0

var simulation := DasCapitalSimulation.new()
var theme_source := PlainrootTheme.new()
var preferences := PlainrootGamePreferences.new()
var portal_dark := true
var snapshot: Dictionary
var facility_id := 1
var playing := false
var accumulated := 0.0
var tick_rate := 1
var compact_inspector := false
var base: ColorRect
var navigation: HBoxContainer
var deck: BoxContainer
var map: Region
var inspector: PanelContainer
var facility_picker: OptionButton
var shipment_picker: OptionButton
var shipment_note: Label
var hud_emblem: TextureRect
var summary: Label
var profit_summary: Label
var stock_note: Label
var operations_note: Label
var status_text: Label
var run_button: Button
var step_button: Button
var speed_picker: OptionButton
var trade_group: VBoxContainer
var price_field: LineEdit
var price_apply: Button
var price_module := 0
var price_product := 0
var recipe_row: HFlowContainer
var recipe_picker: OptionButton
var recipe_apply: Button
var line_toggle: Button
var recipe_module := 0
var line_enabled := true


func _ready() -> void:
	var setting := preferences.read("dascapital", {"tick-rate": 1})
	if setting["tick-rate"] in [1, 2, 4]:
		tick_rate = setting["tick-rate"]
	_build_ui()
	theme_source.follow_system_theme()
	portal_dark = _prefers_dark()
	_apply_theme(theme_source.get_system_tokens(portal_dark))
	_refresh()
	_add_facility_choices()
	_configure_facility()
	resized.connect(_reflow)
	_reflow()


func _build_ui() -> void:
	base = ColorRect.new()
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(base)
	var frame := MarginContainer.new()
	frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(frame)
	var content := VBoxContainer.new()
	frame.add_child(content)
	var header := HFlowContainer.new()
	content.add_child(header)
	var identity := HBoxContainer.new()
	identity.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(identity)
	hud_emblem = TextureRect.new()
	hud_emblem.custom_minimum_size = Vector2(30, 30)
	hud_emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hud_emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hud_emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	identity.add_child(hud_emblem)
	var title := _label(identity, tr("DasCapital"), 26)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	run_button = _button(header, tr("Run"), _toggle_running, true)
	step_button = _button(header, tr("Step"), _step_once)
	speed_picker = OptionButton.new()
	speed_picker.accessibility_name = tr("Simulation speed")
	for value in [1, 2, 4]:
		speed_picker.add_item("%d×" % value, value)
		if value == tick_rate:
			speed_picker.select(speed_picker.item_count - 1)
	speed_picker.custom_minimum_size.y = 40
	speed_picker.item_selected.connect(_change_speed)
	header.add_child(speed_picker)
	_button(header, tr("Save"), _save)
	_button(header, tr("Load"), _load)
	summary = _label(content, "", 16)
	profit_summary = _label(content, "", 16)
	status_text = _label(content, "", 16)
	status_text.hide()
	navigation = HBoxContainer.new()
	content.add_child(navigation)
	_button(navigation, tr("Map"), _show_compact.bind(false))
	_button(navigation, tr("Inspector"), _show_compact.bind(true))

	deck = BoxContainer.new()
	deck.size_flags_vertical = SIZE_EXPAND_FILL
	content.add_child(deck)
	map = Region.new()
	map.size_flags_horizontal = SIZE_EXPAND_FILL
	map.size_flags_vertical = SIZE_EXPAND_FILL
	map.facility_picked.connect(_select_facility)
	deck.add_child(map)
	_build_inspector()


func _build_inspector() -> void:
	inspector = PanelContainer.new()
	deck.add_child(inspector)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	inspector.add_child(scroll)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(details)
	_label(details, tr("Facility"), 19)
	facility_picker = OptionButton.new()
	facility_picker.accessibility_name = tr("Facility")
	facility_picker.tooltip_text = tr("Press F1 through F4 to select a facility.")
	facility_picker.custom_minimum_size.y = 40
	facility_picker.item_selected.connect(func(index: int) -> void:
		_select_facility(facility_picker.get_item_id(index)))
	details.add_child(facility_picker)
	_label(details, tr("Inventory"), 19)
	stock_note = _label(details, "", 16)
	_label(details, tr("Operations"), 19)
	operations_note = _label(details, "", 16)
	trade_group = VBoxContainer.new()
	details.add_child(trade_group)
	var price_label := tr("Unit price ($)")
	_label(trade_group, price_label, 16)
	var trade_row := HFlowContainer.new()
	trade_group.add_child(trade_row)
	price_field = LineEdit.new()
	price_field.custom_minimum_size = Vector2(120, 40)
	price_field.max_length = 16
	price_field.accessibility_name = price_label
	price_field.text_submitted.connect(func(_amount: String) -> void: _apply_price())
	trade_row.add_child(price_field)
	price_apply = _button(trade_row, tr("Set price"), _apply_price, true)
	recipe_row = HFlowContainer.new()
	details.add_child(recipe_row)
	recipe_picker = OptionButton.new()
	recipe_picker.accessibility_name = tr("Production recipe")
	recipe_picker.custom_minimum_size.y = 40
	recipe_row.add_child(recipe_picker)
	recipe_apply = _button(recipe_row, tr("Set recipe"), _apply_recipe, true)
	line_toggle = _button(recipe_row, tr("Stop line"), _toggle_line)

	_label(details, tr("Shipments"), 19)
	shipment_picker = OptionButton.new()
	shipment_picker.accessibility_name = tr("Follow shipment")
	shipment_picker.custom_minimum_size.y = 40
	shipment_picker.item_selected.connect(_follow_shipment)
	details.add_child(shipment_picker)
	shipment_note = _label(details, "", 16)


func _show_compact(show_inspector: bool) -> void:
	compact_inspector = show_inspector
	_reflow()


func _reflow() -> void:
	var wide := size.x >= WIDE_WIDTH
	navigation.visible = not wide
	map.visible = wide or not compact_inspector
	inspector.visible = wide or compact_inspector
	inspector.custom_minimum_size.x = 365 if wide else 0
	inspector.size_flags_horizontal = SIZE_SHRINK_END if wide else SIZE_EXPAND_FILL


func _add_facility_choices() -> void:
	facility_picker.clear()
	for facility: Dictionary in snapshot.factories:
		var caption := _facility_name(facility.id)
		facility_picker.add_item(caption, facility.id)
		map.set_facility_label(facility.id, caption)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_F1, KEY_F2, KEY_F3, KEY_F4]:
		_select_facility(event.keycode - KEY_F1 + 1)
		get_viewport().set_input_as_handled()


func _select_facility(id: int) -> void:
	facility_id = id
	facility_picker.select(facility_picker.get_item_index(id))
	_configure_facility()
	if size.x < WIDE_WIDTH:
		_show_compact(true)


func _configure_facility() -> void:
	price_module = 0
	recipe_module = 0
	recipe_picker.clear()
	for module: Dictionary in _facility().modules:
		if price_module == 0 and not module.offers.is_empty():
			var offer: Dictionary = module.offers[0]
			price_module = module.id
			price_product = offer.product
			price_field.text = _dollar_amount(offer.price)
		if module.recipe > 0:
			var active := _recipe(module.recipe)
			for recipe in snapshot.recipes:
				if recipe.products == active.products:
					recipe_picker.add_item(tr(recipe.name), recipe.id)
			if recipe_picker.item_count > 1:
				recipe_module = module.id
				recipe_picker.select(recipe_picker.get_item_index(module.recipe))
				break
			recipe_picker.clear()
	trade_group.visible = price_module > 0
	recipe_row.visible = recipe_module > 0
	_refresh_inspector()


func _apply_price() -> void:
	var cents := _price_cents(price_field.text)
	if cents < 0:
		_status(tr("Enter a valid price with at most two decimal places."))
		return
	if simulation.set_price(price_module, price_product, cents):
		price_field.text = _dollar_amount(cents)
		_status(tr("Price updated."))
		_refresh()
	else:
		_status(tr("The price could not be changed."))


func _dollar_amount(cents: int) -> String:
	var units: int = snapshot.cents_per_dollar
	@warning_ignore("integer_division")
	var amount := "%s%d.%02d" % ["-" if cents < 0 else "", absi(cents / units), absi(cents % units)]
	var locale := TranslationServer.get_locale()
	if locale.get_slice("_", 0) in ["de", "ru"]:
		amount = amount.replace(".", ",")
	return TextServerManager.get_primary_interface().format_number(amount, locale)


func _price_cents(amount: String) -> int:
	var locale := TranslationServer.get_locale()
	var normalized := TextServerManager.get_primary_interface().parse_number(amount.strip_edges(), locale)
	var parts := normalized.replace(",", ".").split(".")
	if parts.size() > 2 or not parts[0].is_valid_int() or parts[0].begins_with("-") or parts[0].begins_with("+"):
		return -1
	var units: int = snapshot.cents_per_dollar
	var dollars := parts[0].to_int()
	@warning_ignore("integer_division")
	var max_dollars: int = snapshot.max_price / units
	if dollars > max_dollars:
		return -1
	var cents := dollars * units
	if parts.size() == 2:
		var fraction := parts[1]
		if fraction.length() > 2 or not fraction.is_valid_int() or fraction.begins_with("+") or fraction.begins_with("-"):
			return -1
		cents += fraction.to_int() * (10 if fraction.length() == 1 else 1)
	return cents if cents <= snapshot.max_price else -1


func _apply_recipe() -> void:
	if simulation.set_recipe(recipe_module, recipe_picker.get_selected_id()):
		_status(tr("Recipe updated."))
		_refresh()
	else:
		_status(tr("Stop the line and let the current batch finish."))


func _toggle_line() -> void:
	if simulation.set_module_enabled(recipe_module, not line_enabled):
		_refresh()


func _recipe(id: int) -> Dictionary:
	for recipe: Dictionary in snapshot.recipes:
		if recipe.id == id:
			return recipe
	return {}


func _facility() -> Dictionary:
	for facility: Dictionary in snapshot.factories:
		if facility.id == facility_id:
			return facility
	return snapshot.factories[0]


func _facility_name(id: int) -> String:
	match id:
		0: return tr("Regional market")
		1: return tr("Timber works")
		2: return tr("Textile mill")
		3: return tr("Chair factory")
		4: return tr("Furniture store")
	return ""


func _refresh() -> void:
	snapshot = simulation.snapshot()
	var company: Dictionary = snapshot.companies[0]
	summary.text = tr("Tick %s · Cash $%s · Chairs sold %s") % [
		str(snapshot.tick), _dollar_amount(company.cash), str(snapshot.retail_sales)]
	profit_summary.text = tr("Net profit $%s / $%s") % [
		_dollar_amount(company.cash_change), _dollar_amount(snapshot.profit_target)]
	var ended: bool = snapshot.outcome != 0
	if ended:
		playing = false
		_status(tr("Profit target met.") if snapshot.outcome == 1 else tr("The company could not cover an expense."))
	run_button.disabled = ended
	step_button.disabled = ended
	run_button.text = tr("Pause") if playing else tr("Run")
	_refresh_inspector()
	map.show_shipments(snapshot.shipments)
	_refresh_shipments()


func _refresh_inspector() -> void:
	if snapshot.is_empty():
		return
	var groups := PackedStringArray()
	var operations := PackedStringArray()
	for module: Dictionary in _facility().modules:
		if module.has("inventory"):
			var inventory: Dictionary = module.inventory
			var stock := PackedStringArray()
			for item in inventory.stock:
				stock.append(tr("%s × %s") % [str(item.quantity), tr(item.name)])
			var line := tr("%s · %s/%s space used · %s reserved") % [
				tr(module.name), str(inventory.used), str(inventory.capacity), str(inventory.reserved)]
			groups.append(line + "\n" + (tr("Empty") if stock.is_empty() else ", ".join(stock)))
			continue
		var status := tr(module.status)
		if module.batch_start >= 0 and module.batch_finish > snapshot.tick:
			var recipe := _recipe(module.recipe)
			status = tr("%s · completes at tick %s") % [tr(recipe.name), str(module.batch_finish)]
		operations.append(tr("%s — %s") % [tr(module.name), status])
		if module.id == recipe_module:
			recipe_apply.disabled = module.batch_start >= 0 or snapshot.outcome != 0
			recipe_picker.disabled = recipe_apply.disabled
			line_enabled = module.enabled
			line_toggle.text = tr("Stop line") if line_enabled else tr("Start line")
			line_toggle.disabled = snapshot.outcome != 0
	if price_module > 0:
		price_apply.disabled = snapshot.outcome != 0
		price_field.editable = not price_apply.disabled
	stock_note.text = "\n\n".join(groups)
	operations_note.text = "\n".join(operations)
	map.show_facility(facility_id, snapshot.factories)


func _refresh_shipments() -> void:
	shipment_picker.clear()
	shipment_picker.add_item(tr("All shipments"), 0)
	var current := map.focused_shipment
	var index := 0
	for shipment: Dictionary in snapshot.shipments:
		shipment_picker.add_item(tr("%s → %s") % [_facility_name(shipment.source), _facility_name(shipment.destination)], shipment.id)
		if shipment.id == current:
			index = shipment_picker.item_count - 1
	shipment_picker.select(index)
	_follow_shipment(index)


func _follow_shipment(index: int) -> void:
	map.focus_shipment(shipment_picker.get_item_id(index))
	shipment_note.text = tr("%d in transit") % snapshot.shipments.size()
	for row: Dictionary in snapshot.shipments:
		if row.id == map.focused_shipment:
			shipment_note.text = tr("%s × %s · arrives at tick %s") % [
				str(row.quantity), tr(row.product), str(row.arrival_tick)]
			break
	map.position_shipments(float(snapshot.tick))


func _process(delta: float) -> void:
	var dark := _prefers_dark()
	if theme_source.dispatch_system_theme() or dark != portal_dark:
		portal_dark = dark
		_apply_theme(theme_source.get_system_tokens(dark))
	if not playing:
		return
	accumulated += minf(delta, 0.25) * tick_rate
	if accumulated >= TICK_SECONDS:
		var steps := int(accumulated / TICK_SECONDS)
		accumulated -= steps * TICK_SECONDS
		simulation.advance(steps)
		_refresh()
	map.position_shipments(float(snapshot.tick) + accumulated / TICK_SECONDS)


func _toggle_running() -> void:
	playing = not playing
	run_button.text = tr("Pause") if playing else tr("Run")


func _step_once() -> void:
	playing = false
	accumulated = 0.0
	simulation.advance(1)
	_refresh()


func _change_speed(index: int) -> void:
	tick_rate = speed_picker.get_item_id(index)
	preferences.write("dascapital", {"tick-rate": tick_rate})


func _save() -> void:
	var temp := SAVE_PATH + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		_status(tr("Could not save the game."))
		return
	var written := file.store_string(simulation.save_state())
	file.flush()
	var error := file.get_error()
	file.close()
	var source := ProjectSettings.globalize_path(temp)
	if not written or error != OK or DirAccess.rename_absolute(source, ProjectSettings.globalize_path(SAVE_PATH)) != OK:
		DirAccess.remove_absolute(source)
		_status(tr("Could not save the game."))
		return
	_status(tr("Game saved."))


func _load() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null or file.get_length() > SAVE_LIMIT or not simulation.load_state(file.get_as_text()):
		_status(tr("Could not load the save."))
		return
	playing = false
	accumulated = 0.0
	_refresh()
	_configure_facility()
	_status(tr("Game loaded."))


func _status(message: String) -> void:
	status_text.text = message
	status_text.visible = not message.is_empty()


func _prefers_dark() -> bool:
	return not DisplayServer.is_dark_mode_supported() or DisplayServer.is_dark_mode()


func _apply_theme(tokens: Dictionary) -> void:
	var ui := Theme.new()
	ui.default_font_size = 16
	ui.set_color("font_color", "Label", tokens.on_surface)
	ui.set_type_variation(&"PrimaryButton", &"Button")
	for kind in [&"Button", &"PrimaryButton"]:
		var primary: bool = kind == &"PrimaryButton"
		var background: Color = tokens.primary if primary else tokens.surface_container_high
		var foreground: Color = tokens.on_primary if primary else tokens.on_surface
		for state in ["normal", "hover", "pressed", "disabled"]:
			var fill: Color = background if state == "normal" else background.lerp(foreground, 0.13)
			if state == "disabled":
				fill = tokens.surface_container
			ui.set_stylebox(state, kind, _style(fill, Color.TRANSPARENT, 20, tokens.space_3))
			ui.set_stylebox(state + "_mirrored", kind, ui.get_stylebox(state, kind))
		for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
			ui.set_color(state, kind, foreground)
		ui.set_color("font_disabled_color", kind, tokens.on_surface.lerp(tokens.surface, 0.50))
		ui.set_stylebox("focus", kind, _style(Color.TRANSPARENT, tokens.outline, 20, 0))
	ui.set_stylebox("panel", "PanelContainer", _style(tokens.surface_container, tokens.outline_variant, 14, tokens.space_3))
	ui.set_stylebox("normal", "LineEdit", _style(tokens.surface_container_high, tokens.outline_variant, 8, tokens.space_3))
	ui.set_stylebox("focus", "LineEdit", _style(Color.TRANSPARENT, tokens.primary, 8, 0))
	ui.set_color("font_color", "LineEdit", tokens.on_surface)
	ui.set_color("caret_color", "LineEdit", tokens.on_surface)
	for kind in ["VBoxContainer", "HBoxContainer", "BoxContainer"]:
		ui.set_constant("separation", kind, tokens.space_3)
	for edge in ["left", "right", "top", "bottom"]:
		ui.set_constant("margin_" + edge, "MarginContainer", tokens.space_3)
	base.color = tokens.surface
	hud_emblem.texture = DARK_EMBLEM if tokens.dark else LIGHT_EMBLEM
	map.set_accent(tokens.primary)
	theme = ui


func _style(fill: Color, outline: Color, radius: int, spacing: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = outline
	box.set_border_width_all(2 if outline.a > 0 else 0)
	box.set_corner_radius_all(radius)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_content_margin(side, spacing)
	return box


func _button(parent: Container, caption: String, action: Callable, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 40
	if primary:
		button.theme_type_variation = &"PrimaryButton"
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _label(parent: Container, caption: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label
