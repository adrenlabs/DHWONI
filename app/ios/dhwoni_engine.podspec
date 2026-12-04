# Builds the shared C++ engine sources into a framework the Runner target links.
# The same engine/CMakeLists.txt drives the Android build; here CocoaPods invokes
# CMake with the iOS toolchain so there is exactly one copy of the sources.
Pod::Spec.new do |s|
  s.name             = 'dhwoni_engine'
  s.version          = '1.0.0'
  s.summary          = 'Dhwoni audio engine (C++ core + C ABI).'
  s.description      = 'The realtime mixer, DSP, timeline and media decoder that back the Dhwoni app.'
  s.homepage         = 'https://adrenlabs.example/dhwoni'
  s.license          = { :type => 'Proprietary' }
  s.author           = { 'Adren Labs' => 'engineering@adrenlabs.example' }
  s.source           = { :path => '.' }
  s.ios.deployment_target = '13.0'
  s.static_framework = true

  engine_root = File.expand_path(File.join(__dir__, '..', '..', 'engine'))

  s.source_files = [
    File.join(engine_root, 'src', '**', '*.cpp'),
    File.join(engine_root, 'src', '**', '*.h'),
    File.join(engine_root, 'include', '**', '*.h')
  ]
  s.exclude_files = [
    File.join(engine_root, 'src', 'android', '**'),
    File.join(engine_root, 'tools', '**')
  ]
  s.public_header_files = File.join(engine_root, 'include', 'dhwoni', '*.h')
  s.header_mappings_dir = engine_root
  s.pod_target_xcconfig = {
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++20',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'GCC_WARN_INHIBIT_ALL_WARNINGS' => 'NO',
    'HEADER_SEARCH_PATHS' => "\"#{engine_root}/include\" \"#{engine_root}/src\"",
    'OTHER_LDFLAGS' => '-lc++'
  }
  s.libraries = 'c++'
end
