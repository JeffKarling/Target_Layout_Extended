# Benchmarking and perf_scope developer guide

Each operational component can isolate its hot path in a colocated `<name>BENCH/` target linked against `perf_scope`. This guide covers the CMake wiring, C++ benchmark harness, `baseline.json` snapshots, and Linux `perf` commands.

See [benchmarking and hardware performance baselines](benchmarking_and_profiling.md) for the architectural rationale behind hardware invariants and birth baselines.

## Colocated benchmark layout

Just as `<name>TEST/` isolates unit verification, `<name>BENCH/` isolates performance measurement. Review [component segmentation opportunities](standards/component_segmentation_opportunities.md) for how isolated components enable fine grained benchmarking.

```text title="Colocated benchmark directory layout"
targets/tbb_algos/
├── CMakeLists.txt
├── tbb_algos.cpp
├── tbb_algos.catalog
├── tbb_algos/
│   └── tbb_algos.hpp
├── tbb_algosTEST/
│   ├── CMakeLists.txt
│   └── tbb_algosTEST.cpp
└── tbb_algosBENCH/
    ├── CMakeLists.txt
    ├── tbb_algosBENCH.cpp
    └── baseline.json
```

## Benchmark CMake configuration

The benchmark `CMakeLists.txt` derives target names from `${DIR_NAME}`, passes baseline and report paths as compile definitions, and registers both a `ctest` entry and a `*_run` target.

```cmake title="targets/tbb_algos/tbb_algosBENCH/CMakeLists.txt"
cmake_path(GET CMAKE_CURRENT_LIST_DIR FILENAME DIR_NAME)
string(REGEX REPLACE "BENCH$" "" COMPONENT_NAME ${DIR_NAME})

add_executable(${DIR_NAME} ${DIR_NAME}.cpp)

include(${CMAKE_BINARY_DIR}/target_properties.cmake)
include(${CMAKE_BINARY_DIR}/target_compile_options.cmake)

target_compile_definitions(${DIR_NAME} PRIVATE
        COMPONENT_BASELINE_PATH="${CMAKE_CURRENT_SOURCE_DIR}/baseline.json"
        COMPONENT_REPORT_PATH="${TLE_REPORT_DIR}/${COMPONENT_NAME}_score_report.md"
)

target_link_libraries(${DIR_NAME}
        PRIVATE
        ${PROJECT_NAME}::${COMPONENT_NAME}
        ${PROJECT_NAME}::perf_scope
)

add_test(NAME ${DIR_NAME} COMMAND ${DIR_NAME})

add_custom_target(${DIR_NAME}_run
        COMMAND $<TARGET_FILE:${DIR_NAME}>
        DEPENDS ${DIR_NAME}
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        COMMENT "Running component benchmark ${DIR_NAME} and evaluating against baseline.json"
        VERBATIM
)
```

Because `tbb_algosBENCH` links only `tbb_algos` and `perf_scope`, the benchmark binary runs without application startup overhead.

## Writing the C++ harness and domain metrics

When a new benchmark runs for the first time without an existing `baseline.json`, `perf_scope::load_or_create_baseline()` captures initial hardware counters and serializes `baseline.json` using the `score_baseline` struct provided by `main()`.

```cpp title="targets/tbb_algos/tbb_algosBENCH/tbb_algosBENCH.cpp"
ps::score_baseline default_birth{};
default_birth.component = "tbb_algos";
default_birth.birth_metrics = current_metrics;
```

Individual benchmarks can also print domain specific metrics before emitting the standardized `perf_scope` report, as shown in `journalBENCH.cpp`.

```cpp title="Printing domain latency alongside perf_scope report"
std::cout << "producer latency: "
          << static_cast<double>(producer_time.count()) /
                 static_cast<double>(k_bursts * k_batch)
          << " ns per call, " << k_batch << " calls per workload operation\n";

auto const report = ps::format_performance_report(baseline, evaluation);
std::cout << report;
```

## Birth baseline snapshot

Commit `baseline.json` alongside the benchmark source code so future runs compare against the birth snapshot.

```json title="targets/tbb_algos/tbb_algosBENCH/baseline.json"
{
  "component": "tbb_algos",
  "wall_ns_per_op": 650000.000,
  "cycles_per_op": 1850000.000,
  "instructions_per_op": 3900000.000,
  "ipc": 2.108,
  "branch_misses_per_op": 450.000,
  "cache_misses_per_op": 120.000
}
```

## Workstation setup and running benchmarks

On Linux systems where `/proc/sys/kernel/perf_event_paranoid` is above 1, `perf_scope` logs a warning and falls back to `std::chrono::steady_clock`. Lower `perf_event_paranoid` and lock the power profile to performance before taking baseline measurements.

```bash title="Configure workstation and run component benchmark"
sudo sysctl kernel.perf_event_paranoid=1
powerprofilesctl set performance
cmake --build --preset GNU_Custom_Release --target tbb_algosBENCH_run
```

```markdown title="build/reports/GNU_Custom_Release/tbb_algos_score_report.md"
# Component Benchmark Report (tbb_algos)
- Latency (ns/op):      318450.00 (birth: 650000.00, speedup: 2.04x)
- Hardware PMU/op:      cycles=910200.00, instructions=2450100.00, IPC=2.69, branch_misses=180.00, cache_misses=35.00
- Bottleneck:           hardware_saturated
- Directive:            stop_hardware_saturated
```

Executing benchmarks and evaluating PMU hardware counters is mandatory for algorithmic changes under [mandatory benchmark verification](standards/mandatory_benchmark_verification.md).

## Evaluating target clones and whole app perf

Custom release presets activate `-march=native`. To measure the genuine speedup of `target_clones` on portable distribution binaries, run the benchmark under a default preset such as `GNU_Default_Release`. Review [function multi versioning and target clones](standards/function_multi_versioning_and_target_clones.md) for qualification rules.

For whole application profiling across all components, `cmake/perf.cmake` provides CMake targets writing to `build/reports/<preset>/` and `build/<preset>/profiling/`.

* **`Perf_stat`.** Runs `perf stat` across hardware and scheduling counters and writes `perf_stat_report.txt`.
* **`Perf_record`.** Records DWARF call graph samples with `perf record -g --call-graph dwarf -F 999` to `perf.data`.
* **`Perf_report`.** Runs `perf report --stdio --no-children` to generate a hotspot summary table in `perf_hotspot_report.txt`.
* **`Perf_annotate`.** Runs `perf annotate --stdio -l` to write instruction level cycle attribution to `perf_annotate_report.txt`.
