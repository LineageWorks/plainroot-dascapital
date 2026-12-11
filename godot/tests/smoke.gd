extends SceneTree

const WORKBENCH := preload("res://main.tscn")
const Region := preload("res://region.gd")

var failures := 0


func _initialize() -> void:
	call_deferred("_exercise")


func _exercise() -> void:
	root.size = Vector2i(1366, 768)
	var app := WORKBENCH.instantiate()
	root.add_child(app)
	await process_frame
	var expected_locale := TranslationServer.get_locale().get_slice("_", 0)
	var launcher := load(ProjectSettings.get_setting("application/config/icon")) as Texture2D
	_check(launcher != null and launcher.get_size() == Vector2(256, 256), "approved launcher icon is available")
	_check(app.is_layout_rtl() == (expected_locale in ["ar", "he"]), "locale determines HUD direction")
	var translations := {"de": "Sägewerk", "ru": "Лесопилка", "ar": "منشرة الأخشاب", "he": "מנסרה"}
	_check(app._facility_name(1) == translations.get(expected_locale, "Timber works"), "localized facility names")
	_check(app.snapshot.factories.size() == 4 and app.map.markers.size() == 4, "four facilities share stable simulation IDs")
	_check(app.map.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "3D region uses an orthographic camera")
	_check(app.facility_picker.focus_mode != Control.FOCUS_NONE, "keyboard facility selector is focusable")
	await _exercise_production_network(app)

	var market_point: Vector2 = app.map.camera.unproject_position(Region.SITES[4] + Vector3(0, 2, 0))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = app.map.get_global_transform() * market_point
	press.global_position = press.position
	press.pressed = true
	root.push_input(press, true)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release, true)
	await physics_frame
	await physics_frame
	await process_frame
	_check(app.facility_id == 4, "pointer ray selects the furniture store")

	app.facility_picker.grab_focus()
	_check(root.gui_get_focus_owner() == app.facility_picker, "facility selector can receive keyboard focus")
	_key(root, KEY_F3)
	await process_frame
	_check(app.facility_id == 3, "keyboard selects the chair factory inspector")
	var simulation: DasCapitalSimulation = app.simulation
	var trace := PackedStringArray()
	_check(simulation.advance(101) == 0 and simulation.snapshot().tick == 0, "adapter rejects oversized jumps")
	_check(app.recipe_picker.item_count == 3, "chair line has three compatible recipes")
	app.recipe_picker.select(1)
	trace.append("recipe %d %d" % [app.recipe_module, app.recipe_picker.get_selected_id()])
	app.recipe_apply.pressed.emit()
	_check(app.operations_note.text.length() > 0, "chair factory exposes operation status")

	app.facility_picker.item_selected.emit(3)
	var default_prices := {"de": "1,20", "ru": "1,20", "ar": "١٫٢٠"}
	_check(app.price_field.text == default_prices.get(expected_locale, "1.20"), "120 raw cents displays as $1.20")
	var initial_cash := {"de": "50000,00", "ru": "50000,00", "ar": "٥٠٠٠٠٫٠٠"}
	_check(app.summary.text.contains(initial_cash.get(expected_locale, "50000.00")), "initial cash displays $50,000")
	var goal := {"de": "1000000,00", "ru": "1000000,00", "ar": "١٠٠٠٠٠٠٫٠٠"}
	_check(app.profit_summary.text.contains(goal.get(expected_locale, "1000000.00")), "HUD displays the $1,000,000 goal")
	_check(app._price_cents("10.00") == 1000 and app._price_cents("0.1") == 10, "dollars convert to whole cents")
	_check(app._price_cents("10000000.01") == -1, "prices above the simulation limit are rejected")
	var previous_price_hash := simulation.state_hash()
	app.price_field.text = "1.255"
	app.price_apply.pressed.emit()
	_check(simulation.state_hash() == previous_price_hash, "subcent prices leave the core unchanged")
	var edited_prices := {"de": "1,25", "ru": "1,25", "ar": "١٫٢٥"}
	app.price_field.text = edited_prices.get(expected_locale, "1.25")
	trace.append("price %d chairs 125" % app.price_module)
	app.price_field.text_submitted.emit(app.price_field.text)
	_check(app._facility().modules[1].offers[0].price == 125, "entering $1.25 commits 125 cents to the core")
	app.step_button.pressed.emit()
	trace.append("tick 1")
	_check(app.snapshot.tick == 1 and not app.snapshot.shipments.is_empty(), "step dispatches incoming shipments")
	_check(app.map.vehicles.size() == app.snapshot.shipments.size(), "in-transit goods appear in the 3D map")
	app.shipment_picker.select(1)
	app.shipment_picker.item_selected.emit(1)
	_check(app.map.focused_shipment > 0 and app.map.route.get_child_count() > 0 and
		not app.shipment_note.text.is_empty(), "follow shipment shows a route and its arrival")
	var before_save := simulation.state_hash()
	app._save()
	_check(FileAccess.file_exists(app.SAVE_PATH), "save is written to a local profile")
	var saved := FileAccess.get_file_as_string(app.SAVE_PATH)
	_check(saved.begins_with("CAPITALISM_SIM_SAVE"), "Godot writes the shared simulation format")
	simulation.advance(100)
	app._load()
	_check(simulation.state_hash() == before_save and app.snapshot.shipments.size() > 0
		and app.snapshot.profit_target == 100000000, "loading resumes shipments and preserves the profit target")
	_check(not simulation.load_state("invalid save") and simulation.state_hash() == before_save,
		"invalid saves leave the current state intact")
	simulation.advance(99)
	trace.append("tick 99")
	app._refresh()
	_check(app.snapshot.retail_sales > 0, "the furniture store sells chairs")
	_compare_cli(trace, simulation.state_hash())

	app.run_button.pressed.emit()
	_check(app.playing, "run starts the clock")
	app.speed_picker.select(2)
	app.speed_picker.item_selected.emit(2)
	_check(app.tick_rate == 4, "4× speed changes the simulation rate")
	await create_timer(0.24).timeout
	_check(simulation.snapshot().tick > 100, "the selected speed advances the clock")
	app.run_button.pressed.emit()
	var paused_at: int = simulation.snapshot().tick
	await create_timer(0.16).timeout
	_check(not app.playing and simulation.snapshot().tick == paused_at, "pause stops the clock")
	var title: Label = app.hud_emblem.get_parent().get_child(app.hud_emblem.get_index() + 1)
	for viewport_size in [Vector2(390, 844), Vector2(768, 1024), Vector2(1366, 768)]:
		root.size = Vector2i(viewport_size)
		await process_frame
		await process_frame
		_check(app.size.is_equal_approx(viewport_size), "game follows the window's logical dimensions")
		_check(app.navigation.visible == (viewport_size.x < app.WIDE_WIDTH), "HUD reflows for %s" % viewport_size)
		var margin: MarginContainer = app.base.get_parent().get_child(1)
		_check(margin.get_combined_minimum_size().x <= viewport_size.x, "HUD fits %s" % viewport_size)
		_check(title.get_line_count() == 1, "game title fits on one line at %s" % viewport_size)
		app.expand_button.pressed.emit()
		await process_frame
		await process_frame
		_check(app.expand_dialog.visible and app.expand_dialog.size.x <= viewport_size.x
			and app.expand_dialog.size.y <= viewport_size.y,
			"construction dialog fits %s" % viewport_size)
		var confirm: Button = app.expand_dialog.get_ok_button()
		_check(confirm.get_global_rect().end.y <= app.expand_dialog.size.y,
			"construction confirmation is inside the dialog at %s" % viewport_size)
		_check(app.expand_dialog.is_layout_rtl() == (expected_locale in ["ar", "he"]),
			"construction dialog follows locale direction")
		app.expand_dialog.get_cancel_button().pressed.emit()
		await process_frame
		_check(not app.expand_dialog.visible, "cancel closes the construction dialog")
		if app.navigation.visible:
			app._show_compact(false)
			_check(app.map.visible and not app.inspector.visible, "compact map can be shown solo")
			app._show_compact(true)
			_check(app.inspector.visible and not app.map.visible, "compact inspector is reachable")
	for dark in [false, true]:
		var tokens: Dictionary = app.theme_source.get_tokens(dark)
		app._apply_theme(tokens)
		_check(app.base.color == tokens.surface, "workbench uses Plainroot semantic surfaces")
		var emblem: Texture2D = app.DARK_EMBLEM if dark else app.LIGHT_EMBLEM
		_check(app.hud_emblem.texture == emblem, "HUD emblem follows the Plainroot theme")
	_exercise_growth(app, trace)
	await _check_steady_world_layout(app)
	var image_path := OS.get_environment("DASCAPITAL_SMOKE_SCREENSHOT")
	if not image_path.is_empty():
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png(image_path) == OK, "capture the rendered workbench")
	if failures == 0:
		print("DasCapital smoke passed (%s)." % expected_locale)
	quit(1 if failures else 0)


func _exercise_production_network(app: Control) -> void:
	var simulation: DasCapitalSimulation = app.simulation
	var original := simulation.save_state()
	var first := simulation.production_routes()
	var route_ids := {}
	var endpoints := {}
	for route: Dictionary in first.items:
		route_ids[route.id] = true
		endpoints[Vector2i(route.source, route.destination)] = true
	_check(first.items.size() == 5 and route_ids.size() == 5 and not first.truncated,
		"configured routes carry stable, unique IDs and exist before any shipment")
	for edge in [Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 3), Vector2i(2, 3), Vector2i(3, 4)]:
		_check(endpoints.has(edge), "the configured furniture route uses authoritative endpoints")
	_key(root, KEY_F7)
	await process_frame
	_check(app.network.visible and not app.map.visible and app.network.facility_buttons.size() == 5,
		"keyboard opens the production network with one control per location")
	var button: Button = app.network.facility_buttons[3]
	button.grab_focus()
	_check(root.gui_get_focus_owner() == button, "the network facility button receives keyboard focus")
	_key(root, KEY_ENTER)
	await process_frame
	_check(app.facility_id == 3 and app.network.selected_facility == 3 and not app.network.adjacency.text.is_empty(),
		"keyboard facility selection updates the inspector and textual routes")
	_check(simulation.save_state() == original, "the network and its facility selection do not modify the save")
	var expected := simulation.state_hash()
	app.step_button.pressed.emit()
	_check(not app.network.shipments.is_empty() and simulation.production_routes() == first,
		"live shipments have their own IDs and the configured route IDs persist across ticks")
	var route_hash := simulation.state_hash()
	var shipment: int = app.network.shipments.keys()[0]
	app.network.shipment_picker.item_selected.emit(1)
	_check(app.map.focused_shipment == shipment and app.network.selected_shipment == shipment,
		"network shipment selection updates the shared map selection")
	_check(simulation.state_hash() == route_hash, "shipment selection leaves the simulation unchanged")
	var crowded := simulation.snapshot()
	var sample: Dictionary = crowded.shipments[0]
	for index in range(100):
		var extra := sample.duplicate()
		extra.id = 1000 + index
		crowded.shipments.append(extra)
	app.network.update_network(crowded, first, app._facility_name)
	_check(app.network.shipments.size() == app.network.SHIPMENT_LIMIT and app.network.has_more,
		"the production network bounds dense shipment geometry and its selection list")
	var compact := Vector2i(520, 680)
	root.size = compact
	await process_frame
	await process_frame
	for node: Button in app.network.facility_buttons.values():
		_check(Rect2(Vector2.ZERO, app.network.graph.size).grow(1).encloses(node.get_rect()),
			"the compact network bounds every facility button")
	_check(simulation.load_state(original) and simulation.state_hash() == expected and simulation.production_routes() == first,
		"loading the original save restores the same configured route IDs and simulation state")
	root.size = Vector2i(1366, 768)
	app._refresh()
	app._select_facility(1)
	app._show_map()
	await process_frame
	_check(not app.network.visible and app.map.visible, "map remains available after closing the network")


func _check_steady_world_layout(app: Control) -> void:
	var original_size := root.size
	for viewport_size in [Vector2i(1366, 768), Vector2i(1920, 1080)]:
		root.size = viewport_size
		await process_frame
		await process_frame
		var map_size: Vector2 = app.map.size
		var camera_size: float = app.map.camera.size
		var stable := true
		var tracked_expansion_shipments := false
		for _tick in range(40):
			app.step_button.pressed.emit()
			for shipment: Dictionary in app.snapshot.shipments:
				if shipment.source == 5 and shipment.destination == 6:
					tracked_expansion_shipments = true
					var index: int = app.shipment_picker.get_item_index(shipment.id)
					app.shipment_picker.select(index)
					app.shipment_picker.item_selected.emit(index)
					break
			await process_frame
			await process_frame
			stable = stable and app.map.size == map_size and is_equal_approx(app.map.camera.size, camera_size)
		_check(tracked_expansion_shipments, "layout test follows the long expansion shipment label")
		_check(stable, "shipments and their selected labels keep the map and camera stable at %s" % viewport_size)
	root.size = original_size
	await process_frame
	await process_frame


func _exercise_growth(app: Control, trace: PackedStringArray) -> void:
	var simulation: DasCapitalSimulation = app.simulation
	var baseline := simulation.save_state()
	var baseline_hash := simulation.state_hash()
	var baseline_routes := simulation.production_routes()
	var initial: Dictionary = simulation.snapshot()
	_check(app.expand_button.visible and app.map.vacant_labels[5].visible, "expansion has a vacant site")
	app.expand_button.pressed.emit()
	_check(app.construction_recipe.item_count == 3 and not app.expand_dialog.get_ok_button().disabled,
		"construction lists the chair recipes and permits an affordable build")
	_check(simulation.state_hash() == baseline_hash, "opening the quote does not spend cash")
	app.snapshot.companies[0].cash = initial.construction_cost
	app._update_expansion_quote()
	_check(app.expand_dialog.get_ok_button().disabled, "construction requires the cash reserve")
	app.snapshot.companies[0].cash = initial.companies[0].cash
	app._update_expansion_quote()
	var recipe: int = app.construction_recipe.get_selected_id()
	app.expand_dialog.get_ok_button().pressed.emit()
	_check(app.facility_id == 5 and app.map.markers.size() == 6 and not app.map.vacant_labels[5].visible,
		"building opens and selects the new factory and store")
	_check(app.snapshot.companies[0].cash == initial.companies[0].cash - initial.construction_cost,
		"construction charges its quoted price once")
	_check(not app.expand_button.visible and simulation.build_chair_factory(recipe) == 0,
		"the occupied site cannot be built twice")
	var expansion_routes := simulation.production_routes()
	_check(expansion_routes.items.size() == 8 and baseline_routes.items.all(
		func(route: Dictionary) -> bool: return expansion_routes.items.has(route)),
		"the expansion adds market and store routes while preserving the original route identities")
	if initial.tick > 100:
		trace.append("tick %d" % (initial.tick - 100))
	trace.append("build 1 %d" % recipe)
	_compare_cli(trace, simulation.state_hash())

	_check(app.line_picker.item_count == 2, "the expansion has two separately selectable production lines")
	app.line_picker.select(1)
	app.line_picker.item_selected.emit(1)
	var second_line: int = app.recipe_module
	app.line_toggle.pressed.emit()
	_check(not app.line_enabled, "the selected line can be paused independently")
	app.line_picker.select(0)
	app.line_picker.item_selected.emit(0)
	_check(app.line_enabled and app.recipe_module != second_line, "the other line remains running")
	app._select_facility(6)
	_check(app.trade_group.visible, "the new store can set its chair price")
	app.step_button.pressed.emit()
	_check(app.snapshot.shipments.any(func(row: Dictionary) -> bool: return row.destination == 5),
		"the new factory receives market deliveries")

	app._select_facility(3)
	app.table_button.pressed.emit()
	_check(app.snapshot.tables_available and app.line_picker.item_count == 2 and app.line_enabled,
		"the added table line opens alongside chairs and is selected")
	_check(simulation.add_table_line() == 0, "the table line cannot be added twice")
	app._select_facility(4)
	_check(app.offer_picker.item_count == 2, "the downtown store offers both products")
	app.offer_picker.select(1)
	app.offer_picker.item_selected.emit(1)
	_check(app._price_cents(app.price_field.text) == 240, "tables display their own price")
	app.price_field.text = "2.75"
	app.price_apply.pressed.emit()
	var sales: Dictionary = app._facility().modules[1]
	_check(sales.offers[0].price == 125 and sales.offers[1].price == 275,
		"editing tables preserves the chair price")

	var expanded := simulation.save_state()
	var expanded_hash := simulation.state_hash()
	var expanded_routes := simulation.production_routes()
	_check(expanded_routes.items.size() == 9, "the same transfer exposes a separate route entry for tables")
	app._select_facility(6)
	_key(root, KEY_F7)
	_check(app.network.facility_buttons.has(6), "the view displays the second store when it exists")
	_write_save(app.SAVE_PATH, baseline)
	app._load()
	_check(simulation.state_hash() == baseline_hash and app.map.markers.size() == 4
		and app.map.vacant_labels[5].visible and app.facility_id == 1, "loading the original layout clears expansion sites")
	_check(not app.network.facility_buttons.has(6) and simulation.production_routes() == baseline_routes,
		"loading the base save removes expansion nodes and restores original routes")
	_write_save(app.SAVE_PATH, expanded)
	app._load()
	_check(simulation.state_hash() == expanded_hash and app.map.markers.size() == 6
		and app.snapshot.tables_available, "loading restores both buildings, table production and prices")
	_check(app.network.facility_buttons.has(6) and simulation.production_routes() == expanded_routes,
		"expanded saves restore the same production network and route identities")
	app._show_map()
	app._select_facility(4)


func _write_save(path: String, document: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	_check(file != null, "test can replace its isolated save")
	if file != null:
		file.store_string(document)
		file.close()


func _compare_cli(commands: PackedStringArray, expected: String) -> void:
	var cli := OS.get_environment("DASCAPITAL_SMOKE_CLI")
	if cli.is_empty():
		return
	var process := OS.execute_with_pipe(cli, ["--jsonl"], true)
	_check(process.has("stdio"), "CLI replay starts")
	if not process.has("stdio"):
		return
	var stream: FileAccess = process.stdio
	_check(stream.store_string("\n".join(commands) + "\nstatus\n/quit\n"), "CLI receives the same commands")
	for command in commands:
		var response: Variant = JSON.parse_string(stream.get_line())
		_check(response is Dictionary and response.get("ok", false), "CLI accepts " + command)
	var report: Variant = JSON.parse_string(stream.get_line())
	_check(report is Dictionary and report.get("ok", false) and report.get("state_hash") == expected,
		"CLI and Godot replay hashes match")
	stream.close()


func _key(view: Viewport, code: Key) -> void:
	var press := InputEventKey.new()
	press.keycode = code
	press.pressed = true
	view.push_input(press, true)
	var release := press.duplicate() as InputEventKey
	release.pressed = false
	view.push_input(release, true)


func _check(condition: bool, problem: String) -> void:
	if not condition:
		printerr("DasCapital smoke: ", problem)
		failures += 1
