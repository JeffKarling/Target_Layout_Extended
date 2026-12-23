cmake_path(GET CMAKE_CURRENT_LIST_DIR FILENAME DIR_NAME)

add_library(${DIR_NAME} STATIC)
add_library(${PROJECT_NAME}::${DIR_NAME} ALIAS ${DIR_NAME})

include(${CMAKE_BINARY_DIR}/target_properties.cmake)
include(${CMAKE_BINARY_DIR}/target_compile_options.cmake)

# Relax strict compiler warnings for machine generated Protobuf code while retaining project optimization and hardening defaults
target_compile_options(
    ${DIR_NAME}
    PRIVATE
        $<$<CXX_COMPILER_ID:Clang>:-Wno-global-constructors
        -Wno-conversion
        -Wno-sign-conversion>
        $<$<CXX_COMPILER_ID:GNU>:-Wno-conversion
        -Wno-sign-conversion>
)
add_custom_command(
    DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/${PROJECT_NAME}/${DIR_NAME}/${DIR_NAME}.proto
    COMMAND
        ${CMAKE_COMMAND} -E make_directory ${CMAKE_CURRENT_BINARY_DIR}/${PROJECT_NAME}/${DIR_NAME}
    OUTPUT
        ${CMAKE_CURRENT_BINARY_DIR}/${PROJECT_NAME}/${DIR_NAME}/${DIR_NAME}.pb.cc
        ${CMAKE_CURRENT_BINARY_DIR}/${PROJECT_NAME}/${DIR_NAME}/${DIR_NAME}.pb.h
    COMMENT "Generating ${DIR_NAME} C++ header and translation unit from ${DIR_NAME}.proto"
    COMMAND ${PROTOC_EXECUTABLE}
    ARGS
        --proto_path=${CMAKE_CURRENT_SOURCE_DIR}/${PROJECT_NAME}/${DIR_NAME} ${DIR_NAME}.proto
        --cpp_out=${CMAKE_CURRENT_BINARY_DIR}/${PROJECT_NAME}/${DIR_NAME}
    VERBATIM
)

target_sources(
    ${DIR_NAME}
    PRIVATE ${CMAKE_CURRENT_BINARY_DIR}/${PROJECT_NAME}/${DIR_NAME}/${DIR_NAME}.pb.cc
    PUBLIC
        FILE_SET ${DIR_NAME}
            TYPE HEADERS
            BASE_DIRS ${CMAKE_CURRENT_BINARY_DIR}
            FILES ${CMAKE_CURRENT_BINARY_DIR}/${PROJECT_NAME}/${DIR_NAME}/${DIR_NAME}.pb.h
)

# Suppress static analysis on machine generated Protobuf sources that cannot be modified for human style rules
# Mark headers as SYSTEM so downstream consumers ignore compiler diagnostics in generated headers
set_target_properties(
    ${DIR_NAME}
    PROPERTIES SYSTEM ON CXX_CLANG_TIDY "" CXX_INCLUDE_WHAT_YOU_USE "" CXX_CPPCHECK ""
)

target_link_libraries(${DIR_NAME} PUBLIC PkgConfig::protobuf)

if(BUILD_TESTING)
    add_subdirectory(${DIR_NAME}TEST)
endif()
