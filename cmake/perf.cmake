include_guard(GLOBAL)

find_program(PERF_EXECUTABLE "perf")

if(PERF_EXECUTABLE)
    set(PERF_DATA_DIR "${CMAKE_BINARY_DIR}/profiling")
    file(MAKE_DIRECTORY "${PERF_DATA_DIR}")

    # Target 1: Hardware counter statistics saved to console and file
    add_custom_target(
        Perf_stat
        COMMAND
            /bin/sh -c
            "\"${PERF_EXECUTABLE}\" stat -e task-clock,context-switches,cpu-migrations,page-faults,cycles,instructions,branches,branch-misses,cache-references,cache-misses \"$<TARGET_FILE:app>\" 2>&1 | tee \"${TLE_REPORT_DIR}/perf_stat_report.txt\""
        COMMENT "Running perf stat on app and writing ${TLE_REPORT_DIR}/perf_stat_report.txt"
        DEPENDS app
        WORKING_DIRECTORY "${TLE_REPORT_DIR}"
        VERBATIM
    )

    # Target 2: Call-graph sampling recording
    add_custom_target(
        Perf_record
        COMMAND ${CMAKE_COMMAND} -E rm -f "${PERF_DATA_DIR}/perf.data"
        COMMAND
            "${PERF_EXECUTABLE}" record -g --call-graph dwarf -F 999 -o "${PERF_DATA_DIR}/perf.data"
            "$<TARGET_FILE:app>"
        COMMENT "Recording DWARF call-graph profile to ${PERF_DATA_DIR}/perf.data"
        DEPENDS app
        WORKING_DIRECTORY "${PERF_DATA_DIR}"
        VERBATIM
    )

    # Target 3: Non-interactive text hotspot summary for developers and AI agents
    add_custom_target(
        Perf_report
        COMMAND
            /bin/sh -c
            "\"${PERF_EXECUTABLE}\" report --stdio --no-children --percent-limit 0.5 -i \"${PERF_DATA_DIR}/perf.data\" > \"${TLE_REPORT_DIR}/perf_hotspot_report.txt\" && cat \"${TLE_REPORT_DIR}/perf_hotspot_report.txt\""
        COMMENT
            "Generating non-interactive hotspot summary in ${TLE_REPORT_DIR}/perf_hotspot_report.txt"
        DEPENDS app
        WORKING_DIRECTORY "${TLE_REPORT_DIR}"
        VERBATIM
    )

    # Target 4: Non-interactive assembly and source line annotation
    add_custom_target(
        Perf_annotate
        COMMAND
            /bin/sh -c
            "\"${PERF_EXECUTABLE}\" annotate --stdio -l -i \"${PERF_DATA_DIR}/perf.data\" > \"${TLE_REPORT_DIR}/perf_annotate_report.txt\""
        COMMENT
            "Generating instruction-level annotation in ${TLE_REPORT_DIR}/perf_annotate_report.txt"
        DEPENDS app
        WORKING_DIRECTORY "${TLE_REPORT_DIR}"
        VERBATIM
    )

    message(STATUS "[PROFILING] Linux perf tool found at: ${PERF_EXECUTABLE}")
else()
    message(STATUS "[PROFILING] Linux perf tool NOT found.")
endif()
