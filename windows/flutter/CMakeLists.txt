# This file controls Flutter-level build steps. It should not be edited.
cmake_minimum_required(VERSION 3.13)

set(EPHEMERAL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/ephemeral")

# Configuration provided via flutter tool.
include(${EPHEMERAL_DIR}/generated_config.cmake OPTIONAL)

# TODO: Move the rest of this into files in ephemeral. See
# https://github.com/flutter/flutter/issues/57146.
set(WRAPPER_ROOT "${EPHEMERAL_DIR}/cpp_client_wrapper")

# Published to parent scope for install step.
set(FLUTTER_LIBRARY "${EPHEMERAL_DIR}/flutter_windows.dll" PARENT_SCOPE)
set(FLUTTER_ICU_DATA_FILE "${EPHEMERAL_DIR}/icudtl.dat" PARENT_SCOPE)
set(PROJECT_BUILD_DIR "${PROJECT_DIR}/build/" PARENT_SCOPE)
set(AOT_LIBRARY "${PROJECT_DIR}/build/windows/app.so" PARENT_SCOPE)

list(APPEND FLUTTER_LIBRARY_HEADERS
  "flutter_export.h"
  "flutter_windows.h"
  "flutter_messenger.h"
  "flutter_plugin_registrar.h"
  "flutter_texture_registrar.h"
)
list(TRANSFORM FLUTTER_LIBRARY_HEADERS PREPEND "${EPHEMERAL_DIR}/")
add_library(flutter INTERFACE)
target_include_directories(flutter INTERFACE
  "${EPHEMERAL_DIR}"
)
target_link_libraries(flutter INTERFACE "${EPHEMERAL_DIR}/flutter_windows.dll.lib")
add_dependencies(flutter flutter_assemble)

add_library(flutter_wrapper_plugin STATIC
  "${WRAPPER_ROOT}/plugin_registrar.cc"
)
apply_standard_settings(flutter_wrapper_plugin)
set_target_properties(flutter_wrapper_plugin PROPERTIES
  POSITION_INDEPENDENT_CODE ON)
target_link_libraries(flutter_wrapper_plugin PUBLIC flutter)
target_include_directories(flutter_wrapper_plugin PUBLIC
  "${WRAPPER_ROOT}/include"
)

add_library(flutter_wrapper_app STATIC
  "${WRAPPER_ROOT}/core_implementations.cc"
  "${WRAPPER_ROOT}/standard_codec.cc"
)
apply_standard_settings(flutter_wrapper_app)
set_target_properties(flutter_wrapper_app PROPERTIES
  POSITION_INDEPENDENT_CODE ON)
target_link_libraries(flutter_wrapper_app PUBLIC flutter)
target_include_directories(flutter_wrapper_app PUBLIC
  "${WRAPPER_ROOT}/include"
)

# System-level dependencies.
find_package(unofficial-skia CONFIG)
if(unofficial-skia_FOUND)
  message(STATUS "Unofficial Skia package found.")
  add_library(flutter_wrapper_app_skia INTERFACE)
  target_link_libraries(flutter_wrapper_app_skia INTERFACE unofficial::skia::skia)
  target_include_directories(flutter_wrapper_app_skia INTERFACE "${EPHEMERAL_DIR}")
  add_dependencies(flutter_wrapper_app_skia flutter_assemble)
  target_link_libraries(flutter_wrapper_app PUBLIC flutter_wrapper_app_skia)
endif()

# By default, there are no bundled libraries. Plugins can add to this list
# in their CMakeLists.txt files.
set(PLUGIN_BUNDLED_LIBRARIES "")

# By default, there are no plugin FFI libraries. Plugins can add to this list
# in their CMakeLists.txt files.
set(PLUGIN_FFI_LIBRARIES "")

# === Flutter tool backend ===
# These commands are a bit of a hack; they run during the build phase, not the
# configure phase, so that the Flutter tool can inject build-time configuration.
# In the future, this will be replaced with a proper CMake integration.
set(FLUTTER_TOOL_ENVIRONMENT
  "FLUTTER_ROOT=${FLUTTER_ROOT}"
  "PROJECT_DIR=${PROJECT_DIR}"
  "FLUTTER_EPHEMERAL_DIR=${EPHEMERAL_DIR}"
  "FLUTTER_TARGET=${FLUTTER_TARGET}"
  "FLUTTER_BUILD_DIR=${PROJECT_DIR}/build/windows"
)
# The tool backend is a bit of a hack; it runs during the build phase, not
# configure phase.
add_custom_target(flutter_assemble VERBATIM
  COMMAND "${CMAKE_COMMAND}" -E env
    ${FLUTTER_TOOL_ENVIRONMENT}
    "${FLUTTER_ROOT}/packages/flutter_tools/bin/tool_backend.bat"
      windows-x64 $<CONFIG>
  WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
)
