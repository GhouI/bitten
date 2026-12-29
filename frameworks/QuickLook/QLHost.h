/* What makes a thumbnail or a preview, for QuickLookThumbnailing and
 * QuickLookUI too. QLThumbnailRequestRef and QLPreviewRequestRef are these. */
#import <AppKit/AppKit.h>
#import <QuickLook/QuickLook.h>

@interface BNQLRequest : NSObject
- (instancetype)initForPreview:(BOOL)preview ofURL:(NSURL *)url size:(CGSize)size scale:(CGFloat)scale icon:(BOOL)icon;
@property (readonly) BOOL preview;
@property (readonly) NSURL *url;
@property (readonly) NSString *type;
@property (readonly) NSDictionary *options;
@property (readonly) CGSize size; /* in points; a preview's is unbounded */
@property (readonly) CGFloat scale;
@property (readonly) NSBundle *generatorBundle;
@property (readonly) BOOL cancelled;
/* Has the generator that claims the file's type nearest answer, or, for the
 * types QuickLook knows itself, the file as it is. NO when neither did. */
- (BOOL)run;
- (void)cancel;

/* The answer: a picture, or a document of a type. */
@property CGImageRef image;
@property NSData *data;
@property NSString *dataType;
@property NSDictionary *properties;
- (void)answerData:(NSData *)data type:(NSString *)type properties:(NSDictionary *)properties;
- (void)answerImage:(CGImageRef)image properties:(NSDictionary *)properties;
@property (readonly) NSString *text; /* nil when the document is not plain text */
/* The answer as a picture that fits the size asked for, never enlarged. */
- (CGImageRef)copyPicture CF_RETURNS_RETAINED;

/* A context the generator draws in, and its document while it works. */
- (CGContextRef)createContext:(CGSize)size bitmap:(BOOL)bitmap properties:(NSDictionary *)properties CF_RETURNS_RETAINED;
- (CGContextRef)createPDFContext:(const CGRect *)box info:(CFDictionaryRef)info properties:(NSDictionary *)properties CF_RETURNS_RETAINED;
- (void)flushContext:(CGContextRef)context;
@property id document;
@end

@interface BNQLGenerator : NSObject
/* The one that claims a type most closely, and how many steps up from the type its claim is. */
+ (BNQLGenerator *)generatorForType:(NSString *)type distance:(NSUInteger *)distance;
@property (readonly) NSBundle *bundle;
- (void)generate:(BNQLRequest *)request;
- (void)cancel:(BNQLRequest *)request;
@end

/* Steps from a type up to one it conforms to; NSNotFound when it does not. */
NSUInteger BNQLDistance(NSString *type, NSString *to);
