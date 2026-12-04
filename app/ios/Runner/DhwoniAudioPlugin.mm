// Copyright (c) 2026 Adren Labs. All rights reserved.
#import "DhwoniAudioPlugin.h"

#import <AVFoundation/AVFoundation.h>
#import <os/log.h>

#import "DhwoniEngine.h"

#include <cstddef>
#include <cstring>

static NSString *const kChannelName = @"dhwoni/audio";

@interface DhwoniAudioPlugin ()
@property (nonatomic, strong) DhwoniEngine *engine;
@property (nonatomic, strong) AVAudioEngine *audioEngine;
@property (nonatomic, strong) AVAudioSourceNode *sourceNode;
@end

@implementation DhwoniAudioPlugin {
  FlutterMethodChannel *_channel;
  BOOL _observersInstalled;
}

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
  FlutterMethodChannel *channel =
      [FlutterMethodChannel methodChannelWithName:kChannelName
                                  binaryMessenger:[registrar messenger]];
  DhwoniAudioPlugin *instance = [[DhwoniAudioPlugin alloc] init];
  [registrar addMethodCallDelegate:instance channel:channel];
}

- (instancetype)init {
  self = [super init];
  if (self) {
    _audioEngine = [[AVAudioEngine alloc] init];
  }
  return self;
}

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
  if ([call.method isEqualToString:@"createEngine"]) {
    [self createEngine:call result:result];
  } else if ([call.method isEqualToString:@"attachEngine"]) {
    // Compatibility with the Android channel contract: the engine handle is
    // created here rather than handed over, so both sides report the same thing.
    result(@(self.engine != nil));
  } else if ([call.method isEqualToString:@"start"]) {
    [self startEngine:call result:result];
  } else if ([call.method isEqualToString:@"stop"]) {
    [self stopEngine];
    result(nil);
  } else if ([call.method isEqualToString:@"hardwareSampleRate"]) {
    result(@([self currentSampleRate]));
  } else if ([call.method isEqualToString:@"isRunning"]) {
    result(@(self.audioEngine.isRunning));
  } else {
    result(FlutterMethodNotImplemented);
  }
}

#pragma mark - engine

- (void)createEngine:(FlutterMethodCall *)call result:(FlutterResult)result {
  if (self.engine != nil) {
    result(@(YES));
    return;
  }
  const int sampleRate = [call.arguments[@"sampleRate"] intValue] ?: 48000;
  const int blockFrames = [call.arguments[@"blockFrames"] intValue] ?: 256;
  NSString *error = nil;
  DhwoniEngine *engine = [DhwoniEngine engineWithSampleRate:sampleRate
                                             maxBlockFrames:blockFrames
                                                      error:&error];
  if (engine == nil) {
    result([FlutterError errorWithCode:@"engine_create"
                               message:error ?: @"engine creation failed"
                               details:nil]);
    return;
  }
  self.engine = engine;
  [self installInterruptionObserver];
  result(@(engine.handle != NULL));
}

- (void)startEngine:(FlutterMethodCall *)call result:(FlutterResult)result {
  if (self.engine == nil) {
    result([FlutterError errorWithCode:@"no_engine"
                               message:@"createEngine must be called first"
                               details:nil]);
    return;
  }
  if (self.audioEngine.isRunning) {
    result(@([self currentSampleRate]));
    return;
  }

  NSError *error = nil;
  if (![self configureSession:&error]) {
    result([FlutterError errorWithCode:@"audio_session"
                               message:error.localizedDescription ?: @"session configuration failed"
                               details:nil]);
    return;
  }

  // Ask the output node what it will actually run at: on iOS the hardware rate
  // is 48 kHz on modern devices but 44.1 kHz on older ones, and the engine must
  // not be told the requested rate when it is not what the route provides.
  AVAudioFormat *outputFormat = [self.audioEngine.outputNode outputFormatForBus:0];
  const double hardwareRate = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 48000.0;
  AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:hardwareRate
                                                                        channels:2];
  [self.engine setHardwareSampleRate:(int)hardwareRate];

  // The render block runs on the audio thread and must not retain: it holds a
  // weak reference and bails out to silence if the wrapper is gone.
  __weak DhwoniEngine *weakEngine = self.engine;
  self.sourceNode = [[AVAudioSourceNode alloc] initWithFormat:format
                                                 renderBlock:^OSStatus(
                                                     BOOL *isSilence, const AudioTimeStamp *ts,
                                                     AVAudioFrameCount frameCount,
                                                     AudioBufferList *outputData) {
    DhwoniEngine *strongEngine = weakEngine;
    if (strongEngine == nil) {
      *isSilence = YES;
      return noErr;
    }
    // Interleaved stereo: one buffer, frameCount * 2 floats.
    AudioBuffer *buffer = &outputData->mBuffers[0];
    const int channels = (int)buffer->mNumberChannels;
    float *data = (float *)buffer->mData;
    std::memset(data, 0, static_cast<std::size_t>(buffer->mDataByteSize));
    const int rc = [strongEngine renderInto:data frames:(int)frameCount channels:channels];
    if (rc != 0) {
      *isSilence = YES;
      return noErr;
    }
    return noErr;
  }];

  [self.audioEngine attachNode:self.sourceNode];
  [self.audioEngine connect:self.sourceNode to:self.audioEngine.mainMixerNode format:format];

  // Low-latency monitoring for post work: keep the IO buffer small.
  self.audioEngine.mainMixerNode.outputVolume = 1.0;

  if (![self.audioEngine startAndReturnError:&error]) {
    result([FlutterError errorWithCode:@"audio_start"
                               message:error.localizedDescription ?: @"AVAudioEngine failed to start"
                               details:nil]);
    return;
  }
  result(@((int)hardwareRate));
}

- (void)stopEngine {
  if (self.audioEngine.isRunning) [self.audioEngine stop];
  if (self.sourceNode != nil) {
    [self.audioEngine detachNode:self.sourceNode];
    self.sourceNode = nil;
  }
  NSError *deactivationError = nil;
  [[AVAudioSession sharedInstance]
        setActive:NO
      withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
            error:&deactivationError];
}

- (BOOL)configureSession:(NSError *_Nullable *_Nullable)outError {
  AVAudioSession *session = [AVAudioSession sharedInstance];
  // PlayAndRecord would route output to the receiver by default; for a monitor
  // app plain Playback gives the speaker/monitoring path at full rate.
  AVAudioSessionCategoryOptions options = 0;
  if (![session setCategory:AVAudioSessionCategoryPlayback
                withOptions:options
                      error:outError]) {
    return NO;
  }
  // Match the engine: request the session's preferred high-quality rate.
  NSError *rateError = nil;
  NSError *bufferError = nil;
  [session setPreferredSampleRate:48000.0 error:&rateError];
  [session setPreferredIOBufferDuration:0.0058 error:&bufferError];  // ~256 frames at 48 kHz
  return [session setActive:YES error:outError];
}

- (int)currentSampleRate {
  return (int)[AVAudioSession sharedInstance].sampleRate;
}

#pragma mark - interruptions and routes

- (void)installInterruptionObserver {
  if (_observersInstalled) return;
  _observersInstalled = YES;

  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserverForName:AVAudioSessionInterruptionNotification
                      object:[AVAudioSession sharedInstance]
                       queue:[NSOperationQueue mainQueue]
                  usingBlock:^(NSNotification *note) {
    AVAudioSessionInterruptionType type =
        [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
    [self.engine sessionInterruption:(type == AVAudioSessionInterruptionTypeBegan)];
    if (type == AVAudioSessionInterruptionTypeEnded) {
      AVAudioSessionInterruptionOptions opts =
          [note.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
      if (opts & AVAudioSessionInterruptionOptionShouldResume) {
        [self startEngine:[FlutterMethodCall methodCallWithMethodName:@"start" arguments:@{}]
                   result:^(id _) {}];
      }
    }
  }];

  [center addObserverForName:AVAudioSessionRouteChangeNotification
                      object:[AVAudioSession sharedInstance]
                       queue:[NSOperationQueue mainQueue]
                  usingBlock:^(NSNotification *note) {
    [self.engine routeChanged];
    // A route change can restart the session under us; make sure it is active.
    NSError *error = nil;
    if (![[AVAudioSession sharedInstance] setActive:YES error:&error]) {
      os_log(OS_LOG_DEFAULT, "dhwoni: session reactivation failed");
    }
  }];

  [center addObserverForName:AVAudioEngineConfigurationChangeNotification
                      object:self.audioEngine
                       queue:[NSOperationQueue mainQueue]
                  usingBlock:^(NSNotification *note) {
    // Device format changed (headphones, USB, Bluetooth): restart the graph and
    // tell the engine to reset its DSP tails.
    [self.engine routeChanged];
    if (self.audioEngine.isRunning) {
      [self.audioEngine stop];
      NSError *restartError = nil;
      if (![self.audioEngine startAndReturnError:&restartError]) {
        os_log(OS_LOG_DEFAULT, "dhwoni: engine restart after format change failed");
      }
    }
  }];
}

- (void)dealloc {
  [self stopEngine];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
