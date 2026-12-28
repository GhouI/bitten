/* NSSpellChecker and the kill ring. There are no dictionaries here, so no
 * language is available, every word passes and nothing is suggested; words
 * the user teaches or ignores are kept for the life of the program. */
#import <AppKit/AppKit.h>
#import <objc/message.h>

NSString *const NSSpellCheckerDidChangeAutomaticTextReplacementNotification =
    @"NSSpellCheckerDidChangeAutomaticTextReplacementNotification";
NSString *const NSSpellCheckerDidChangeAutomaticSpellingCorrectionNotification =
    @"NSSpellCheckerDidChangeAutomaticSpellingCorrectionNotification";

@interface NSSpellChecker : NSObject
@property BOOL automaticallyIdentifiesLanguages;
@end
@implementation NSSpellChecker {
    NSMutableSet<NSString *> *_learned;
    NSMutableDictionary<NSNumber *, NSMutableSet<NSString *> *> *_ignored;
    NSString *_language;
    NSPanel *_spellingPanel, *_substitutionsPanel;
}
+ (NSSpellChecker *)sharedSpellChecker {
    static NSSpellChecker *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [NSSpellChecker new]; });
    return shared;
}
+ (BOOL)sharedSpellCheckerExists { return YES; }
+ (NSInteger)uniqueSpellDocumentTag {
    static NSInteger last;
    return ++last;
}
+ (BOOL)isAutomaticTextReplacementEnabled { return NO; }
+ (BOOL)isAutomaticSpellingCorrectionEnabled { return NO; }
+ (BOOL)isAutomaticQuoteSubstitutionEnabled { return NO; }
+ (BOOL)isAutomaticDashSubstitutionEnabled { return NO; }
+ (BOOL)isAutomaticCapitalizationEnabled { return NO; }
+ (BOOL)isAutomaticPeriodSubstitutionEnabled { return NO; }
+ (BOOL)isAutomaticTextCompletionEnabled { return NO; }
- (instancetype)init {
    if ((self = [super init])) {
        _learned = [NSMutableSet set];
        _ignored = [NSMutableDictionary dictionary];
    }
    return self;
}
- (NSArray<NSString *> *)availableLanguages { return @[]; }
- (NSArray<NSString *> *)userPreferredLanguages { return @[]; }
- (NSString *)language { return _language ?: @"en"; }
- (BOOL)setLanguage:(NSString *)language {
    BOOL known = [self.availableLanguages containsObject:language];
    if (known) _language = [language copy];
    return known;
}
- (NSRange)checkSpellingOfString:(NSString *)s startingAt:(NSInteger)at {
    return NSMakeRange(NSNotFound, 0);
}
- (NSRange)checkSpellingOfString:(NSString *)s startingAt:(NSInteger)at language:(NSString *)language wrap:(BOOL)wrap
          inSpellDocumentWithTag:(NSInteger)tag wordCount:(NSInteger *)words {
    if (words) *words = -1;
    return NSMakeRange(NSNotFound, 0);
}
- (NSRange)checkGrammarOfString:(NSString *)s startingAt:(NSInteger)at language:(NSString *)language wrap:(BOOL)wrap
         inSpellDocumentWithTag:(NSInteger)tag details:(NSArray **)details {
    if (details) *details = nil;
    return NSMakeRange(NSNotFound, 0);
}
- (NSInteger)countWordsInString:(NSString *)s language:(NSString *)language { return -1; }
- (NSArray *)checkString:(NSString *)s range:(NSRange)range types:(uint64_t)types options:(NSDictionary *)options
    inSpellDocumentWithTag:(NSInteger)tag orthography:(id *)orthography wordCount:(NSInteger *)words {
    if (orthography) *orthography = nil;
    if (words) *words = -1;
    return @[];
}
- (NSInteger)requestCheckingOfString:(NSString *)s range:(NSRange)range types:(uint64_t)types
                             options:(NSDictionary *)options inSpellDocumentWithTag:(NSInteger)tag
                   completionHandler:(void (^)(NSInteger, NSArray *, id, NSInteger))done {
    static NSInteger last;
    NSInteger sequence = ++last;
    if (done) dispatch_async(dispatch_get_global_queue(0, 0), ^{ done(sequence, @[], nil, -1); });
    return sequence;
}
- (NSInteger)requestCandidatesForSelectedRange:(NSRange)range inString:(NSString *)s types:(uint64_t)types
                                       options:(NSDictionary *)options inSpellDocumentWithTag:(NSInteger)tag
                             completionHandler:(void (^)(NSInteger, NSArray *))done {
    static NSInteger last;
    NSInteger sequence = ++last;
    if (done) dispatch_async(dispatch_get_global_queue(0, 0), ^{ done(sequence, @[]); });
    return sequence;
}
- (NSArray<NSString *> *)guessesForWordRange:(NSRange)range inString:(NSString *)s language:(NSString *)language
                      inSpellDocumentWithTag:(NSInteger)tag {
    return @[];
}
- (NSArray<NSString *> *)completionsForPartialWordRange:(NSRange)range inString:(NSString *)s
                                               language:(NSString *)language inSpellDocumentWithTag:(NSInteger)tag {
    return @[];
}
- (NSString *)correctionForWordRange:(NSRange)range inString:(NSString *)s language:(NSString *)language
              inSpellDocumentWithTag:(NSInteger)tag {
    return nil;
}
- (NSString *)languageForWordRange:(NSRange)range inString:(NSString *)s orthography:(id)orthography { return nil; }
- (BOOL)preventsAutocorrectionBeforeString:(NSString *)s language:(NSString *)language { return NO; }
- (void)recordResponse:(NSInteger)response toCorrection:(NSString *)c forWord:(NSString *)w
              language:(NSString *)language inSpellDocumentWithTag:(NSInteger)tag {}
- (void)learnWord:(NSString *)w { if (w) [_learned addObject:w]; }
- (BOOL)hasLearnedWord:(NSString *)w { return w && [_learned containsObject:w]; }
- (void)unlearnWord:(NSString *)w { if (w) [_learned removeObject:w]; }
- (void)ignoreWord:(NSString *)w inSpellDocumentWithTag:(NSInteger)tag {
    if (!w) return;
    if (!_ignored[@(tag)]) _ignored[@(tag)] = [NSMutableSet set];
    [_ignored[@(tag)] addObject:w];
}
- (NSArray<NSString *> *)ignoredWordsInSpellDocumentWithTag:(NSInteger)tag { return _ignored[@(tag)].allObjects ?: @[]; }
- (void)setIgnoredWords:(NSArray<NSString *> *)words inSpellDocumentWithTag:(NSInteger)tag {
    _ignored[@(tag)] = [NSMutableSet setWithArray:words ?: @[]];
}
- (void)closeSpellDocumentWithTag:(NSInteger)tag { [_ignored removeObjectForKey:@(tag)]; }
- (NSPanel *)spellingPanel {
    if (!_spellingPanel) {
        _spellingPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 320, 120) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                      backing:NSBackingStoreBuffered defer:YES];
        _spellingPanel.title = @"Spelling and Grammar";
    }
    return _spellingPanel;
}
- (NSPanel *)substitutionsPanel {
    if (!_substitutionsPanel) {
        _substitutionsPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 320, 120) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                           backing:NSBackingStoreBuffered defer:YES];
        _substitutionsPanel.title = @"Substitutions";
    }
    return _substitutionsPanel;
}
- (void)updatePanels {}
- (void)updateSpellingPanelWithMisspelledWord:(NSString *)w {}
- (void)updateSpellingPanelWithGrammarString:(NSString *)s detail:(NSDictionary *)d {}
- (void)showCorrectionIndicatorOfType:(NSInteger)type primaryString:(NSString *)s alternativeStrings:(NSArray *)more
                      forStringInRect:(NSRect)r view:(NSView *)v completionHandler:(void (^)(NSString *))done {
    if (done) done(nil);
}
- (void)dismissCorrectionIndicatorForView:(NSView *)v {}
@end

/* The kill ring behind Control-K and Control-Y. Deletions in a row build
 * one entry; yanking again after a yank gives the entry before. */
static NSMutableArray<NSMutableString *> *ring(void) {
    static NSMutableArray *r;
    if (!r) r = [NSMutableArray array];
    return r;
}
static BOOL yanked, fresh = YES;
static NSUInteger back;
static NSMutableString *entry(void) {
    if (fresh || !ring().count) {
        [ring() addObject:[NSMutableString string]];
        if (ring().count > 60) [ring() removeObjectAtIndex:0];
    }
    fresh = NO;
    back = 0;
    return ring().lastObject;
}
void _NSInitializeKillRing(void) {}
void _NSNewKillRingSequence(void) { fresh = YES; }
void _NSAppendToKillRing(NSString *s) { [entry() appendString:s ?: @""]; }
void _NSPrependToKillRing(NSString *s) { [entry() insertString:s ?: @"" atIndex:0]; }
void _NSSetKillRingToYankedState(void) { yanked = YES; }
NSString *_NSYankFromKillRing(void) {
    fresh = YES;
    back = 0;
    return ring().lastObject ? [ring().lastObject copy] : @"";
}
NSString *_NSYankPreviousFromKillRing(void) {
    if (!ring().count) return @"";
    if (yanked) back = (back + 1) % ring().count;
    return [ring()[ring().count - 1 - back] copy];
}

/* NSSpeechSynthesizer: there is no speech engine, so there are no voices
 * and speaking does not start. */
@interface NSSpeechSynthesizer : NSObject
@property (weak) id delegate;
@property float rate, volume;
@property BOOL usesFeedbackWindow;
@end
@implementation NSSpeechSynthesizer
+ (NSArray<NSString *> *)availableVoices { return @[]; }
+ (NSString *)defaultVoice { return @""; }
+ (NSDictionary *)attributesForVoice:(NSString *)voice { return @{}; }
+ (BOOL)isAnyApplicationSpeaking { return NO; }
- (instancetype)init { return [self initWithVoice:nil]; }
- (instancetype)initWithVoice:(NSString *)voice {
    if ((self = [super init])) { _rate = 175; _volume = 1; }
    return self;
}
- (NSString *)voice { return nil; }
- (BOOL)setVoice:(NSString *)voice { return voice == nil; }
- (BOOL)isSpeaking { return NO; }
- (BOOL)startSpeakingString:(NSString *)s { return NO; }
- (BOOL)startSpeakingString:(NSString *)s toURL:(NSURL *)url { return NO; }
- (void)stopSpeaking {}
- (void)stopSpeakingAtBoundary:(NSUInteger)boundary {}
- (void)pauseSpeakingAtBoundary:(NSUInteger)boundary {}
- (void)continueSpeaking {}
- (id)objectForProperty:(NSString *)p error:(NSError **)e { return nil; }
- (BOOL)setObject:(id)o forProperty:(NSString *)p error:(NSError **)e { return NO; }
@end
