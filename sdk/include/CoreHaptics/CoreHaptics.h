/* bitten SDK: CoreHaptics: patterns, and an engine that no Mac's own hardware has. */
#ifndef BITTEN_COREHAPTICS_H
#define BITTEN_COREHAPTICS_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NSString *CHHapticEventParameterID, *CHHapticDynamicParameterID, *CHHapticEventType, *CHHapticPatternKey;
extern CHHapticEventParameterID const CHHapticEventParameterIDHapticIntensity, CHHapticEventParameterIDHapticSharpness;
extern CHHapticDynamicParameterID const CHHapticDynamicParameterIDHapticIntensityControl, CHHapticDynamicParameterIDHapticSharpnessControl;
extern CHHapticEventType const CHHapticEventTypeHapticTransient, CHHapticEventTypeHapticContinuous;

@interface CHHapticEventParameter : NSObject
@property (readonly) CHHapticEventParameterID parameterID;
@property float value;
- (instancetype)initWithParameterID:(CHHapticEventParameterID)parameterID value:(float)value;
@end
@interface CHHapticDynamicParameter : NSObject
@property (readonly) CHHapticDynamicParameterID parameterID;
@property float value;
@property NSTimeInterval relativeTime;
- (instancetype)initWithParameterID:(CHHapticDynamicParameterID)parameterID value:(float)value relativeTime:(NSTimeInterval)time;
@end
@interface CHHapticEvent : NSObject
@property (readonly) CHHapticEventType type;
@property (readonly) NSArray<CHHapticEventParameter *> *eventParameters;
@property NSTimeInterval relativeTime;
@property NSTimeInterval duration;
- (instancetype)initWithEventType:(CHHapticEventType)type parameters:(NSArray<CHHapticEventParameter *> *)parameters relativeTime:(NSTimeInterval)time;
- (instancetype)initWithEventType:(CHHapticEventType)type parameters:(NSArray<CHHapticEventParameter *> *)parameters relativeTime:(NSTimeInterval)time
                         duration:(NSTimeInterval)duration;
@end
@interface CHHapticPattern : NSObject
@property (readonly) NSTimeInterval duration;
- (nullable instancetype)initWithEvents:(NSArray<CHHapticEvent *> *)events parameters:(NSArray<CHHapticDynamicParameter *> *)parameters
                                  error:(NSError **)error;
- (nullable instancetype)initWithDictionary:(NSDictionary<CHHapticPatternKey, id> *)dictionary error:(NSError **)error;
- (nullable NSDictionary<CHHapticPatternKey, id> *)exportDictionaryAndReturnError:(NSError **)error;
@end

#pragma clang assume_nonnull end
#endif
