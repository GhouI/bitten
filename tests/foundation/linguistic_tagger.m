// Cutting text into words, sentences and paragraphs, and what can be told
// about them without a model: their type, script and language.
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)

static NSString *joined(NSString *s, NSLinguisticTagScheme scheme, NSLinguisticTaggerUnit unit, NSLinguisticTaggerOptions options) {
    NSArray<NSValue *> *ranges = nil;
    NSArray *tags = [NSLinguisticTagger tagsForString:s range:NSMakeRange(0, s.length) unit:unit scheme:scheme options:options
                                          orthography:nil tokenRanges:&ranges];
    NSMutableArray *out = [NSMutableArray array];
    for (NSUInteger i = 0; i < tags.count; i++)
        [out addObject:[NSString stringWithFormat:@"%@=%@", [s substringWithRange:ranges[i].rangeValue], tags[i]]];
    return [out componentsJoinedByString:@"|"];
}

int main(void) {
    @autoreleasepool {
        NSString *s = @"Hi there,  you.";
        SAME(joined(s, NSLinguisticTagSchemeTokenType, NSLinguisticTaggerUnitWord, 0),
             @"Hi=Word| =Whitespace|there=Word|,=Punctuation|  =Whitespace|you=Word|.=Punctuation");
        SAME(joined(s, NSLinguisticTagSchemeTokenType, NSLinguisticTaggerUnitWord,
                    NSLinguisticTaggerOmitWhitespace | NSLinguisticTaggerOmitPunctuation), @"Hi=Word|there=Word|you=Word");
        SAME(joined(s, NSLinguisticTagSchemeTokenType, NSLinguisticTaggerUnitWord, NSLinguisticTaggerOmitWords | NSLinguisticTaggerOmitWhitespace),
             @",=Punctuation|.=Punctuation");
        // no model: a word is some word, the rest has its class
        SAME(joined(@"(\"well-made\" 42!)\n", NSLinguisticTagSchemeLexicalClass, NSLinguisticTaggerUnitWord, 0),
             @"(=OpenParenthesis|\"=OpenQuote|well=OtherWord|-=WordJoiner|made=OtherWord|\"=CloseQuote| =OtherWhitespace|42=Number|"
             @"!=SentenceTerminator|)=CloseParenthesis|\n=ParagraphBreak");
        SAME(joined(@"One.  Two!\nThree?", NSLinguisticTagSchemeScript, NSLinguisticTaggerUnitSentence, 0), @"One.  =Latn|Two!\n=Latn|Three?=Latn");
        SAME(joined(@"One. Two!\nThree?", NSLinguisticTagSchemeScript, NSLinguisticTaggerUnitParagraph, 0), @"One. Two!\n=Latn|Three?=Latn");

        NSArray *schemes = [NSLinguisticTagger availableTagSchemesForLanguage:@"en"];
        CHECK([schemes containsObject:NSLinguisticTagSchemeTokenType] && [schemes containsObject:NSLinguisticTagSchemeLanguage]);
        CHECK(![schemes containsObject:NSLinguisticTagSchemeLexicalClass] && ![schemes containsObject:NSLinguisticTagSchemeLemma]);
        CHECK(![[NSLinguisticTagger availableTagSchemesForUnit:NSLinguisticTaggerUnitSentence language:@"en"]
            containsObject:NSLinguisticTagSchemeTokenType]);

        NSString *german = @"Das ist nicht der Hund und die Katze ist mit ihr.";
        SAME([NSLinguisticTagger dominantLanguageForString:german], @"de");
        SAME([NSLinguisticTagger dominantLanguageForString:@"This is the house that was built for you."], @"en");
        SAME([NSLinguisticTagger dominantLanguageForString:@"12"], @"und");
        SAME([NSLinguisticTagger dominantLanguageForString:@"\u3053\u308c\u306f\u672c\u3067\u3059"], @"ja");
        SAME([NSLinguisticTagger tagForString:@"\u041f\u0440\u0438\u0432\u0435\u0442" atIndex:2 unit:NSLinguisticTaggerUnitWord
                                       scheme:NSLinguisticTagSchemeScript orthography:nil tokenRange:NULL], @"Cyrl");
        SAME([NSLinguisticTagger tagForString:@"\u3053\u308c" atIndex:0 unit:NSLinguisticTaggerUnitDocument
                                       scheme:NSLinguisticTagSchemeScript orthography:nil tokenRange:NULL], @"Jpan");

        NSLinguisticTagger *tagger = [[NSLinguisticTagger alloc] initWithTagSchemes:@[ NSLinguisticTagSchemeLanguage ] options:0];
        SAME(tagger.dominantLanguage, nil);
        NSMutableString *text = [NSMutableString stringWithString:@"This is the cat. And that was the dog."];
        tagger.string = text;
        NSRange token, sentence;
        SAME([tagger tagAtIndex:12 scheme:NSLinguisticTagSchemeLanguage tokenRange:&token sentenceRange:&sentence], @"en");
        CHECK(NSEqualRanges(token, NSMakeRange(12, 3)) && NSEqualRanges(sentence, NSMakeRange(0, 17)));
        SAME([tagger tagAtIndex:12 unit:NSLinguisticTaggerUnitWord scheme:NSLinguisticTagSchemeTokenType tokenRange:NULL], nil); // not asked for
        CHECK(NSEqualRanges([tagger sentenceRangeForRange:NSMakeRange(20, 2)], NSMakeRange(17, 21)));
        [text insertString:@"big " atIndex:12];
        [tagger stringEditedInRange:NSMakeRange(12, 4) changeInLength:4];
        CHECK(NSEqualRanges([tagger tokenRangeAtIndex:17 unit:NSLinguisticTaggerUnitWord], NSMakeRange(16, 3)));
        [tagger setOrthography:[NSOrthography defaultOrthographyForLanguage:@"nl"] range:NSMakeRange(0, text.length)];
        SAME(tagger.dominantLanguage, @"nl");
        SAME([tagger orthographyAtIndex:3 effectiveRange:&token].dominantLanguage, @"nl");
        CHECK(NSEqualRanges(token, NSMakeRange(0, text.length)));
        RAISES(NSRangeException, [tagger tokenRangeAtIndex:500 unit:NSLinguisticTaggerUnitWord]);

        __block int words = 0;
        [@"a b c d" enumerateLinguisticTagsInRange:NSMakeRange(0, 7) scheme:NSLinguisticTagSchemeTokenType options:NSLinguisticTaggerOmitWhitespace
                                       orthography:nil usingBlock:^(NSLinguisticTag tag, NSRange r, NSRange in, BOOL *stop) {
                                           if (++words == 2) *stop = YES;
                                       }];
        CHECK(words == 2);

        NSOrthography *hindi = [NSOrthography defaultOrthographyForLanguage:@"hi"];
        SAME(hindi.languageMap, @{@"Deva" : @[ @"hi" ]});
        SAME([NSOrthography defaultOrthographyForLanguage:@"zh-Hant"].dominantScript, @"Hant");
        NSOrthography *two = [NSOrthography orthographyWithDominantScript:@"Latn" languageMap:@{@"Cyrl" : @[ @"ru" ], @"Latn" : @[ @"en", @"fr" ]}];
        SAME(two.dominantLanguage, @"en");
        SAME(two.allScripts, @[ @"Latn", @"Cyrl" ]);
        SAME(two.allLanguages, @[ @"en", @"fr", @"ru" ]);
        SAME([two dominantLanguageForScript:@"Grek"], nil);
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:two requiringSecureCoding:YES error:NULL];
        SAME([NSKeyedUnarchiver unarchivedObjectOfClass:[NSOrthography class] fromData:data error:NULL], two);
        if (!failures) printf("linguistic_tagger ok\n");
    }
    return failures != 0;
}
