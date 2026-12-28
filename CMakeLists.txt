# Copyright (C) 2007-2009 LuaDist.
# Created by Peter Kapec
# Redistribution and use of this file is allowed according to the terms of the MIT license.
# For details see the COPYRIGHT file distributed with LuaDist.
# Please note that the package source code is licensed under its own license.
CMAKE_MINIMUM_REQUIRED(VERSION 3.18)
PROJECT(lanes CXX)
set (CMAKE_CXX_STANDARD 20)

# ------------------------------------------------------------------------------
# find OneLuaPro's liblua installation and version info
if(NOT LUA_HINTS)
  if(WIN32)
    set(LUA_HINTS "c:/Apps")
  endif()
endif()
find_package(liblua REQUIRED CONFIG HINTS ${LUA_HINTS})
if(liblua_FOUND)
  message(STATUS "liblua version        : ${liblua_VERSION}")
  message(STATUS "liblua install prefix : ${LIBLUA_INSTALLDIR}")
  message(STATUS "liblua include dir    : ${LIBLUA_INCLUDEDIR}")
  message(STATUS "liblua lib dir        : ${LIBLUA_LIBDIR}")
  # set lane's own CMake variables accordingly
  set(LUA_INCLUDE_DIR ${LIBLUA_INCLUDEDIR})
  set(LUA_LIBRARY ${LIBLUA_LIBDIR}/liblua.lib)
else()
  message(FATAL_ERROR "Unable to find liblua version ${liblua_VERSION}.")
endif()
# ------------------------------------------------------------------------------
# Installation prefix directory - automatically set from find_package()
# Needs to be defined before project definition statement - for whatever reason
if(NOT CMAKE_INSTALL_PREFIX)
  set(CMAKE_INSTALL_PREFIX ${LIBLUA_INSTALLDIR})
endif()
# ------------------------------------------------------------------------------

CMAKE_MINIMUM_REQUIRED(VERSION 3.23)
PROJECT(lanes CXX)

# FIND_PACKAGE(Lua51 REQUIRED)
INCLUDE_DIRECTORIES(${LUA_INCLUDE_DIR})

if(USE_PTHREAD)
ADD_DEFINITIONS(-DHAVE_WIN32_PTHREAD)
endif(USE_PTHREAD)
#2DO - patch threading.c to suppot cygwin.
# The following values are just a guess.
# WARNING: test segfault under Cygwin
IF(CYGWIN)
  ADD_DEFINITIONS(-D_PRIO_MODE=SCHED_FIFO)
  ADD_DEFINITIONS(-D_PRIO_HI=15) # maximum that doesn't crash
  ADD_DEFINITIONS(-D_PRIO_0=0)
  ADD_DEFINITIONS(-D_PRIO_LO=-15) # ???
  ADD_DEFINITIONS(-Dpthread_yield=sched_yield)
ENDIF(CYGWIN)


# Build
INCLUDE_DIRECTORIES(src)
aux_source_directory(./src LANES_SRC)
ADD_LIBRARY(lanes_core MODULE ${LANES_SRC})

IF(UNIX AND NOT CYGWIN)
  SET(LIBS pthread)
ENDIF(UNIX AND NOT CYGWIN)


if(WIN32)
TARGET_LINK_LIBRARIES(lanes_core ${LUA_LIBRARY} ${LIBS})
else(WIN32)
TARGET_LINK_LIBRARIES(lanes_core ${LIBS})
endif(WIN32)

SET_TARGET_PROPERTIES(lanes_core PROPERTIES PREFIX "")

# ------------------------------------------------------------------------------
target_compile_definitions(lanes_core PRIVATE
  _CRT_SECURE_NO_WARNINGS _WINDLL NODEBUG
)
set_target_properties(lanes_core PROPERTIES
  CXX_STANDARD ${CMAKE_CXX_STANDARD}
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
)
if(CMAKE_CXX_COMPILER_ID MATCHES "IntelLLVM")
  # Silence "warning: function declared 'noreturn' should not return
  #          [-Winvalid-noreturn]" warnings
  # Silence "warning: attribute 'nodiscard' cannot be applied to functions
  #          without return value [-Wignored-attributes]"
  target_compile_options(lanes_core PRIVATE
    -Wno-invalid-noreturn
    -Wno-ignored-attributes
  )
endif()
# ------------------------------------------------------------------------------

# ------------------------------------------------------------------------------
# Setup GNU-alike installatin directories
include (GNUInstallDirs)
set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${PROJECT_BINARY_DIR}/${CMAKE_INSTALL_LIBDIR})
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${PROJECT_BINARY_DIR}/${CMAKE_INSTALL_LIBDIR})
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${PROJECT_BINARY_DIR}/${CMAKE_INSTALL_BINDIR})
set(INSTALL_LIBDIR
  ${CMAKE_INSTALL_LIBDIR} CACHE PATH "Installation directory for libraries")
set(INSTALL_BINDIR
  ${CMAKE_INSTALL_BINDIR} CACHE PATH "Installation directory for executables")
set(INSTALL_INCLUDEDIR
  ${CMAKE_INSTALL_INCLUDEDIR} CACHE PATH "Installation directory for header files")
set(INSTALL_DOCDIR
  ${CMAKE_INSTALL_DOCDIR} CACHE PATH "Installation directory for documentation")
set(INSTALL_MANDIR
  ${CMAKE_INSTALL_MANDIR} CACHE PATH "Installation directory for manpages")
set(INSTALL_DATAROOTDIR
  ${CMAKE_INSTALL_DATAROOTDIR} CACHE PATH "Installation directory for data")
# Redefine original install dirs for OneLuaPro
set(INSTALL_CMOD
  ${INSTALL_LIBDIR}/lua/${liblua_VERSION_MAJOR}.${liblua_VERSION_MINOR}
  CACHE PATH "Directory to install Lua binary modules.")
set(INSTALL_LMOD
  ${INSTALL_DATAROOTDIR}/lua/${liblua_VERSION_MAJOR}.${liblua_VERSION_MINOR}
  CACHE PATH "Directory to install Lua modules.")
set(INSTALL_DATA
  ${INSTALL_DATAROOTDIR}/doc/lanes
  CACHE PATH "Directory the package can store documentation, tests or other data in.")

# ------------------------------------------------------------------------------
# Documentation (Pandoc)
# lanes.html = docs/oneluapro/lanes.md.in + the reference in docs/index.html, the
# file of the original project. The filter docs/oneluapro/lanes.lua joins them
# and compares them with the source code. Required on Windows only, a build on
# Linux without pandoc has no documentation.
find_program(PANDOC_EXECUTABLE pandoc DOC "Path to pandoc executable")
if(NOT PANDOC_EXECUTABLE AND WIN32)
  message(FATAL_ERROR "Pandoc not found, it is needed to create lanes.html.")
elseif(NOT PANDOC_EXECUTABLE)
  message(WARNING "Pandoc not found, lanes.html is not created.")
endif()
# version number in the documentation, from src/lanes.hpp
set(LANES_VERSION "")
foreach(_part MAJOR MINOR PATCH)
  file(STRINGS src/lanes.hpp _line REGEX "^#define LANES_VERSION_${_part} [0-9]+")
  if(NOT _line MATCHES " ([0-9]+)")
    message(FATAL_ERROR "No LANES_VERSION_${_part} in src/lanes.hpp.")
  endif()
  list(APPEND LANES_VERSION ${CMAKE_MATCH_1})
endforeach()
list(JOIN LANES_VERSION "." LANES_VERSION)
message(STATUS "lanes version         : ${LANES_VERSION}")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS src/lanes.hpp)

set(DOC_SOURCE "${PROJECT_BINARY_DIR}/lanes.md")
configure_file(docs/oneluapro/lanes.md.in "${DOC_SOURCE}" @ONLY)
set(DOC_HTML "${PROJECT_BINARY_DIR}/lanes.html")
add_custom_command(
  OUTPUT "${DOC_HTML}"
  COMMAND ${PANDOC_EXECUTABLE} "${DOC_SOURCE}"
  -f gfm -t html5 -s --metadata title=lanes --metadata lang=en
  --metadata reference=docs/index.html --metadata src=src
  --lua-filter docs/oneluapro/lanes.lua --toc --toc-depth=2
  --embed-resources --css docs/oneluapro/lanes.css -o "${DOC_HTML}"
  DEPENDS "${DOC_SOURCE}" docs/index.html
  docs/oneluapro/lanes.lua docs/oneluapro/lanes.css
  src/lanes.lua src/lane.cpp src/linda.cpp
  WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
  COMMENT "Converting lanes.md to lanes.html"
  VERBATIM
)
if(PANDOC_EXECUTABLE)
  add_custom_target(lanes_doc ALL DEPENDS "${DOC_HTML}")
  INSTALL (FILES "${DOC_HTML}" DESTINATION ${INSTALL_DATA})
endif()

# ------------------------------------------------------------------------------
# Install files
INSTALL (TARGETS lanes_core DESTINATION ${INSTALL_CMOD})
INSTALL (FILES src/lanes.lua DESTINATION ${INSTALL_LMOD})
INSTALL (FILES ABOUT BUGS COPYRIGHT CHANGES README TODO DESTINATION ${INSTALL_DATA}/misc)
INSTALL (DIRECTORY tests DESTINATION ${INSTALL_DATA})

# ------------------------------------------------------------------------------
# Unit tests (Catch2, unit_tests/): cmake -DLANES_BUILD_TESTS=ON, then ctest
option(LANES_BUILD_TESTS "Build the Catch2 unit tests (unit_tests/)" OFF)
if(LANES_BUILD_TESTS)
  # the test sources include "lanes/src/...": the parent of this directory goes
  # on the include path, so the clone must sit in a directory named "lanes"
  get_filename_component(_lanes_dir_name ${CMAKE_CURRENT_SOURCE_DIR} NAME)
  if(NOT _lanes_dir_name STREQUAL "lanes")
    message(FATAL_ERROR "LANES_BUILD_TESTS needs the source directory to be "
      "named 'lanes' (it is '${_lanes_dir_name}')")
  endif()
  get_filename_component(_lanes_parent_dir ${CMAKE_CURRENT_SOURCE_DIR} DIRECTORY)

  # deep_userdata_example: test module required by lanes and by the scripted
  # tests (deep_tests.cpp also compiles it into the executable)
  add_library(deep_userdata_example MODULE
    deep_userdata_example/deep_userdata_example.cpp src/compat.cpp src/deep.cpp)
  target_include_directories(deep_userdata_example PRIVATE ${_lanes_parent_dir})
  target_compile_definitions(deep_userdata_example PRIVATE
    _CRT_SECURE_NO_WARNINGS _WINDLL NDEBUG)
  set_target_properties(deep_userdata_example PROPERTIES
    PREFIX ""
    CXX_STANDARD ${CMAKE_CXX_STANDARD}
    CXX_STANDARD_REQUIRED ON
    CXX_EXTENSIONS OFF)
  if(WIN32)
    target_link_libraries(deep_userdata_example PRIVATE ${LUA_LIBRARY})
  endif()

  file(GLOB _lanes_test_src CONFIGURE_DEPENDS
    ${CMAKE_CURRENT_SOURCE_DIR}/unit_tests/*.cpp)
  add_executable(UnitTests ${_lanes_test_src} src/deep.cpp src/compat.cpp)
  target_include_directories(UnitTests PRIVATE ${_lanes_parent_dir})
  target_compile_definitions(UnitTests PRIVATE _CRT_SECURE_NO_WARNINGS NDEBUG)
  set_target_properties(UnitTests PROPERTIES
    CXX_STANDARD ${CMAKE_CXX_STANDARD}
    CXX_STANDARD_REQUIRED ON
    CXX_EXTENSIONS OFF
    ENABLE_EXPORTS ON)
  if(CMAKE_CXX_COMPILER_ID MATCHES "IntelLLVM")
    foreach(_t UnitTests deep_userdata_example)
      target_compile_options(${_t} PRIVATE
        -Wno-invalid-noreturn
        -Wno-ignored-attributes)
    endforeach()
  endif()
  if(WIN32)
    target_link_libraries(UnitTests PRIVATE ${LUA_LIBRARY})
  else()
    target_link_libraries(UnitTests PRIVATE ${LUA_LIBRARY} ${LIBS}
      ${CMAKE_DL_LIBS} m)
  endif()

  # the tests look for unit_tests/scripts and tests/ relative to the working
  # directory, require "lanes" from src/ and the binary modules from the build
  # tree
  enable_testing()
  function(lanes_add_unit_test _name)
    add_test(NAME ${_name}
      COMMAND ${CMAKE_COMMAND} -E env
        "LUA_PATH=./src/?.lua$<SEMICOLON>./tests/?.lua"
        "LUA_CPATH=$<TARGET_FILE_DIR:lanes_core>/?$<TARGET_FILE_SUFFIX:lanes_core>$<SEMICOLON>$<TARGET_FILE_DIR:deep_userdata_example>/?$<TARGET_FILE_SUFFIX:deep_userdata_example>"
        $<TARGET_FILE:UnitTests> --rng-seed 0 ${ARGN}
      WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
    if(WIN32)
      # lua.dll lives next to the binary modules of the installation
      set_tests_properties(${_name} PROPERTIES ENVIRONMENT_MODIFICATION
        "PATH=path_list_prepend:${LIBLUA_INSTALLDIR}/lib/lua/${liblua_VERSION_MAJOR}.${liblua_VERSION_MINOR}")
    endif()
  endfunction()
  # the whole suite, and the keeper tests of the OneLuaPro fork on their own
  lanes_add_unit_test(lanes_unit_tests)
  lanes_add_unit_test(lanes_keeper_clones "misc.clonable_userdata.*")
  add_dependencies(UnitTests lanes_core deep_userdata_example)
endif()
# ------------------------------------------------------------------------------
