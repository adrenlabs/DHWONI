// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Objective-C face of the Dhwoni C ABI.
//
// The engine is the same C++ core the Android build uses; this header is the
// only place the C ABI is visible to ARC-managed code, so the audio thread never
// touches a managed object.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The engine is an opaque C type; the wrapper keeps it as `void *` in the
// header so Swift/ObjC clients never need the C++-visible declaration.
struct dwh_engine;

@interface DhwoniEngine : NSObject {
  /// Owned by this object and destroyed in dealloc.
  dwh_engine *_engine;
}

/// Creates the engine at [sampleRate] with [maxBlockFrames] per callback.
/// Returns nil and fills [error] when the engine refuses the configuration.
+ (nullable instancetype)engineWithSampleRate:(int)sampleRate
                               maxBlockFrames:(int)maxBlockFrames
                                        error:(NSString *_Nullable *_Nullable)error;

/// The raw `dwh_engine *`, handed to Dart so both layers address one instance.
@property (nonatomic, readonly) void *handle;

/// Renders [frames] interleaved float frames into [buffer] (non-interleaved-safe:
/// the buffer must hold frames * channels floats).
- (int)renderInto:(float *)buffer frames:(int)frames channels:(int)channels;

/// Latency compensation for the current output route, in seconds.
- (double)outputLatency;

- (void)sessionInterruption:(BOOL)began;
- (void)routeChanged;
- (void)setHardwareSampleRate:(int)rate;

- (NSString *)versionString;

@end

NS_ASSUME_NONNULL_END
