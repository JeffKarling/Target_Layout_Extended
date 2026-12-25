# Journal developer guide

Structured logging and boundary exception handling in Target Layout Extended are provided by the external shared library [jring](https://github.com/JeffKarling/jring). The library was extracted out of this repository into a standalone project so every executable and shared package links against one shared `libjring.so` instance with one flight recorder ring buffer and one background consumer thread.

See the [jring developer guide](https://github.com/JeffKarling/jring/blob/main/documentation/developer_guide.md) and [jring performance comparison](https://github.com/JeffKarling/jring/blob/main/documentation/performance_comparison.md) for full API details, runtime policy tuning, and Google Benchmark results.

## Linking jring in Target Layout Extended

`cmake/dependencies.cmake` imports the library through `find_package(jring CONFIG GLOBAL REQUIRED)`. Components that expose `jring::catalog_entry` in their public header link `jring::jring` as `PUBLIC` and include `<jring/jring.hpp>` with angle brackets.

```cmake title="targets/<name>/CMakeLists.txt"
target_link_libraries(${DIR_NAME}
    PUBLIC jring::jring
)
```

## Simplified catalog entries

`jring::catalog_entry` contains only `message_id` and `summary`. Component names are no longer stored in catalog entries or emitted as a `COMPONENT=` journald field. `systemd-journald` receives `CODE_FILE`, `CODE_LINE`, and `CODE_FUNC` directly from `std::source_location`.

```cpp title="targets/<name>/tle/<name>/<name>.hpp"
#include <jring/jring.hpp>

namespace tle::<name> {
    struct catalog {
        jring::catalog_entry k_boundary_fault{
            .message_id = "51a3b901c2d44f6e87a213098df24103",
            .summary = "Unhandled fault caught at component boundary firewall"
        };
    };
    inline constexpr catalog k_catalog{};
} // namespace tle::<name>
```

## Logging and boundary firewalls

Emit internal diagnostics using `jring::log` with `jring::severity`, `jring::message`, and optional `jring::binary_payload` or `jring::as_binary_payload`. Wrap `noexcept` boundaries in a single `try` block and delegate catches to `jring::catch_boundary_exception`.

```cpp title="targets/<name>/<name>.cpp"
auto execute_task() noexcept -> bool {
    try {
        jring::log(jring::severity::info, jring::message{"task completed"});
        return true;
    } catch (...) {
        return jring::catch_boundary_exception(k_catalog);
    }
}
```

## Unit testing with custom sinks

Redirect consumer emissions into memory using the public hooks `jring::set_record_sink`, `jring::reset_record_sink`, and `jring::drop_history`, synchronizing with `jring::flush`.
