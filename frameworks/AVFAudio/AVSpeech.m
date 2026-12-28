/* Speech without voices: what is to be said is cancelled. */
#import <AVFAudio/AVFAudio.h>

const float AVSpeechUtteranceMinimumSpeechRate = 0, AVSpeechUtteranceMaximumSpeechRate = 1, AVSpeechUtteranceDefaultSpeechRate = 0.5;

@implementation AVSpeechSynthesisVoice
+ (NSArray<AVSpeechSynthesisVoice *> *)speechVoices { return @[]; }
+ (NSString *)currentLanguageCode { return NSLocale.preferredLanguages.firstObject ?: @"en-US"; }
+ (AVSpeechSynthesisVoice *)voiceWithLanguage:(NSString *)language { return nil; }
+ (AVSpeechSynthesisVoice *)voiceWithIdentifier:(NSString *)identifier { return nil; }
@end

@implementation AVSpeechUtterance
+ (instancetype)speechUtteranceWithString:(NSString *)string { return [[self alloc] initWithString:string]; }
- (instancetype)initWithString:(NSString *)string {
    if ((self = [super init])) {
        _speechString = [string copy];
        _rate = AVSpeechUtteranceDefaultSpeechRate;
        _pitchMultiplier = _volume = 1;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    AVSpeechUtterance *copy = [[[self class] alloc] initWithString:_speechString];
    copy.voice = _voice;
    copy.rate = _rate;
    copy.pitchMultiplier = _pitchMultiplier;
    copy.volume = _volume;
    copy.preUtteranceDelay = _preUtteranceDelay;
    copy.postUtteranceDelay = _postUtteranceDelay;
    return copy;
}
@end

@implementation AVSpeechSynthesizer
- (void)speakUtterance:(AVSpeechUtterance *)utterance {
    dispatch_async(dispatch_get_main_queue(), ^{
        id<AVSpeechSynthesizerDelegate> delegate = self.delegate;
        if ([delegate respondsToSelector:@selector(speechSynthesizer:didCancelSpeechUtterance:)])
            [delegate speechSynthesizer:self didCancelSpeechUtterance:utterance];
    });
}
- (BOOL)stopSpeakingAtBoundary:(AVSpeechBoundary)boundary { return NO; }
- (BOOL)pauseSpeakingAtBoundary:(AVSpeechBoundary)boundary { return NO; }
- (BOOL)continueSpeaking { return NO; }
@end
