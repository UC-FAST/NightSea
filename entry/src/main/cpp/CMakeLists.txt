cmake_minimum_required(VERSION 3.16)
project(nightsea_smb LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Build libsmb2 as an independent shared library (LGPL compliance: keep it
# replaceable and preserve its licence files under libsmb2/).
include(${CMAKE_CURRENT_SOURCE_DIR}/libsmb2/lib/sources.cmake)
# These optional backends are empty under the OHOS config (no libquic /
# librdmacm / krb5) and are not needed by NightSea.
set(SMB2_SKIPPED_SOURCES
  quic.c
  smbdirect.c
  krb5-wrapper.c
)
set(SMB2_SOURCES "")
foreach(SMB2_SOURCE IN LISTS SMB2_CORE_SOURCES)
  if(SMB2_SOURCE IN_LIST SMB2_SKIPPED_SOURCES)
    continue()
  endif()
  list(APPEND SMB2_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/libsmb2/lib/${SMB2_SOURCE}")
endforeach()

add_library(smb2 SHARED ${SMB2_SOURCES})
target_include_directories(smb2
  PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/libsmb2/include
  PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/libsmb2/include/smb2
    ${CMAKE_CURRENT_SOURCE_DIR}/libsmb2/lib
    ${CMAKE_CURRENT_SOURCE_DIR}/libsmb2_config
)
target_compile_definitions(smb2 PRIVATE
  HAVE_CONFIG_H
  _FILE_OFFSET_BITS=64
)
target_compile_options(smb2 PRIVATE
  -w
  -Os
  -ffunction-sections
  -fdata-sections
)
target_link_options(smb2 PRIVATE
  -Wl,--gc-sections
  -Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/libsmb2.map
  -Wl,-s
)
target_link_libraries(smb2 PRIVATE m)

include_directories(${CMAKE_CURRENT_SOURCE_DIR})

add_library(nightsea_smb SHARED smb_bridge.cpp smb_napi.cpp)
target_compile_options(nightsea_smb PRIVATE
  -Wall
  -Wextra
  -Os
  -ffunction-sections
  -fdata-sections
)
target_link_options(nightsea_smb PRIVATE
  -Wl,--gc-sections
  -Wl,-s
)
target_link_libraries(nightsea_smb PUBLIC libace_napi.z.so smb2 m dl)
