list(APPEND CMAKE_MODULE_PATH
        "${CMAKE_CURRENT_LIST_DIR}"
        "${CMAKE_CURRENT_LIST_DIR}/templates"
)

configure_file(
        "${CMAKE_CURRENT_LIST_DIR}/templates/target_properties.cmake"
        "${CMAKE_BINARY_DIR}/target_properties.cmake"
        COPYONLY
)
configure_file(
        "${CMAKE_CURRENT_LIST_DIR}/templates/target_compile_options.cmake"
        "${CMAKE_BINARY_DIR}/target_compile_options.cmake"
        COPYONLY
)

cmake_path(GET CMAKE_BINARY_DIR FILENAME TLE_PRESET_NAME)
cmake_path(GET CMAKE_BINARY_DIR PARENT_PATH TLE_BUILD_ROOT)
set(TLE_REPORT_DIR "${TLE_BUILD_ROOT}/reports/${TLE_PRESET_NAME}" CACHE INTERNAL "Directory for generated preset reports and diagrams")
file(MAKE_DIRECTORY "${TLE_REPORT_DIR}")

include(iwyu)
include(dependencies)
include(graphviz)
include(perf)
