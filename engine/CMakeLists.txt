# Dhwoni shared audio engine
# Copyright (c) 2026 Adren Labs. All rights reserved.
cmake_minimum_required(VERSION 3.22)

project(dhwoni_engine VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

option(DHWONI_BUILD_TESTS "Build the native test suite" ON)
option(DHWONI_BUILD_SHARED "Build the C ABI shared library (desktop/CI)" ON)
option(DHWONI_ENABLE_SANITIZERS "Enable ASan/UBSan for debug builds" OFF)
option(DHWONI_WERROR "Treat compiler warnings as errors" ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "" FORCE)
endif()

set(DHWONI_WARNINGS
  -Wall -Wextra -Wpedantic -Wshadow -Wnon-virtual-dtor -Wcast-align
  -Wunused -Woverloaded-virtual -Wnull-dereference -Wfloat-equal
  -Wno-unused-parameter
)

# Vendored decoders (dr_libs) are compiled with the same optimisation but
# without the warnings-as-errors policy: they are third-party and unmodified.
set(DHWONI_VENDOR_WARNINGS -w)
if(NOT MSVC)
  foreach(_w ${DHWONI_WARNINGS})
    add_compile_options($<$<COMPILE_LANGUAGE:CXX>:${_w}>)
  endforeach()
  if(DHWONI_WERROR)
    add_compile_options($<$<COMPILE_LANGUAGE:CXX>:-Werror>)
  endif()
endif()

if(DHWONI_ENABLE_SANITIZERS AND NOT MSVC)
  add_compile_options(-fsanitize=address,undefined -fno-omit-frame-pointer)
  add_link_options(-fsanitize=address,undefined)
endif()

if(ANDROID)
  add_compile_options(-ffast-math -funroll-loops -fvisibility=hidden)
else()
  add_compile_options(-O2)
endif()

# ---------------------------------------------------------------------------
# Core library: all audio logic, no platform or UI dependency.
# ---------------------------------------------------------------------------
add_library(dhwoni_core STATIC
  src/core/log.cpp
  src/media/idgen.cpp
  src/dsp/fft.cpp
  src/dsp/biquad.cpp
  src/dsp/dynamics.cpp
  src/dsp/reverb.cpp
  src/dsp/delay.cpp
  src/dsp/resampler.cpp
  src/dsp/gain_pan.cpp
  src/media/wav_io.cpp
  src/audio/audio_capture.cpp
  src/media/audio_decoder.cpp
  src/media/peaks.cpp
  src/timeline/json.cpp
  src/timeline/project.cpp
  src/timeline/project_json.cpp
  src/timeline/edits.cpp
  src/render/mixer.cpp
  src/render/renderer.cpp
  src/engine.cpp
)

target_include_directories(dhwoni_core PUBLIC
  $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
  $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/third_party>
  $<INSTALL_INTERFACE:include>
)
target_include_directories(dhwoni_core PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)

find_package(Threads REQUIRED)
target_link_libraries(dhwoni_core PUBLIC Threads::Threads)

# ---------------------------------------------------------------------------
# C ABI surface for Dart FFI
# ---------------------------------------------------------------------------
# Android always ships the C ABI as a shared object: the Dart FFI bindings and
# the JNI bridge both open the same `libdhwoni_engine.so`.
if(ANDROID)
  set(DHWONI_BUILD_SHARED ON)
endif()

if(DHWONI_BUILD_SHARED)
  add_library(dhwoni SHARED src/c_api.cpp)
  target_link_libraries(dhwoni PRIVATE dhwoni_core)
  set_target_properties(dhwoni PROPERTIES
    CXX_VISIBILITY_PRESET hidden
    VISIBILITY_INLINES_HIDDEN ON
    OUTPUT_NAME "dhwoni_engine")
  target_compile_definitions(dhwoni PRIVATE DHWONI_BUILDING_SHARED=1)
else()
  add_library(dhwoni STATIC src/c_api.cpp)
  target_link_libraries(dhwoni PUBLIC dhwoni_core)
endif()

if(ANDROID)
  # JNI bridge so the platform audio writer thread can render without a Dart
  # round-trip. It lives in the same shared object the FFI bindings open.
  target_sources(dhwoni PRIVATE src/android/jni_bridge.cpp)
  find_library(DHWONI_LOG_LIB log)
  if(DHWONI_LOG_LIB)
    target_link_libraries(dhwoni PRIVATE ${DHWONI_LOG_LIB})
  endif()
endif()

target_include_directories(dhwoni PUBLIC $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>)
target_include_directories(dhwoni PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)

# ---------------------------------------------------------------------------
# Host-side tool: benchmark, selftest and reference signal generation for CI.
# ---------------------------------------------------------------------------
if(NOT ANDROID)
  add_executable(dhwoni_tool tools/dhwoni_tool.cpp)
  target_link_libraries(dhwoni_tool PRIVATE dhwoni dhwoni_core)
  target_include_directories(dhwoni_tool PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
endif()

if(DHWONI_BUILD_TESTS)
  enable_testing()
  add_subdirectory(tests)
endif()

# ---------------------------------------------------------------------------
# R-SEC-08: fuzz targets for the parsers that take untrusted bytes.
#
# Built without the libFuzzer runtime by default, in which case the binary runs
# each corpus file once — so the corpus is exercised on every normal build and a
# crash is caught by CI rather than only by someone remembering to fuzz. With
# DHWONI_FUZZ=ON and clang, the same source becomes a real libFuzzer binary.
# ---------------------------------------------------------------------------
option(DHWONI_BUILD_FUZZERS "Build the parser fuzz targets" ON)
if(NOT ANDROID AND DHWONI_BUILD_FUZZERS)
  add_executable(dhwoni_fuzz fuzz/fuzz_targets.cpp)
  target_link_libraries(dhwoni_fuzz PRIVATE dhwoni_core)
  target_include_directories(dhwoni_fuzz PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
  if(DHWONI_FUZZ)
    # Sanitised build: a fuzzer without ASan reports crashes but not the silent
    # overruns that are the more common parser bug.
    # The libFuzzer runtime supplies main(); the source omits its own driver when
    # this is defined. Defining it when *not* fuzzing would leave no main at all.
    target_compile_definitions(dhwoni_fuzz PRIVATE DHWONI_HAVE_FUZZER_RUNTIME)
    target_compile_options(dhwoni_fuzz PRIVATE -fsanitize=fuzzer,address -g)
    target_link_options(dhwoni_fuzz PRIVATE -fsanitize=fuzzer,address)
  endif()
endif()

install(TARGETS dhwoni_core dhwoni
  RUNTIME DESTINATION bin
  LIBRARY DESTINATION lib
  ARCHIVE DESTINATION lib)
install(DIRECTORY include/dhwoni DESTINATION include)
