#pragma once
// Minimal stand-ins used ONLY to syntax-check the Objective-C++ bridge on a
// Linux host that has no Apple SDK. Not part of the shipped project.
typedef signed char BOOL;
#define YES ((BOOL)1)
#define NO ((BOOL)0)
#define nil ((id)0)
typedef long NSInteger;
typedef unsigned long NSUInteger;
typedef double NSTimeInterval;
typedef struct objc_object *id;
typedef struct objc_selector *SEL;
#define NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_END
#define nullable
#define nonnull
__attribute__((objc_root_class)) @interface NSObject
+ (instancetype)alloc;
+ (instancetype)new;
- (instancetype)init;
- (void)dealloc;
@end
@interface NSString : NSObject
+ (instancetype)stringWithFormat:(NSString *)fmt, ...;
+ (instancetype)stringWithUTF8String:(const char *)s;
@property (readonly) const char *UTF8String;
- (BOOL)isEqualToString:(NSString *)other;
@end
@interface NSError : NSObject
@property (readonly) NSString *localizedDescription;
@end
@interface NSNotification : NSObject
@property (readonly) id userInfo;
@end
@interface NSNotificationCenter : NSObject
+ (instancetype)defaultCenter;
- (void)addObserverForName:(NSString *)name object:(id)obj queue:(id)q usingBlock:(void (^)(NSNotification *))block;
- (void)removeObserver:(id)observer;
@end
@interface NSOperationQueue : NSObject
+ (instancetype)mainQueue;
@end
@interface NSValue : NSObject
@end
@interface NSDictionary : NSObject
+ (instancetype)dictionaryWithObjects:(const id *)objects forKeys:(const id *)keys count:(NSUInteger)count;
- (id)objectForKeyedSubscript:(id)key;
@end
@interface NSMutableArray : NSObject
@end
@interface NSArray : NSObject
- (id)objectForKeyedSubscript:(id)key;
@end
@interface NSNumber : NSObject
+ (instancetype)numberWithInt:(int)v;
+ (instancetype)numberWithBool:(BOOL)v;
+ (instancetype)numberWithDouble:(double)v;
+ (instancetype)numberWithUnsignedInteger:(NSUInteger)v;
@property (readonly) int intValue;
@property (readonly) double doubleValue;
@property (readonly) BOOL boolValue;
@property (readonly) NSUInteger unsignedIntegerValue;
@end
