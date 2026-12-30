/* NSLinguisticTagger and NSOrthography.
 *
 * Text is cut into words, sentences and paragraphs by the tokenizer
 * CoreFoundation has over ICU. The type, script and language of a piece are
 * told from the text itself. Which words are nouns or names, and what a
 * word's stem is, macOS knows from a model it has for a few languages;
 * bitten has none, so those schemes are not among the available ones and a
 * word is NSLinguisticTagOtherWord, as on a Mac for a language without a
 * model. Punctuation and spaces have their lexical classes all the same. */
#import "FoundationInternal.h"

NSLinguisticTagScheme const NSLinguisticTagSchemeTokenType = @"TokenType";
NSLinguisticTagScheme const NSLinguisticTagSchemeLexicalClass = @"LexicalClass";
NSLinguisticTagScheme const NSLinguisticTagSchemeNameType = @"NameType";
NSLinguisticTagScheme const NSLinguisticTagSchemeNameTypeOrLexicalClass = @"NameTypeOrLexicalClass";
NSLinguisticTagScheme const NSLinguisticTagSchemeLemma = @"Lemma";
NSLinguisticTagScheme const NSLinguisticTagSchemeLanguage = @"Language";
NSLinguisticTagScheme const NSLinguisticTagSchemeScript = @"Script";

#define TAG(name) NSLinguisticTag const NSLinguisticTag##name = @#name
TAG(Word); TAG(Punctuation); TAG(Whitespace); TAG(Other);
TAG(Noun); TAG(Verb); TAG(Adjective); TAG(Adverb); TAG(Pronoun); TAG(Determiner); TAG(Particle); TAG(Preposition); TAG(Number);
TAG(Conjunction); TAG(Interjection); TAG(Classifier); TAG(Idiom); TAG(OtherWord);
TAG(SentenceTerminator); TAG(OpenQuote); TAG(CloseQuote); TAG(OpenParenthesis); TAG(CloseParenthesis); TAG(WordJoiner); TAG(Dash);
TAG(OtherPunctuation); TAG(ParagraphBreak); TAG(OtherWhitespace);
TAG(PersonalName); TAG(PlaceName); TAG(OrganizationName);

/* ---- scripts and languages --------------------------------------------------------- */

/* CoreFoundation's tokenizer.c */
typedef struct __CFStringTokenizer *CFStringTokenizerRef;
enum { kCFStringTokenizerUnitSentence = 1, kCFStringTokenizerUnitWordBoundary = 4 };
CFStringTokenizerRef CFStringTokenizerCreate(CFAllocatorRef, CFStringRef, CFRange, CFOptionFlags, CFLocaleRef);
CFOptionFlags CFStringTokenizerGoToTokenAtIndex(CFStringTokenizerRef, CFIndex);
CFRange CFStringTokenizerGetCurrentTokenRange(CFStringTokenizerRef);
CFStringRef CFStringTokenizerCopyBestStringLanguage(CFStringRef, CFRange);
Boolean bitten_script_code(uint32_t character, char code[5]);

/* The script most letters of some text are in, as ISO 15924 writes it;
 * Zyyy when it has none. Japanese is told by its kana, and Chinese is taken
 * for simplified unless a character only the traditional script has says
 * otherwise. */
static NSString *script_of(NSString *text) {
    NSCountedSet<NSString *> *seen = [NSCountedSet set];
    NSUInteger n = text.length;
    for (NSUInteger i = 0; i < n; i++) {
        uint32_t c = [text characterAtIndex:i];
        if ((c & 0xfc00) == 0xd800 && i + 1 < n) c = 0x10000 + ((c - 0xd800) << 10) + ([text characterAtIndex:++i] & 0x3ff);
        char code[5];
        if (bitten_script_code(c, code) && strcmp(code, "Zyyy") && strcmp(code, "Zinh") && strcmp(code, "Zzzz")) [seen addObject:@(code)];
    }
    if ([seen countForObject:@"Hira"] || [seen countForObject:@"Kana"]) return @"Jpan";
    NSString *best = nil;
    for (NSString *code in [seen.allObjects sortedArrayUsingSelector:@selector(compare:)])
        if (!best || [seen countForObject:code] > [seen countForObject:best]) best = code;
    if ([best isEqualToString:@"Hang"]) return @"Kore";
    if ([best isEqualToString:@"Hani"]) {
        NSString *simple = [text stringByApplyingTransform:@"Traditional-Simplified" reverse:NO];
        return simple && ![simple isEqualToString:text] ? @"Hant" : @"Hans";
    }
    return best ?: @"Zyyy";
}
static NSString *language_of(NSString *text, NSString *script) {
    NSString *found = (__bridge_transfer NSString *)CFStringTokenizerCopyBestStringLanguage((__bridge CFStringRef)text,
                                                                                            CFRangeMake(0, (CFIndex)text.length));
    if ([script isEqualToString:@"Hant"] && [found hasPrefix:@"zh"]) return @"zh-Hant";
    return found ?: @"und";
}
/* The script a language is written in, when nothing is known but its tag. */
static NSString *script_for_language(NSString *language) {
    for (NSString *part in [language componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-_"]])
        if (part.length == 4 && ![part isEqualToString:language]) return part.capitalizedString;
    static NSDictionary<NSString *, NSString *> *scripts;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        scripts = @{@"el" : @"Grek", @"ru" : @"Cyrl", @"uk" : @"Cyrl", @"bg" : @"Cyrl", @"sr" : @"Cyrl", @"mk" : @"Cyrl", @"be" : @"Cyrl",
                    @"kk" : @"Cyrl", @"hy" : @"Armn", @"he" : @"Hebr", @"yi" : @"Hebr", @"ar" : @"Arab", @"fa" : @"Arab", @"ur" : @"Arab",
                    @"hi" : @"Deva", @"mr" : @"Deva", @"ne" : @"Deva", @"bn" : @"Beng", @"pa" : @"Guru", @"gu" : @"Gujr", @"ta" : @"Taml",
                    @"te" : @"Telu", @"kn" : @"Knda", @"ml" : @"Mlym", @"si" : @"Sinh", @"th" : @"Thai", @"lo" : @"Laoo", @"my" : @"Mymr",
                    @"km" : @"Khmr", @"bo" : @"Tibt", @"ka" : @"Geor", @"am" : @"Ethi", @"ja" : @"Jpan", @"ko" : @"Kore", @"zh" : @"Hans"};
    });
    NSString *base = [language componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-_"]].firstObject.lowercaseString;
    if ([base isEqualToString:@"zh"] && ([language hasSuffix:@"TW"] || [language hasSuffix:@"HK"] || [language hasSuffix:@"MO"])) return @"Hant";
    return !base.length || [base isEqualToString:@"und"] ? @"Zyyy" : scripts[base] ?: @"Latn";
}

@implementation NSOrthography {
    NSString *_script;
    NSDictionary<NSString *, NSArray<NSString *> *> *_map;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithDominantScript:(NSString *)script languageMap:(NSDictionary<NSString *, NSArray<NSString *> *> *)map {
    if (!script || !map) [NSException raise:NSInvalidArgumentException format:@"-[NSOrthography %@]: nil argument", NSStringFromSelector(_cmd)];
    if ((self = [super init])) {
        _script = [script copy];
        _map = [[NSDictionary alloc] initWithDictionary:map copyItems:YES];
    }
    return self;
}
+ (instancetype)orthographyWithDominantScript:(NSString *)script languageMap:(NSDictionary<NSString *, NSArray<NSString *> *> *)map {
    return [[self alloc] initWithDominantScript:script languageMap:map];
}
+ (instancetype)defaultOrthographyForLanguage:(NSString *)language {
    NSString *script = script_for_language(language);
    return [self orthographyWithDominantScript:script languageMap:@{script : @[ language ]}];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.dominantScript forKey:@"NSDominantScript"];
    [coder encodeObject:self.languageMap forKey:@"NSLanguageMap"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSSet *classes = [NSSet setWithObjects:[NSDictionary class], [NSArray class], [NSString class], nil];
    NSString *script = [coder decodeObjectOfClass:[NSString class] forKey:@"NSDominantScript"];
    NSDictionary *map = [coder decodeObjectOfClasses:classes forKey:@"NSLanguageMap"];
    return script && [map isKindOfClass:[NSDictionary class]] ? [self initWithDominantScript:script languageMap:map] : nil;
}
- (NSString *)dominantScript { return _script; }
- (NSDictionary<NSString *, NSArray<NSString *> *> *)languageMap { return _map; }
- (NSArray<NSString *> *)languagesForScript:(NSString *)script { return self.languageMap[script]; }
- (NSString *)dominantLanguageForScript:(NSString *)script { return [self languagesForScript:script].firstObject; }
- (NSString *)dominantLanguage { return [self dominantLanguageForScript:self.dominantScript] ?: @"und"; }
- (NSArray<NSString *> *)allScripts {
    NSMutableArray *all = [[self.languageMap.allKeys sortedArrayUsingSelector:@selector(compare:)] mutableCopy];
    if ([all containsObject:self.dominantScript]) {
        [all removeObject:self.dominantScript];
        [all insertObject:self.dominantScript atIndex:0];
    }
    return all;
}
- (NSArray<NSString *> *)allLanguages {
    NSMutableOrderedSet *all = [NSMutableOrderedSet orderedSet];
    for (NSString *script in self.allScripts) [all addObjectsFromArray:self.languageMap[script]];
    return all.array;
}
- (NSUInteger)hash { return self.dominantScript.hash ^ self.languageMap.hash; }
- (BOOL)isEqual:(id)other {
    return [other isKindOfClass:[NSOrthography class]] && [self.dominantScript isEqual:[other dominantScript]] &&
           [self.languageMap isEqual:[other languageMap]];
}
- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p>{ %@ -> %@ }", [self class], (void *)self, self.dominantScript, self.languageMap];
}
@end

/* ---- the tagger -------------------------------------------------------------------- */

@interface _BNKnownOrthography : NSObject {
  @public
    NSOrthography *_orthography;
    NSRange _range;
}
@end
@implementation _BNKnownOrthography
@end

@implementation NSLinguisticTagger {
    NSArray<NSLinguisticTagScheme> *_schemes;
    NSString *_string;
    NSMutableArray<_BNKnownOrthography *> *_told; /* what the program said, the latest first */
    CFStringTokenizerRef _words, _sentences;
}
- (instancetype)init { return [self initWithTagSchemes:@[] options:0]; }
- (instancetype)initWithTagSchemes:(NSArray<NSLinguisticTagScheme> *)schemes options:(NSUInteger)options {
    if ((self = [super init])) {
        _schemes = [schemes copy];
        _told = [NSMutableArray array];
    }
    return self;
}
- (void)_bn_forget {
    if (_words) CFRelease(_words);
    if (_sentences) CFRelease(_sentences);
    _words = _sentences = NULL;
}
- (void)dealloc { [self _bn_forget]; }
- (NSArray<NSLinguisticTagScheme> *)tagSchemes { return _schemes; }
- (NSString *)string { return _string; }
- (void)setString:(NSString *)string {
    [self _bn_forget];
    [_told removeAllObjects];
    _string = string;
}
/* The string is the program's own and may have changed. */
- (void)stringEditedInRange:(NSRange)range changeInLength:(NSInteger)delta {
    [self _bn_forget];
    NSUInteger old_end = (NSUInteger)((NSInteger)NSMaxRange(range) - delta);
    for (_BNKnownOrthography *o in [_told copy]) {
        if (NSMaxRange(o->_range) <= range.location) continue;
        if (o->_range.location >= old_end) o->_range.location = (NSUInteger)((NSInteger)o->_range.location + delta);
        else if (o->_range.location <= range.location && NSMaxRange(o->_range) >= old_end)
            o->_range.length = (NSUInteger)((NSInteger)o->_range.length + delta);
        else [_told removeObjectIdenticalTo:o];
    }
}

+ (NSArray<NSLinguisticTagScheme> *)availableTagSchemesForUnit:(NSLinguisticTaggerUnit)unit language:(NSString *)language {
    return unit == NSLinguisticTaggerUnitWord ? @[ NSLinguisticTagSchemeTokenType, NSLinguisticTagSchemeLanguage, NSLinguisticTagSchemeScript ]
                                              : @[ NSLinguisticTagSchemeLanguage, NSLinguisticTagSchemeScript ];
}
+ (NSArray<NSLinguisticTagScheme> *)availableTagSchemesForLanguage:(NSString *)language {
    return [self availableTagSchemesForUnit:NSLinguisticTaggerUnitWord language:language];
}

- (NSString *)_bn_checked:(NSRange)range {
    NSUInteger length = _string.length;
    if (range.location > length || range.length > length - range.location)
        [NSException raise:NSRangeException format:@"-[NSLinguisticTagger]: range {%lu, %lu} out of bounds; string length %lu",
                                                   (unsigned long)range.location, (unsigned long)range.length, (unsigned long)length];
    return _string;
}
static NSRange token_at(CFStringTokenizerRef *kept, NSString *string, NSUInteger index, CFOptionFlags unit) {
    if (!*kept) *kept = CFStringTokenizerCreate(NULL, (__bridge CFStringRef)string, CFRangeMake(0, (CFIndex)string.length), unit, NULL);
    CFRange r = {kCFNotFound, 0};
    if (*kept && CFStringTokenizerGoToTokenAtIndex(*kept, (CFIndex)index)) r = CFStringTokenizerGetCurrentTokenRange(*kept);
    return r.location == kCFNotFound ? [string rangeOfComposedCharacterSequenceAtIndex:index]
                                     : NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length);
}
static BOOL is_space(NSString *s, NSUInteger i) {
    return [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:[s characterAtIndex:i]];
}
static BOOL ends_line(NSString *s, NSUInteger i) {
    return [[NSCharacterSet newlineCharacterSet] characterIsMember:[s characterAtIndex:i]];
}
- (NSRange)tokenRangeAtIndex:(NSUInteger)index unit:(NSLinguisticTaggerUnit)unit {
    NSString *s = [self _bn_checked:NSMakeRange(index, 0)];
    NSUInteger length = s.length;
    if (index >= length) return NSMakeRange(length, 0);
    switch (unit) {
    case NSLinguisticTaggerUnitDocument: return NSMakeRange(0, length);
    case NSLinguisticTaggerUnitParagraph: return [s paragraphRangeForRange:NSMakeRange(index, 0)];
    case NSLinguisticTaggerUnitSentence: return token_at(&_sentences, s, index, kCFStringTokenizerUnitSentence);
    default: break;
    }
    if (!is_space(s, index)) return token_at(&_words, s, index, kCFStringTokenizerUnitWordBoundary);
    /* Spaces that follow each other are one token, line ends another. */
    BOOL line = ends_line(s, index);
    NSUInteger start = index, end = index + 1;
    while (start > 0 && is_space(s, start - 1) && ends_line(s, start - 1) == line) start--;
    while (end < length && is_space(s, end) && ends_line(s, end) == line) end++;
    return NSMakeRange(start, end - start);
}
- (NSRange)sentenceRangeForRange:(NSRange)range { return [self tokenRangeAtIndex:range.location unit:NSLinguisticTaggerUnitSentence]; }

/* ---- what a piece is ---- */

- (void)setOrthography:(NSOrthography *)orthography range:(NSRange)range {
    [self _bn_checked:range];
    if (!orthography) {
        for (_BNKnownOrthography *o in [_told copy]) if (NSIntersectionRange(o->_range, range).length) [_told removeObjectIdenticalTo:o];
        return;
    }
    _BNKnownOrthography *o = [_BNKnownOrthography new];
    o->_orthography = orthography;
    o->_range = range;
    [_told insertObject:o atIndex:0];
}
- (NSOrthography *)orthographyAtIndex:(NSUInteger)index effectiveRange:(NSRangePointer)effective {
    NSString *s = [self _bn_checked:NSMakeRange(index, 0)];
    if (effective) *effective = NSMakeRange(index, 0);
    if (index >= s.length) return nil;
    for (_BNKnownOrthography *o in _told) {
        if (!NSLocationInRange(index, o->_range)) continue;
        if (effective) *effective = o->_range;
        return o->_orthography;
    }
    NSRange range = [self tokenRangeAtIndex:index unit:NSLinguisticTaggerUnitSentence];
    NSString *text = [s substringWithRange:range], *script = script_of(text), *language = language_of(text, script);
    if ([language isEqualToString:@"und"]) language = self.dominantLanguage; /* too short to tell by itself */
    if (![script_for_language(language) isEqualToString:script]) language = language_of(text, script);
    if (effective) *effective = range;
    return [NSOrthography orthographyWithDominantScript:script languageMap:@{script : @[ language ]}];
}
- (NSString *)dominantLanguage {
    if (!_string) return nil;
    for (_BNKnownOrthography *o in _told)
        if (o->_range.length == _string.length) return o->_orthography.dominantLanguage;
    return language_of(_string, script_of(_string));
}
+ (NSString *)dominantLanguageForString:(NSString *)string {
    NSLinguisticTagger *tagger = [[self alloc] initWithTagSchemes:@[ NSLinguisticTagSchemeLanguage ] options:0];
    tagger.string = string;
    return tagger.dominantLanguage;
}

static NSLinguisticTag type_of(NSString *s, NSRange r) {
    if (is_space(s, r.location)) return NSLinguisticTagWhitespace;
    NSRange found = [s rangeOfCharacterFromSet:[NSCharacterSet alphanumericCharacterSet] options:0 range:r];
    if (found.length) return NSLinguisticTagWord;
    found = [s rangeOfCharacterFromSet:[NSCharacterSet punctuationCharacterSet] options:0 range:r];
    return found.length ? NSLinguisticTagPunctuation : NSLinguisticTagOther;
}
static NSLinguisticTag class_of(NSString *s, NSRange r, NSLinguisticTag type) {
    unichar c = [s characterAtIndex:r.location];
    if (type == NSLinguisticTagWhitespace) return ends_line(s, r.location) ? NSLinguisticTagParagraphBreak : NSLinguisticTagOtherWhitespace;
    if (type == NSLinguisticTagWord) {
        static NSCharacterSet *not_number;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSMutableCharacterSet *number = [NSMutableCharacterSet decimalDigitCharacterSet];
            [number addCharactersInString:@".,"];
            not_number = number.invertedSet;
        });
        return [s rangeOfCharacterFromSet:not_number options:0 range:r].length ? NSLinguisticTagOtherWord : NSLinguisticTagNumber;
    }
    if (type != NSLinguisticTagPunctuation) return NSLinguisticTagOther;
    if (c < 0x80 ? c == '.' || c == '!' || c == '?' : c == 0x2026 || c == 0x3002 || c == 0xff01 || c == 0xff1f || c == 0x0964)
        return NSLinguisticTagSentenceTerminator;
    if (c == '"' || c == '\'') {
        BOOL opens = r.location == 0 || is_space(s, r.location - 1) || [s characterAtIndex:r.location - 1] == '(';
        return opens ? NSLinguisticTagOpenQuote : NSLinguisticTagCloseQuote;
    }
    if (c == 0x201c || c == 0x2018 || c == 0xab || c == 0x201e || c == 0x201a || c == 0x300c || c == 0x300e) return NSLinguisticTagOpenQuote;
    if (c == 0x201d || c == 0x2019 || c == 0xbb || c == 0x300d || c == 0x300f) return NSLinguisticTagCloseQuote;
    if (c == '(' || c == '[' || c == '{' || c == 0xff08 || c == 0x3010) return NSLinguisticTagOpenParenthesis;
    if (c == ')' || c == ']' || c == '}' || c == 0xff09 || c == 0x3011) return NSLinguisticTagCloseParenthesis;
    if (c == '-' || c == 0x2010 || c == 0x2011) {
        BOOL joins = r.location > 0 && NSMaxRange(r) < s.length && !is_space(s, r.location - 1) && !is_space(s, NSMaxRange(r));
        return joins ? NSLinguisticTagWordJoiner : NSLinguisticTagDash;
    }
    return c >= 0x2012 && c <= 0x2015 ? NSLinguisticTagDash : NSLinguisticTagOtherPunctuation;
}
- (NSLinguisticTag)_bn_tagOf:(NSRange)range unit:(NSLinguisticTaggerUnit)unit scheme:(NSLinguisticTagScheme)scheme {
    if (![_schemes containsObject:scheme] || !range.length) return nil;
    if ([scheme isEqualToString:NSLinguisticTagSchemeScript]) {
        NSString *own = script_of([_string substringWithRange:range]);
        return [own isEqualToString:@"Zyyy"] ? [self orthographyAtIndex:range.location effectiveRange:NULL].dominantScript : own;
    }
    if ([scheme isEqualToString:NSLinguisticTagSchemeLanguage]) {
        if (unit == NSLinguisticTaggerUnitDocument) return self.dominantLanguage;
        if (unit != NSLinguisticTaggerUnitParagraph) return [self orthographyAtIndex:range.location effectiveRange:NULL].dominantLanguage;
        NSString *text = [_string substringWithRange:range], *language = language_of(text, script_of(text));
        return [language isEqualToString:@"und"] ? [self orthographyAtIndex:range.location effectiveRange:NULL].dominantLanguage : language;
    }
    if (unit != NSLinguisticTaggerUnitWord) return nil;
    NSLinguisticTag type = type_of(_string, range);
    if ([scheme isEqualToString:NSLinguisticTagSchemeTokenType]) return type;
    if ([scheme isEqualToString:NSLinguisticTagSchemeLexicalClass] || [scheme isEqualToString:NSLinguisticTagSchemeNameTypeOrLexicalClass])
        return class_of(_string, range, type);
    if ([scheme isEqualToString:NSLinguisticTagSchemeNameType]) return type == NSLinguisticTagWord ? NSLinguisticTagOtherWord : type;
    return nil;
}

/* ---- asking ---- */

- (void)enumerateTagsInRange:(NSRange)range unit:(NSLinguisticTaggerUnit)unit scheme:(NSLinguisticTagScheme)scheme
                     options:(NSLinguisticTaggerOptions)options usingBlock:(void (^)(NSLinguisticTag, NSRange, BOOL *))block {
    NSString *s = [self _bn_checked:range];
    BOOL stop = NO;
    for (NSUInteger at = range.location; at < NSMaxRange(range) && !stop;) {
        NSRange token = [self tokenRangeAtIndex:at unit:unit];
        at = NSMaxRange(token) > at ? NSMaxRange(token) : at + 1;
        if (unit == NSLinguisticTaggerUnitWord && (options & 15)) {
            NSLinguisticTag type = type_of(s, token);
            NSUInteger omitted = type == NSLinguisticTagWord          ? NSLinguisticTaggerOmitWords
                                 : type == NSLinguisticTagPunctuation ? NSLinguisticTaggerOmitPunctuation
                                 : type == NSLinguisticTagWhitespace  ? NSLinguisticTaggerOmitWhitespace
                                                                      : NSLinguisticTaggerOmitOther;
            if (options & omitted) continue;
        }
        block([self _bn_tagOf:token unit:unit scheme:scheme], token, &stop);
    }
}
- (NSLinguisticTag)tagAtIndex:(NSUInteger)index unit:(NSLinguisticTaggerUnit)unit scheme:(NSLinguisticTagScheme)scheme
                   tokenRange:(NSRangePointer)tokenRange {
    NSRange token = [self tokenRangeAtIndex:index unit:unit];
    if (tokenRange) *tokenRange = token;
    return [self _bn_tagOf:token unit:unit scheme:scheme];
}
- (NSArray<NSLinguisticTag> *)tagsInRange:(NSRange)range unit:(NSLinguisticTaggerUnit)unit scheme:(NSLinguisticTagScheme)scheme
                                  options:(NSLinguisticTaggerOptions)options tokenRanges:(NSArray<NSValue *> **)tokenRanges {
    NSMutableArray *tags = [NSMutableArray array], *ranges = [NSMutableArray array];
    [self enumerateTagsInRange:range unit:unit scheme:scheme options:options usingBlock:^(NSLinguisticTag tag, NSRange token, BOOL *stop) {
        [tags addObject:tag ?: @""];
        [ranges addObject:[NSValue valueWithRange:token]];
    }];
    if (tokenRanges) *tokenRanges = ranges;
    return tags;
}
- (void)enumerateTagsInRange:(NSRange)range scheme:(NSLinguisticTagScheme)scheme options:(NSLinguisticTaggerOptions)options
                  usingBlock:(void (^)(NSLinguisticTag, NSRange, NSRange, BOOL *))block {
    [self enumerateTagsInRange:range unit:NSLinguisticTaggerUnitWord scheme:scheme options:options
                    usingBlock:^(NSLinguisticTag tag, NSRange token, BOOL *stop) { block(tag, token, [self sentenceRangeForRange:token], stop); }];
}
- (NSLinguisticTag)tagAtIndex:(NSUInteger)index scheme:(NSLinguisticTagScheme)scheme tokenRange:(NSRangePointer)tokenRange
                sentenceRange:(NSRangePointer)sentenceRange {
    if (sentenceRange) *sentenceRange = [self tokenRangeAtIndex:index unit:NSLinguisticTaggerUnitSentence];
    return [self tagAtIndex:index unit:NSLinguisticTaggerUnitWord scheme:scheme tokenRange:tokenRange];
}
- (NSArray<NSString *> *)tagsInRange:(NSRange)range scheme:(NSString *)scheme options:(NSLinguisticTaggerOptions)options
                         tokenRanges:(NSArray<NSValue *> **)tokenRanges {
    return [self tagsInRange:range unit:NSLinguisticTaggerUnitWord scheme:scheme options:options tokenRanges:tokenRanges];
}
- (NSArray<NSString *> *)possibleTagsAtIndex:(NSUInteger)index scheme:(NSString *)scheme tokenRange:(NSRangePointer)tokenRange
                               sentenceRange:(NSRangePointer)sentenceRange scores:(NSArray<NSValue *> **)scores {
    NSLinguisticTag tag = [self tagAtIndex:index scheme:scheme tokenRange:tokenRange sentenceRange:sentenceRange];
    if (scores) *scores = tag ? @[ @1.0 ] : nil;
    return tag ? @[ tag ] : nil;
}

/* ---- without a tagger of one's own ---- */

static NSLinguisticTagger *tagger_for(NSString *string, NSLinguisticTagScheme scheme, NSOrthography *orthography) {
    NSLinguisticTagger *tagger = [[NSLinguisticTagger alloc] initWithTagSchemes:scheme ? @[ scheme ] : @[] options:0];
    tagger.string = string;
    if (orthography) [tagger setOrthography:orthography range:NSMakeRange(0, string.length)];
    return tagger;
}
+ (NSLinguisticTag)tagForString:(NSString *)string atIndex:(NSUInteger)index unit:(NSLinguisticTaggerUnit)unit
                         scheme:(NSLinguisticTagScheme)scheme orthography:(NSOrthography *)orthography tokenRange:(NSRangePointer)tokenRange {
    return [tagger_for(string, scheme, orthography) tagAtIndex:index unit:unit scheme:scheme tokenRange:tokenRange];
}
+ (NSArray<NSLinguisticTag> *)tagsForString:(NSString *)string range:(NSRange)range unit:(NSLinguisticTaggerUnit)unit
                                     scheme:(NSLinguisticTagScheme)scheme options:(NSLinguisticTaggerOptions)options
                                orthography:(NSOrthography *)orthography tokenRanges:(NSArray<NSValue *> **)tokenRanges {
    return [tagger_for(string, scheme, orthography) tagsInRange:range unit:unit scheme:scheme options:options tokenRanges:tokenRanges];
}
+ (void)enumerateTagsForString:(NSString *)string range:(NSRange)range unit:(NSLinguisticTaggerUnit)unit scheme:(NSLinguisticTagScheme)scheme
                       options:(NSLinguisticTaggerOptions)options orthography:(NSOrthography *)orthography
                    usingBlock:(void (^)(NSLinguisticTag, NSRange, BOOL *))block {
    [tagger_for(string, scheme, orthography) enumerateTagsInRange:range unit:unit scheme:scheme options:options usingBlock:block];
}
@end

@implementation NSString (NSLinguisticAnalysis)
- (NSArray<NSLinguisticTag> *)linguisticTagsInRange:(NSRange)range scheme:(NSLinguisticTagScheme)scheme
                                            options:(NSLinguisticTaggerOptions)options orthography:(NSOrthography *)orthography
                                        tokenRanges:(NSArray<NSValue *> **)tokenRanges {
    return [tagger_for(self, scheme, orthography) tagsInRange:range scheme:scheme options:options tokenRanges:tokenRanges];
}
- (void)enumerateLinguisticTagsInRange:(NSRange)range scheme:(NSLinguisticTagScheme)scheme options:(NSLinguisticTaggerOptions)options
                           orthography:(NSOrthography *)orthography
                            usingBlock:(void (^)(NSLinguisticTag, NSRange, NSRange, BOOL *))block {
    [tagger_for(self, scheme, orthography) enumerateTagsInRange:range scheme:scheme options:options usingBlock:block];
}
@end
