include_guard(GLOBAL)

find_program(DOT_EXECUTABLE "dot")

if(DOT_EXECUTABLE)
    set(GRAPHVIZ_DOT_DIR "${CMAKE_BINARY_DIR}/graphviz")

    add_custom_target(
        graphviz
        COMMAND ${CMAKE_COMMAND} -E make_directory "${GRAPHVIZ_DOT_DIR}"
        COMMAND ${CMAKE_COMMAND} -E make_directory "${TLE_REPORT_DIR}"
        COMMAND
            ${CMAKE_COMMAND} "--graphviz=${GRAPHVIZ_DOT_DIR}/project.dot" "${PROJECT_SOURCE_DIR}"
        COMMAND
            "${DOT_EXECUTABLE}" -Tsvg -o "${TLE_REPORT_DIR}/project.svg"
            "${GRAPHVIZ_DOT_DIR}/project.dot"
        COMMENT "Generating component dependency graph in ${TLE_REPORT_DIR}/project.svg"
        WORKING_DIRECTORY "${CMAKE_BINARY_DIR}"
        VERBATIM
    )
    message(STATUS "[DIAGRAM] Graphviz dot utility found: ${DOT_EXECUTABLE}")
else()
    message(STATUS "[DIAGRAM] Graphviz dot utility NOT found. graphviz target is disabled.")
endif()
