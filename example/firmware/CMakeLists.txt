cmake_minimum_required(VERSION 3.16)

set(EXTRA_COMPONENT_DIRS
  $ENV{R2P2}/components
  $ENV{HOMEKIT_SDK}/components/homekit)
if($ENV{TARGET} STREQUAL "qemu")
  list(APPEND EXTRA_COMPONENT_DIRS ${CMAKE_CURRENT_LIST_DIR}/../build/boardless/firmware/qemu_eth)
else()
  list(APPEND EXTRA_COMPONENT_DIRS ${CMAKE_CURRENT_LIST_DIR}/../components/board_wifi)
endif()

include($ENV{IDF_PATH}/tools/cmake/project.cmake)
project(picoruby-homekit)

idf_component_get_property(picoruby_lib picoruby-esp32 COMPONENT_LIB)
target_link_libraries(${picoruby_lib} PRIVATE idf::esp_hap_core idf::esp_hap_apple_profiles)
if($ENV{TARGET} STREQUAL "qemu")
  target_compile_definitions(${picoruby_lib} PRIVATE HOMEKIT_TRANSPORT=HAP_TRANSPORT_ETHERNET)
endif()
