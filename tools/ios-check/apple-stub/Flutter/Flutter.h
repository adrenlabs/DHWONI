#pragma once
#import <Foundation/Foundation.h>
@class FlutterMethodChannel;
@interface FlutterError : NSObject
+ (instancetype)errorWithCode:(NSString *)code message:(NSString *)message details:(id)details;
@end
typedef void (^FlutterResult)(id result);
extern NSString *const FlutterMethodNotImplemented;
@interface FlutterMethodCall : NSObject
@property (readonly) NSString *method;
@property (readonly) id arguments;
+ (instancetype)methodCallWithMethodName:(NSString *)name arguments:(id)args;
@end
@protocol FlutterBinaryMessenger
@end
@protocol FlutterPluginRegistrar
- (id<FlutterBinaryMessenger>)messenger;
- (void)addMethodCallDelegate:(id)delegate channel:(FlutterMethodChannel *)channel;
@end
@protocol FlutterPlugin
+ (void)registerWithRegistrar:(id<FlutterPluginRegistrar>)registrar;
@end
@class FlutterMethodChannel;
@interface FlutterMethodChannel : NSObject
+ (instancetype)methodChannelWithName:(NSString *)name binaryMessenger:(id<FlutterBinaryMessenger>)messenger;
- (void)setMethodCallHandler:(void (^)(FlutterMethodCall *, FlutterResult))handler;
@end
