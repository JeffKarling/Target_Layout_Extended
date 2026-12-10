# Boundary error and nullopt developer guide

Operational components keep internal C++ exceptions private and expose `noexcept` public interfaces that return `bool` or `std::optional`. This guide shows how to structure private helpers, `public` boundary proxies, and `systemd-journald` message catalogs without polluting the system journal.

See [component boundaries and catalogs](component_boundaries.md) for the architectural rationale behind physical boundaries and `systemd-journald`.

## Private helpers omit try and catch

Internal helpers inside a `.cpp` file should not wrap their logic in `try` or `catch` blocks. Let unexpected exceptions from `std::filesystem`, protobuf, or internal assertions bubble up to the `public` `noexcept` boundary proxy.

```cpp title="targets/data_package/database_manager/database_manager.cpp"
auto database_store::open(const std::filesystem::path& db_path) noexcept -> std::optional<database_store> {
    if (db_path.empty()) {
        journal::log(journal::severity::warning, journal::message{"rejected open with empty database path"});
        return std::nullopt;
    }
    try {
        database_store store;
        if (!store.initialize(db_path)) {
            return std::nullopt;
        }
        return store;
    } catch (...) {
        (void)journal::catch_boundary_exception(k_catalog.k_init_failed);
        return std::nullopt;
    }
}
```

Inside `load()`, missing or unreadable files clear the state and return `true` without throwing, while a corrupt protobuf stream throws `journal::catalog_exception` so the `public` boundary records the fault.

## Public boundary proxies use a single catch all

Each `public` `noexcept` method wraps its call in one `try` block and delegates to `journal::catch_boundary_exception()` inside a single `catch (...)` clause. No public method repeats typed `catch` blocks.

```cpp title="targets/data_package/database_manager/database_manager.cpp"
auto database_store::save_to(const std::filesystem::path& path) const noexcept -> bool {
    try {
        if (!detail::is_writable_path(path)) {
            journal::log(
                journal::severity::error,
                journal::message{"destination path is not writable: " + path.string()}
            );
            return false;
        }

        std::ofstream out(path.string(), std::ios::out | std::ios::binary | std::ios::trunc);
        if (!out.is_open()) {
            journal::log(
                journal::severity::error,
                journal::message{"failed to open destination file: " + path.string()}
            );
            return false;
        }
        if (!_database.SerializeToOstream(&out)) {
            throw journal::catalog_exception(
                k_catalog.k_save_failed,
                "protobuf serialization failed for: " + path.string()
            );
        }
        return true;
    } catch (...) {
        return journal::catch_boundary_exception(k_catalog.k_save_failed);
    }
}
```

## The centralized Lippincott routine

The single shared Lippincott function in `targets/observability_package/journal/journal_boundary.cpp` rethrows the active exception once and dispatches every exception type in one place.

```cpp title="targets/observability_package/journal/journal_boundary.cpp"
auto catch_boundary_exception(
    const catalog_entry& default_entry,
    std::source_location location
) noexcept -> bool {
    try {
        std::exception_ptr const current = std::current_exception();
        if (current) {
            std::rethrow_exception(current);
        }
        // ... log missing exception fallback ...
    } catch (const catalog_exception& ex) {
        detail::submit_catalog_record(severity::error, ex.entry(), "catalog_exception: ", ex.what(), ...);
    } catch (const std::invalid_argument& ex) {
        detail::submit_catalog_record(severity::error, default_entry, "std::invalid_argument: ", ex.what(), ...);
    } catch (const std::out_of_range& ex) {
        detail::submit_catalog_record(severity::error, default_entry, "std::out_of_range: ", ex.what(), ...);
    } catch (const std::system_error& ex) {
        detail::submit_catalog_record(severity::error, default_entry, "std::system_error: ", ex.what(), ...);
    } catch (const std::exception& ex) {
        detail::submit_catalog_record(severity::error, default_entry, "std::exception: ", ex.what(), ...);
    } catch (...) {
        detail::submit_catalog_record(severity::critical, default_entry, "", "non-standard unknown exception", ...);
    }
    return false;
}
```

| Caught type | Catalog entry used | Priority | Stack trace origin |
| --- | --- | --- | --- |
| `journal::catalog_exception` | The entry carried by the exception | `error` | Throw site, captured before unwinding |
| `std::invalid_argument`, `std::out_of_range`, `std::system_error` | The default entry passed at the boundary | `error` | Boundary `catch` block |
| Any other `std::exception` | The default entry passed at the boundary | `error` | Boundary `catch` block |
| Anything else | The default entry passed at the boundary | `critical` | Boundary `catch` block |

`catalog_exception` is not derived from `std::exception`, so an internal `catch (const std::exception&)` will not swallow it on its way to the boundary.

## When to return status versus throw across the boundary

Every call to `journal::catch_boundary_exception()` captures up to 32 raw stack frames, flushes the 2048 slot flight recorder ring buffer, and emits an `error` or `critical` systemd catalog event.

Do not use boundary exceptions as routine control flow for expected domain conditions. Translating expected validation errors into `false` or `std::nullopt` via `catch_boundary_exception()` floods the system journal with stack traces and catalog alerts that look like production faults.

```cpp title="What not to do: throwing boundary exceptions for expected validation"
auto insert_item_bad(ItemDatabase& db, const Item& item) -> void {
    // Anti-pattern: an empty caller input or missing optional file is normal control flow.
    // Throwing catalog_exception here triggers a 32 frame stack trace and flight recorder flush.
    if (item.id().empty()) {
        throw journal::catalog_exception(k_catalog.k_add_item_failed, "item id must not be empty");
    }
    *db.add_items() = item;
}
```

Return `false` or `std::nullopt` directly for expected domain outcomes, and log a lightweight `journal::severity::warning` or `debug` event only if diagnostics are useful.

```cpp title="Recommended: return status directly for expected conditions"
auto database_store::add_item(const Item& item) noexcept -> bool {
    if (item.id().empty()) {
        journal::log(journal::severity::warning, journal::message{"rejected item with empty id"});
        return false;
    }
    try {
        std::scoped_lock const lock(_db_mutex);
        return upsert_item_impl(_database, item);
    } catch (...) {
        return journal::catch_boundary_exception(k_catalog.k_add_item_failed);
    }
}
```

Reserve `journal::catalog_exception` and boundary exception translation for genuine faults such as broken invariants, corrupt serialized payloads, I/O stream failures, or escaping third party exceptions.

## Declaring catalog contracts

Each component declares its boundary failure contracts in a closed `struct catalog` aggregate inside its public header.

```cpp title="targets/data_package/database_manager/tle/database_manager/database_manager.hpp"
struct catalog {
    journal::catalog_entry k_init_failed{
        .message_id = "4c8a1023e5b94d719f012a34c8b5e101",
        .component = "database_manager",
        .summary = "Database initialization failure caught at component boundary"
    };
    journal::catalog_entry k_add_item_failed{
        .message_id = "4c8a1023e5b94d719f012a34c8b5e102",
        .component = "database_manager",
        .summary = "Item insertion failure caught at component boundary"
    };
    // Up to 8 catalog_entry fields total
};
inline constexpr catalog k_catalog{};
```

**Single entry deduction.** When `struct catalog` declares exactly one `catalog_entry`, `journal::single_entry_catalog` is satisfied and the boundary calls `journal::catch_boundary_exception(k_catalog)`.

**Multiple entry selection.** When `struct catalog` declares two to eight entries, the boundary must pass the specific fallback entry such as `journal::catch_boundary_exception(k_catalog.k_add_item_failed)`.

**Catalog constraints.** `journal.hpp` checks `sizeof(catalog)` against `sizeof(catalog_entry)` in a `consteval` validator. Only `catalog_entry` members are allowed, the maximum is 8 entries, and every `message_id` must be 32 lowercase hexadecimal characters generated via `systemd-id128 new` or `journalctl --new-id128`.

## Documenting and querying catalog files

Each operational component mirrors its `struct catalog` entries in `targets/<name>/<name>.catalog`.

```text title="targets/data_package/database_manager/database_manager.catalog"
# systemd journald message catalog for component: database_manager

-- 4c8a1023e5b94d719f012a34c8b5e101
Subject: Database initialization failure caught at component boundary
Defined-By: tle::database_manager
Support: https://github.com/JeffKarling/Target_Layout_Extended

The database_store::initialize boundary proxy caught an exception from internal
initialization because the supplied path was empty or an existing database file
could not be parsed.
```

Query boundary events and install catalog descriptions on Linux hosts with `journalctl`.

```bash title="Filter events and register catalog descriptions"
journalctl COMPONENT=database_manager PRIORITY=3 -o verbose
sudo cp targets/*/*.catalog /usr/lib/systemd/catalog/
sudo journalctl --update-catalog
journalctl -x MESSAGE_ID=4c8a1023e5b94d719f012a34c8b5e101
```

## Symbolizing RAW_PAYLOAD stack traces offline

Boundary events store raw 64 bit frame addresses in `RAW_PAYLOAD` rather than parsing DWARF tables at runtime. Retrieve the byte array in JSON and pass the little endian addresses to `addr2line`.

```bash title="Query RAW_PAYLOAD and resolve frame addresses"
journalctl -g "snapshot \+ trace" -n 1 -o json
addr2line -e ./build/Clang_Custom_Debug/targets/observability_package/journal/journalTEST/journalTEST -f -C 0x4058bf 0x4036d6
```

```json title="systemd-journald JSON record with RAW_PAYLOAD"
{
  "MESSAGE": "[journal] snapshot + trace",
  "CODE_LINE": "232",
  "RAW_PAYLOAD": [191,88,64,0,0,0,0,0, 214,54,64,0,0,0,0,0]
}
```

The test `SymbolizesBinaryStacktraceAddressesUsingAddr2line` in `targets/observability_package/journal/journalTEST/journalTEST.cpp` verifies this workflow end to end, including executable base offset calculation for position independent binaries.
