# Grouping components into packages

Target Layout keeps one physical component per directory and one CMake target per component. That granularity enforces strict compiler boundaries and levelization during development. When a codebase grows to hundreds of components, you can group components without giving up internal component isolation in different ways. Each approach has distinct pros and cons.

## Why group components into packages

Do not change project core design strategy of using `STATIC` components. As a repository grows, coupling components into a package or packages solves three common issues faced in large codebases.

* **Decluttering.** Moving seldom changed components into a subfolder as a package group keeps the component root directory organized and decluttered, making it easier to find active code.
* **Faster link times.** Collapsing several components into one shrinks downstream link lines, which especially improves fast daily test workflows.
* **Code reusability.** Packaging a subsystem as a standalone library enables cross project code reuse. Using `install(TARGETS ... EXPORT ...)` and `install(EXPORT ...)` lets you distribute the package as a single `CMake COMPONENT` for external projects to consume cleanly via `find_package()`.

Package grouping trades away fine grained DAG visibility for shorter `target_link_libraries` lists. Only group components that downstream consumers genuinely use together, or consumers will pull in redundant dependencies.

## Three ways to define a package grouping

Once components live together in a package folder, CMake gives you three ways to expose them through a single master target.

* **Option 1 `INTERFACE` umbrella.** An `INTERFACE` target has no binary output of its own and simply forwards a list of internal `STATIC` component targets to consumers.
* **Option 2 `SHARED` library over `STATIC` components.** A `SHARED` target folds the internal `STATIC` archives into a single `.so` or `.dll` binary, while keeping each internal component as an isolated `STATIC` library for its own tests.
* **Option 3 `STATIC` archive via `OBJECT` targets.** Internal components compile as `OBJECT` libraries, and the master `STATIC` target merges their object files into one `.a` archive.

## Comparison of component package options

| Package option | Downstream link time | CMake `EXPORT` and `COMPONENT` isolation | Cross boundary LTO | Shared dependency safety | Best fit |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Option 1 `INTERFACE` umbrella | Unchanged because all `.a` files stay on link line | Leaks internal targets into `EXPORT` set | Full LTO across every component | Safe for static builds | Small static only builds wanting shorter link lists |
| Option 2 `SHARED` over `STATIC` | Fast because consumers link one `.so` file | Hides internal `STATIC` targets behind one `CMake COMPONENT` | Blocked at `.so` boundary | Base targets shared by both `.so` and apps must be `SHARED` | Large codebases optimizing link time and packaging |
| Option 3 `STATIC` via `OBJECT` | Moderate because one `.a` replaces many | Hides internal objects, but requires manual `PRIVATE` deps | Full LTO across every component | Safe for single static binaries | Distributing one merged `.a` archive |

## How each option compares

**Option 1 `INTERFACE` umbrella target.** An `INTERFACE` target is the simplest choice when you only want downstream `CMakeLists.txt` files to name one target. Its main drawback is that CMake still expands the umbrella into every underlying `.a` archive on the linker command line, so link times do not improve. When installing with `install(EXPORT ...)`, CMake also requires every internal `STATIC` target to be exported alongside the umbrella. Use Option 1 only in static only builds where you cannot ship shared libraries and simply want shorter dependency lists.

**Option 2 `SHARED` library over `STATIC` components.** Wrapping internal `STATIC` archives into a single `SHARED` library delivers the main benefits of package grouping at scale. Downstream executables and test binaries link one pre-linked `.so` file instead of re-resolving dozens of archives, which cuts incremental link times. Because the internal `STATIC` components stay `PRIVATE` inside the shared object, you can export and install just the package target as one `CMake COMPONENT`. The tradeoffs are runtime `.so` loading via `RPATH`, loss of cross boundary LTO inlining into the package, and the rule that any foundational library linked by both the `.so` and an executable must also be `SHARED` to avoid duplicate static state.

**Option 3 `STATIC` archive via `OBJECT` targets.** Combining `$<TARGET_OBJECTS:...>` from internal `OBJECT` libraries produces one merged `.a` archive without runtime `.so` dependencies and preserves full LTO. However, CMake `OBJECT` libraries do not propagate `PRIVATE` link dependencies to the merged archive automatically. You must repeat third party `PRIVATE` dependencies on the package target itself, and downstream binaries still re-link the full merged archive on every build. Use Option 3 only when an external consumer specifically requires a single static `.a` deliverable.

## Step 1 Move components into a package folder

Create a new directory under `targets/` for the package and move the cohesive components inside it.

```text title="Package directory layout"
targets/
├── CMakeLists.txt
└── core_package/
    ├── CMakeLists.txt
    ├── database_manager/
    ├── db_export/
    └── item_proto/
```

Because `targets/CMakeLists.txt` discovers every subdirectory that contains a `CMakeLists.txt`, adding `targets/core_package/CMakeLists.txt` registers the package automatically without editing `targets/CMakeLists.txt` or the root `CMakeLists.txt`.

## Step 2 Auto register components and collect targets

Inside `targets/core_package/CMakeLists.txt`, reuse the same directory glob loop to register every component inside the package. Because every directory name matches its component target name under the one name rule, you can collect the component aliases automatically.

```cmake title="targets/core_package/CMakeLists.txt"
cmake_path(GET CMAKE_CURRENT_LIST_DIR FILENAME DIR_NAME)

set(PACKAGE_TARGETS "")
file(GLOB COMPONENT_DIRS LIST_DIRECTORIES true CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/*")
foreach(DIR ${COMPONENT_DIRS})
    if(IS_DIRECTORY "${DIR}" AND EXISTS "${DIR}/CMakeLists.txt")
        add_subdirectory("${DIR}")
        cmake_path(GET DIR FILENAME COMP_NAME)
        list(APPEND PACKAGE_TARGETS "${PROJECT_NAME}::${COMP_NAME}")
    endif()
endforeach()
```

## Step 3 Define the master package target

Choose one of the three target definitions in `targets/core_package/CMakeLists.txt` based on the tradeoffs above.

### Option 1 `INTERFACE` umbrella target

```cmake title="INTERFACE umbrella target"
add_library(${DIR_NAME} INTERFACE)
add_library(${PROJECT_NAME}::${DIR_NAME} ALIAS ${DIR_NAME})

target_link_libraries(${DIR_NAME} INTERFACE ${PACKAGE_TARGETS})
```

### Option 2 `SHARED` library over `STATIC` components

Because the `SHARED` target has no `.cpp` files of its own, link the internal `STATIC` targets with `$<LINK_LIBRARY:WHOLE_ARCHIVE,...>` so the linker does not strip their object files. Re-export the internal `INTERFACE_INCLUDE_DIRECTORIES` and any `PUBLIC` external dependencies so downstream consumers can include the component headers.

```cmake title="SHARED package target"
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

add_library(${DIR_NAME} SHARED)
add_library(${PROJECT_NAME}::${DIR_NAME} ALIAS ${DIR_NAME})

target_link_libraries(${DIR_NAME}
    PRIVATE
    "$<LINK_LIBRARY:WHOLE_ARCHIVE,${PACKAGE_TARGETS}>"
    PUBLIC
    PkgConfig::protobuf
    ${PROJECT_NAME}::journal
)

foreach(COMP_TARGET ${PACKAGE_TARGETS})
    string(REPLACE "${PROJECT_NAME}::" "" RAW_TARGET "${COMP_TARGET}")
    target_include_directories(${DIR_NAME} PUBLIC
        $<TARGET_PROPERTY:${RAW_TARGET},INTERFACE_INCLUDE_DIRECTORIES>
    )
endforeach()
```

When building a `SHARED` package library with hidden symbol visibility or targeting Windows DLLs, generate an export header with `GenerateExportHeader` and propagate the export macro definition to the internal `STATIC` components using a generator expression.

```cmake title="Export header propagation"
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

### Option 3 `STATIC` archive via `OBJECT` targets

Convert the internal components inside the package from `STATIC` to `OBJECT`, then merge their object files into one static archive. Repeat any third party `PRIVATE` dependencies from the internal components on the package target.

```cmake title="STATIC archive from OBJECT targets"
add_library(${DIR_NAME} STATIC)
add_library(${PROJECT_NAME}::${DIR_NAME} ALIAS ${DIR_NAME})

foreach(COMP_TARGET ${PACKAGE_TARGETS})
    string(REPLACE "${PROJECT_NAME}::" "" RAW_TARGET "${COMP_TARGET}")
    target_sources(${DIR_NAME} PRIVATE $<TARGET_OBJECTS:${RAW_TARGET}>)
    target_include_directories(${DIR_NAME} PUBLIC
        $<TARGET_PROPERTY:${RAW_TARGET},INTERFACE_INCLUDE_DIRECTORIES>
    )
endforeach()
```

## What stays unchanged inside the package

Moving components into a package folder does not relax any component rules. Internal components still use `#include <<name>/<name>.hpp>`, keep dependencies `PRIVATE` whenever possible, and own their colocated `<name>TEST/` and `<name>BENCH/` targets.
