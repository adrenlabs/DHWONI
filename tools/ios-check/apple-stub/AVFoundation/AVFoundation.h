#pragma once
#import <Foundation/Foundation.h>
typedef struct { unsigned char data[64]; } AudioTimeStamp;
typedef unsigned int OSStatus;
typedef unsigned int AVAudioFrameCount;
#define noErr 0
typedef struct { unsigned int mNumberChannels; unsigned int mDataByteSize; void *mData; } AudioBuffer;
typedef struct { unsigned int mNumberBuffers; AudioBuffer mBuffers[1]; } AudioBufferList;
@interface AVAudioFormat : NSObject
@property (readonly) double sampleRate;
@property (readonly) unsigned int channelCount;
- (instancetype)initStandardFormatWithSampleRate:(double)rate channels:(unsigned int)channels;
@end
@interface AVAudioSourceNode : NSObject
- (instancetype)initWithFormat:(AVAudioFormat *)format
                   renderBlock:(OSStatus (^)(BOOL *, const AudioTimeStamp *, AVAudioFrameCount, AudioBufferList *))block;
@end
@interface AVAudioNode : NSObject
- (AVAudioFormat *)outputFormatForBus:(unsigned long)bus;
@end
@interface AVAudioMixerNode : AVAudioNode
@property float outputVolume;
@end
@interface AVAudioOutputNode : AVAudioNode
@end
enum { AVAudioSessionInterruptionTypeBegan = 1, AVAudioSessionInterruptionTypeEnded = 0 };
enum { AVAudioSessionInterruptionOptionShouldResume = 1 };
@interface AVAudioEngine : NSObject
@property (readonly) AVAudioMixerNode *mainMixerNode;
@property (readonly) AVAudioOutputNode *outputNode;
@property (readonly) BOOL isRunning;
- (void)attachNode:(id)node;
- (void)detachNode:(id)node;
- (void)connect:(id)node to:(id)node2 format:(AVAudioFormat *)format;
- (BOOL)startAndReturnError:(NSError **)error;
- (void)stop;
@end
typedef NSString *AVAudioSessionCategory;
typedef unsigned long AVAudioSessionInterruptionType;
typedef unsigned long AVAudioSessionInterruptionOptions;
extern NSString *const AVAudioSessionInterruptionTypeKey;
extern NSString *const AVAudioSessionInterruptionOptionKey;
extern NSString *const AVAudioSessionInterruptionNotification;
extern NSString *const AVAudioSessionRouteChangeNotification;
extern NSString *const AVAudioEngineConfigurationChangeNotification;
extern AVAudioSessionCategory const AVAudioSessionCategoryPlayback;
typedef unsigned long AVAudioSessionCategoryOptions;
typedef unsigned long AVAudioSessionSetActiveOptions;
extern AVAudioSessionSetActiveOptions const AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation;
@interface AVAudioSession : NSObject
+ (instancetype)sharedInstance;
@property (readonly) double sampleRate;
- (BOOL)setCategory:(AVAudioSessionCategory)category withOptions:(AVAudioSessionCategoryOptions)options error:(NSError **)error;
- (BOOL)setPreferredSampleRate:(double)rate error:(NSError **)error;
- (BOOL)setPreferredIOBufferDuration:(double)duration error:(NSError **)error;
- (BOOL)setActive:(BOOL)active error:(NSError **)error;
- (BOOL)setActive:(BOOL)active withOptions:(AVAudioSessionSetActiveOptions)options error:(NSError **)error;
@end
