# Auto-register subdirectories: leaf directories declare one CMake target; container directories route further.
# Adding a component or router folder never requires editing parent CMakeLists.txt files.
file(GLOB COMPONENT_DIRS LIST_DIRECTORIES true CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/*")
list(SORT COMPONENT_DIRS)
foreach(DIR ${COMPONENT_DIRS})
    if(IS_DIRECTORY "${DIR}" AND EXISTS "${DIR}/CMakeLists.txt")
        add_subdirectory("${DIR}")
    endif()
endforeach()
