/* bitten SDK: NSAnimation and NSViewAnimation. */
#ifndef BITTEN_APPKIT_VIEWANIMATION_H
#define BITTEN_APPKIT_VIEWANIMATION_H
#import <AppKit/AppKitCore.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSUInteger, NSAnimationCurve) {
    NSAnimationEaseInOut, NSAnimationEaseIn, NSAnimationEaseOut, NSAnimationLinear
};
typedef NS_ENUM(NSUInteger, NSAnimationBlockingMode) {
    NSAnimationBlocking, NSAnimationNonblocking, NSAnimationNonblockingThreaded
};
typedef float NSAnimationProgress;

@class NSAnimation;
@protocol NSAnimationDelegate <NSObject>
@optional
- (BOOL)animationShouldStart:(NSAnimation *)animation;
- (void)animationDidStop:(NSAnimation *)animation;
- (void)animationDidEnd:(NSAnimation *)animation;
- (float)animation:(NSAnimation *)animation valueForProgress:(NSAnimationProgress)progress;
- (void)animation:(NSAnimation *)animation didReachProgressMark:(NSAnimationProgress)progress;
@end

@interface NSAnimation : NSObject <NSCopying>
- (instancetype)initWithDuration:(NSTimeInterval)duration animationCurve:(NSAnimationCurve)animationCurve;
- (void)startAnimation;
- (void)stopAnimation;
@property (readonly, getter=isAnimating) BOOL animating;
@property NSAnimationProgress currentProgress;
@property NSTimeInterval duration;
@property NSAnimationBlockingMode animationBlockingMode;
@property float frameRate;
@property NSAnimationCurve animationCurve;
@property (readonly) float currentValue;
@property (nullable, weak) id<NSAnimationDelegate> delegate;
@property (copy) NSArray<NSNumber *> *progressMarks;
- (void)addProgressMark:(NSAnimationProgress)progressMark;
- (void)removeProgressMark:(NSAnimationProgress)progressMark;
- (void)startWhenAnimation:(NSAnimation *)animation reachesProgress:(NSAnimationProgress)startProgress;
- (void)stopWhenAnimation:(NSAnimation *)animation reachesProgress:(NSAnimationProgress)stopProgress;
- (void)clearStartAnimation;
- (void)clearStopAnimation;
@property (nullable, readonly, copy) NSArray<NSRunLoopMode> *runLoopModesForAnimating;
@end

@interface NSViewAnimation : NSAnimation
- (instancetype)initWithViewAnimations:(NSArray<NSDictionary<NSString *, id> *> *)viewAnimations;
@property (copy) NSArray<NSDictionary<NSString *, id> *> *viewAnimations;
@end

APPKIT_EXTERN NSNotificationName const NSAnimationProgressMarkNotification;
APPKIT_EXTERN NSString *const NSAnimationProgressMark;
APPKIT_EXTERN NSString *const NSViewAnimationTargetKey;
APPKIT_EXTERN NSString *const NSViewAnimationEffectKey;
APPKIT_EXTERN NSString *const NSViewAnimationFadeInEffect;
APPKIT_EXTERN NSString *const NSViewAnimationFadeOutEffect;

#pragma clang assume_nonnull end
#endif
