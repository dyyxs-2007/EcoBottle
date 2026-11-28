cmake_minimum_required(VERSION 3.16)
project(EcoCore LANGUAGES C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

file(GLOB ECOCORE_SOURCES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/src/*.c")

add_library(ecocore_static STATIC ${ECOCORE_SOURCES})
target_include_directories(ecocore_static PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_compile_options(ecocore_static PRIVATE -Wall -Wextra -Werror)
set_target_properties(ecocore_static PROPERTIES OUTPUT_NAME ecocore)

add_library(ecocore_shared SHARED ${ECOCORE_SOURCES})
target_include_directories(ecocore_shared PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_compile_options(ecocore_shared PRIVATE -Wall -Wextra -Werror)
set_target_properties(ecocore_shared PROPERTIES OUTPUT_NAME ecocore)

if(UNIX AND NOT APPLE)
    target_link_libraries(ecocore_static PUBLIC m)
    target_link_libraries(ecocore_shared PUBLIC m)
endif()

enable_testing()
add_executable(test_ecocore "${CMAKE_CURRENT_SOURCE_DIR}/tests/test_ecocore.c")
target_link_libraries(test_ecocore PRIVATE ecocore_static)
target_compile_options(test_ecocore PRIVATE -Wall -Wextra -Werror)
add_test(NAME test_ecocore COMMAND test_ecocore)
