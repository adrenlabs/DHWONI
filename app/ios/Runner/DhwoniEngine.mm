// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Thin Objective-C++ wrapper over the engine's C ABI. Compiled as .mm so the C++
// header can be included from a file that also participates in ARC.
#import "DhwoniEngine.h"

#import <os/log.h>

#include "dhwoni/dhwoni.h"

@implementation DhwoniEngine

+ (instancetype)engineWithSampleRate:(int)sampleRate
                       maxBlockFrames:(int)maxBlockFrames
                                error:(NSString **)error {
  dwh_engine *engine = nullptr;
  const int rc = dwh_engine_create(sampleRate, maxBlockFrames, &engine);
  if (rc != DWH_OK || engine == nullptr) {
    if (error != NULL) {
      const char *text = dwh_last_error();
      *error = [NSString stringWithFormat:@"engine_create failed (%d): %s", rc,
                                           text != nullptr ? text : "unknown"];
    }
    return nil;
  }
  DhwoniEngine *wrapper = [[DhwoniEngine alloc] init];
  wrapper->_engine = engine;
  os_log(OS_LOG_DEFAULT, "dhwoni engine %{public}s ready at %d Hz", dwh_version_string(), sampleRate);
  return wrapper;
}

- (void *)handle {
  return _engine;
}

- (int)renderInto:(float *)buffer frames:(int)frames channels:(int)channels {
  if (_engine == nullptr || buffer == nullptr) return DWH_ERR_INVALID_ARGUMENT;
  return dwh_process_realtime(_engine, buffer, frames, channels);
}

- (double)outputLatency {
  if (_engine == nullptr) return 0.0;
  dwh_transport_snapshot snapshot;
  if (dwh_transport_snapshot_get(_engine, &snapshot) != DWH_OK) return 0.0;
  // The engine reports position in samples; latency itself comes from the audio
  // session, which is applied by the caller. Nothing to add here yet.
  return 0.0;
}

- (void)sessionInterruption:(BOOL)began {
  if (_engine != nullptr) dwh_session_interruption(_engine, began ? 1 : 0);
}

- (void)routeChanged {
  if (_engine != nullptr) dwh_session_route_changed(_engine);
}

- (void)setHardwareSampleRate:(int)rate {
  if (_engine != nullptr) dwh_set_hardware_sample_rate(_engine, rate);
}

- (NSString *)versionString {
  return [NSString stringWithUTF8String:dwh_version_string()];
}

- (void)dealloc {
  if (_engine != nullptr) {
    dwh_engine_destroy(_engine);
    _engine = nullptr;
  }
}

@end
