# Package grouping and boundaries

## Core principle

Keep every physical component as an isolated `STATIC` library under the one name rule. Separate pure router folders that only register subdirectories from dedicated leaf package targets that wrap cohesive components in a `SHARED` library.

## Mandatory rules

**Link package targets from outside the package.** Components and executables outside a package boundary must link the `SHARED` package target such as `${PROJECT_NAME}::observability_package` or `${PROJECT_NAME}::data_package`. Never reach inside a router folder to link an internal `STATIC` component directly from outside. Linking an internal `STATIC` target across a `.so` boundary duplicates static state such as flight recorder ring buffers.

**Separate router folders from leaf package targets.** Router directories such as `targets/`, `targets/data/`, and `targets/observability/` contain only a `CMakeLists.txt` that discovers and registers child subdirectories. Place the `SHARED` or `INTERFACE` package target in its own leaf directory such as `targets/data/data_package/` or `targets/observability/observability_package/`. That target declares its constituent `PACKAGE_TARGETS` explicitly instead of sweeping sibling directories automatically.

**Keep leaf target names globally unique.** Router folders exist solely for navigation and may be nested freely without affecting CMake target names or `#include` paths. Every leaf target directory must still carry a unique name because CMake target names and public include paths share a flat namespace. Runtime logging in `tle::journal::extract_component` extracts the leaf component folder at any nesting depth without requiring a folder suffix convention.

**Keep internal components as `STATIC` libraries.** Moving a component into a router folder must never change its target type to `OBJECT`. CMake `OBJECT` libraries break transitive `PRIVATE` link closures for colocated unit tests and couple component build files to parent packaging choices.

**Enforce cohesion before grouping.** Only bundle components into a package target when consumers genuinely use them together. Keep unrelated components standalone at the root of `targets/` so downstream binaries do not pull in unused dependencies.

**Separate application and library release boundaries.** Mixing a production executable and a reusable `find_package` library SDK in one repository is discouraged in production. This repository models a production executable with internal `SHARED` packages. Do not add external `install(EXPORT ...)` SDK targets unless the repository is explicitly converted into a standalone library project.

**Provide a build tree anchor for sourceless `SHARED` packages.** Generate a tiny anchor `.cpp` file in `${CMAKE_CURRENT_BINARY_DIR}` for the `SHARED` package target. Link internal `STATIC` components with `$<LINK_LIBRARY:WHOLE_ARCHIVE,...>`, re-export internal `INTERFACE_INCLUDE_DIRECTORIES`, and suppress static analysis tools on the generated anchor target.
