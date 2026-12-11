extends Control

const Region = preload("res://region.gd")
const ProductionNetwork = preload("res://production_network.gd")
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
var network_open := false
var base: ColorRect
var navigation: HBoxContainer
var deck: BoxContainer
var map: Region
var network: ProductionNetwork
var network_button: Button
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
var expand_button: Button
var expand_dialog: ConfirmationDialog
var construction_details: Label
var construction_recipe: OptionButton
var table_button: Button
var trade_group: VBoxContainer
var offer_picker: OptionButton
var price_field: LineEdit
var price_apply: Button
var price_module := 0
var price_product := 0
var recipe_row: HFlowContainer
var line_picker: OptionButton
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
	network_button = _button(header, tr("Production network"), _toggle_network)
	network_button.toggle_mode = true
	expand_button = _button(header, tr("Expand"), _show_expansion)
	_build_expansion_dialog()
	summary = _label(content, "", 16)
	profit_summary = _label(content, "", 16)
	status_text = _label(content, "", 16)
	status_text.hide()
	navigation = HBoxContainer.new()
	content.add_child(navigation)
	_button(navigation, tr("Map"), _show_map)
	_button(navigation, tr("Inspector"), _show_compact.bind(true))

	deck = BoxContainer.new()
	deck.size_flags_vertical = SIZE_EXPAND_FILL
	content.add_child(deck)
	map = Region.new()
	map.size_flags_horizontal = SIZE_EXPAND_FILL
	map.size_flags_vertical = SIZE_EXPAND_FILL
	map.facility_picked.connect(_select_facility)
	deck.add_child(map)
	network = ProductionNetwork.new()
	network.size_flags_horizontal = SIZE_EXPAND_FILL
	network.size_flags_vertical = SIZE_EXPAND_FILL
	network.facility_selected.connect(func(id: int) -> void: _select_facility(id, false))
	network.shipment_selected.connect(_select_network_shipment)
	deck.add_child(network)
	network.hide()
	_build_inspector()


func _build_expansion_dialog() -> void:
	expand_dialog = ConfirmationDialog.new()
	expand_dialog.title = tr("Open a chair factory")
	expand_dialog.accessibility_name = expand_dialog.title
	expand_dialog.borderless = true
	expand_dialog.unresizable = true
	expand_dialog.wrap_controls = false
	expand_dialog.ok_button_text = tr("Build")
	expand_dialog.cancel_button_text = tr("Cancel")
	expand_dialog.confirmed.connect(_build_factory)
	add_child(expand_dialog)
	expand_dialog.get_ok_button().theme_type_variation = &"PrimaryButton"
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	expand_dialog.add_child(scroll)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(details)
	_label(details, expand_dialog.title, 21)
	_label(details, tr("Build a two-line chair factory and a store serving the same regional market."), 16)
	construction_details = _label(details, "", 16)
	construction_recipe = OptionButton.new()
	construction_recipe.accessibility_name = tr("Production recipe")
	construction_recipe.custom_minimum_size.y = 40
	details.add_child(construction_recipe)


func _build_inspector() -> void:
	inspector = PanelContainer.new()
	deck.add_child(inspector)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	scroll.follow_focus = true
	inspector.add_child(scroll)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(details)
	_label(details, tr("Facility"), 19)
	facility_picker = OptionButton.new()
	facility_picker.accessibility_name = tr("Facility")
	facility_picker.tooltip_text = tr("Press F1 through F6 to select an open facility.")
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
	offer_picker = OptionButton.new()
	offer_picker.accessibility_name = tr("Product to price")
	offer_picker.custom_minimum_size.y = 40
	offer_picker.item_selected.connect(_choose_offer)
	trade_group.add_child(offer_picker)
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
	table_button = _button(details, tr("Add table line"), _add_table_line)
	table_button.tooltip_text = tr("Tables use beams from this factory and sell at the downtown store.")
	line_picker = OptionButton.new()
	line_picker.accessibility_name = tr("Production line")
	line_picker.custom_minimum_size.y = 40
	line_picker.item_selected.connect(_choose_line)
	details.add_child(line_picker)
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
	shipment_picker.fit_to_longest_item = false
	shipment_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	shipment_picker.custom_minimum_size.y = 40
	shipment_picker.item_selected.connect(_follow_shipment)
	details.add_child(shipment_picker)
	shipment_note = _label(details, "", 16)


func _show_compact(show_inspector: bool) -> void:
	compact_inspector = show_inspector
	_reflow()


func _show_map() -> void:
	network_open = false
	network_button.set_pressed_no_signal(false)
	_show_compact(false)


func _toggle_network() -> void:
	network_open = network_button.button_pressed
	if network_open:
		_refresh_network()
		network.set_facility(facility_id)
	_show_compact(false)
	if network_open and network.facility_buttons.has(facility_id):
		network.facility_buttons[facility_id].grab_focus()
	else:
		network_button.grab_focus()


func _reflow() -> void:
	var wide := size.x >= WIDE_WIDTH
	navigation.visible = not wide
	map.visible = not network_open and (wide or not compact_inspector)
	network.visible = network_open and (wide or not compact_inspector)
	inspector.visible = wide or compact_inspector
	inspector.custom_minimum_size.x = 365 if wide else 0
	inspector.size_flags_horizontal = SIZE_SHRINK_END if wide else SIZE_EXPAND_FILL


func _sync_facility_choices() -> void:
	facility_picker.clear()
	var captions := {}
	for facility: Dictionary in snapshot.factories:
		var caption := _facility_name(facility.id)
		facility_picker.add_item(caption, facility.id)
		captions[facility.id] = caption
	if not captions.has(facility_id):
		facility_id = snapshot.factories[0].id
	facility_picker.select(facility_picker.get_item_index(facility_id))
	map.sync_facilities(captions)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F7:
		network_button.set_pressed_no_signal(not network_open)
		_toggle_network()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode >= KEY_F1 and event.keycode <= KEY_F6:
		if facility_picker.get_item_index(event.keycode - KEY_F1 + 1) < 0:
			return
		_select_facility(event.keycode - KEY_F1 + 1)
		get_viewport().set_input_as_handled()


func _select_facility(id: int, show_inspector := true) -> void:
	facility_id = id
	facility_picker.select(facility_picker.get_item_index(id))
	_configure_facility()
	if network_open:
		network.set_facility(id)
	if show_inspector and size.x < WIDE_WIDTH:
		_show_compact(true)


func _configure_facility(preferred_line := 0) -> void:
	price_module = 0
	recipe_module = 0
	offer_picker.clear()
	line_picker.clear()
	for module: Dictionary in _facility().modules:
		for offer: Dictionary in module.offers:
			offer_picker.add_item(tr(offer.name))
			offer_picker.set_item_metadata(offer_picker.item_count - 1, [module.id, offer.product])
		if module.recipe > 0 and facility_id in [3, 5]:
			line_picker.add_item(tr(module.name), module.id)
	trade_group.visible = offer_picker.item_count > 0
	offer_picker.visible = offer_picker.item_count > 1
	if trade_group.visible:
		offer_picker.select(0)
		_choose_offer(0)
	recipe_row.visible = line_picker.item_count > 0
	line_picker.visible = line_picker.item_count > 1
	if recipe_row.visible:
		var index := maxi(0, line_picker.get_item_index(preferred_line))
		line_picker.select(index)
		_choose_line(index)
	_refresh_inspector()


func _choose_offer(index: int) -> void:
	var choice: Array = offer_picker.get_item_metadata(index)
	price_module = choice[0]
	price_product = choice[1]
	for module: Dictionary in _facility().modules:
		if module.id == price_module:
			for offer: Dictionary in module.offers:
				if offer.product == price_product:
					price_field.text = _dollar_amount(offer.price)
					return


func _choose_line(index: int) -> void:
	recipe_module = line_picker.get_item_id(index)
	recipe_picker.clear()
	for module: Dictionary in _facility().modules:
		if module.id == recipe_module:
			var active := _recipe(module.recipe)
			for recipe in snapshot.recipes:
				if recipe.products == active.products:
					recipe_picker.add_item(tr(recipe.name), recipe.id)
			recipe_picker.select(recipe_picker.get_item_index(module.recipe))
			break
	recipe_picker.visible = recipe_picker.item_count > 1
	recipe_apply.visible = recipe_picker.visible
	_refresh_inspector()


func _show_expansion() -> void:
	construction_recipe.clear()
	for recipe: Dictionary in snapshot.recipes:
		if recipe.makes_chairs:
			construction_recipe.add_item(tr(recipe.name), recipe.id)
	_update_expansion_quote()
	expand_dialog.popup_centered(Vector2i(mini(int(size.x) - 32, 470), 320))
	construction_recipe.grab_focus()


func _update_expansion_quote() -> void:
	var remaining: int = snapshot.companies[0].cash - snapshot.construction_cost
	construction_details.text = tr("Construction $%s · Cash after construction $%s") % [
		_dollar_amount(snapshot.construction_cost), _dollar_amount(remaining)]
	var reserve: int = snapshot.minimum_cash_reserve
	if remaining < reserve:
		construction_details.text += "\n" + tr("Keep at least $%s in cash to build.") % _dollar_amount(reserve)
	expand_dialog.get_ok_button().disabled = remaining < reserve or expand_button.disabled


func _build_factory() -> void:
	var id := simulation.build_chair_factory(construction_recipe.get_selected_id())
	if id <= 0:
		_status(tr("The factory could not be built."))
		return
	_refresh()
	_select_facility(id)
	_status(tr("The new chair factory and store are open."))


func _add_table_line() -> void:
	var line := simulation.add_table_line()
	if line <= 0:
		_status(tr("The table line could not be added."))
		return
	_refresh()
	_configure_facility(line)
	_status(tr("The table line is open. Set its selling price at the downtown store."))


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
		5: return tr("Second chair factory")
		6: return tr("Second furniture store")
	return ""


func _refresh() -> void:
	snapshot = simulation.snapshot()
	if facility_picker.item_count != snapshot.factories.size():
		_sync_facility_choices()
		_configure_facility()
	var company: Dictionary = snapshot.companies[0]
	var summary_format := tr("Tick %s · Cash $%s · Furniture sold %s") if snapshot.tables_available \
		else tr("Tick %s · Cash $%s · Chairs sold %s")
	summary.text = summary_format % [
		str(snapshot.tick), _dollar_amount(company.cash), str(snapshot.retail_sales)]
	profit_summary.text = tr("Net profit $%s / $%s") % [
		_dollar_amount(company.cash_change), _dollar_amount(snapshot.profit_target)]
	var ended: bool = snapshot.outcome != 0
	if ended:
		playing = false
		_status(tr("Profit target met.") if snapshot.outcome == 1 else tr("The company could not cover an expense."))
	run_button.disabled = ended
	step_button.disabled = ended
	expand_button.visible = snapshot.expansion_site_empty
	expand_button.disabled = ended or not expand_button.visible
	if expand_dialog.visible:
		_update_expansion_quote()
	run_button.text = tr("Pause") if playing else tr("Run")
	_refresh_inspector()
	map.show_shipments(snapshot.shipments)
	_refresh_shipments()
	if network_open:
		_refresh_network()


func _refresh_network() -> void:
	network.update_network(snapshot, simulation.production_routes(), _facility_name)
	network.set_shipment(map.focused_shipment)


func _select_network_shipment(id: int) -> void:
	var index := shipment_picker.get_item_index(id)
	if index >= 0:
		shipment_picker.select(index)
		_follow_shipment(index)


func _refresh_inspector() -> void:
	if snapshot.is_empty():
		return
	table_button.visible = facility_id == 3 and not snapshot.tables_available
	table_button.disabled = snapshot.outcome != 0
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
	if network_open:
		network.set_shipment(map.focused_shipment)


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
	expand_dialog.hide()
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
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		ui.set_color(state, "OptionButton", tokens.on_surface)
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
	ui.set_stylebox("panel", "AcceptDialog", _style(tokens.surface_container_high, tokens.outline_variant, 16, tokens.space_3))
	ui.set_constant("buttons_separation", "AcceptDialog", tokens.space_3)
	ui.set_constant("buttons_min_height", "AcceptDialog", 40)
	for edge in ["left", "right", "top", "bottom"]:
		ui.set_constant("margin_" + edge, "MarginContainer", tokens.space_3)
	base.color = tokens.surface
	hud_emblem.texture = DARK_EMBLEM if tokens.dark else LIGHT_EMBLEM
	map.set_accent(tokens.primary)
	network.set_colors(tokens)
	theme = ui
	expand_dialog.theme = ui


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
