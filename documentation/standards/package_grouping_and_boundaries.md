# Package grouping and boundaries

## Core principle

Keep every physical component as an isolated `STATIC` library under the one name rule. When cohesive components are grouped into a package folder under `targets/`, wrap them in a `SHARED` package target and enforce strict package boundaries for all external consumers.

## Mandatory rules

**Link package targets from outside the package.** Components and executables outside a package folder must link the `SHARED` package target such as `${PROJECT_NAME}::observability_package` or `${PROJECT_NAME}::data_package`. Never reach inside a package folder to link an internal `STATIC` component directly from outside. Linking an internal `STATIC` target across a `.so` boundary duplicates static state such as flight recorder ring buffers.

**Keep internal components as `STATIC` libraries.** Moving a component into a package folder must never change its target type to `OBJECT`. CMake `OBJECT` libraries break transitive `PRIVATE` link closures for colocated unit tests and couple component build files to parent packaging choices.

**Use the `*_package` directory naming convention.** Name every package folder with the `_package` suffix under `targets/`. Runtime logging in `tle::journal::extract_component` unwraps `*_package/` segments automatically so logs continue to attribute records to the underlying physical component.

**Enforce cohesion before grouping.** Only move components into a package when consumers genuinely use them together. Keep unrelated components standalone at the root of `targets/` so downstream binaries do not pull in unused dependencies.

**Separate application and library release boundaries.** Mixing a production executable and a reusable `find_package` library SDK in one repository is discouraged in production. This repository models a production executable with internal `SHARED` packages. Do not add external `install(EXPORT ...)` SDK targets unless the repository is explicitly converted into a standalone library project.

**Provide a build tree anchor for sourceless `SHARED` packages.** Generate a tiny anchor `.cpp` file in `${CMAKE_CURRENT_BINARY_DIR}` for the `SHARED` package target, link internal `STATIC` components with `$<LINK_LIBRARY:WHOLE_ARCHIVE,...>`, re-export internal `INTERFACE_INCLUDE_DIRECTORIES`, and suppress static analysis tools on the generated anchor target.
