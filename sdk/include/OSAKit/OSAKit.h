/* OSAKit: scripts in the languages the system has components for. */
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

@class OSALanguageInstance;
typedef NS_OPTIONS(NSUInteger, OSAStorageOptions) { OSANull = 0, OSAPreventGetSource = 1, OSACompileIntoContext = 2, OSAStayOpenApplet = 0x10000 };

extern NSString *const OSAScriptErrorMessageKey, *const OSAScriptErrorBriefMessageKey, *const OSAScriptErrorNumberKey, *const OSAScriptErrorRangeKey,
    *const OSAScriptErrorAppNameKey, *const OSAScriptErrorPartialResultKey, *const OSAScriptErrorOffendingObjectKey, *const OSAScriptErrorExpectedTypeKey,
    *const OSAScriptErrorAppAddressKey;
extern NSString *const OSAScriptErrorMessage, *const OSAScriptErrorNumber, *const OSAScriptErrorAppName, *const OSAScriptErrorBriefMessage,
    *const OSAScriptErrorRange;
extern NSString *const OSAStorageScriptType, *const OSAStorageScriptBundleType, *const OSAStorageApplicationType, *const OSAStorageApplicationBundleType,
    *const OSAStorageTextType;

@interface OSALanguage : NSObject
+ (NSArray<OSALanguage *> *)availableLanguages;
+ (nullable OSALanguage *)languageForName:(NSString *)name;
+ (nullable OSALanguage *)languageForScriptDataDescriptor:(NSAppleEventDescriptor *)descriptor;
+ (nullable OSALanguage *)defaultLanguage;
+ (void)setDefaultLanguage:(nullable OSALanguage *)language;
@property (nullable, readonly) NSString *name, *info, *version;
@property (readonly) OSType type, subType, manufacturer;
@property (readonly) NSUInteger features;
@property (readonly, getter=isThreadSafe) BOOL threadSafe;
- (OSALanguageInstance *)sharedLanguageInstance;
@end

@interface OSALanguageInstance : NSObject
+ (instancetype)languageInstanceWithLanguage:(nullable OSALanguage *)language;
- (instancetype)initWithLanguage:(nullable OSALanguage *)language;
@property (nullable, readonly) OSALanguage *language;
@property (nullable, retain) NSAppleEventDescriptor *defaultTarget;
- (nullable NSAttributedString *)richTextFromDescriptor:(NSAppleEventDescriptor *)descriptor;
@end

@interface OSAScript : NSObject <NSCopying>
+ (nullable NSAppleEventDescriptor *)scriptDataDescriptorWithContentsOfURL:(NSURL *)url;
- (instancetype)initWithSource:(NSString *)source;
- (instancetype)initWithSource:(NSString *)source language:(nullable OSALanguage *)language;
- (instancetype)initWithSource:(NSString *)source fromURL:(nullable NSURL *)url languageInstance:(nullable OSALanguageInstance *)instance
           usingStorageOptions:(OSAStorageOptions)storageOptions;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url language:(nullable OSALanguage *)language
                                         error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url languageInstance:(nullable OSALanguageInstance *)instance
                           usingStorageOptions:(OSAStorageOptions)storageOptions error:(NSError **)error;
- (nullable instancetype)initWithCompiledData:(NSData *)data error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
@property (readonly, copy) NSString *source;
@property (nullable, readonly) NSURL *url;
@property (nullable, retain) OSALanguage *language;
@property (nullable, retain) OSALanguageInstance *languageInstance;
@property (readonly, getter=isCompiled) BOOL compiled;
@property (nullable, readonly) NSAttributedString *richTextSource;
- (nullable NSAttributedString *)richTextFromDescriptor:(NSAppleEventDescriptor *)descriptor;
- (BOOL)compileAndReturnError:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable NSAppleEventDescriptor *)executeAndReturnError:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable NSAppleEventDescriptor *)executeAndReturnDisplayValue:(NSAttributedString *_Nullable *_Nonnull)displayValue
                                                            error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable NSAppleEventDescriptor *)executeAppleEvent:(NSAppleEventDescriptor *)event error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable NSAppleEventDescriptor *)executeHandlerWithName:(NSString *)name arguments:(NSArray *)arguments
                                                      error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (BOOL)writeToURL:(NSURL *)url ofType:(NSString *)type error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (BOOL)writeToURL:(NSURL *)url ofType:(NSString *)type usingStorageOptions:(OSAStorageOptions)storageOptions
             error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable NSData *)compiledDataForType:(NSString *)type usingStorageOptions:(OSAStorageOptions)storageOptions
                                   error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
@end

#pragma clang assume_nonnull end
