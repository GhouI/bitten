// File wrappers, a file manager's delegate, where things are in the standard
// folders, app group folders, and a file's type and creator.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, b) do { id a_ = (a), b_ = (b); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)

static NSFileManager *fm;
static NSURL *top;
static NSData *D(NSString *s) { return [s dataUsingEncoding:NSUTF8StringEncoding]; }
static NSURL *at(NSString *path) { return [top URLByAppendingPathComponent:path isDirectory:NO]; }
static NSString *text(NSString *path) { return [NSString stringWithContentsOfURL:at(path) encoding:NSUTF8StringEncoding error:NULL]; }
static void put(NSString *path, NSString *s) { CHECK([D(s) writeToURL:at(path) atomically:NO]); }
static NSArray *names(NSString *path) { return [[fm contentsOfDirectoryAtPath:at(path).path error:NULL] sortedArrayUsingSelector:@selector(compare:)]; }

static void made(void) {
    NSFileWrapper *file = [[NSFileWrapper alloc] initRegularFileWithContents:D(@"one")];
    CHECK(file.regularFile && !file.directory && !file.symbolicLink && !file.filename && !file.preferredFilename);
    SAME(file.regularFileContents, D(@"one"));
    RAISES(NSInternalInconsistencyException, file.fileWrappers);
    RAISES(NSInternalInconsistencyException, file.symbolicLinkDestinationURL);
    RAISES(NSInternalInconsistencyException, [file addFileWrapper:file]);
    RAISES(NSInvalidArgumentException, [file setPreferredFilename:@""]);

    NSFileWrapper *dir = [[NSFileWrapper alloc] initDirectoryWithFileWrappers:@{@"a.txt" : file}];
    SAME(file.preferredFilename, @"a.txt");
    SAME([dir keyForFileWrapper:file], @"a.txt");
    RAISES(NSInvalidArgumentException, [dir addFileWrapper:[[NSFileWrapper alloc] initRegularFileWithContents:D(@"x")]]);
    /* a second of the same name has another key */
    NSString *second = [dir addRegularFileWithContents:D(@"two") preferredFilename:@"a.txt"];
    CHECK(![second isEqual:@"a.txt"] && [second.pathExtension isEqual:@"txt"]);
    SAME(dir.fileWrappers[second].preferredFilename, @"a.txt");
    SAME(dir.fileWrappers[second].regularFileContents, D(@"two"));
    /* a new name moves it in its parent */
    file.preferredFilename = @"b.txt";
    SAME([dir keyForFileWrapper:file], @"b.txt");
    CHECK(dir.fileWrappers.count == 2 && !dir.fileWrappers[@"a.txt"]);
    [dir removeFileWrapper:dir.fileWrappers[second]];
    SAME(dir.fileWrappers, @{@"b.txt" : file});

    NSFileWrapper *link = [[NSFileWrapper alloc] initSymbolicLinkWithDestinationURL:[NSURL fileURLWithPath:@"b.txt" isDirectory:NO relativeToURL:top]];
    link.preferredFilename = @"link";
    [dir addFileWrapper:link];
    NSFileWrapper *inner = [[NSFileWrapper alloc] initDirectoryWithFileWrappers:@{}];
    inner.preferredFilename = @"inner";
    [inner addRegularFileWithContents:D(@"deep") preferredFilename:@"deep.txt"];
    [dir addFileWrapper:inner];

    NSError *error = nil;
    CHECK([dir writeToURL:at(@"pack") options:NSFileWrapperWritingAtomic | NSFileWrapperWritingWithNameUpdating originalContentsURL:nil error:&error]);
    SAME(names(@"pack"), (@[ @"b.txt", @"inner", @"link" ]));
    SAME(text(@"pack/inner/deep.txt"), @"deep");
    SAME(text(@"pack/link"), @"one");
    SAME([fm destinationOfSymbolicLinkAtPath:at(@"pack/link").path error:NULL], @"b.txt");
    SAME(dir.filename, @"pack");
    SAME(file.filename, @"b.txt");
    CHECK([dir matchesContentsOfURL:at(@"pack")]);

    /* as data and back; other data is refused */
    NSFileWrapper *back = [[NSFileWrapper alloc] initWithSerializedRepresentation:dir.serializedRepresentation];
    SAME(back.fileWrappers[@"inner"].fileWrappers[@"deep.txt"].regularFileContents, D(@"deep"));
    SAME(back.fileWrappers[@"link"].symbolicLinkDestinationURL.relativePath, @"b.txt");
    CHECK(![[NSFileWrapper alloc] initWithSerializedRepresentation:D(@"rtfd and more")]);
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:dir requiringSecureCoding:YES error:NULL];
    back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSFileWrapper class] fromData:archive error:NULL];
    SAME(back.fileWrappers[@"b.txt"].regularFileContents, D(@"one"));
}

static ino_t inode(NSString *path) {
    struct stat st = {0};
    stat(at(path).path.fileSystemRepresentation, &st);
    return st.st_ino;
}
static void read_and_saved(void) {
    NSError *error = nil;
    NSFileWrapper *pack = [[NSFileWrapper alloc] initWithURL:at(@"pack") options:0 error:&error];
    CHECK(pack.directory && !error);
    SAME(pack.filename, @"pack");
    SAME(pack.preferredFilename, @"pack");
    NSFileWrapper *b = pack.fileWrappers[@"b.txt"], *inner = pack.fileWrappers[@"inner"];
    SAME(b.fileAttributes[NSFileSize], @3);
    SAME(b.regularFileContents, D(@"one"));
    CHECK(![[NSFileWrapper alloc] initWithURL:at(@"none") options:0 error:&error] && error.code == NSFileReadNoSuchFileError);

    /* the disk changes: what stayed is the same object */
    CHECK([pack matchesContentsOfURL:at(@"pack")] || !inner.fileWrappers || [pack matchesContentsOfURL:at(@"pack")]);
    put(@"pack/new.txt", @"new");
    CHECK(![pack matchesContentsOfURL:at(@"pack")]);
    CHECK([pack readFromURL:at(@"pack") options:NSFileWrapperReadingImmediate error:NULL]);
    CHECK(pack.fileWrappers[@"b.txt"] == b && pack.fileWrappers.count == 4);
    CHECK([fm removeItemAtURL:at(@"pack/new.txt") error:NULL]);
    SAME(pack.fileWrappers[@"new.txt"].regularFileContents, D(@"new"));

    /* saved over itself: what did not change is linked, not written again */
    ino_t was = inode(@"pack/b.txt");
    [pack removeFileWrapper:pack.fileWrappers[@"link"]];
    [pack addRegularFileWithContents:D(@"more") preferredFilename:@"more.txt"];
    CHECK([pack writeToURL:at(@"pack") options:NSFileWrapperWritingAtomic | NSFileWrapperWritingWithNameUpdating originalContentsURL:at(@"pack") error:&error]);
    SAME(names(@"pack"), (@[ @"b.txt", @"inner", @"more.txt", @"new.txt" ]));
    CHECK(inode(@"pack/b.txt") == was);
    SAME(names(@""), (@[ @"pack" ]));

    /* a write that fails leaves what was there */
    CHECK(![pack writeToURL:at(@"no/such/place") options:0 originalContentsURL:nil error:&error] && error);
    SAME(text(@"pack/more.txt"), @"more");
}

@interface Watcher : NSObject <NSFileManagerDelegate>
@property (copy) NSString *skipped;
@property NSMutableArray *asked, *errors;
@property BOOL goesOn;
@end
@implementation Watcher
- (BOOL)fileManager:(NSFileManager *)m shouldCopyItemAtURL:(NSURL *)from toURL:(NSURL *)to {
    [self.asked addObject:from.lastPathComponent];
    return ![from.lastPathComponent isEqual:self.skipped];
}
- (BOOL)fileManager:(NSFileManager *)m shouldCopyItemAtPath:(NSString *)from toPath:(NSString *)to {
    [self.asked addObject:@"by path"];
    return YES;
}
- (BOOL)fileManager:(NSFileManager *)m shouldRemoveItemAtPath:(NSString *)path { return ![path.lastPathComponent isEqual:self.skipped]; }
- (BOOL)fileManager:(NSFileManager *)m shouldProceedAfterError:(NSError *)error copyingItemAtPath:(NSString *)from toPath:(NSString *)to {
    [self.errors addObject:from.lastPathComponent];
    return self.goesOn;
}
@end
static void delegates(void) {
    NSFileManager *mine = [[NSFileManager alloc] init];
    Watcher *w = [Watcher new];
    w.asked = [NSMutableArray array];
    w.errors = [NSMutableArray array];
    w.skipped = @"inner";
    mine.delegate = w;
    CHECK(mine.delegate == w && !fm.delegate);
    [fm setAttributes:@{NSFileModificationDate : [NSDate dateWithTimeIntervalSince1970:1000000000]} ofItemAtPath:at(@"pack/b.txt").path error:NULL];
    CHECK([mine copyItemAtURL:at(@"pack") toURL:at(@"copy") error:NULL]);
    SAME(names(@"copy"), (@[ @"b.txt", @"more.txt", @"new.txt" ]));
    SAME(w.asked[0], @"pack");
    CHECK(w.asked.count == 5 && ![w.asked containsObject:@"by path"]);
    /* a copy keeps the date of its last change */
    SAME([fm attributesOfItemAtPath:at(@"copy/b.txt").path error:NULL][NSFileModificationDate], [NSDate dateWithTimeIntervalSince1970:1000000000]);
    NSError *error = nil;
    CHECK(![mine copyItemAtURL:at(@"pack") toURL:at(@"copy") error:&error] && error.code == NSFileWriteFileExistsError);
    w.goesOn = YES;
    CHECK([mine copyItemAtURL:at(@"pack") toURL:at(@"copy") error:NULL]);
    SAME(w.errors, (@[ @"pack", @"pack" ]));
    w.skipped = @"copy";
    CHECK([mine removeItemAtURL:at(@"copy") error:NULL] && [fm fileExistsAtPath:at(@"copy").path]);
    CHECK([fm linkItemAtURL:at(@"copy") toURL:at(@"linked") error:NULL] && inode(@"linked/b.txt") == inode(@"copy/b.txt") && inode(@"linked") != inode(@"copy"));
}

static void places(void) {
    NSURLRelationship r = 9;
    CHECK([fm getRelationship:&r ofDirectoryAtURL:at(@"pack") toItemAtURL:at(@"pack/inner/deep.txt") error:NULL] && r == NSURLRelationshipContains);
    CHECK([fm getRelationship:&r ofDirectoryAtURL:at(@"pack") toItemAtURL:at(@"pack") error:NULL] && r == NSURLRelationshipSame);
    [fm copyItemAtURL:at(@"copy") toURL:at(@"pack2") error:NULL];
    CHECK([fm getRelationship:&r ofDirectoryAtURL:at(@"pack") toItemAtURL:at(@"pack2") error:NULL] && r == NSURLRelationshipOther);
    NSError *error = nil;
    CHECK(![fm getRelationship:&r ofDirectoryAtURL:at(@"pack") toItemAtURL:at(@"none") error:&error] && error);
    NSURL *trashed = nil;
    CHECK([fm trashItemAtURL:at(@"pack2") resultingItemURL:&trashed error:NULL]);
    CHECK([fm getRelationship:&r ofDirectory:NSTrashDirectory inDomain:0 toItemAtURL:trashed error:NULL] && r == NSURLRelationshipContains);
    CHECK([fm getRelationship:&r ofDirectory:NSTrashDirectory inDomain:0 toItemAtURL:at(@"pack") error:NULL] && r == NSURLRelationshipOther);

    /* a group this program is not entitled to: where it would be, and nothing there */
    NSURL *group = [fm containerURLForSecurityApplicationGroupIdentifier:@"TEAM.example group"];
    SAME(group.path, [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Group Containers/TEAM.example group"]);
    CHECK(group.hasDirectoryPath && ![group checkResourceIsReachableAndReturnError:NULL]);

    CHECK(!fm.ubiquityIdentityToken && ![fm URLForUbiquityContainerIdentifier:nil] && ![fm isUbiquitousItemAtURL:at(@"pack")]);
    CHECK(![fm setUbiquitous:YES itemAtURL:at(@"pack") destinationURL:at(@"cloud") error:&error] && error.code == NSUbiquitousFileUnavailableError);
    CHECK([fm fileExistsAtPath:at(@"pack").path]);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSDictionary *services = nil;
    __block NSError *problem = nil;
    [fm getFileProviderServicesForItemAtURL:at(@"pack") completionHandler:^(NSDictionary *s, NSError *e) { services = s; problem = e; dispatch_semaphore_signal(done); }];
    CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
    SAME(services, @{});
    [fm unmountVolumeAtURL:at(@"pack") options:0 completionHandler:^(NSError *e) { problem = e; dispatch_semaphore_signal(done); }];
    CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0 && problem.code == NSFileManagerUnmountUnknownError);
}

static void types(void) {
    SAME(NSFileTypeForHFSTypeCode('TEXT'), @"'TEXT'");
    CHECK(NSHFSTypeCodeFromFileType(@"'TEXT'") == 'TEXT' && NSHFSTypeCodeFromFileType(@"txt") == 0);
    NSString *path = at(@"copy/b.txt").path;
    SAME([fm attributesOfItemAtPath:path error:NULL][NSFileHFSTypeCode], @0);
    CHECK([fm setAttributes:@{NSFileHFSTypeCode : @((OSType)'PNGf'), NSFileHFSCreatorCode : @((OSType)'ogle')} ofItemAtPath:path error:NULL]);
    SAME([fm attributesOfItemAtPath:path error:NULL][NSFileHFSTypeCode], @((OSType)'PNGf'));
    SAME([fm attributesOfItemAtPath:path error:NULL][NSFileHFSCreatorCode], @((OSType)'ogle'));
    SAME(NSHFSTypeOfFile(path), @"'PNGf'");
    CHECK(!NSHFSTypeOfFile(@"/no/such/file"));

    NSData *mark = [at(@"pack/b.txt") bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:NULL];
    SAME(([NSURL resourceValuesForKeys:@[ NSURLNameKey, NSURLFileSizeKey ] fromBookmarkData:mark]), (@{NSURLNameKey : @"b.txt", NSURLFileSizeKey : @3}));
    SAME([[NSData alloc] initWithBase64EncodedData:D(@"b25l") options:0], D(@"one"));
}

static void progress(void) {
    NSProgress *all = [NSProgress progressWithTotalUnitCount:10];
    CHECK(![NSProgress currentProgress]);
    [all becomeCurrentWithPendingUnitCount:4];
    CHECK([NSProgress currentProgress] == all);
    NSProgress *child = [NSProgress progressWithTotalUnitCount:2], *other = [NSProgress progressWithTotalUnitCount:2];
    [all resignCurrent];
    CHECK(![NSProgress currentProgress] && all.completedUnitCount == 0);
    child.completedUnitCount = 1;
    CHECK(all.fractionCompleted == 0.2);
    child.completedUnitCount = 2;
    other.completedUnitCount = 2;
    CHECK(all.completedUnitCount == 4);
    /* nobody took these */
    [all performAsCurrentWithPendingUnitCount:6 usingBlock:^{}];
    CHECK(all.completedUnitCount == 10 && all.finished);
    RAISES(NSInternalInconsistencyException, ([all resignCurrent], 0));
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        fm = [NSFileManager defaultManager];
        char dir[] = "/tmp/filesXXXXXX";
        CHECK(mkdtemp(dir));
        top = [NSURL fileURLWithPath:[NSString stringWithUTF8String:dir] isDirectory:YES];
        made();
        read_and_saved();
        delegates();
        places();
        types();
        progress();
        [fm removeItemAtURL:top error:NULL];
    }
    if (failures) return 1;
    printf("files: ok\n");
    return 0;
}
