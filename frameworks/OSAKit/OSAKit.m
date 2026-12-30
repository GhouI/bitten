/* OSAKit without a scripting component: no language is available, a script
 * keeps its source, and compiling or running it fails as when the component
 * cannot be opened. NSAppleScript (Foundation) answers alike. */
#import <OSAKit/OSAKit.h>
#include <string.h>

#define NAMED(name) NSString *const name = @#name;
NAMED(OSAScriptErrorMessage) NAMED(OSAScriptErrorNumber) NAMED(OSAScriptErrorAppName) NAMED(OSAScriptErrorBriefMessage) NAMED(OSAScriptErrorRange)
NSString *const OSAScriptErrorMessageKey = @"OSAScriptErrorMessage";
NSString *const OSAScriptErrorNumberKey = @"OSAScriptErrorNumber";
NSString *const OSAScriptErrorAppNameKey = @"OSAScriptErrorAppName";
NSString *const OSAScriptErrorBriefMessageKey = @"OSAScriptErrorBriefMessage";
NSString *const OSAScriptErrorRangeKey = @"OSAScriptErrorRange";
NSString *const OSAScriptErrorPartialResultKey = @"OSAScriptErrorPartialResult";
NSString *const OSAScriptErrorOffendingObjectKey = @"OSAScriptErrorOffendingObject";
NSString *const OSAScriptErrorExpectedTypeKey = @"OSAScriptErrorExpectedType";
NSString *const OSAScriptErrorAppAddressKey = @"OSAScriptErrorAppAddress";
NSString *const OSAStorageScriptType = @"scpt", *const OSAStorageScriptBundleType = @"scptd", *const OSAStorageApplicationType = @"applet",
    *const OSAStorageApplicationBundleType = @"app", *const OSAStorageTextType = @"applescript";

enum { errOSACantOpenComponent = -1762, fnfErr = -43, ioErr = -36 };

static void fail(NSDictionary **error, NSInteger number, NSString *message) {
    if (error) *error = @{OSAScriptErrorNumberKey : @(number), OSAScriptErrorMessageKey : message, OSAScriptErrorBriefMessageKey : message};
}
static void no_component(NSDictionary **error) { fail(error, errOSACantOpenComponent, @"The scripting component is not available."); }

@implementation OSALanguage
+ (NSArray<OSALanguage *> *)availableLanguages { return @[]; }
+ (OSALanguage *)languageForName:(NSString *)name { return nil; }
+ (OSALanguage *)languageForScriptDataDescriptor:(NSAppleEventDescriptor *)descriptor { return nil; }
+ (OSALanguage *)defaultLanguage { return nil; }
+ (void)setDefaultLanguage:(OSALanguage *)language {}
/* What one would say of itself; there is never one. */
- (NSString *)name { return nil; }
- (NSString *)info { return nil; }
- (NSString *)version { return nil; }
- (OSType)type { return 'osa '; }
- (OSType)subType { return 0; }
- (OSType)manufacturer { return 0; }
- (NSUInteger)features { return 0; }
- (BOOL)isThreadSafe { return NO; }
- (OSALanguageInstance *)sharedLanguageInstance { return [OSALanguageInstance languageInstanceWithLanguage:self]; }
@end

@implementation OSALanguageInstance
+ (instancetype)languageInstanceWithLanguage:(OSALanguage *)language { return [[self alloc] initWithLanguage:language]; }
- (instancetype)initWithLanguage:(OSALanguage *)language {
    if ((self = [super init])) _language = language;
    return self;
}
- (NSAttributedString *)richTextFromDescriptor:(NSAppleEventDescriptor *)descriptor { return nil; }
@end

@implementation OSAScript
+ (NSAppleEventDescriptor *)scriptDataDescriptorWithContentsOfURL:(NSURL *)url {
    NSData *data = [NSData dataWithContentsOfURL:url];
    return data ? [NSAppleEventDescriptor descriptorWithDescriptorType:'scpt' data:data] : nil;
}
- (instancetype)init { return [self initWithSource:@""]; }
- (instancetype)initWithSource:(NSString *)source { return [self initWithSource:source language:nil]; }
- (instancetype)initWithSource:(NSString *)source language:(OSALanguage *)language {
    return [self initWithSource:source fromURL:nil languageInstance:language.sharedLanguageInstance usingStorageOptions:OSANull];
}
- (instancetype)initWithSource:(NSString *)source fromURL:(NSURL *)url languageInstance:(OSALanguageInstance *)instance
           usingStorageOptions:(OSAStorageOptions)storageOptions {
    if ((self = [super init])) {
        _source = [source copy];
        _url = url;
        _languageInstance = instance;
        _language = instance.language;
    }
    return self;
}
- (instancetype)initWithContentsOfURL:(NSURL *)url error:(NSDictionary **)errorInfo {
    return [self initWithContentsOfURL:url language:nil error:errorInfo];
}
/* Only the component can read a compiled script. */
- (instancetype)initWithContentsOfURL:(NSURL *)url language:(OSALanguage *)language error:(NSDictionary **)errorInfo {
    NSError *error = nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:&error];
    if (!data) {
        fail(errorInfo, fnfErr, error.localizedDescription ?: @"The script could not be read.");
        return nil;
    }
    NSString *source = data.length >= 4 && !memcmp(data.bytes, "Fasd", 4) ? nil : [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!source) {
        no_component(errorInfo);
        return nil;
    }
    return [self initWithSource:source fromURL:url languageInstance:language.sharedLanguageInstance usingStorageOptions:OSANull];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url languageInstance:(OSALanguageInstance *)instance usingStorageOptions:(OSAStorageOptions)storageOptions
                                error:(NSError **)error {
    NSDictionary *info = nil;
    self = [self initWithContentsOfURL:url language:instance.language error:&info];
    if (!self && error)
        *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:[info[OSAScriptErrorNumberKey] integerValue]
                                 userInfo:@{NSLocalizedDescriptionKey : info[OSAScriptErrorMessageKey]}];
    return self;
}
- (instancetype)initWithCompiledData:(NSData *)data error:(NSDictionary **)errorInfo {
    no_component(errorInfo);
    return nil;
}
- (id)copyWithZone:(NSZone *)zone {
    OSAScript *copy = [[[self class] allocWithZone:zone] initWithSource:_source fromURL:_url languageInstance:_languageInstance usingStorageOptions:OSANull];
    copy.language = _language;
    return copy;
}
- (BOOL)isCompiled { return NO; }
- (NSAttributedString *)richTextSource { return nil; /* coloured by compiling */ }
- (NSAttributedString *)richTextFromDescriptor:(NSAppleEventDescriptor *)descriptor { return nil; }
- (BOOL)compileAndReturnError:(NSDictionary **)errorInfo {
    no_component(errorInfo);
    return NO;
}
- (NSAppleEventDescriptor *)executeAndReturnError:(NSDictionary **)errorInfo {
    no_component(errorInfo);
    return nil;
}
- (NSAppleEventDescriptor *)executeAndReturnDisplayValue:(NSAttributedString **)displayValue error:(NSDictionary **)errorInfo {
    if (displayValue) *displayValue = nil;
    return [self executeAndReturnError:errorInfo];
}
- (NSAppleEventDescriptor *)executeAppleEvent:(NSAppleEventDescriptor *)event error:(NSDictionary **)errorInfo { return [self executeAndReturnError:errorInfo]; }
- (NSAppleEventDescriptor *)executeHandlerWithName:(NSString *)name arguments:(NSArray *)arguments error:(NSDictionary **)errorInfo {
    return [self executeAndReturnError:errorInfo];
}
- (BOOL)writeToURL:(NSURL *)url ofType:(NSString *)type error:(NSDictionary **)errorInfo {
    return [self writeToURL:url ofType:type usingStorageOptions:OSANull error:errorInfo];
}
/* Text is the one kind that needs no compiling. */
- (BOOL)writeToURL:(NSURL *)url ofType:(NSString *)type usingStorageOptions:(OSAStorageOptions)storageOptions error:(NSDictionary **)errorInfo {
    NSData *data = [self compiledDataForType:type usingStorageOptions:storageOptions error:errorInfo];
    NSError *error = nil;
    if (!data) return NO;
    if ([data writeToURL:url options:NSDataWritingAtomic error:&error]) return YES;
    fail(errorInfo, ioErr, error.localizedDescription ?: @"The script could not be written.");
    return NO;
}
- (NSData *)compiledDataForType:(NSString *)type usingStorageOptions:(OSAStorageOptions)storageOptions error:(NSDictionary **)errorInfo {
    if ([type isEqualToString:OSAStorageTextType]) return [_source dataUsingEncoding:NSUTF8StringEncoding];
    no_component(errorInfo);
    return nil;
}
@end
