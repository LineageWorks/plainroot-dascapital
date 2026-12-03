cmake_minimum_required(VERSION 3.21)
project(plainroot_dascapital LANGUAGES CXX)

set(PLAINROOT_GODOT_DIR "" CACHE PATH "Plainroot shared Godot extension")
set(CAPITALISM_CORE_DIR "" CACHE PATH "Pinned CapitalismGameCore source checkout")

add_subdirectory("${PLAINROOT_GODOT_DIR}" plainroot-godot)
# Keep the upstream standalone configure defaults and use its core target here.
set(BUILD_SIMULATION_TESTS OFF)
add_subdirectory("${CAPITALISM_CORE_DIR}" capitalism-core EXCLUDE_FROM_ALL)
set_target_properties(simulation_core PROPERTIES POSITION_INDEPENDENT_CODE ON)

add_library(plainroot_dascapital SHARED simulation_extension.cpp)
target_compile_features(plainroot_dascapital PRIVATE cxx_std_23)
target_link_libraries(plainroot_dascapital PRIVATE godot::cpp simulation_core)
set_target_properties(plainroot_dascapital PROPERTIES
    CXX_VISIBILITY_PRESET hidden
    VISIBILITY_INLINES_HIDDEN ON
)
install(TARGETS plainroot_dascapital LIBRARY DESTINATION bin)
