# DasCapital

DasCapital is a 3D production and market game. The first playable scenario
connects a timber works, textile mill, chair factory, and furniture store.
The separate [CapitalismGameCore](https://github.com/LineageWorks/CapitalismGameCore) checkout owns
the deterministic simulation, its CLI, and the source timber model.

[Plainroot Games](https://github.com/LineageWorks/plainroot-games) pins this
game, CapitalismGameCore, and the shared Godot integration as submodules.
Run these commands from the Games root with its submodules initialized and
the sibling Plainroot API built.

```sh
just run-dascapital
just --set locale he run-dascapital
just test-dascapital
just stage-dascapital
```

The staged executable is `.stage/usr/bin/plainroot-dascapital`. The workspace
uses the pinned Linux Godot editor, export template, and C++ bindings.

## Play the furniture scenario

- Select a building on the map or in the facility picker. F1 through F4 open
  the starting facilities. F5 and F6 select the expansion factory and store
  once they open.
- Start the clock or advance one tick at a time. The inventory and operations
  panels show stock, reservations, and active production.
- Choose a shipment to highlight its truck and route. The inspector shows
  the cargo and expected arrival tick.
- Open **Production network** or press F7 for the furniture supply view.
  Dashed routes are configured and solid routes have shipments in transit.
  Choose a facility to inspect stock space, reservations, active batches,
  and connected goods. Choose a shipment to highlight it on the map.
- Enter the store's chair price in dollars. The simulation, CLI commands, and
  save files store whole cents. For example, 1000 cents is $10.00. The company
  starts with $50,000 and wins after earning $1,000,000 in net profit. The HUD
  shows both accumulated profit and its target. Loading a save restores that
  run’s original target.
- To switch chair recipes during production,
  stop the line, let the current batch finish, choose a recipe, and restart
  the line.
- **Expand** quotes construction and remaining cash for a second chair factory
  and store. Choose a chair recipe and build on the designated plots. The
  factory has two independently managed lines and buys its inputs from the
  market. Both stores compete for the same regional chair demand.
- In the original chair factory, choose **Add table line** to use a spare
  production cell. Tables consume two beams per batch and share the existing
  delivery to the downtown furniture store. Select chairs or tables in that
  store to set each selling price separately.
- **Save** writes the local furniture slot. **Load** opens it paused and
  restores in-progress production and shipments.

The Godot adapter accepts typed actions and makes copies of the data the UI
displays. Godot owns the map, animation, and HUD. The simulation owns time,
inventory, decisions, and the save format. The workbench follows the Plainroot
system theme and uses the game's English, German, Italian, Russian, Arabic,
and Hebrew catalogs. Game speed is stored separately from the saved simulation.

[Artwork credits](ARTWORK.md) cover the Plainroot Art identity assets used
in the app and Linux launcher.

## License

The software is licensed under the [GNU General Public License](LICENSE),
version 3 or any later version (`GPL-3.0-or-later`).
Original Plainroot artwork is credited to Lineage Works under
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). See [artwork notices](LICENSE.artwork).
