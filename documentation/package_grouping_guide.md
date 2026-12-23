# Grouping components into packages

Target Layout keeps one physical component per directory and one `STATIC` CMake target per component. That granularity enforces strict compiler boundaries and levelization during development. When a codebase grows to hundreds of components, you can group cohesive components into packages without giving up internal component isolation.

This repository is small enough to stay flat in real life. It intentionally organizes components under `targets/data/` and `targets/observability/` with dedicated leaf package targets `data_package` and `observability_package` as a live educational example.

## Application repositories versus library repositories

In John Lakos's physical design ethos, reusable library packages and end user applications have distinct lifecycles and release boundaries. Mixing an executable deliverable and a reusable library SDK inside one project is discouraged in production.

For educational maintainability, this repository models a single **production executable** rather than maintaining two separate repositories. Its packages serve internal application goals such as decluttering and faster incremental link times. When you build a standalone library repository instead, the exact same component rules, one name conventions, and `SHARED` package structure apply, and you expose the package target to external consumers with `install(TARGETS ... EXPORT ...)` and `find_package()`.

## Why group components into packages

Keep the core design strategy of compiling every internal component as a `STATIC` library. As a repository grows, grouping cohesive components into packages solves three common scaling issues.

* **Decluttering.** Moving cohesive subsystems into package subdirectories keeps `targets/` organized and makes active code easy to navigate.
* **Faster link times.** Collapsing several `STATIC` components into a single `SHARED` package library shrinks downstream link lines and speeds up daily incremental builds.
* **Clean library distribution.** In a standalone library repository, exporting a package target lets external projects consume an entire subsystem through `find_package()` without exposing every internal component target.

Package grouping trades fine grained DAG visibility for shorter `target_link_libraries` lists. Only group components that downstream consumers genuinely use together, or consumers will pull in redundant dependencies.

## Two valid ways to define a package grouping

Once components live together in a package folder, Target Layout supports two ways to expose them through a single master target while preserving `STATIC` internal components.

* **Option 1 `INTERFACE` umbrella.** An `INTERFACE` target has no binary output of its own and simply forwards a list of internal `STATIC` component targets to consumers.
* **Option 2 `SHARED` library over `STATIC` components.** A `SHARED` target folds the internal `STATIC` archives into a single `.so` binary while keeping each internal component as an isolated `STATIC` library for its own unit tests.

## Comparison of component package options

| Package option | Downstream link time | Internal target isolation | Cross boundary LTO | Shared dependency safety | Best fit |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Option 1 `INTERFACE` umbrella | Unchanged because all `.a` files stay on link line | Leaks internal targets into consumer links and exports | Full LTO across every component | Safe for static builds | Static only builds wanting shorter link lists |
| Option 2 `SHARED` over `STATIC` | Fast because consumers link one `.so` file | Hides internal `STATIC` targets behind one `.so` boundary | Blocked at `.so` boundary | Foundational targets shared across `.so` boundaries must also be `SHARED` | Large codebases optimizing link time and packaging |

## How each option compares

**Option 1 `INTERFACE` umbrella target.** An `INTERFACE` target is the simplest choice when you only want downstream `CMakeLists.txt` files to name one target. Its main drawback is that CMake still expands the umbrella into every underlying `.a` archive on the linker command line, so link times do not improve. In a library repository, `install(EXPORT ...)` also requires every internal `STATIC` target to be exported alongside the umbrella. Use Option 1 only in static only builds where shared libraries are not allowed.

**Option 2 `SHARED` library over `STATIC` components.** Wrapping internal `STATIC` archives into a single `SHARED` library delivers the primary benefits of package grouping at scale. Downstream executables and packages link one pre-linked `.so` file instead of resolving dozens of archives, which cuts incremental link times. The tradeoffs are runtime `.so` loading via `RPATH`, no cross boundary LTO inlining into the package, and the shared dependency rule. Any foundational component linked by both a `SHARED` package and another binary must also cross a `SHARED` boundary to avoid duplicate static state.

## Why `OBJECT` libraries are discouraged

A common CMake suggestion is to convert internal components from `STATIC` to `OBJECT` and merge them into a single `.a` archive using `$<TARGET_OBJECTS:...>`. That pattern conflicts with Target Layout's Lakos component model and is intentionally excluded here.

* **Broken transitive `PRIVATE` dependencies.** In CMake, linking one `OBJECT` library privately to another does not propagate the second library's object files to downstream executables. For example, `db_export` links `item_proto` privately. Converting both to `OBJECT` libraries breaks `db_exportTEST` at link time unless you leak `item_proto` as `PUBLIC` or duplicate private dependencies in test targets.
* **Broken component uniformity.** Every component in Target Layout uses the exact same `STATIC` library template regardless of whether it lives at the root of `targets/` or inside a package folder. Changing a component's target type to `OBJECT` couples its own `CMakeLists.txt` to its parent's packaging choice.

## Live package layout in this repository

This repository demonstrates Option 2 with two `SHARED` packages alongside two standalone top level components.

```text title="Live package directory layout"
targets/
├── CMakeLists.txt
├── app/
├── tbb_algos/
├── data/
│   ├── CMakeLists.txt
│   ├── data_package/
│   │   └── CMakeLists.txt
│   ├── database_manager/
│   ├── db_export/
│   └── item_proto/
└── observability/
    ├── CMakeLists.txt
    ├── observability_package/
    │   └── CMakeLists.txt
    ├── journal/
    ├── journal_policy_example/
    └── perf_scope/
```

* **`targets/observability/` and `observability_package`.** The router registers `journal`, `perf_scope`, `journal_policy_example`, and the leaf package target `observability_package`. That `SHARED` target wraps the three components into `libobservability_package.so` so both `data_package` and `app` share one ring buffer instance.
* **`targets/data/` and `data_package`.** The router registers `database_manager`, `db_export`, `item_proto`, and the leaf package target `data_package`. That `SHARED` target wraps the three components into `libdata_package.so`. Its internal components link `PUBLIC ${PROJECT_NAME}::observability_package` across the package boundary while linking internal `item_proto` directly as `STATIC`.
* **`targets/tbb_algos/` and `targets/app/`.** Remain standalone top level components to show that you only group components when cohesion justifies a package. `app` stays strictly at the top of the dependency graph.

Every router `CMakeLists.txt` simply discovers and registers child subdirectories. Adding a component or moving it between flat and nested router folders requires zero edits to `#include` directives or `target_link_libraries` calls.

## Step 1 Keep router files single purpose

Router directories exist purely for navigation and never declare library targets. `targets/CMakeLists.txt`, `targets/data/CMakeLists.txt`, and `targets/observability/CMakeLists.txt` share the exact same content.

```cmake title="targets/data/CMakeLists.txt"
# Auto-register subdirectories: leaf directories declare one CMake target; container directories route further.
# Adding a component or router folder never requires editing parent CMakeLists.txt files.
file(GLOB COMPONENT_DIRS LIST_DIRECTORIES true CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/*")
list(SORT COMPONENT_DIRS)
foreach(DIR ${COMPONENT_DIRS})
    if(IS_DIRECTORY "${DIR}" AND EXISTS "${DIR}/CMakeLists.txt")
        add_subdirectory("${DIR}")
    endif()
endforeach()
```

Folder hierarchy and library grouping stay completely decoupled. As long as every leaf target directory keeps a globally unique name, CMake resolves sibling targets and `ALIAS` names at generate time regardless of traversal order or nesting depth.

## Step 2 Define the leaf package target

Place the package target inside its own leaf directory such as `targets/data/data_package/CMakeLists.txt`. Declare `PACKAGE_TARGETS` explicitly so internal helpers or tools inside the same router folder are never swept into the shared library accidentally.

```cmake title="targets/data/data_package/CMakeLists.txt target list"
cmake_path(GET CMAKE_CURRENT_LIST_DIR FILENAME DIR_NAME)

set(PACKAGE_TARGETS
    ${PROJECT_NAME}::database_manager
    ${PROJECT_NAME}::db_export
    ${PROJECT_NAME}::item_proto
)
```

Choose Option 1 or Option 2 based on the tradeoffs above.

### Option 1 `INTERFACE` umbrella target

```cmake title="INTERFACE umbrella target"
add_library(${DIR_NAME} INTERFACE)
add_library(${PROJECT_NAME}::${DIR_NAME} ALIAS ${DIR_NAME})

target_link_libraries(${DIR_NAME} INTERFACE ${PACKAGE_TARGETS})
```

### Option 2 `SHARED` library over `STATIC` components

Because the `SHARED` target has no component `.cpp` files of its own, generate a tiny anchor file in `${CMAKE_CURRENT_BINARY_DIR}` and link the internal `STATIC` targets with `$<LINK_LIBRARY:WHOLE_ARCHIVE,...>` so the linker retains all object files. Re-export the internal `INTERFACE_INCLUDE_DIRECTORIES` and any `PUBLIC` dependencies so downstream consumers can include the component headers.

```cmake title="targets/data/data_package/CMakeLists.txt"
set(PACKAGE_ANCHOR "${CMAKE_CURRENT_BINARY_DIR}/${DIR_NAME}_anchor.cpp")
if(NOT EXISTS "${PACKAGE_ANCHOR}")
    file(WRITE "${PACKAGE_ANCHOR}" "// Anchor translation unit for ${DIR_NAME} shared library.\n")
endif()

add_library(${DIR_NAME} SHARED "${PACKAGE_ANCHOR}")
add_library(${PROJECT_NAME}::${DIR_NAME} ALIAS ${DIR_NAME})

include(${CMAKE_BINARY_DIR}/target_properties.cmake)
include(${CMAKE_BINARY_DIR}/target_compile_options.cmake)

set_target_properties(
    ${DIR_NAME}
    PROPERTIES
        VERSION ${PROJECT_VERSION}
        SOVERSION ${PROJECT_VERSION_MAJOR}
        CXX_CLANG_TIDY ""
        CXX_INCLUDE_WHAT_YOU_USE ""
        CXX_CPPCHECK ""
)

target_link_libraries(
    ${DIR_NAME}
    PRIVATE "$<LINK_LIBRARY:WHOLE_ARCHIVE,${PACKAGE_TARGETS}>"
    PUBLIC PkgConfig::protobuf ${PROJECT_NAME}::observability_package
)

foreach(COMP_TARGET ${PACKAGE_TARGETS})
    string(REPLACE "${PROJECT_NAME}::" "" RAW_TARGET "${COMP_TARGET}")
    target_include_directories(
        ${DIR_NAME}
        PUBLIC $<TARGET_PROPERTY:${RAW_TARGET},INTERFACE_INCLUDE_DIRECTORIES>
    )
endforeach()
```

When building a `SHARED` package library with hidden symbol visibility or targeting Windows DLLs, generate an export header with `GenerateExportHeader` and propagate the export macro definition to the internal `STATIC` components using a generator expression.

```cmake title="Export header propagation for hidden visibility builds"
include(GenerateExportHeader)

generate_export_header(${DIR_NAME}
    EXPORT_FILE_NAME "${CMAKE_CURRENT_BINARY_DIR}/${DIR_NAME}/${DIR_NAME}_export.h"
)

target_sources(${DIR_NAME} PUBLIC
    FILE_SET ${DIR_NAME}_export TYPE HEADERS
    BASE_DIRS "${CMAKE_CURRENT_BINARY_DIR}"
    FILES "${CMAKE_CURRENT_BINARY_DIR}/${DIR_NAME}/${DIR_NAME}_export.h"
)

foreach(COMP_TARGET ${PACKAGE_TARGETS})
    string(REPLACE "${PROJECT_NAME}::" "" RAW_TARGET "${COMP_TARGET}")
    target_compile_definitions(${RAW_TARGET} PRIVATE
        $<$<STREQUAL:$<TARGET_PROPERTY:${DIR_NAME},TYPE>,SHARED_LIBRARY>:${DIR_NAME}_EXPORTS>
    )
endforeach()
```

## What stays unchanged inside the package

Moving components into a router folder does not relax any component rules. Internal components remain `STATIC` libraries, still use `#include <tle/<name>/<name>.hpp>`, keep dependencies `PRIVATE` whenever possible, and own their colocated `<name>TEST/` and `<name>BENCH/` targets. `tle::journal::extract_component` reads the leaf component directory at any nesting depth so runtime logs attribute every record to its physical component without requiring a `_package` folder suffix.
