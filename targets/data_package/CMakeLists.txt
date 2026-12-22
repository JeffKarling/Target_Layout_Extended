cmake_path(GET CMAKE_CURRENT_LIST_DIR FILENAME DIR_NAME)

set(PACKAGE_TARGETS "")
file(GLOB COMPONENT_DIRS LIST_DIRECTORIES true CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/*")
list(SORT COMPONENT_DIRS)
foreach(DIR ${COMPONENT_DIRS})
    if(IS_DIRECTORY "${DIR}" AND EXISTS "${DIR}/CMakeLists.txt")
        add_subdirectory("${DIR}")
        cmake_path(GET DIR FILENAME COMP_NAME)
        list(APPEND PACKAGE_TARGETS "${PROJECT_NAME}::${COMP_NAME}")
    endif()
endforeach()

set(PACKAGE_ANCHOR "${CMAKE_CURRENT_BINARY_DIR}/${DIR_NAME}_anchor.cpp")
if(NOT EXISTS "${PACKAGE_ANCHOR}")
    file(WRITE "${PACKAGE_ANCHOR}" "// Anchor translation unit for ${DIR_NAME} shared library.\n")
endif()

add_library(${DIR_NAME} SHARED "${PACKAGE_ANCHOR}")
add_library(${PROJECT_NAME}::${DIR_NAME} ALIAS ${DIR_NAME})

include(${CMAKE_BINARY_DIR}/target_properties.cmake)
include(${CMAKE_BINARY_DIR}/target_compile_options.cmake)

set_target_properties(
    ${DIR_NAME}
    PROPERTIES
        VERSION ${PROJECT_VERSION}
        SOVERSION ${PROJECT_VERSION_MAJOR}
        INSTALL_RPATH "\$ORIGIN"
        CXX_CLANG_TIDY ""
        CXX_INCLUDE_WHAT_YOU_USE ""
        CXX_CPPCHECK ""
)

target_link_libraries(
    ${DIR_NAME}
    PRIVATE "$<LINK_LIBRARY:WHOLE_ARCHIVE,${PACKAGE_TARGETS}>"
    PUBLIC PkgConfig::protobuf ${PROJECT_NAME}::observability_package
)

foreach(COMP_TARGET ${PACKAGE_TARGETS})
    string(REPLACE "${PROJECT_NAME}::" "" RAW_TARGET "${COMP_TARGET}")
    target_include_directories(
        ${DIR_NAME}
        PUBLIC $<TARGET_PROPERTY:${RAW_TARGET},INTERFACE_INCLUDE_DIRECTORIES>
    )
endforeach()

install(
    TARGETS ${DIR_NAME}
    LIBRARY DESTINATION "${CMAKE_INSTALL_LIBDIR}/${PROJECT_NAME}" NAMELINK_SKIP
)
