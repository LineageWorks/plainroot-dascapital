#include "capitalism/simulation.hpp"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

#include <cstdint>
#include <exception>
#include <limits>
#include <sstream>
#include <string_view>

namespace plainroot::dascapital {
namespace {

namespace sim = capitalism::sim;
using namespace godot;

constexpr int kMaxSteps = 100;
constexpr int kMaxSaveBytes = 8 * 1024 * 1024;
constexpr int kMaxProductionRoutes = 96;
constexpr sim::FactoryId kFurnitureFactory = 3;
constexpr sim::FactoryId kFurnitureStore = 4;
constexpr sim::FactoryId kExpansionFactory = 5;
constexpr sim::FactoryId kExpansionStore = 6;

String text(std::string_view value)
{
    return String::utf8(value.data(), static_cast<int64_t>(value.size()));
}

bool valid_id(int64_t id)
{
    return id > 0 && id <= std::numeric_limits<sim::Id>::max();
}

Dictionary inventory_snapshot(const sim::Inventory& inventory)
{
    Array items;
    for (const auto& [product, quantity] : inventory.stock_by_product()) {
        Dictionary item;
        item["product"] = static_cast<int>(product);
        item["name"] = text(sim::product_name(product));
        item["quantity"] = quantity;
        item["quality"] = static_cast<int>(inventory.quality(product));
        items.push_back(item);
    }
    Dictionary snapshot;
    snapshot["stock"] = items;
    snapshot["capacity"] = inventory.capacity();
    snapshot["used"] = inventory.used_capacity();
    snapshot["reserved"] = inventory.reserved_capacity();
    return snapshot;
}

Dictionary module_snapshot(const sim::FactoryModule& module)
{
    Dictionary snapshot;
    snapshot["id"] = static_cast<int64_t>(module.id);
    snapshot["name"] = text(module.name);
    snapshot["type"] = text(sim::module_type_name(module.type));
    snapshot["enabled"] = module.enabled;
    snapshot["status"] = text(sim::block_reason_name(module.block_reason));
    snapshot["recipe"] = static_cast<int64_t>(module.recipe_id.value_or(0));
    snapshot["batch_start"] = module.active_batch ? static_cast<int64_t>(module.active_batch->start_tick) : -1;
    snapshot["batch_finish"] = module.active_batch ? static_cast<int64_t>(module.active_batch->finish_tick) : -1;
    if (module.inventory) snapshot["inventory"] = inventory_snapshot(*module.inventory);

    Array offers;
    for (const auto& [product, offer] : module.sale_offers) {
        Dictionary item;
        item["product"] = static_cast<int>(product);
        item["name"] = text(sim::product_name(product));
        item["price"] = offer.unit_price;
        offers.push_back(item);
    }
    snapshot["offers"] = offers;
    return snapshot;
}

class DasCapitalSimulation : public RefCounted {
    GDCLASS(DasCapitalSimulation, RefCounted)

public:
    void reset()
    {
        simulation_ = sim::Simulation::make_furniture_scenario();
    }

    int64_t advance(int64_t steps)
    {
        if (steps < 1 || steps > kMaxSteps) return 0;
        const auto before = simulation_.tick();
        simulation_.run(static_cast<sim::Tick>(steps));
        return static_cast<int64_t>(simulation_.tick() - before);
    }

    bool set_price(int64_t module, int64_t product, int64_t price)
    {
        return valid_id(module) && product >= 0 && product <= static_cast<int>(sim::Product::Tables) &&
            simulation_.set_sale_price(static_cast<sim::ModuleId>(module), static_cast<sim::Product>(product), price);
    }

    int64_t build_chair_factory(int64_t recipe)
    {
        if (!valid_id(recipe) || simulation_.factories().size() != kFurnitureStore) return 0;
        const auto company = simulation_.factory(kFurnitureFactory).owner;
        const auto built = simulation_.build_chair_factory(company, static_cast<sim::RecipeId>(recipe));
        return built ? built->first : 0;
    }

    int64_t add_table_line()
    {
        sim::ModuleId transfer = 0;
        sim::ModuleId retail = 0;
        for (const auto id : simulation_.factory(kFurnitureFactory).modules) {
            const auto& module = simulation_.module(id);
            if (module.internal_transfer && module.internal_transfer->target_stock.count(sim::Product::Chairs))
                transfer = id;
        }
        for (const auto id : simulation_.factory(kFurnitureStore).modules) {
            const auto& module = simulation_.module(id);
            if (module.type == sim::ModuleType::B2CSale && module.sale_offers.count(sim::Product::Chairs))
                retail = id;
        }
        return simulation_.add_table_line(transfer, retail).value_or(0);
    }

    bool set_recipe(int64_t module, int64_t recipe)
    {
        return valid_id(module) && valid_id(recipe) &&
            simulation_.set_manufacturing_recipe(static_cast<sim::ModuleId>(module), static_cast<sim::RecipeId>(recipe));
    }

    bool set_module_enabled(int64_t module, bool enabled)
    {
        return valid_id(module) &&
            simulation_.set_module_enabled(static_cast<sim::ModuleId>(module), enabled);
    }

    String state_hash() const { return text(simulation_.state_hash()); }

    String save_state() const
    {
        std::ostringstream stream;
        simulation_.save(stream);
        return text(stream.str());
    }

    bool load_state(const String& document)
    {
        const auto bytes = document.utf8();
        if (bytes.length() == 0 || bytes.length() > kMaxSaveBytes) return false;
        try {
            std::istringstream stream(std::string(bytes.get_data(), bytes.length()));
            auto restored = sim::Simulation::load(stream);
            if (restored.tick() > static_cast<sim::Tick>(std::numeric_limits<int64_t>::max())) return false;
            const auto layout = sim::Simulation::make_furniture_scenario();
            const auto count = restored.factories().size();
            if (count != kFurnitureStore && count != kExpansionStore) return false;
            if (restored.companies().size() != layout.companies().size()) return false;
            for (const auto& [id, factory] : layout.factories()) {
                const auto entry = restored.factories().find(id);
                if (entry == restored.factories().end() || entry->second.name != factory.name ||
                    entry->second.owner != factory.owner) return false;
            }
            if (count == kExpansionStore) {
                const auto owner = layout.factory(kFurnitureFactory).owner;
                for (const auto id : {kExpansionFactory, kExpansionStore}) {
                    const auto entry = restored.factories().find(id);
                    if (entry == restored.factories().end() || entry->second.owner != owner) return false;
                }
            }
            simulation_ = std::move(restored);
            return true;
        } catch (const std::exception&) {
            return false;
        }
    }

    Dictionary snapshot() const
    {
        Dictionary frame;
        frame["tick"] = static_cast<int64_t>(simulation_.tick());
        frame["outcome"] = static_cast<int>(simulation_.outcome());
        frame["retail_sales"] = simulation_.stats().units_sold_b2c;
        frame["cents_per_dollar"] = sim::kCentsPerDollar;
        frame["max_price"] = sim::kMaxMarketPrice;
        frame["profit_target"] = simulation_.profit_target();
        frame["expansion_site_empty"] = simulation_.factories().size() == kFurnitureStore;
        frame["construction_cost"] = sim::kFactoryConstructionCost;
        frame["minimum_cash_reserve"] = sim::kFactoryMinimumCashReserve;
        frame["tables_available"] =
            simulation_.market_demand_rules().count({sim::SaleChannel::B2C, sim::Product::Tables}) != 0;

        Array companies;
        for (const auto& [id, company] : simulation_.companies()) {
            Dictionary item;
            item["id"] = static_cast<int64_t>(id);
            item["cash"] = company.cash;
            item["cash_change"] = company.cash - company.starting_cash;
            companies.push_back(item);
        }
        frame["companies"] = companies;

        Array factories;
        for (const auto& [id, factory] : simulation_.factories()) {
            Dictionary item;
            item["id"] = static_cast<int64_t>(id);
            item["name"] = text(factory.name);
            Array modules;
            for (const auto module : factory.modules)
                modules.push_back(module_snapshot(simulation_.module(module)));
            item["modules"] = modules;
            factories.push_back(item);
        }
        frame["factories"] = factories;

        Array recipes;
        for (const auto& [id, recipe] : simulation_.recipes()) {
            Dictionary item;
            item["id"] = static_cast<int64_t>(id);
            item["name"] = text(recipe.name);
            item["duration"] = static_cast<int64_t>(recipe.duration_ticks);
            Array products;
            for (const auto& output : recipe.outputs) products.push_back(static_cast<int>(output.first));
            item["products"] = products;
            item["makes_chairs"] = recipe.outputs.size() == 1 && recipe.outputs.count(sim::Product::Chairs) != 0;
            recipes.push_back(item);
        }
        frame["recipes"] = recipes;

        Array shipments;
        for (const auto& [id, shipment] : simulation_.shipments()) {
            Dictionary item;
            item["id"] = static_cast<int64_t>(id);
            item["source"] = shipment.source_inventory ?
                static_cast<int64_t>(simulation_.module(*shipment.source_inventory).factory_id) : 0;
            item["destination"] = static_cast<int64_t>(simulation_.module(shipment.destination_inventory).factory_id);
            item["product"] = text(sim::product_name(shipment.product));
            item["quantity"] = shipment.quantity;
            item["dispatch_tick"] = static_cast<int64_t>(shipment.dispatch_tick);
            item["arrival_tick"] = static_cast<int64_t>(shipment.arrival_tick);
            shipments.push_back(item);
        }
        frame["shipments"] = shipments;
        return frame;
    }

    Dictionary production_routes() const
    {
        Array routes;
        Dictionary result;
        const auto add = [&](sim::ModuleId rule, sim::ModuleId origin, sim::ModuleId destination,
                             sim::Product product, bool enabled) {
            if (routes.size() >= kMaxProductionRoutes) return false;
            const auto from = origin ? simulation_.module(origin).factory_id : 0;
            const auto to = simulation_.module(destination).factory_id;
            Dictionary route;
            route["id"] = text(std::to_string(rule) + ":" + std::to_string(origin) + ":" +
                std::to_string(static_cast<int>(product)));
            route["source"] = static_cast<int64_t>(from);
            route["destination"] = static_cast<int64_t>(to);
            route["product"] = text(sim::product_name(product));
            route["enabled"] = enabled;
            routes.push_back(route);
            return true;
        };
        const auto collect = [&]() {
            for (const auto& [id, module] : simulation_.modules()) {
                if (const auto& market = module.market_input) {
                    if (!add(id, 0, market->destination_inventory, market->product, module.enabled)) return false;
                }
                if (const auto& transfer = module.internal_transfer) {
                    for (const auto source : transfer->source_inventories)
                        for (const auto& [product, count] : transfer->target_stock)
                            if (count > 0 && !add(id, source, transfer->destination_inventory, product, module.enabled))
                                return false;
                }
            }
            return true;
        };
        result["truncated"] = !collect();
        result["items"] = routes;
        return result;
    }

protected:
    static void _bind_methods()
    {
        ClassDB::bind_method(D_METHOD("reset"), &DasCapitalSimulation::reset);
        ClassDB::bind_method(D_METHOD("advance", "steps"), &DasCapitalSimulation::advance);
        ClassDB::bind_method(D_METHOD("set_price", "module", "product", "price"), &DasCapitalSimulation::set_price);
        ClassDB::bind_method(D_METHOD("build_chair_factory", "recipe"), &DasCapitalSimulation::build_chair_factory);
        ClassDB::bind_method(D_METHOD("add_table_line"), &DasCapitalSimulation::add_table_line);
        ClassDB::bind_method(D_METHOD("set_recipe", "module", "recipe"), &DasCapitalSimulation::set_recipe);
        ClassDB::bind_method(D_METHOD("set_module_enabled", "module", "enabled"), &DasCapitalSimulation::set_module_enabled);
        ClassDB::bind_method(D_METHOD("snapshot"), &DasCapitalSimulation::snapshot);
        ClassDB::bind_method(D_METHOD("production_routes"), &DasCapitalSimulation::production_routes);
        ClassDB::bind_method(D_METHOD("state_hash"), &DasCapitalSimulation::state_hash);
        ClassDB::bind_method(D_METHOD("save_state"), &DasCapitalSimulation::save_state);
        ClassDB::bind_method(D_METHOD("load_state", "document"), &DasCapitalSimulation::load_state);
    }

private:
    sim::Simulation simulation_ = sim::Simulation::make_furniture_scenario();
};

void initialize(ModuleInitializationLevel level)
{
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) GDREGISTER_CLASS(DasCapitalSimulation);
}

void terminate(ModuleInitializationLevel) {}

} // namespace
} // namespace plainroot::dascapital

extern "C" GDExtensionBool GDE_EXPORT plainroot_dascapital_library_init(
    GDExtensionInterfaceGetProcAddress get_proc_address,
    GDExtensionClassLibraryPtr library,
    GDExtensionInitialization* initialization)
{
    godot::GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
    init.register_initializer(plainroot::dascapital::initialize);
    init.register_terminator(plainroot::dascapital::terminate);
    init.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
