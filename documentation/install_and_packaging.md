# Install and packaging

Target Layout Extended models a production Linux executable rather than a hybrid application and library SDK. Mixing an executable deliverable with a reusable `find_package` SDK in one release unit couples unrelated consumers and widens the supported ABI surface. The live CMake install rules therefore ship only runtime deliverables required to execute `app` and resolve its `systemd` message catalogs.

## What gets installed

Every install target uses standard Linux paths from `GNUInstallDirs` plus one project specific cache variable `TLE_INSTALL_CATALOGDIR` that defaults to `lib/systemd/catalog`.

```text
<prefix>/
├── bin/
│   └── app
├── lib64/
│   └── tle/
│       ├── libdata_package.so.1
│       ├── libdata_package.so.1.3.0
│       ├── libobservability_package.so.1
│       └── libobservability_package.so.1.3.0
├── lib/
│   └── systemd/
│       └── catalog/
│           ├── tle-database_manager.catalog
│           ├── tle-db_export.catalog
│           ├── tle-journal.catalog
│           ├── tle-journal_policy_example.catalog
│           ├── tle-perf_scope.catalog
│           └── tle-tbb_algos.catalog
└── share/
    └── doc/
        └── tle/
            └── LICENSE
```

**Executable binary.** The `app` target installs into `${CMAKE_INSTALL_BINDIR}`.

**Private runtime libraries.** Both `data_package` and `observability_package` install into `${CMAKE_INSTALL_LIBDIR}/${PROJECT_NAME}` with `NAMELINK_SKIP`. Placing internal shared libraries inside a private subdirectory without unversioned `.so` linker namelinks prevents external projects from accidentally linking against them.

**Message catalogs.** The shared template `cmake/templates/target_properties.cmake` checks each component directory for `${DIR_NAME}.catalog` and installs matching files into `${TLE_INSTALL_CATALOGDIR}` as `${PROJECT_NAME}-${DIR_NAME}.catalog`. Prefixing catalog filenames with `tle-` prevents collisions inside `/usr/lib/systemd/catalog`.

**License metadata.** `cmake/packaging.cmake` installs `LICENSE` under `${CMAKE_INSTALL_DOCDIR}`.

Public headers and static `.a` archives are intentionally excluded from installation. Exported target files and `find_package` config files are excluded as well.

## Relocatable RPATH resolution

Installed ELF binaries use `$ORIGIN` relative runtime search paths so `app` runs from any staging directory or system prefix without `LD_LIBRARY_PATH`.

**Application search path.** `targets/app/CMakeLists.txt` sets `INSTALL_RPATH` to `$ORIGIN/../${CMAKE_INSTALL_LIBDIR}/${PROJECT_NAME}`. When `app` starts from `<prefix>/bin/app`, the dynamic loader navigates one directory up and resolves the private package libraries inside `<prefix>/lib64/tle` or `<prefix>/lib/tle`.

**Package library search path.** `data_package` and `observability_package` both set `INSTALL_RPATH` to `$ORIGIN`. Because `data_package` links `observability_package`, the dynamic loader resolves that sibling library directly inside the private package directory.

## Staging an install locally

Build a release preset and install it into a local staging directory to verify the layout outside the build tree.

```bash
cmake --workflow --preset GNU_Default_Release_Verify
cmake --install build/GNU_Default_Release --prefix build/GNU_Default_Release/staging
build/GNU_Default_Release/staging/bin/app
```

You can inspect the embedded runtime search path with `readelf`.

```bash
readelf -d build/GNU_Default_Release/staging/bin/app | grep -E 'RPATH|RUNPATH'
readelf -d build/GNU_Default_Release/staging/lib64/tle/libdata_package.so.1.3.0 | grep -E 'RPATH|RUNPATH'
```

## Updating the systemd message catalog

After installing into `/usr` or installing the generated RPM package, rebuild the binary catalog index so `journalctl -x` expands component `MESSAGE_ID` entries.

```bash
sudo journalctl --update-catalog
```

## Building packages with CPack

`cmake/packaging.cmake` pulls package metadata directly from the root `project()` call. It reuses the project name, version, and description along with the homepage URL and `MIT-0` SPDX license. It always enables the `TGZ` generator and appends `RPM` whenever `rpmbuild` is present on the host.

`cmake/cpack_options.cmake` applies `/` as the packaging prefix for `TGZ` archives and `/usr` for `RPM` packages. `CPACK_RPM_EXCLUDE_FROM_AUTO_FILELIST_ADDITION` excludes `/usr/lib/systemd` and `/usr/lib/systemd/catalog` so the generated RPM does not claim ownership of system directories provided by `systemd`.

`rpmbuild` rejects build and package paths containing spaces. When working inside a directory with spaces, `cmake/packaging.cmake` skips adding `RPM` to the default generator list. You can still build an RPM locally by passing a space free output directory such as `cpack --preset GNU_Default_Release_Package -G RPM -B /tmp/tle_packages`.

Four package presets pair with the release configure presets in `CMakePresets.json`.

- `GNU_Default_Release_Package`
- `GNU_Custom_Release_Package`
- `Clang_Default_Release_Package`
- `Clang_Custom_Release_Package`

Run a package preset after building the matching release preset. Generated archives and RPM files appear under `build/<preset>/packages/`.

```bash
cpack --preset GNU_Default_Release_Package
tar -tzf build/GNU_Default_Release/packages/tle-1.3.0-Linux.tar.gz
rpm -qlp build/GNU_Default_Release/packages/tle-1.3.0-Linux.rpm
```

## Reference pattern for standalone library SDKs

When applying Target Layout Extended to a separate reusable library repository, the install rules change to expose a stable consumer interface.

**Public headers via file sets.** Attach public headers to each exported library target with `target_sources(${DIR_NAME} PUBLIC FILE_SET HEADERS BASE_DIRS "${CMAKE_CURRENT_SOURCE_DIR}" FILES ...)` and install them with `FILE_SET HEADERS DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}"`.

**Exported CMake targets.** Keep linker namelinks enabled by omitting `NAMELINK_SKIP`, pass `EXPORT ${PROJECT_NAME}Targets` to `install(TARGETS ...)`, and write the imported target definitions with `install(EXPORT ${PROJECT_NAME}Targets NAMESPACE ${PROJECT_NAME}:: DESTINATION "${CMAKE_INSTALL_LIBDIR}/cmake/${PROJECT_NAME}")`.

**Package configuration helpers.** Include `CMakePackageConfigHelpers` to generate `<name>Config.cmake` with `configure_package_config_file` and `<name>ConfigVersion.cmake` with `write_basic_package_version_file`, then install both files into `${CMAKE_INSTALL_LIBDIR}/cmake/${PROJECT_NAME}`. Keep `STATIC` internal helper archives unexported unless they are part of the public link interface.
