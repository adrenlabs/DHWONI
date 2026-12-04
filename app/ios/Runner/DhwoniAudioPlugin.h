// Copyright (c) 2026 Adren Labs. All rights reserved.
#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN

/// `dhwoni/audio` on iOS: owns AVAudioSession and the output render callback.
///
/// Android drives the engine from a Java writer thread over JNI. iOS has no
/// equivalent push model — Core Audio pulls from a realtime block — so
/// AVAudioEngine's source node renders the engine directly on the audio thread.
@interface DhwoniAudioPlugin : NSObject <FlutterPlugin>
@end

NS_ASSUME_NONNULL_END
