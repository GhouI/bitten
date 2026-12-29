/* The objects around a text view: NSTextContainer, NSTextAttachment and
 * NSTextRange. */
#import <AppKit/AppKit.h>

@implementation NSTextContainer {
    NSSize _size;
    CGFloat _padding;
    BOOL _widthTracks, _heightTracks;
    __weak NSTextView *_textView;
    __weak NSLayoutManager *_layoutManager;
    NSLineBreakMode _lineBreakMode;
    NSUInteger _maximumNumberOfLines;
}
- (instancetype)initWithSize:(NSSize)size {
    self = [super init];
    _size = size;
    _padding = 5;
    _lineBreakMode = NSLineBreakByWordWrapping;
    return self;
}
- (instancetype)init { return [self initWithSize:NSMakeSize(1e7, 1e7)]; }
- (instancetype)initWithContainerSize:(NSSize)size { return [self initWithSize:size]; }
- (NSSize)size { return _size; }
- (void)setSize:(NSSize)s { _size = s; }
- (NSSize)containerSize { return _size; }
- (void)setContainerSize:(NSSize)s { _size = s; }
- (CGFloat)lineFragmentPadding { return _padding; }
- (void)setLineFragmentPadding:(CGFloat)p { _padding = p; }
- (BOOL)widthTracksTextView { return _widthTracks; }
- (void)setWidthTracksTextView:(BOOL)b { _widthTracks = b; }
- (BOOL)heightTracksTextView { return _heightTracks; }
- (void)setHeightTracksTextView:(BOOL)b { _heightTracks = b; }
- (NSTextView *)textView { return _textView; }
- (void)setTextView:(NSTextView *)v { _textView = v; }
- (NSLayoutManager *)layoutManager { return _layoutManager; }
- (void)setLayoutManager:(NSLayoutManager *)m { _layoutManager = m; }
- (NSLineBreakMode)lineBreakMode { return _lineBreakMode; }
- (void)setLineBreakMode:(NSLineBreakMode)m { _lineBreakMode = m; }
- (NSUInteger)maximumNumberOfLines { return _maximumNumberOfLines; }
- (void)setMaximumNumberOfLines:(NSUInteger)n { _maximumNumberOfLines = n; }
@end

/* A string of the attachment character carrying the attachment (as
 * AppKit's NSAttributedString addition makes one). */
@implementation NSAttributedString (BittenAttachment)
+ (NSAttributedString *)attributedStringWithAttachment:(NSTextAttachment *)attachment {
    unichar c = 0xFFFC;
    NSString *s = [NSString stringWithCharacters:&c length:1];
    return [[NSAttributedString alloc] initWithString:s attributes:attachment ? @{ @"NSAttachment" : attachment } : @{}];
}
@end

/* The Look Up panel: there is none here. */
@implementation NSView (BittenDefinition)
- (void)showDefinitionForAttributedString:(NSAttributedString *)s atPoint:(NSPoint)p {}
- (void)showDefinitionForAttributedString:(NSAttributedString *)s range:(NSRange)r options:(NSDictionary *)o
            baselineOriginProvider:(NSPoint (^)(NSRange))provider {}
@end

@implementation NSTextAttachment {
    NSData *_contents;
    NSString *_fileType;
    NSImage *_image;
    NSRect _bounds;
    id _fileWrapper;
    id _attachmentCell;
}
- (instancetype)initWithData:(NSData *)data ofType:(NSString *)uti {
    self = [super init];
    _contents = data;
    _fileType = [uti copy];
    return self;
}
- (instancetype)init { return [self initWithData:nil ofType:nil]; }
- (instancetype)initWithFileWrapper:(id )w {
    self = [self initWithData:nil ofType:nil];
    _fileWrapper = w;
    return self;
}
+ (NSAttributedString *)_bn_attachmentString { return nil; }
- (NSData *)contents { return _contents; }
- (void)setContents:(NSData *)d { _contents = d; }
- (NSString *)fileType { return _fileType; }
- (void)setFileType:(NSString *)t { _fileType = [t copy]; }
- (NSImage *)image {
    if (!_image && _contents) _image = [[NSImage alloc] initWithData:_contents];
    return _image;
}
- (void)setImage:(NSImage *)i { _image = i; }
- (NSRect)bounds {
    if (NSIsEmptyRect(_bounds) && self.image) return NSMakeRect(0, 0, self.image.size.width, self.image.size.height);
    return _bounds;
}
- (void)setBounds:(NSRect)b { _bounds = b; }
- (id )fileWrapper { return _fileWrapper; }
- (void)setFileWrapper:(id )w { _fileWrapper = w; }
- (id)attachmentCell { return _attachmentCell; }
- (void)setAttachmentCell:(id)c {
    _attachmentCell = c;
    if ([c respondsToSelector:@selector(setAttachment:)]) [c setAttachment:self];
}
- (void)dealloc {
    if ([_attachmentCell respondsToSelector:@selector(setAttachment:)] && [_attachmentCell attachment] == self)
        [_attachmentCell setAttachment:nil];
}
@end

@implementation NSTextRange {
    id<NSTextLocation> _location, _end;
}
- (instancetype)initWithLocation:(id<NSTextLocation>)location endLocation:(id<NSTextLocation>)end {
    if (end && [location compare:end] == NSOrderedDescending) return nil;
    self = [super init];
    _location = location;
    _end = end ?: location;
    return self;
}
- (instancetype)initWithLocation:(id<NSTextLocation>)location { return [self initWithLocation:location endLocation:nil]; }
- (id<NSTextLocation>)location { return _location; }
- (id<NSTextLocation>)endLocation { return _end; }
- (BOOL)isEmpty { return [_location compare:_end] == NSOrderedSame; }
- (BOOL)isEqualToTextRange:(NSTextRange *)o {
    return [_location compare:o.location] == NSOrderedSame && [_end compare:o.endLocation] == NSOrderedSame;
}
- (BOOL)containsLocation:(id<NSTextLocation>)l {
    return [_location compare:l] != NSOrderedDescending && [l compare:_end] == NSOrderedAscending;
}
- (BOOL)containsRange:(NSTextRange *)r {
    return [_location compare:r.location] != NSOrderedDescending && [r.endLocation compare:_end] != NSOrderedDescending;
}
- (BOOL)intersectsWithTextRange:(NSTextRange *)r {
    return [_location compare:r.endLocation] == NSOrderedAscending && [r.location compare:_end] == NSOrderedAscending;
}
@end
