cmake_path(GET CMAKE_CURRENT_LIST_DIR FILENAME DIR_NAME)

# An executable is a component too: directory name == target name (app).
# It has no public header because nothing links against it.
add_executable(${DIR_NAME} ${DIR_NAME}.cpp)

include(${CMAKE_BINARY_DIR}/target_properties.cmake)
include(${CMAKE_BINARY_DIR}/target_compile_options.cmake)

# Application loop uses C++23 std::views::enumerate
target_compile_features(${DIR_NAME} PRIVATE cxx_std_23)

target_link_libraries(
    ${DIR_NAME}
    PRIVATE
        ${PROJECT_NAME}::data_package
        ${PROJECT_NAME}::observability_package
        ${PROJECT_NAME}::tbb_algos
)

set_target_properties(
    ${DIR_NAME}
    PROPERTIES INSTALL_RPATH "\$ORIGIN/../${CMAKE_INSTALL_LIBDIR}/${PROJECT_NAME}"
)

install(TARGETS ${DIR_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
