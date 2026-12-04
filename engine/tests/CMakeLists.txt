# Native test suite. Deliberately dependency-free (no GoogleTest): the engine's
# licence policy is MIT/Apache-2.0 only and a hand-rolled harness keeps CI quick.

add_executable(dhwoni_tests
  main.cpp
  test_dsp.cpp
  test_json.cpp
  test_media.cpp
  test_project.cpp
  test_engine.cpp
  test_capture.cpp
)
target_link_libraries(dhwoni_tests PRIVATE dhwoni dhwoni_core)
target_include_directories(dhwoni_tests PRIVATE
  ${CMAKE_CURRENT_SOURCE_DIR}
  ${CMAKE_CURRENT_SOURCE_DIR}/../src
  ${CMAKE_CURRENT_SOURCE_DIR}/../tools
)
add_test(NAME dhwoni_tests COMMAND dhwoni_tests)
