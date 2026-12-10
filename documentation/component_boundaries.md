# Component boundaries and catalogs

In a system built around physical components, the boundary between components acts as an architectural wall. A component consumer only sees `tle/<name>/<name>.hpp` and links `${PROJECT_NAME}::<name>`. Everything else stays private inside `targets/<name>/`.

**Target Layout Extended** demonstrates two runtime practices at service and subsystem walls. First, unexpected exceptions thrown inside private internals are caught at the `public` `noexcept` boundary proxy. Second, boundary failures and diagnostics are recorded to `systemd-journald` through the internal `journal` library.

For C++ implementation examples, anti patterns, and `addr2line` commands, see [boundary error and nullopt developer guide](boundary_error_developer_guide.md).

## Architectural rationale and why not standard text logging

A developer encountering this architecture might ask why the project does not simply use `spdlog` or plain text syslog. Standard text logging frameworks are familiar, but they conflict with John Lakos physical component boundaries in three fundamental ways.

### The breakdown of traditional logging in component architectures

**Unbounded runtime string allocations.** Libraries like `spdlog` format arbitrary strings on the heap inside failing processes. When a failure stems from memory exhaustion or corrupt state, heap formatting in the failure path is unreliable and can induce secondary crashes.

**Absence of physical contracts.** Standard loggers have no concept of a physical component contract. Developers sprinkle ad hoc log strings across private implementation files, leaving callers and operators with no documented failure taxonomy.

**Violating boundary decoupling.** To communicate root causes to upstream callers, traditional designs either propagate exception hierarchies or return elaborate error enums. Both practices violate Lakos principles by creating tight physical coupling between callers and callee internal error types.

### The symbiosis of journald and physical component boundaries

`systemd-journald` provides the exact operating system primitives required to enforce physical component isolation.

Message catalogs are a native feature of `systemd-journald`, not an internal naming convention invented by this project. A message catalog is an indexed database mapping 128 bit `MESSAGE_ID` UUIDs to diagnostic documentation and operator runbooks. When operators run `journalctl -x`, the journal renders this documentation alongside the event.

**Dual channel decoupling.** Upstream C++ callers receive a clean boolean `false` or `std::nullopt`, preserving strict architectural decoupling. Concurrently, the runtime environment transmits structured diagnostic fields to `systemd-journald`.

**The catalog as a companion contract.** In Lakos physical design, a component is an atomic unit. Each operational directory pairs `<name>.hpp` as the compile time contract with `<name>.catalog` as the runtime failure contract. An engineer reads the header to see what the component does and reads the catalog to see how it can fail. See [boundary exceptions and catalog contract logging](standards/boundary_exceptions_and_catalog_logging.md) for the rule specification.

**In memory flight recorder with automatic lookbehind.** High volume debug traces remain inside a 2048 slot ring buffer with zero disk I/O. When an unhandled boundary exception occurs, the consumer thread flushes recent skipped debug breadcrumbs ahead of the fault record. See [generous structured logging](standards/generous_structured_logging.md) for ring buffer mechanics.

**Pre unwinding binary stack capture.** Standard logging frameworks capture call stacks after unwinding reaches an outer catch block and often parse DWARF tables on the critical path. The journal infrastructure captures raw 64 bit instruction pointers directly into stack buffers at the throw site before unwinding begins, enabling zero overhead offline symbolization.

## Exception boundaries and when noexcept applies

Inside a component `.cpp` file, standard C++ exceptions and throwing standard library or third party calls are often convenient. Allowing exceptions to escape across subsystem boundaries introduces coupling between components.

* **Hidden control flow.** A function signature in `tle/<name>/<name>.hpp` does not declare which exception types its internal implementation or transitive `PRIVATE` dependencies might throw.
* **ABI and compiler flag friction.** Propagating exceptions across boundaries requires uniform unwinding tables and matching exception semantics across linked targets.
* **Unclear failure ownership.** When an uncaught exception unwinds across multiple components, the context where the boundary contract was violated becomes harder to trace.

Public functions in operational components such as `database_manager`, `tbb_algos` and `db_export` are marked `noexcept`. They return explicit status values to keep subsystem interfaces narrow and predictable.

### Physical boundary guarantees

When a component links private third party libraries or calls system facilities, the author cannot predict every exception those dependencies might throw. Marking public interfaces `noexcept` creates a compiler enforced firewall. The boundary catches every unhandled internal exception before it can leak into caller call stacks, records the failure against the component catalog, and returns a deterministic status.

## The Lippincott function pattern

Writing repetitive `try` and `catch` blocks with multiple `catch` clauses inside every public method creates boilerplate clutter. Instead, **Target Layout Extended** uses a **Lippincott function** provided by `targets/observability_package/journal/`.

A Lippincott function is a centralized exception handling routine called from a single `catch (...)` block at a `noexcept` boundary proxy. Private helpers inside the component omit `try` and `catch` blocks so unexpected faults bubble up naturally. At the public boundary, a single catch all routine delegates to the centralized handler, which rethrows the active exception once, decodes its type, records the catalog event, and returns a clean error status.

Expected domain conditions such as invalid caller inputs or missing optional state should return `false` or `std::nullopt` directly rather than throwing across the boundary. Boundary exceptions are reserved for genuine faults that justify capturing a stack trace and flushing the flight recorder.

## Binary stack traces and offline symbolization

The binary logging architecture in `targets/observability_package/journal/` separates diagnostic recording from diagnostic symbolization.

**Zero symbolization overhead.** The process never inspects symbol tables or DWARF sections while handling errors, and no string allocations take place on the failure path.

**Pre unwinding frame capture.** When an internal helper throws a catalog exception, the constructor captures active stack frames before unwinding destroys the call site.

**Compact binary footprint.** Every stack frame takes 8 bytes of storage in `RAW_PAYLOAD`, which operators symbolize offline against the matching binary with tools such as `addr2line`.

## The catalog file as component documentation

Colocating `<name>.catalog` inside `targets/<name>/` keeps runtime failure documentation aligned with the header contract.

* **Clear boundary specification.** A developer or AI agent inspecting a component reads `<name>.hpp` to see available operations and `<name>.catalog` to see which boundary failures it reports.
* **Direct production triage.** Operators seeing `COMPONENT` or a known `MESSAGE_ID` in `journalctl` know immediately which directory owns the failure.
* **Unit tested catalog hygiene.** Each `<name>TEST/` suite verifies that declared `MESSAGE_ID` strings conform to the 32 character lowercase hexadecimal UUID rule and that boundary failures return clean status values without leaking exceptions.
