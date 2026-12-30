/* bitten SDK: NSFileWrapper, a file, directory or symbolic link held as an
 * object. Included from Foundation.h. */
#ifndef BITTEN_FOUNDATION_NSFILEWRAPPER_H
#define BITTEN_FOUNDATION_NSFILEWRAPPER_H

#pragma clang assume_nonnull begin

typedef NS_OPTIONS(NSUInteger, NSFileWrapperReadingOptions) {
    NSFileWrapperReadingImmediate = 1,
    NSFileWrapperReadingWithoutMapping = 2
} NS_SWIFT_NAME(FileWrapper.ReadingOptions);
typedef NS_OPTIONS(NSUInteger, NSFileWrapperWritingOptions) {
    NSFileWrapperWritingAtomic = 1,
    NSFileWrapperWritingWithNameUpdating = 2
} NS_SWIFT_NAME(FileWrapper.WritingOptions);

NS_SWIFT_NAME(FileWrapper)
@interface NSFileWrapper : NSObject <NSSecureCoding>
- (nullable instancetype)initWithURL:(NSURL *)url options:(NSFileWrapperReadingOptions)options error:(NSError **)outError;
- (instancetype)initDirectoryWithFileWrappers:(NSDictionary<NSString *, NSFileWrapper *> *)childrenByPreferredName;
- (instancetype)initRegularFileWithContents:(NSData *)contents;
- (instancetype)initSymbolicLinkWithDestinationURL:(NSURL *)url;
- (nullable instancetype)initWithSerializedRepresentation:(NSData *)serializeRepresentation;
- (nullable instancetype)initWithCoder:(NSCoder *)inCoder;
@property (readonly, getter=isDirectory) BOOL directory;
@property (readonly, getter=isRegularFile) BOOL regularFile;
@property (readonly, getter=isSymbolicLink) BOOL symbolicLink;
@property (nullable, copy) NSString *preferredFilename;
@property (nullable, copy) NSString *filename;
@property (copy) NSDictionary<NSString *, id> *fileAttributes;
- (BOOL)matchesContentsOfURL:(NSURL *)url;
- (BOOL)readFromURL:(NSURL *)url options:(NSFileWrapperReadingOptions)options error:(NSError **)outError;
- (BOOL)writeToURL:(NSURL *)url options:(NSFileWrapperWritingOptions)options originalContentsURL:(nullable NSURL *)originalContentsURL error:(NSError **)outError;
@property (nullable, readonly, copy) NSData *serializedRepresentation;
- (NSString *)addFileWrapper:(NSFileWrapper *)child;
- (NSString *)addRegularFileWithContents:(NSData *)data preferredFilename:(NSString *)fileName;
- (void)removeFileWrapper:(NSFileWrapper *)child;
@property (nullable, readonly, copy) NSDictionary<NSString *, NSFileWrapper *> *fileWrappers;
- (nullable NSString *)keyForFileWrapper:(NSFileWrapper *)child NS_SWIFT_NAME(keyForChildFileWrapper(_:));
@property (nullable, readonly, copy) NSData *regularFileContents;
@property (nullable, readonly, copy) NSURL *symbolicLinkDestinationURL;
@end

/* From before Mac OS X 10.6, by path. */
@interface NSFileWrapper (NSDeprecated)
- (nullable id)initWithPath:(NSString *)path __attribute__((swift_private));
- (id)initSymbolicLinkWithDestination:(NSString *)path __attribute__((swift_private));
- (BOOL)needsToBeUpdatedFromPath:(NSString *)path;
- (BOOL)updateFromPath:(NSString *)path;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomicFlag updateFilenames:(BOOL)updateFilenamesFlag;
- (NSString *)addFileWithPath:(NSString *)path;
- (NSString *)addSymbolicLinkWithDestination:(NSString *)path preferredFilename:(NSString *)filename;
- (NSString *)symbolicLinkDestination;
@end

#pragma clang assume_nonnull end
#endif
